#!/usr/bin/env node
// Per-repo .github/boat-snapshot.json schema (commands are trusted repository code):
// {snapshot:"ci-<repo>",type:"small|default|large|xlarge",node:"24.22.1",npm:"11.19.1",
//  nodeSha256:{x64:"<64-hex>",arm64:"<64-hex>"},
//  boatCliVersion:"1.0.155",boatCliSha256:"<64-hex>",
//  projects:[{dir:".",lockfile:"package-lock.json",install:"npm ci"}],
//  derived:[{dir:".",run:"npm run tokens:build"}],
//  playwright:{dir:".",browsers:["chromium"]},compose:["infra/compose.yml"],
//  images:["postgres:16.4"],imagesFile:"scripts/ci/compose-images.txt",apt:["postgresql-client"]}
// projects is required (may be empty for dependency-free tooling repos).
// derived/playwright/compose/images/apt/nodeSha256/boatCliVersion/boatCliSha256 are optional.
// Non-Node toolchains (first used by jawhar for Flutter and Android, 2026-12-10), all optional:
//  setup:[{dir:".",run:"bash scripts/ci/install-toolchain.sh"}]  snapshot only, after Node, before projects
//  warm:[{dir:".",run:"flutter build apk --debug"}]              snapshot only, after projects and derived
//  env:{JAVA_HOME:"/usr/lib/jvm/java-21-openjdk-amd64",ANDROID_HOME:"$HOME/android-sdk"}, path:["$HOME/flutter/bin"]
//    exported in every build command; boat-restore.mjs writes them to GITHUB_ENV/GITHUB_PATH.
//  projects[].cache:"home"  dependencies live under $HOME (pub cache), not in node_modules: restore re-runs install.
// Dependency trees and the npm cache are packed into one file each (~/ci-cache/<repo>/packed/): Boat
// copies a snapshot to a new machine file by file, so 165,000 small files took 30 to 50 s and one
// file of the same content takes a few (measured on ci-cadence, 2026-12-21). boat-restore.mjs
// unpacks them, and still reads snapshots made before that.
// checkCache:{inputs:["eslint.config.mjs"],run:[{dir:".",run:"npx eslint . --cache --cache-location $CI_CHECK_CACHE/eslint --cache-strategy content"}]}
//    What a tool saves about the source at this commit, so a job does only the work of the files that changed since:
//    ESLint, Prettier, `tsrs --incremental` (it reads what tsc saved, and tsc reads its files), Turborepo (--cache-dir $CI_CHECK_CACHE/turbo), and Jest's compiled files
//    (cacheDirectory: $CI_CHECK_CACHE/jest; run the suite once here), and Vitest's (fsModuleCachePath:
//    $CI_CHECK_CACHE/vitest, also filled by one run of the suite). boat-restore.mjs exports CI_CHECK_CACHE in every
//    job, runs the job in the folder of the snapshot (these tools save its path), and lists the files that differ from
//    the snapshot's commit in $CI_CHECK_CACHE/changed.txt, for a tool whose own cache is slow (Prettier).
//    inputs: files or folders that change a result without changing the checked file (configs, local rules, allowlists, Babel
//    settings). Optional `buckets: { <name>: { project?: "platform", paths: ["eslint", "types-*.tsbuildinfo"], inputs: [...] } }`
//    scopes invalidation per tool so editing one config or one workspace lockfile drops only that bucket's cache files;
//    any top-level `inputs` entry not listed in a bucket remains global (fail closed). Never cache a type-aware ESLint
//    setup, or test results: they also depend on other files.
//    Measured 2026-12-22: Cadence lint 84 s to 11 s, format 53 s to 21 s, back office types 39 s to 10 s.
// pnpm projects use pnpm-lock.yaml and a pinned packageManager:"pnpm@<version>".
// --config path --dry-run --keep --boat binary. Vendor unchanged as scripts/ci/.
import { readFileSync, writeFileSync, mkdtempSync, rmSync, appendFileSync } from 'node:fs';
import { join, posix } from 'node:path';
import { tmpdir } from 'node:os';
import { execFileSync } from 'node:child_process';
const PROTECTED = 'bx_dvbbw3fx';
const TOKEN_PATH = '/tmp/ci-npm-token';
const args = process.argv.slice(2);
let configPath = '.github/boat-snapshot.json', boat = 'boat', dry = false, keep = false;
for (let i = 0; i < args.length; i++) {
  if (args[i] === '--config') configPath = args[++i];
  else if (args[i] === '--boat') boat = args[++i];
  else if (args[i] === '--dry-run') dry = true;
  else if (args[i] === '--keep') keep = true;
  else throw Error(`unknown argument ${args[i]}`);
}
const c = JSON.parse(readFileSync(configPath, 'utf8'));
const git = (...a) => execFileSync('git', a, { encoding: 'utf8', env: { ...process.env, CI: 'true' } }).trim();
const repo = process.env.GITHUB_REPOSITORY?.split('/').pop() || git('remote', 'get-url', 'origin').split(/[/:]/).pop().replace(/\.git$/, '');
const commit = git('rev-parse', 'HEAD');
if (!/^[a-z0-9-]+$/.test(repo) || !/^ci-[a-z0-9-]+$/.test(c.snapshot)) throw Error('invalid repo or snapshot name');
if (!['small', 'default', 'large', 'xlarge'].includes(c.type)) throw Error('invalid machine type');
if (![c.node, c.npm].every(v => /^\d+\.\d+\.\d+$/.test(v))) throw Error('pin Node/npm versions');
const HEX64 = /^[0-9a-f]{64}$/;
const nodeSha256 = {
  x64: c.nodeSha256?.x64 || process.env.NODE_TARBALL_SHA256_X64 || '',
  arm64: c.nodeSha256?.arm64 || process.env.NODE_TARBALL_SHA256_ARM64 || '',
};
for (const [arch, digest] of Object.entries(nodeSha256)) {
  if (digest && !HEX64.test(digest)) throw Error(`invalid nodeSha256.${arch}: expected 64-char lowercase hex SHA-256`);
}
const hasNodePin = Boolean(nodeSha256.x64 || nodeSha256.arm64);
const safePath = p => typeof p === 'string' && !posix.isAbsolute(p) && !p.includes('\\') && !p.split('/').includes('..') && !p.includes('\n');
if (!Array.isArray(c.projects)) throw Error('projects array required');
for (const p of c.projects) {
  if (!safePath(p.dir) || !safePath(p.lockfile) || typeof p.install !== 'string' || !p.install.trim()) throw Error('invalid project');
  if (/pnpm/.test(p.install)) {
    const pkg = JSON.parse(git('show', `HEAD:${posix.join(p.dir, 'package.json')}`));
    if (!/^pnpm@\d+\.\d+\.\d+(?:\+.*)?$/.test(pkg.packageManager)) throw Error('pnpm requires pinned packageManager');
    p.packageManager = pkg.packageManager;
  }
}
for (const d of [...(c.setup ?? []), ...(c.warm ?? [])]) if (!safePath(d.dir) || typeof d.run !== 'string' || !d.run.trim()) throw Error('invalid setup/warm command');
const safeBucketGlob = p => typeof p === 'string' && p.length > 0 && !p.includes('/') && !p.includes('\\') && p !== '.' && p !== '..' && !p.includes('\n');
if (c.checkCache) {
  const inputsOk = c.checkCache.inputs === undefined ? Boolean(c.checkCache.buckets) : (Array.isArray(c.checkCache.inputs) && c.checkCache.inputs.every(safePath));
  const runOk = Array.isArray(c.checkCache.run) && c.checkCache.run.length > 0 && c.checkCache.run.every(d => safePath(d.dir) && typeof d.run === 'string' && d.run.trim());
  const bucketsOk = c.checkCache.buckets === undefined || (
    c.checkCache.buckets && typeof c.checkCache.buckets === 'object' && !Array.isArray(c.checkCache.buckets)
    && Object.values(c.checkCache.buckets).every(b =>
      b && typeof b === 'object'
      && Array.isArray(b.paths) && b.paths.length > 0 && b.paths.every(safeBucketGlob)
      && (b.inputs === undefined || (Array.isArray(b.inputs) && b.inputs.every(safePath)))
      && (b.project === undefined || safePath(b.project)))
  );
  if (!inputsOk || !runOk || !bucketsOk) throw Error('invalid checkCache');
}
for (const p of c.projects) if (p.cache !== undefined && p.cache !== 'home') throw Error('project cache must be "home"');
const envValue = v => typeof v === 'string' && /^[\w$/.:+-]+$/.test(v);
if (!Object.entries(c.env ?? {}).every(([k, v]) => /^[A-Z_][A-Z0-9_]*$/.test(k) && envValue(v)) || !(c.path ?? []).every(envValue)) throw Error('invalid env or path entry');
const toolEnv = `${c.path?.length ? `export PATH="${c.path.join(':')}:$PATH"; ` : ''}${Object.entries(c.env ?? {}).map(([k, v]) => `export ${k}="${v}"; `).join('')}`;
for (const d of c.derived ?? []) if (!safePath(d.dir) || typeof d.run !== 'string') throw Error('invalid derived command');
for (const f of c.compose ?? []) if (!safePath(f)) throw Error('invalid compose path');
if (c.playwright && (!safePath(c.playwright.dir) || !Array.isArray(c.playwright.browsers) || !c.playwright.browsers.every(b => ['chromium', 'firefox', 'webkit', 'chromium-headless-shell'].includes(b)))) throw Error('invalid playwright config');
const q = s => `'${String(s).replace(/'/g, `'"'"'`)}'`;
const base = `/home/user/ci-cache/${repo}`, work = `${base}/work`;
const plan = ['create VM (no account environment)', 'archive HEAD and upload', 'keep the git objects of the source', 'French apt mirror and apt packages', `Node ${c.node}, npm ${c.npm}`, ...(c.setup?.length ? ['setup commands (toolchains)'] : []), 'install project dependencies', ...(c.warm?.length ? ['warm commands'] : []), ...(c.checkCache ? ['keep the results of the checks'] : []), ...(c.playwright ? ['install persistent Playwright browsers'] : []), 'record Docker images for background prefetch', 'prune source, pack dependency trees and the npm cache, write snapshot.json', `save ${c.snapshot}`, keep ? 'keep VM' : 'delete VM in finally'];
if (dry) { console.log(JSON.stringify({ repo, commit, config: c, plan }, null, 2)); process.exit(0); }
const temp = mkdtempSync(join(tmpdir(), 'boat-snapshot-'));
let id;
let readySeen = false;
function call(a) {
  if (a.some(v => String(v).includes(PROTECTED))) throw Error('refusing protected Boat sandbox');
  const output = execFileSync(boat, a, { encoding: 'utf8', maxBuffer: 32 * 1024 * 1024, env: { ...process.env, CI: 'true', BOAT_NO_UPDATE: '1' } });
  if (output.trim()) console.log(output.trim());
  return output;
}
const remote = (script, timeout = 600) => {
  const raw = call(['exec', id, '--timeout', String(timeout), '--json', '--', 'bash', '-lc', `set -euo pipefail; export CI=true; ${toolEnv}${script}`]);
  return raw.split(/\r?\n/).filter(Boolean).map(line => {
    const frame = JSON.parse(line);
    if (frame.success === false || (frame.exitCode != null && frame.exitCode !== 0)) throw Error('remote command failed');
    return frame.stdout ?? (frame.type === 'stdout' ? frame.data : '') ?? '';
  }).join('');
};
try {
  // Capture the created id even if the CLI exits nonzero after reporting a ready event.
  const capture = output => {
    for (const line of String(output).split(/\r?\n/).filter(l => l.trim())) {
      let event; try { event = JSON.parse(line); } catch { continue; }
      if (['created', 'ready'].includes(event.event)) id = event.id;
      if (event.event === 'ready') readySeen = true;
    }
  };
  try { capture(call(['new', '--type', c.type, '--no-env', '--ttl', '3600', '--json'])); }
  catch (e) { capture(e.stdout ?? ''); throw e; }
  if (!readySeen || !id || !/^bx_[a-z0-9]+$/.test(id) || id === PROTECTED) throw Error('missing or protected ready id');
  console.log(`build VM: ${id}`);
  const archive = join(temp, 'source.tar.gz');
  // LF as committed: on Windows, autocrlf would rewrite text files (and lockfile hashes) in the archive.
  // A partial checkout has no copy of the files it skips. Naming them out is not enough: `git archive` downloads
  // every one of them first, unless --worktree-attributes makes it read .gitattributes from the checkout.
  let skipped = []; try { skipped = git('sparse-checkout', 'list').split('\n').filter(l => l.startsWith('!')).map(l => l.slice(1)); } catch { /* a full checkout */ }
  const paths = skipped.length ? ['--', '.', ...skipped.map(l => `:(exclude,glob)${l.startsWith('/') ? l.slice(1) : `**/${l}`}${l.endsWith('/') ? '**' : ''}`)] : [];
  git('-c', 'core.autocrlf=false', '-c', 'core.eol=lf', 'archive', ...(paths.length ? ['--worktree-attributes'] : []), '--format=tar.gz', '-o', archive, 'HEAD', ...paths);
  call(['scp', archive, `${id}:/tmp/ci-source.tar.gz`]);
  remote(`mkdir -p ${q(work)}; tar xzf /tmp/ci-source.tar.gz -C ${q(work)}`);
  // The source goes at the end, its git objects stay: one file that every checkout reads instead of asking
  // GitHub for each blob (HealsFit, 10,809 files: 13.5 s a job, 9 of them downloading). `git init` copies its
  // template into each new repository, so objects/info/alternates in the template is all a checkout needs, and
  // git downloads only what changed since this snapshot. checkout.workers=0 writes the files on every core.
  const store = `${base}/git`;
  remote(`cd ${q(work)}; mkdir -p ${q(store)}/objects/pack; cp -r /usr/share/git-core/templates ${q(store)}/template; mkdir -p ${q(store)}/template/objects/info; echo ${q(store)}/objects > ${q(store)}/template/objects/info/alternates; git init -q .; git -c core.autocrlf=false add -A -f .; git -c core.quotePath=false ls-files -s > ${q(base)}/files.txt; git ls-files -s | cut -d' ' -f2 | sort -u | git -c pack.window=0 -c pack.compression=1 pack-objects -q ${q(store)}/objects/pack/pack >/dev/null; rm -rf .git; sudo git config --system init.templateDir ${q(store)}/template; sudo git config --system checkout.workers 0; du -sh ${q(store)}`);
  remote(`sudo sed -i 's#http://[a-z.]*archive.ubuntu.com#http://fr.archive.ubuntu.com#g' /etc/apt/sources.list.d/ubuntu.sources; printf 'Acquire::AllowReleaseInfoChange::Label "true";\\n' | sudo tee /etc/apt/apt.conf.d/99-allow-releaseinfo-change >/dev/null; sudo apt-get update; sudo apt-get install -y --no-install-recommends ${['zstd', ...(c.apt ?? [])].map(q).join(' ')}`);
  const verifyNode = hasNodePin
    ? `case "$arch" in x64) expected=${q(nodeSha256.x64)};; arm64) expected=${q(nodeSha256.arm64)};; esac; if [ -z "$expected" ]; then echo "missing pinned SHA-256 for Node v${c.node} ($arch)" >&2; exit 1; fi; printf '%s  /tmp/node.tar.xz\\n' "$expected" | sha256sum -c - || { rm -f /tmp/node.tar.xz; exit 1; }; `
    : '';
  remote(`if [ "$(node -v 2>/dev/null || true)" != v${c.node} ]; then arch=$(uname -m); case "$arch" in x86_64) arch=x64;; aarch64) arch=arm64;; *) exit 1;; esac; curl -fsSL "https://nodejs.org/dist/v${c.node}/node-v${c.node}-linux-$arch.tar.xz" -o /tmp/node.tar.xz; ${verifyNode}sudo tar xJf /tmp/node.tar.xz -C /usr/local --strip-components=1; rm -f /tmp/node.tar.xz; fi; export PATH=/usr/local/bin:$PATH; if [ "$(npm -v)" != ${q(c.npm)} ]; then sudo /usr/local/bin/npm i -g npm@${c.npm}; fi`);
  for (const item of c.setup ?? []) remote(`export PATH=/usr/local/bin:$PATH; cd ${q(posix.join(work, item.dir))}; ${item.run}`, 1800);
  // Private registries: NODE_AUTH_TOKEN, set explicitly by the caller (CI: a packages:read
  // GITHUB_TOKEN), travels as a 0600 file, never on a command line, is scoped strictly to
  // project installs (never derived, warm, or playwright steps), and is verified absent from
  // $HOME and deleted immediately after installs finish. There is deliberately no fallback to `gh auth token`.
  const token = process.env.NODE_AUTH_TOKEN;
  if (token) {
    if (/[\r\n]/.test(token)) throw Error('invalid NODE_AUTH_TOKEN');
    const tokenFile = join(temp, 'npm-token'); writeFileSync(tokenFile, token, { mode: 0o600 });
    call(['scp', tokenFile, `${id}:${TOKEN_PATH}`]);
    rmSync(tokenFile);
    remote(`chmod 600 ${TOKEN_PATH}`);
  }
  const auth = token ? `export NODE_AUTH_TOKEN="$(cat ${TOKEN_PATH})"; ` : '';
  for (const p of c.projects) remote(`export PATH=/usr/local/bin:$PATH; ${auth}cd ${q(posix.join(work, p.dir))}; ${p.packageManager ? `command -v corepack >/dev/null || sudo npm install -g corepack; sudo corepack enable; corepack prepare ${q(p.packageManager)} --activate; export PNPM_HOME="$HOME/.local/share/pnpm"; pnpm config set store-dir "$HOME/.local/share/pnpm/store"; ` : ''}${p.install}`, 1800);
  if (token) remote(`if grep -rlsF -f ${TOKEN_PATH} ~/.npmrc ~/.config ~/.yarnrc ~/.yarnrc.yml ~/.local/share/pnpm 2>/dev/null; then echo 'registry token persisted in $HOME' >&2; exit 9; fi; rm -f ${TOKEN_PATH}`);
  // Start each derived command in a fresh shell so it resolves the current workspace mount.
  for (const item of c.derived ?? []) remote(`export PATH=/usr/local/bin:$PATH; unset NODE_AUTH_TOKEN; cd ${q(posix.join(work, item.dir))}; ${item.run}`, 1800);
  for (const item of c.warm ?? []) remote(`export PATH=/usr/local/bin:$PATH; unset NODE_AUTH_TOKEN; cd ${q(posix.join(work, item.dir))}; ${item.run}`, 1800);
  // A failing check still leaves its results, and main being red is no reason to have no snapshot.
  for (const item of c.checkCache?.run ?? []) remote(`export PATH=/usr/local/bin:$PATH; unset NODE_AUTH_TOKEN; export CI_CHECK_CACHE=${q(`${base}/checks`)}; mkdir -p "$CI_CHECK_CACHE"; cd ${q(posix.join(work, item.dir))}; { ${item.run}; } > /tmp/check.log 2>&1 || { echo '::warning::check cache command failed'; grep -aE 'FAIL|error|✖|\\[warn\\]' /tmp/check.log | sort -u | cut -c1-200 | sed -n 1,40p || true; tail -5 /tmp/check.log; }`, 1800);
  if (c.playwright) remote(`export PATH=/usr/local/bin:$PATH; unset NODE_AUTH_TOKEN; export PLAYWRIGHT_BROWSERS_PATH=$HOME/.local/share/ms-playwright; sed -i '1i export PLAYWRIGHT_BROWSERS_PATH=$HOME/.local/share/ms-playwright' ~/.bashrc; cd ${q(posix.join(work, c.playwright.dir))}; npx playwright install --with-deps ${c.playwright.browsers.map(q).join(' ')}`, 1800);
  const images = new Set(c.images ?? []);
  for (const f of c.compose ?? []) {
    const output = remote(`cd ${q(work)}; docker compose -f ${q(f)} --profile '*' config --images`);
    output.trim().split(/\s+/).filter(Boolean).forEach(i => images.add(i));
  }
  // A Boat snapshot keeps $HOME but no Docker state, and docker load of a saved archive was slower
  // than a parallel pull (HealsFit, 2026-11-03: 129 s vs 52 s). The snapshot only records the image
  // list; boat-restore --images starts the pulls in the background right after checkout.
  // The uploaded script walks only work, preserves whole dependency trees (including symlinks),
  // and removes source bottom-up without following symlinks outside work.
  const payload = `import fs from 'node:fs'; import path from 'node:path'; import crypto from 'node:crypto'; import os from 'node:os'; import {execFileSync} from 'node:child_process';
const c=${JSON.stringify(c)}, root=${JSON.stringify(work)};
const trees=[];
function scan(dir){for(const e of fs.readdirSync(dir,{withFileTypes:true})){const p=path.join(dir,e.name);if(e.name==='node_modules' && e.isDirectory()) trees.push(path.relative(root,p));else if(e.isDirectory()) scan(p);}}
scan(root);
const projects=c.projects.map(p=>({...p,lockSha256:crypto.createHash('sha256').update(fs.readFileSync(path.join(root,p.dir,p.lockfile))).digest('hex'),nodeModules:[]}));
// A tree belongs to its closest project: platform/apps/mobile/node_modules to platform/apps/mobile, not to platform.
const under=(dir,t)=>{const r=path.relative(dir,t);return !r.startsWith('..')&&!path.isAbsolute(r);};
for(const t of trees){const owner=projects.filter(p=>under(p.dir,t)).sort((a,b)=>path.resolve(root,b.dir).length-path.resolve(root,a.dir).length)[0];if(owner)owner.nodeModules.push(t);}
const locks=new Set(projects.map(p=>path.resolve(root,p.dir,p.lockfile)));
function prune(dir){for(const e of fs.readdirSync(dir,{withFileTypes:true})){const p=path.join(dir,e.name);if(trees.includes(path.relative(root,p))||locks.has(p))continue;if(e.isDirectory()){prune(p);if(!fs.readdirSync(p).length)fs.rmdirSync(p);}else fs.unlinkSync(p);}}
const digest=p=>{const at=path.join(root,p);const files=fs.statSync(at).isDirectory()?fs.readdirSync(at,{recursive:true,withFileTypes:true}).filter(e=>e.isFile()).map(e=>path.join(e.parentPath,e.name)).sort():[at];return files.reduce((h,f)=>h.update(fs.readFileSync(f)),crypto.createHash('sha256')).digest('hex');};
const checkInputs=c.checkCache?[...new Set([...(c.checkCache.inputs??[]),...Object.values(c.checkCache.buckets??{}).flatMap(b=>b.inputs??[])])]:[];
const checkCache=c.checkCache?{inputs:Object.fromEntries(checkInputs.map(f=>[f,digest(f)]))}:undefined;
prune(root);
const packed=${JSON.stringify(`${base}/packed`)};fs.mkdirSync(packed,{recursive:true});
function pack(name,from,members){const file=path.join(packed,name);execFileSync('tar',['-I','zstd -T0 -3','-cf',file,'-C',from,'--',...members],{stdio:['ignore','ignore','inherit']});for(const m of members)fs.rmSync(path.join(from,m),{recursive:true,force:true});return name;}
projects.forEach((p,i)=>{if(p.nodeModules.length)p.packed=pack('project-'+i+'.tar.zst',root,p.nodeModules);});
const npmCache=path.join(os.homedir(),'.npm/_cacache');const packedNpmCache=fs.existsSync(npmCache)?pack('npm-cache.tar.zst',path.dirname(npmCache),['_cacache']):undefined;
if(checkCache&&fs.existsSync(${JSON.stringify(`${base}/checks`)}))checkCache.packed=pack('checks.tar.zst',${JSON.stringify(base)},['checks']);
const record={repo:${JSON.stringify(repo)},commit:${JSON.stringify(commit)},builtAt:new Date().toISOString(),node:c.node,npm:c.npm,projects:projects.map(({dir,lockfile,lockSha256,nodeModules,packed})=>({dir,lockfile,lockSha256,nodeModules,packed})),packedNpmCache,checkCache,playwright:c.playwright??null,images:${JSON.stringify([...images])}};
fs.writeFileSync(${JSON.stringify(`${base}/snapshot.json`)},JSON.stringify(record,null,2));console.log(JSON.stringify(record,null,2));`;
  const script = join(temp, 'prune.mjs'); writeFileSync(script, payload);
  call(['scp', script, `${id}:/tmp/ci-prune.mjs`]);
  const record = remote('export PATH=/usr/local/bin:$PATH; node /tmp/ci-prune.mjs');
  console.log(record.trim());
  call(['snapshot', id, c.snapshot]);
  if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `\nBoat snapshot ${c.snapshot}, VM ${id}\n\n\`\`\`json\n${record}\n\`\`\`\n`);
} finally {
  try {
    if (id && id !== PROTECTED) {
      // Boat no longer exposes usage after deletion. Capture it while the VM still exists.
      try { call(['usage', id, '--json']); } catch { console.warn('::warning::could not read Boat usage'); }
      if (!keep) call(['delete', id, '--yes']);
      else if (process.env.NODE_AUTH_TOKEN) try { remote(`rm -f ${TOKEN_PATH}`); } catch { console.warn('::warning::could not remove the registry token from the kept VM'); }
    }
  }
  finally { rmSync(temp, { recursive: true, force: true }); }
}
