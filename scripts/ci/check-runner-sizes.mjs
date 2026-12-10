#!/usr/bin/env node
// Canonical Boat policy (alphafoundr-skills/scripts/check-runner-sizes.mjs) plus the jawhar runner-exception rule.
// Usage: node scripts/check-runner-sizes.mjs [workflow-dir] [--repo name] [--max-parallel n]
import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
export const MAX_PARALLEL = 12;
const ALLOWED = /^boat(-small|-large|-xlarge)?(\/(from=ci-[a-z0-9-]+|debug))*$/;
const scalar = s => s.replace(/\s+#.*$/, '').trim().replace(/^['"]|['"]$/g, '');
export function check(text, repo, maxParallel = MAX_PARALLEL) {
  const lines = text.replace(/\r/g, '').split('\n');
  const out = [];
  const problem = (i, msg) => out.push(`${i + 1}: ${msg}`);
  const above = (i, re) => lines.slice(Math.max(0, i - 3), i).some(l => re.test(l));
  const jobsAt = lines.findIndex(l => /^jobs:\s*(#.*)?$/.test(l));
  const headers = lines.map((l, i) => ({ l, i })).filter(({ l, i }) => i > jobsAt && /^  [\w-]+:\s*(#.*)?$/.test(l));
  const jobs = jobsAt < 0 ? [] : headers.map(({ l, i }, n) => ({ id: l.trim().split(':')[0], i, end: headers[n + 1]?.i ?? lines.length }));
  let count = 0, exceptions = 0;
  // With BOAT_API_KEY set, `boat login` stores no token and later commands fail "not logged in".
  lines.forEach((l, i) => { if (/\bboat(\.exe)?\s+login\b/.test(l.replace(/#.*$/, ''))) problem(i, 'never `boat login` in CI; pass BOAT_API_KEY as a step env variable'); });
  lines.forEach((l, i) => {
    const m = l.match(/^\s*runs-on:\s*(.*)$/);
    if (!m) return;
    count++;
    const label = scalar(m[1]);
    const job = jobs.find(j => i > j.i && i < j.end);
    // Boat has no macOS or Windows machines: such a job stays GitHub-hosted with a stated reason.
    if (/^(macos|windows)-[\w.-]+$/.test(label) && above(i, /#\s*runner-exception:\s*\S/)) { exceptions++; return; }
    if (!ALLOWED.test(label)) {
      const why = /blacksmith-/.test(label) ? 'Blacksmith is retired, 2026-11-03' : /\$\{\{/.test(label) ? 'runs-on expressions are forbidden' : !label || /^[\[{]/.test(label) ? 'runs-on arrays/maps are forbidden; use a scalar Boat label' : /ubuntu-|self-hosted|windows-|macos-/.test(label) ? 'non-Boat runner is forbidden' : 'invalid Boat runner label';
      problem(i, why); return;
    }
    if (/^boat-(large|xlarge)(\/|$)/.test(label) && !above(i, /#\s*runner-size:\s*\S.*?, measured in run \d{6,}\b/)) problem(i, 'large runner needs # runner-size: <why>, measured in run <id> within 3 lines above');
    if (!label.split('/').includes(`from=ci-${repo}`) && !above(i, /#\s*boat-snapshot: none,\s*\S/)) problem(i, `runner needs /from=ci-${repo} or # boat-snapshot: none, <reason>`);
    // The snapshot pins Node; setup-node re-downloads it (~25 s a job).
    if (label.includes('/from=') && job && lines.slice(job.i + 1, job.end).some(x => /uses:\s*['"]?actions\/setup-node@/.test(x))) problem(i, 'snapshot job must not use actions/setup-node; the snapshot pins Node');
  });
  for (const j of jobs) {
    const body = lines.slice(j.i + 1, j.end);
    const strategy = body.findIndex(l => /^    strategy:/.test(l));
    if (strategy < 0) continue;
    const strat = [];
    for (let k = strategy + 1; k < body.length && !/^    \S/.test(body[k]); k++) strat.push(body[k]);
    const value = body[strategy].replace(/^    strategy:\s*/, '');
    if (/\bmatrix\s*:/.test([value, ...strat].join('\n'))) {
      const m = [value, ...strat].join('\n').match(/\bmax-parallel:\s*(\d+)\s*(?:[,}\n#]|$)/);
      if (!m || +m[1] < 1 || +m[1] > maxParallel) problem(j.i + strategy + 1, `strategy.matrix needs constant max-parallel: 1..${maxParallel}`);
    }
  }
  const onAt = lines.findIndex(l => /^(?:on|'on'|"on")\s*:/.test(l));
  // A workflow whose every job is a runner-exception starts no Boat VM, so the concurrency rule
  // (which caps Boat starts) does not apply to it.
  if (onAt >= 0 && !(count && exceptions === count)) {
    const trigger = [lines[onAt]];
    for (let k = onAt + 1; k < lines.length && !/^\S/.test(lines[k]); k++) trigger.push(lines[k]);
    if (/\b(push|pull_request)\b/.test(trigger.map(l => l.replace(/#.*$/, '')).join('\n'))) {
      const at = lines.findIndex(l => /^concurrency:/.test(l));
      if (at < 0) problem(onAt, 'push/pull_request workflow requires top-level concurrency');
      else {
        let body = lines[at];
        for (let k = at + 1; k < lines.length && !/^\S/.test(lines[k]); k++) body += `\n${lines[k]}`;
        if (!/cancel-in-progress:\s*(true\b|\$\{\{)/.test(body) && !above(at, /#\s*concurrency: keep,\s*\S/)) problem(at, 'concurrency needs cancel-in-progress: true/expression or # concurrency: keep, <reason>');
      }
    }
  }
  // A flow mapping cannot hold an expression: `{ group: x-${{ github.ref }} }` is invalid YAML, and
  // GitHub then rejects the whole workflow (healsfit, 2026-11-03: "no workflow_dispatch trigger").
  lines.forEach((l, i) => {
    const value = l.replace(/^\s*(-\s*)?[\w-]+:\s*/, '');
    if (/^\{/.test(value) && /\$\{\{/.test(value)) problem(i, 'a ${{ }} expression inside a { } flow mapping is invalid YAML; use block style');
  });
  // Templates may contain a standalone steps snippet; actual workflows still need runners.
  if (!count && !/^steps:\s*$/m.test(text)) problem(0, 'no runs-on found (wrong directory?)');
  return out;
}
function main() {
  let dir = '.github/workflows', repo, max = MAX_PARALLEL;
  const args = process.argv.slice(2);
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--repo') repo = args[++i];
    else if (args[i] === '--max-parallel') max = Number(args[++i]);
    else if (args[i].startsWith('--')) throw Error(`unknown option ${args[i]}`);
    else dir = args[i];
  }
  repo ||= process.env.GITHUB_REPOSITORY?.split('/').pop();
  repo ||= execFileSync('git', ['remote', 'get-url', 'origin'], { encoding: 'utf8' }).trim().split(/[/:]/).pop().replace(/\.git$/, '');
  if (!/^[a-z0-9-]+$/.test(repo) || !Number.isInteger(max) || max < 1) throw Error('invalid repo or max-parallel');
  const files = readdirSync(dir).filter(n => /\.ya?ml$/.test(n)).sort();
  const problems = files.flatMap(n => check(readFileSync(join(dir, n), 'utf8'), repo, max).map(p => `${join(dir, n)}:${p}`));
  if (!files.length) problems.push(`${dir}:1: no workflow files found`);
  if (problems.length) { console.error(problems.join('\n')); process.exitCode = 1; } else console.log('check-runner-sizes: OK');
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(`check-runner-sizes:1: ${e.message}`); process.exitCode = 1; }
}
