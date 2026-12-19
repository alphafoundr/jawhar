#!/usr/bin/env node
// Per-repo .github/boat-snapshot.json schema (commands are trusted repository code):
// {snapshot:"ci-<repo>",type:"small|default|large|xlarge",node:"24.22.1",npm:"11.19.1",
//  nodeSha256:{x64:"<64-hex>",arm64:"<64-hex>"},
//  boatCliVersion:"1.0.155",boatCliSha256:"<64-hex>",
//  projects:[{dir:".",lockfile:"package-lock.json",install:"npm ci"}],
//  derived:[{dir:".",run:"npm run tokens:build"}],
//  playwright:{dir:".",browsers:["chromium"]},compose:["infra/compose.yml"],
//  images:["postgres:16.4"],apt:["postgresql-client"]}
// projects is required (may be empty for dependency-free tooling repos).
// derived/playwright/compose/images/apt/nodeSha256/boatCliVersion/boatCliSha256 are optional.
// Non-Node toolchains (first used by jawhar for Flutter and Android, 2026-12-10), all optional:
//  setup:[{dir:".",run:"bash scripts/ci/install-toolchain.sh"}]  snapshot only, after Node, before projects
//  warm:[{dir:".",run:"flutter build apk --debug"}]              snapshot only, after projects and derived
//  env:{JAVA_HOME:"/usr/lib/jvm/java-21-openjdk-amd64",ANDROID_HOME:"$HOME/android-sdk"}, path:["$HOME/flutter/bin"]
//    exported in every build command; boat-restore.mjs writes them to GITHUB_ENV/GITHUB_PATH.
//  projects[].cache:"home"  dependencies live under $HOME (pub cache), not in node_modules: restore re-runs install.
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
for (const p of c.projects) if (p.cache !== undefined && p.cache !== 'home') throw Error('project cache must be "home"');
const envValue = v => typeof v === 'string' && /^[\w$\/.:+-]+$/.test(v);
if (!Object.entries(c.env ?? {}).every(([k, v]) => /^[A-Z_][A-Z0-9_]*$/.test(k) && envValue(v)) || !(c.path ?? []).every(envValue)) throw Error('invalid env or path entry');
const toolEnv = `${c.path?.length ? `export PATH="${c.path.join(':')}:$PATH"; ` : ''}${Object.entries(c.env ?? {}).map(([k, v]) => `export ${k}="${v}"; `).join('')}`;
for (const d of c.derived ?? []) if (!safePath(d.dir) || typeof d.run !== 'string') throw Error('invalid derived command');
for (const f of c.compose ?? []) if (!safePath(f)) throw Error('invalid compose path');
if (c.playwright && (!safePath(c.playwright.dir) || !Array.isArray(c.playwright.browsers) || !c.playwright.browsers.every(b => ['chromium', 'firefox', 'webkit', 'chromium-headless-shell'].includes(b)))) throw Error('invalid playwright config');
const q = s => `'${String(s).replace(/'/g, `'"'"'`)}'`;
const base = `/home/user/ci-cache/${repo}`, work = `${base}/work`;
const plan = ['create VM (no account environment)', 'archive HEAD and upload', 'French apt mirror and apt packages', `Node ${c.node}, npm ${c.npm}`, ...(c.setup?.length ? ['setup commands (toolchains)'] : []), 'install project dependencies', ...(c.warm?.length ? ['warm commands'] : []), ...(c.playwright ? ['install persistent Playwright browsers'] : []), 'record Docker images for background prefetch', 'prune source and write snapshot.json', `save ${c.snapshot}`, keep ? 'keep VM' : 'delete VM in finally'];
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
  git('-c', 'core.autocrlf=false', '-c', 'core.eol=lf', 'archive', '--format=tar.gz', '-o', archive, 'HEAD');
  call(['scp', archive, `${id}:/tmp/ci-source.tar.gz`]);
  remote(`mkdir -p ${q(work)}; tar xzf /tmp/ci-source.tar.gz -C ${q(work)}`);
  remote(`sudo sed -i 's#http://[a-z.]*archive.ubuntu.com#http://fr.archive.ubuntu.com#g' /etc/apt/sources.list.d/ubuntu.sources; printf 'Acquire::AllowReleaseInfoChange::Label "true";\\n' | sudo tee /etc/apt/apt.conf.d/99-allow-releaseinfo-change >/dev/null; sudo apt-get update; ${c.apt?.length ? `sudo apt-get install -y --no-install-recommends ${c.apt.map(q).join(' ')}` : ':'}`);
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
  for (const item of c.derived ?? []) remote(`export PATH=/usr/local/bin:$PATH; cd ${q(posix.join(work, item.dir))}; ${item.run}`, 1800);
  for (const item of c.warm ?? []) remote(`export PATH=/usr/local/bin:$PATH; cd ${q(posix.join(work, item.dir))}; ${item.run}`, 1800);
  if (c.playwright) remote(`export PATH=/usr/local/bin:$PATH; export PLAYWRIGHT_BROWSERS_PATH=$HOME/.local/share/ms-playwright; sed -i '1i export PLAYWRIGHT_BROWSERS_PATH=$HOME/.local/share/ms-playwright' ~/.bashrc; cd ${q(posix.join(work, c.playwright.dir))}; npx playwright install --with-deps ${c.playwright.browsers.map(q).join(' ')}`, 1800);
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
  const payload = `import fs from 'node:fs'; import path from 'node:path'; import crypto from 'node:crypto';
const c=${JSON.stringify(c)}, root=${JSON.stringify(work)};
const trees=[];
function scan(dir){for(const e of fs.readdirSync(dir,{withFileTypes:true})){const p=path.join(dir,e.name);if(e.name==='node_modules' && e.isDirectory()) trees.push(path.relative(root,p));else if(e.isDirectory()) scan(p);}}
scan(root);
const projects=c.projects.map(p=>({...p,lockSha256:crypto.createHash('sha256').update(fs.readFileSync(path.join(root,p.dir,p.lockfile))).digest('hex'),nodeModules:trees.filter(t=>{const r=path.relative(p.dir,t);return !r.startsWith('..')&&!path.isAbsolute(r);})}));
const locks=new Set(projects.map(p=>path.resolve(root,p.dir,p.lockfile)));
function prune(dir){for(const e of fs.readdirSync(dir,{withFileTypes:true})){const p=path.join(dir,e.name);if(trees.includes(path.relative(root,p))||locks.has(p))continue;if(e.isDirectory()){prune(p);if(!fs.readdirSync(p).length)fs.rmdirSync(p);}else fs.unlinkSync(p);}}
prune(root);
const record={repo:${JSON.stringify(repo)},commit:${JSON.stringify(commit)},builtAt:new Date().toISOString(),node:c.node,npm:c.npm,projects:projects.map(({dir,lockfile,lockSha256,nodeModules})=>({dir,lockfile,lockSha256,nodeModules})),playwright:c.playwright??null,images:${JSON.stringify([...images])}};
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
