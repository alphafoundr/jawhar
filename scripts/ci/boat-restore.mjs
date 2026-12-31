#!/usr/bin/env node
// Run right after checkout (no setup-node: the snapshot pins Node). Config schema is documented in boat-snapshot.mjs.
// Options: --config <path> --project <dir> (repeatable) --images --wait-images --fail-on-miss
import { readFileSync, writeFileSync, readdirSync, existsSync, renameSync, mkdirSync, utimesSync, openSync, appendFileSync, rmSync, statSync, symlinkSync } from 'node:fs';
import { resolve, join, dirname, relative, isAbsolute } from 'node:path';
import { homedir } from 'node:os';
import { createHash } from 'node:crypto';
import { execFileSync, spawn, spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

function globToRegExp(pattern) {
  if (!pattern || pattern.includes('/') || pattern.includes('\\') || pattern === '.' || pattern === '..') {
    throw Error(`invalid checkCache bucket path: ${pattern}`);
  }
  return new RegExp(`^${pattern.replace(/[.+?^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '.*')}$`);
}

const normProjectDir = d => {
  const s = String(d ?? '').replace(/\\/g, '/').replace(/^\.\/+/, '').replace(/\/+$/, '');
  return s || '.';
};

/**
 * Reconciles the snapshot's checkCache directory against current config inputs and lockfile misses.
 * When `config.buckets` is defined, only the buckets whose project lockfile or config inputs
 * changed are removed; unaffected tool caches remain warm. Any top-level `config.inputs` entry not
 * assigned to a bucket acts as a global input (fail closed).
 */
export function reconcileCheckCache({ kept, moved, hasRecord, missedProjects, knownProjects = null, config, known, digest }) {
  const wipeAll = reason => {
    rmSync(kept, { recursive: true, force: true });
    mkdirSync(kept, { recursive: true });
    return { wiped: true, reason, invalidated: [] };
  };
  if (!moved) return wipeAll('the folder');
  if (!hasRecord || !existsSync(kept)) return wipeAll('the snapshot (it holds none)');

  const buckets = config.buckets;
  if (!buckets || !Object.keys(buckets).length) {
    if (missedProjects.size) return wipeAll('a lockfile');
    let changed = '';
    try { changed = (config.inputs ?? []).find(file => known[file] !== digest(file)) ?? ''; }
    catch (e) { changed = e.message; }
    if (changed) return wipeAll(changed);
    return { wiped: false, reason: '', invalidated: [] };
  }

  // Compile and validate every bucket glob upfront so bad configs fail closed even on cache hit.
  const bucketMatchers = Object.fromEntries(
    Object.entries(buckets).map(([name, b]) => [name, (b.paths ?? []).map(globToRegExp)]),
  );
  const allBucketMatchers = Object.values(bucketMatchers).flat();

  const digestCache = new Map();
  const checkFile = file => {
    if (!digestCache.has(file)) digestCache.set(file, digest(file));
    return digestCache.get(file);
  };

  const bucketedInputs = new Set(Object.values(buckets).flatMap(b => b.inputs ?? []));
  const globalInputs = (config.inputs ?? []).filter(file => !bucketedInputs.has(file));
  if (globalInputs.length) {
    let globalChanged = '';
    try { globalChanged = globalInputs.find(file => known[file] !== checkFile(file)) ?? ''; }
    catch (e) { globalChanged = e.message; }
    if (globalChanged) return wipeAll(globalChanged);
  }

  const invalidated = [];
  for (const [name, bucket] of Object.entries(buckets)) {
    let reason = '';
    if (bucket.project) {
      const proj = normProjectDir(bucket.project);
      if (knownProjects && !knownProjects.has(proj)) reason = `unknown project (${proj})`;
      else if (missedProjects.has(proj)) reason = `lockfile (${proj})`;
    } else if (missedProjects.size) {
      reason = 'a lockfile';
    }
    if (!reason) {
      try { reason = (bucket.inputs ?? []).find(file => known[file] !== checkFile(file)) ?? ''; }
      catch (e) { reason = e.message; }
    }
    if (!reason) continue;
    const matchers = bucketMatchers[name];
    for (const entry of readdirSync(kept)) {
      if (matchers.some(re => re.test(entry))) {
        rmSync(join(kept, entry), { recursive: true, force: true });
      }
    }
    invalidated.push({ name, reason });
  }
  // Fail closed for any unbucketed cache entry when a lockfile missed.
  if (missedProjects.size) {
    const unowned = [];
    for (const entry of readdirSync(kept)) {
      if (!allBucketMatchers.some(re => re.test(entry))) {
        rmSync(join(kept, entry), { recursive: true, force: true });
        unowned.push(entry);
      }
    }
    if (unowned.length) invalidated.push({ name: 'unbucketed', reason: `a lockfile (${unowned.join(', ')})` });
  }
  return { wiped: false, reason: '', invalidated };
}

async function main() {
let root = process.cwd();
const args = process.argv.slice(2);
let configPath = '.github/boat-snapshot.json', failOnMiss = false;
const selectedProjects = [];
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--config') configPath = args[++i];
  else if (args[i] === '--project') {
    if (!args[i + 1]) throw Error('--project requires a directory');
    selectedProjects.push(args[++i]);
  }
  else if (args[i] === '--fail-on-miss') failOnMiss = true;
  else if (args[i] === '--images' || args[i] === '--wait-images') continue;
  else throw Error(`unknown argument ${args[i]}`);
}
const config = JSON.parse(readFileSync(configPath, 'utf8'));
const repo = process.env.GITHUB_REPOSITORY?.split('/').pop() || execFileSync('git', ['remote', 'get-url', 'origin'], { encoding: 'utf8', env: { ...process.env, CI: 'true' } }).trim().split(/[/:]/).pop().replace(/\.git$/, '');
if (!/^[a-z0-9-]+$/.test(repo)) throw Error('invalid repo');
const work = join(homedir(), 'ci-cache', repo, 'work'); // the folder the snapshot was built in
let cache = work;
function inside(base, path) {
  const result = resolve(base, path), rel = relative(base, result);
  if (rel.startsWith('..') || isAbsolute(rel)) throw Error(`path escapes root: ${path}`);
  return result;
}
const warn = msg => console.log(`::warning::${String(msg).replace(/[\r\n]/g, ' ')}`);
let record;
try { record = JSON.parse(readFileSync(join(dirname(cache), 'snapshot.json'), 'utf8')); } catch (e) { warn(`snapshot unavailable: ${e.code || e.message}`); }
const baseEnv = { ...process.env, CI: 'true', PLAYWRIGHT_BROWSERS_PATH: join(homedir(), '.local/share/ms-playwright') };
delete baseEnv.NODE_AUTH_TOKEN;
const installEnv = process.env.NODE_AUTH_TOKEN ? { ...baseEnv, NODE_AUTH_TOKEN: process.env.NODE_AUTH_TOKEN } : baseEnv;
// Toolchains outside Node (config env/path, e.g. Flutter, JDK, Android SDK in $HOME): this step and
// every later step of the job get them.
const home = v => String(v).replace(/\$HOME\b/g, homedir());
const toolPath = (config.path ?? []).map(home);
if (toolPath.length) {
  baseEnv.PATH = `${toolPath.join(':')}:${baseEnv.PATH}`;
  installEnv.PATH = baseEnv.PATH;
  if (process.env.GITHUB_PATH) appendFileSync(process.env.GITHUB_PATH, [...toolPath].reverse().map(p => `${p}\n`).join(''));
}
for (const [k, v] of Object.entries(config.env ?? {})) {
  if (!/^[A-Z_][A-Z0-9_]*$/.test(k) || /[\r\n]/.test(v)) throw Error(`invalid env entry ${k}`);
  baseEnv[k] = home(v);
  installEnv[k] = baseEnv[k];
  if (process.env.GITHUB_ENV) appendFileSync(process.env.GITHUB_ENV, `${k}=${baseEnv[k]}\n`);
}
const run = (command, cwd, runEnv = baseEnv) => execFileSync(process.platform === 'win32' ? 'cmd.exe' : 'sh', process.platform === 'win32' ? ['/d', '/s', '/c', command] : ['-c', command], { cwd, env: runEnv, stdio: 'inherit' });
// The snapshot installs the pinned Node into /usr/local, so jobs need no setup-node step.
if (config.node && process.version !== `v${config.node}`) {
  // nvm or a runner tool cache can sit earlier on PATH than the snapshot's /usr/local/bin. Re-run
  // under the pinned Node and put /usr/local/bin first for the job's later steps.
  const pinned = '/usr/local/bin/node';
  let version = '';
  try { version = execFileSync(pinned, ['-v'], { encoding: 'utf8' }).trim(); } catch { /* reported as a version mismatch below */ }
  if (version === `v${config.node}` && !process.env.BOAT_RESTORE_REEXEC) {
    if (process.env.GITHUB_PATH) appendFileSync(process.env.GITHUB_PATH, '/usr/local/bin\n');
    console.log(`::notice::Boat restore: ${process.version} was first on PATH; using the pinned ${version} from /usr/local/bin`);
    const again = spawnSync(pinned, [process.argv[1], ...args], { stdio: 'inherit', env: { ...process.env, BOAT_RESTORE_REEXEC: '1', PATH: `/usr/local/bin:${process.env.PATH}` } });
    process.exit(again.status ?? 1);
  }
  throw Error(`Node ${process.version} is not the pinned v${config.node}; is the job running from its snapshot?`);
}
// imagesFile: one image per line, for a repo whose compose files read their image tags from a file.
function imagesToPull() {
  const listed = config.imagesFile ? readFileSync(inside(root, config.imagesFile), 'utf8').split(/\r?\n/).map(line => line.trim()).filter(Boolean) : [];
  return [...new Set([...(record?.images ?? []), ...(config.images ?? []), ...listed])];
}
// --wait-images: a later step that starts containers itself (docker run with its own timeout, not
// compose) first waits here: a foreground pull joins any background pull still in flight. Nothing
// else is restored. (alphafoundr-messaging run 41618453790: docker run timed out at 90 s mid-pull.)
if (args.includes('--wait-images')) {
  const images = imagesToPull();
  const started = Date.now();
  const results = await Promise.all(images.map(image => new Promise(done => {
    const child = spawn('docker', ['pull', '-q', image], { stdio: ['ignore', 'ignore', 'inherit'] });
    child.on('error', e => done(`${image}: ${e.message}`));
    child.on('close', code => done(code === 0 ? null : `${image}: exit ${code}`));
  })));
  const failed = results.filter(Boolean);
  if (failed.length) { console.log(`::error::Boat images: ${failed.join('; ')}`); process.exit(1); }
  console.log(`::notice::Boat images: ${images.length} ready after ${Math.round((Date.now() - started) / 1000)} s`);
  process.exit(0);
}
// A local Supabase publishes ports 54320 to 54329, inside the range Linux hands out at random to
// outgoing connections. When a connection (an image pull, the runner itself) gets 54322, the database
// cannot start: "failed to bind host port 0.0.0.0:54322/tcp: address already in use", and no listener
// shows on the port (bng-os run 50911742610; proven in a container 2026-12-21). Reserved ports are never handed out.
const stackPorts = new Set();
// A stack of its own (config.compose) publishes other ports: 54330 was taken in healsfit run 51549477973.
const supabaseConfig = join(root, 'supabase/config.toml');
const ownPorts = [
  ...(existsSync(supabaseConfig) ? [...readFileSync(supabaseConfig, 'utf8').matchAll(/^\s*\w*port\s*=\s*(\d+)/gm)].map(m => m[1]) : []),
  ...(config.compose ?? []).map(file => join(root, file)).filter(file => existsSync(file))
    .flatMap(file => [...readFileSync(file, 'utf8').matchAll(/^\s*-\s*['"]?(?:[\d.]+:)?(\d+):\d+(?:\/tcp)?['"]?\s*(?:#.*)?$/gm)].map(m => m[1])),
];
const inEphemeralCi = process.env.GITHUB_ACTIONS === 'true' || process.env.DIRECT_CI_JOB === '1';
if (inEphemeralCi && process.platform === 'linux' && (existsSync(supabaseConfig) || ownPorts.length)) {
  const own = [...new Set(ownPorts)];
  let held = '';
  try { held = readFileSync('/proc/sys/net/ipv4/ip_local_reserved_ports', 'utf8').trim(); } catch { /* the write below reports it */ }
  const ports = [...new Set([held, '54320-54329', ...own].filter(Boolean))].join(',');
  const set = spawnSync('sudo', ['-n', 'sysctl', '-qw', `net.ipv4.ip_local_reserved_ports=${ports}`], { encoding: 'utf8' });
  if (set.status === 0) {
    console.log(`::notice::Boat ports: ${ports} kept for the local stack`);
    for (let port = 54320; port < 54330; port++) stackPorts.add(port);
    for (const port of own) stackPorts.add(Number(port));
  }
  else warn(`ports not reserved for the local stack: ${set.stderr || set.error?.message || set.status}`);
}
// --images: start pulling the recorded Docker images in the background (Boat keeps no Docker
// state, and a parallel pull beat docker load). Later steps run while they download; compose
// joins any pull still in flight. Output goes to ~/ci-cache/<repo>/pull.log.
if (args.includes('--images')) {
  const images = imagesToPull();
  if (!images.length) warn('no Docker images recorded; compose will pull them');
  else {
    const log = openSync(join(dirname(cache), 'pull.log'), 'a');
    for (const image of images) {
      const child = spawn('docker', ['pull', '-q', image], { detached: true, env: baseEnv, stdio: ['ignore', log, log] });
      child.on('error', e => warn(`docker pull ${image}: ${e.message}`));
      child.unref();
    }
    console.log(`::notice::Boat images: pulling ${images.length} in the background`);
  }
}
// Boat fills a new machine's home folder from the snapshot in the background, through a mount named
// ascii-lazyfs. Two things go wrong for a job that does not wait for it (both measured 2026-12-21):
// 1. Moving a dependency tree before the loader logs HYDRATION-DONE (15 to 50 s after boot) turns every
//    file of it into a separate download: the ci-cadence mobile typecheck took 92 s to 10 minutes, not 11 to 20 s.
//    A packed snapshot holds a few large files, so this wait is 0 to 4 s there.
// 2. The loader then swaps the mount for the real disk, in the first second without file requests or 15 s
//    later. A step that runs across the swap finds itself in /var/lib/ascii-lazy/retired/home/..., so
//    process.cwd() no longer matches the paths of its own files (bng-os run 50914241297: three failed tests).
// So wait for both here. This loop reads nothing under the home folder, so the swap comes after about a second.
const mounts = process.env.BOAT_RESTORE_MOUNTS || '/proc/mounts', loaderLog = process.env.BOAT_RESTORE_LOADER_LOG || '/var/lib/ascii-lazy/daemon.out';
const diskLimit = Number(process.env.BOAT_RESTORE_DISK_WAIT_S || 180), swapLimit = Number(process.env.BOAT_RESTORE_SWAP_WAIT_S || 30);
const textOf = path => { try { return readFileSync(path, 'utf8'); } catch { return ''; } };
const lazyDisk = () => textOf(mounts).split('\n').some(l => l.startsWith(`ascii-lazyfs ${homedir()} `));
const loading = () => lazyDisk() && !textOf(loaderLog).includes('HYDRATION-DONE');
if (lazyDisk()) {
  const until = async (busy, limit) => {
    const started = Date.now(), seconds = () => (Date.now() - started) / 1000;
    while (busy() && seconds() < limit) await new Promise(done => setTimeout(done, 250));
    return Math.round(seconds());
  };
  const loaded = await until(loading, diskLimit);
  if (loading()) warn(`Boat disk still loading after ${loaded} s; later steps will be slow`);
  else {
    const swapped = await until(lazyDisk, swapLimit);
    if (lazyDisk()) warn(`Boat disk not swapped ${swapped} s after loading; a step may see /var/lib/ascii-lazy/retired as its folder`);
    else console.log(`::notice::Boat disk: loaded after ${loaded} s, swapped after ${swapped} s more`);
  }
  process.chdir(root); // leave the retired mount
}
// A connection opened before the ports were reserved keeps its port for 60 s after it closes
// (TIME-WAIT), and starting the stack twice in that minute fails twice (bng-os run 50913539735).
const portHolders = () => ['/proc/net/tcp', '/proc/net/tcp6'].flatMap(path => textOf(path).split('\n').slice(1))
  .map(line => line.trim().split(/\s+/)[1]?.split(':').pop()).filter(hex => hex && stackPorts.has(parseInt(hex, 16)));
if (stackPorts.size && portHolders().length) {
  const started = Date.now(), seconds = () => Math.round((Date.now() - started) / 1000);
  while (portHolders().length && seconds() < 70) await new Promise(done => setTimeout(done, 250));
  if (portHolders().length) warn(`ports of the local stack still held after ${seconds()} s: ${[...new Set(portHolders().map(hex => parseInt(hex, 16)))].join(', ')}`);
  else console.log(`::notice::Boat ports: free after ${seconds()} s`);
}
// Boat puts the runner in a new folder each time (~/actions-runner-7HQWXt), and most tools keep the folder in what
// they save: ESLint, tsrs, tsc, Next.js, and Jest, which starts over in another folder without a word (six test files of
// 1001-lab: 21 s, and 2 s with its saved results). So a job that uses saved results (checkCache in
// boat-snapshot.mjs) runs in the folder the snapshot was built in, and a link takes the checkout's place.
let moved = false;
if (config.checkCache && inEphemeralCi) {
  try {
    if (existsSync(work)) { cache = `${work}-snapshot`; renameSync(work, cache); }
    mkdirSync(dirname(work), { recursive: true });
    renameSync(root, work); symlinkSync(work, root);
    root = work; moved = true;
    process.chdir(root);
  } catch (e) { warn(`checkout not moved to the snapshot's folder (${e.message}); saved results are not used`); }
}
const normDir = d => { const rel = relative(root, inside(root, d)).replace(/\\/g, '/'); return rel || '.'; };
const selectedSet = new Set(selectedProjects.map(normDir));
if (selectedSet.size) {
  const known = new Set((config.projects ?? []).map(p => normDir(p.dir)));
  for (const dir of selectedSet) {
    if (!known.has(dir)) throw Error(`unknown --project ${dir}; configured projects: ${[...known].join(', ')}`);
  }
}
const projects = selectedSet.size ? config.projects.filter(p => selectedSet.has(normDir(p.dir))) : config.projects;
const fallbackInstall = command => {
  if (!/^\s*npm\s+ci(?:\s|$)/.test(command)) return command;
  const extra = ['--prefer-offline', '--no-audit', '--no-fund'].filter(flag => !new RegExp(`(?:^|\\s)${flag}(?:\\s|$)`).test(command));
  return extra.length ? `${command} ${extra.join(' ')}` : command;
};
const postinstallOf = dir => {
  const pkgPath = join(dir, 'package.json');
  if (!existsSync(pkgPath)) return null;
  try { return JSON.parse(readFileSync(pkgPath, 'utf8'))?.scripts?.postinstall?.trim() || null; } catch { return null; }
};
// Snapshots built since 2026-12-21 keep each project's trees, and the npm cache, in one packed file:
// Boat copies a snapshot file by file, so one large file arrives in seconds where 165,000 small ones
// took 30 to 50 s. All projects unpack side by side, before the loop below checks them one by one.
const packedDir = join(dirname(cache), 'packed');
const unpack = (file, target, members) => new Promise((done, fail) => {
  mkdirSync(target, { recursive: true });
  const child = spawn('tar', ['-I', 'zstd', '-xf', inside(packedDir, file), '-C', target, '--', ...members], { stdio: ['ignore', 'ignore', 'inherit'] });
  child.on('error', fail);
  child.on('close', code => (code === 0 ? done() : fail(Error(`unpacking ${file} failed with exit ${code}`))));
});
const lockHash = project => createHash('sha256').update(readFileSync(inside(inside(root, project.dir), project.lockfile))).digest('hex');
const entryOf = project => record?.repo === repo ? record.projects?.find(p => p.dir === project.dir && p.lockfile === project.lockfile) : undefined;
const unpackError = new Map(), unpackStarted = Date.now();
await Promise.all(projects.map(async project => {
  const entry = entryOf(project);
  try {
    if (!entry?.packed || project.cache === 'home' || entry.lockSha256 !== lockHash(project)) return;
    const trees = entry.nodeModules.filter(tree => !existsSync(inside(root, tree)));
    if (!trees.length) return;
    try { await unpack(entry.packed, root, trees); } catch (e) {
      for (const tree of trees) rmSync(inside(root, tree), { recursive: true, force: true });
      throw e;
    }
    entry.unpacked = trees;
  } catch (e) { unpackError.set(project, e); }
}).concat(moved && record?.checkCache?.packed ? unpack(record.checkCache.packed, dirname(work), ['checks']).catch(e => warn(e.message)) : []));
if (projects.some(p => entryOf(p)?.unpacked)) console.log(`::notice::Boat dependencies: unpacked in ${((Date.now() - unpackStarted) / 1000).toFixed(1)} s`);
let npmCacheReady = !record?.packedNpmCache || existsSync(join(homedir(), '.npm/_cacache'));
let restored = 0, installed = 0, missed = 0, derived = 0;
const installedDirs = new Set();
const missedProjects = new Set();
// The saved trees match the lockfile, so a package.json edited without its lockfile passes here and breaks the next
// real `npm ci` (Cadence, 2026-12-25). A folder where the two differ gets the real install, which decides.
const lockDrift = (cwd, lockfile) => {
  if (!lockfile.endsWith('package-lock.json')) return undefined;
  const list = pkg => ['dependencies', 'devDependencies', 'optionalDependencies']
    .map(kind => JSON.stringify(Object.entries(pkg[kind] || {}).sort(([a], [b]) => (a < b ? -1 : 1)))).join();
  const packages = JSON.parse(readFileSync(inside(cwd, lockfile), 'utf8')).packages || {};
  return Object.keys(packages).filter(dir => !/(^|\/)node_modules\//.test(dir)).find(dir => {
    const file = inside(cwd, join(dir, 'package.json'));
    return existsSync(file) && list(JSON.parse(readFileSync(file, 'utf8'))) !== list(packages[dir]);
  });
};
for (const project of projects) {
  const cwd = inside(root, project.dir);
  try {
    const entry = entryOf(project), hash = lockHash(project);
    if (unpackError.has(project)) throw unpackError.get(project);
    // cache:"home": the snapshot keeps the package cache under $HOME (pub), so install links it offline.
    if (project.cache === 'home') {
      if (!entry || entry.lockSha256 !== hash) warn(`${project.dir}: ${project.lockfile} changed since the snapshot; install may download`);
      run(project.install, cwd, installEnv); installed++; continue;
    }
    if (!entry || entry.lockSha256 !== hash || !Array.isArray(entry.nodeModules) || !entry.nodeModules.length) throw Error('missing dependency trees or stale lockfile');
    const drift = lockDrift(cwd, project.lockfile);
    if (drift !== undefined) throw Error(`${join(drift, 'package.json')} and ${project.lockfile} differ`);
    for (const tree of entry.nodeModules) {
      if (tree.split(/[\\/]/).pop() !== 'node_modules') throw Error('invalid dependency tree');
      const dest = inside(root, tree), source = inside(cache, tree);
      inside(cwd, relative(cwd, dest));
      if (!entry.unpacked?.includes(tree)) {
        if (existsSync(dest)) continue;
        mkdirSync(dirname(dest), { recursive: true }); renameSync(source, dest);
      }
      restored++;
      // The tree matches this lockfile, but its files predate the checkout. Tools that compare
      // mtimes (npm's hidden lockfile, HealsFit lane-init) would reinstall; mark it current.
      const hidden = join(dest, '.package-lock.json'), now = new Date();
      if (existsSync(hidden)) utimesSync(hidden, now, now);
    }
  } catch (e) {
    missed++;
    missedProjects.add(normDir(project.dir));
    warn(`Boat snapshot miss for ${project.dir} (${e.message}); running fallback install. Rebuild ${config.snapshot || 'the snapshot'} via CI snapshot.`);
    if (!npmCacheReady) {
      npmCacheReady = true;
      try { await unpack(record.packedNpmCache, join(homedir(), '.npm'), ['_cacache']); } catch (error) { warn(`npm cache: ${error.message}; install downloads instead`); }
    }
    run(fallbackInstall(project.install), cwd, installEnv);
    installed++;
    installedDirs.add(cwd);
  }
}
const derivedItems = selectedSet.size
  ? (config.derived ?? []).filter(item => {
      const itemDir = inside(root, item.dir);
      return [...selectedSet].some(p => {
        const rel = relative(inside(root, p), itemDir);
        return !rel.startsWith('..') && !isAbsolute(rel);
      });
    })
  : (config.derived ?? []);
for (const item of derivedItems) {
  const cwd = inside(root, item.dir);
  if (installedDirs.has(cwd) && postinstallOf(cwd) === item.run.trim()) {
    console.log(`::notice::Boat dependencies: skipped duplicate derived command already run by install (${item.dir}: ${item.run})`);
    continue;
  }
  run(item.run, inside(root, item.dir), baseEnv); derived++;
}
// What ESLint, Prettier, tsrs, tsc, Jest and Turborepo saved while the snapshot was built (checkCache in boat-snapshot.mjs).
if (config.checkCache) {
  // When --project skipped some configured projects, still verify their lockfiles (read-only hash)
  // so checkCache buckets tied to an unselected stale project are never restored from mismatched state.
  if (selectedSet.size) {
    for (const project of config.projects ?? []) {
      const pDir = normDir(project.dir);
      if (selectedSet.has(pDir)) continue;
      try {
        const entry = entryOf(project);
        const hash = lockHash(project);
        const drift = lockDrift(inside(root, project.dir), project.lockfile);
        if (!entry || entry.lockSha256 !== hash || drift !== undefined) missedProjects.add(pDir);
      } catch {
        missedProjects.add(pDir);
      }
    }
  }
  const kept = join(dirname(work), 'checks');
  const digest = path => { // a file, or a folder with everything in it; the same function is in boat-snapshot.mjs
    const files = statSync(inside(root, path)).isDirectory() ? readdirSync(inside(root, path), { recursive: true, withFileTypes: true }).filter(e => e.isFile()).map(e => join(e.parentPath, e.name)).sort() : [inside(root, path)];
    return files.reduce((hash, file) => hash.update(readFileSync(file)), createHash('sha256')).digest('hex');
  };
  const hasRecord = record?.repo === repo;
  const known = hasRecord ? record.checkCache?.inputs ?? {} : {};
  const knownProjects = new Set((config.projects ?? []).map(p => normDir(p.dir)));
  const outcome = reconcileCheckCache({ kept, moved, hasRecord, missedProjects, knownProjects, config: config.checkCache, known, digest });
  if (outcome.wiped) {
    console.log(`::notice::Boat check results: not used, changed since the snapshot: ${outcome.reason}`);
  } else {
    // changed.txt: what this checkout holds that the snapshot's commit did not. `git ls-files -s` prints "mode hash stage\tpath".
    const listed = text => text.split('\n').filter(Boolean).map(line => [line.slice(line.indexOf('\t') + 1), line.split(' ')[1]]);
    const before = new Map(listed(textOf(join(dirname(work), 'files.txt'))));
    const now = listed(execFileSync('git', ['-c', 'core.quotePath=false', 'ls-files', '-s'], { cwd: root, encoding: 'utf8', maxBuffer: 1 << 28 }));
    // Vitest saves a file with the paths its imports led to, so a saved file that imports a moved or deleted one fails
    // with "Cannot find module" although nothing is wrong (proven 2026-12-22). Forget the files that name one.
    const present = new Set(now.map(([file]) => file)), saved = join(kept, 'vitest');
    const gone = [...before.keys()].filter(file => !present.has(file) && /\.([cm]?[jt]sx?|json|css)$/.test(file) && !/\.(test|spec)\./.test(file)).map(file => `/${file.split('/').pop()}`);
    if (gone.length && existsSync(saved)) {
      const names = new RegExp([...new Set(gone)].map(name => name.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|'));
      const stale = readdirSync(saved).filter(file => names.test(readFileSync(join(saved, file), 'utf8')));
      for (const file of stale) rmSync(join(saved, file));
      console.log(`::notice::Boat check results: ${gone.length} files moved or deleted since the snapshot, ${stale.length} saved Vitest files forgotten`);
    }
    if (before.size) writeFileSync(join(kept, 'changed.txt'), now.filter(([file, hash]) => before.get(file) !== hash && existsSync(join(root, file))).map(([file]) => `${file}\n`).join(''));
    const keptEntries = readdirSync(kept).sort();
    if (outcome.invalidated.length) {
      const dropped = outcome.invalidated.map(b => `${b.name} (${b.reason})`).join(', ');
      console.log(`::notice::Boat check results: invalidated ${dropped}; kept ${keptEntries.join(', ') || 'none'} from the snapshot of ${record.builtAt}`);
    } else {
      console.log(`::notice::Boat check results: ${keptEntries.join(', ')} from the snapshot of ${record.builtAt}`);
    }
  }
  if (process.env.GITHUB_ENV) appendFileSync(process.env.GITHUB_ENV, `CI_CHECK_CACHE=${kept}\n`);
}
console.log(`::notice::Boat dependencies: restored ${restored} trees / installed ${installed} projects / derived ${derived} commands`);
if (failOnMiss && missed > 0) {
  console.log(`::error::Boat dependencies: ${missed} project(s) missed snapshot ${config.snapshot || repo}; rebuild via CI snapshot`);
  process.exit(1);
}
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
