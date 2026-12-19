#!/usr/bin/env node
// CI test-health standard monitor and automatic purge trigger (Khalid, 2026-12-19).
// Vendor unchanged as scripts/ci/check-test-health.mjs.
//
// Exit codes:
//   0  all configured standards passed
//   2  one or more standards crossed -> open or update Test & CI Purge Audit issue
//   1  usage or config error
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { loadAllowlist } from './eslint-test-hygiene.mjs';

export const DEFAULT_STANDARDS = {
  maxRatio: 0.75,
  alertRatio: 0.80,
  maxShardSeconds: 60,
  maxUnshardedSeconds: 90,
  maxDbSeconds: 360,
  maxDbFileSeconds: 60,
  maxMobileSeconds: 90,
  maxMicroFilePct: 5,
  microFileMaxLines: 40,
  microFileMaxTests: 1,
};

const CODE_EXT_RE = /\.(?:[cm]?[jt]sx?|py|dart|go|rs|rb|java|kt|swift)$/i;
const TEST_OR_FIXTURE_RE = /(?:^|\/)(?:[^/]+\.(?:test|spec)\.[^/]+|(?:__tests__|tests?|e2e|fixtures)\/.+)$/i;
const TEST_SPEC_RE = /(?:^|\/)[^/]+\.(?:test|spec)\.[^/]+$/i;
const TEST_CASE_RE = /^\s*(?:it|test)(?:\.(?:only|skip|concurrent|sequential|effect|scoped|live|each|for))?\s*(?:\(|`)/gm;
const IGNORE_DIRS = new Set([
  'node_modules', '.git', '.next', '.expo', 'dist', 'build', 'coverage',
  '.reports', 'playwright-report', 'test-results', 'vendor', 'generated',
  '.generated', 'ios', 'android', 'docs', 'demo', 'product', '.agents', '.claude',
]);

function walkCode(dir, root, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (IGNORE_DIRS.has(entry.name)) continue;
      walkCode(join(dir, entry.name), root, out);
    } else if (CODE_EXT_RE.test(entry.name)) {
      if (/^(?:next|expo)-env\.d\.ts$/i.test(entry.name)) continue;
      const full = join(dir, entry.name);
      out.push({ full, rel: relative(root, full).replace(/\\/g, '/') });
    }
  }
  return out;
}

export function scanCodebase(rootDir, standards = DEFAULT_STANDARDS) {
  const root = resolve(rootDir);
  const files = walkCode(root, root);
  let prodFiles = 0, prodLoc = 0, testFiles = 0, testLoc = 0;
  let specFiles = 0, microFiles = 0;
  const largestTests = [];
  const microList = [];

  for (const { full, rel } of files) {
    const content = readFileSync(full, 'utf8');
    const lines = content ? content.replace(/\r/g, '').split('\n').length : 0;
    if (TEST_OR_FIXTURE_RE.test(rel)) {
      testFiles++;
      testLoc += lines;
      largestTests.push({ file: rel, lines });
      if (TEST_SPEC_RE.test(rel)) {
        specFiles++;
        const cases = (content.match(TEST_CASE_RE) ?? []).length;
        if (lines <= standards.microFileMaxLines && cases <= standards.microFileMaxTests) {
          microFiles++;
          microList.push({ file: rel, lines, cases });
        }
      }
    } else {
      prodFiles++;
      prodLoc += lines;
    }
  }

  largestTests.sort((a, b) => b.lines - a.lines);
  const ratio = prodLoc > 0 ? Number((testLoc / prodLoc).toFixed(3)) : 0;
  const microFilePct = specFiles > 0 ? Number(((microFiles / specFiles) * 100).toFixed(2)) : 0;

  return {
    prodFiles,
    prodLoc,
    testFiles,
    testLoc,
    specFiles,
    ratio,
    microFiles,
    microFilePct,
    topLargestTests: largestTests.slice(0, 20),
    sampleMicroFiles: microList.slice(0, 20),
  };
}

export function parseTestReport(reportPath) {
  const raw = JSON.parse(readFileSync(reportPath, 'utf8'));
  const results = Array.isArray(raw.testResults) ? raw.testResults : [];
  let maxFileSeconds = 0;
  let totalWallSeconds;
  const slowFiles = [];
  let minStart = Infinity, maxEnd = 0;

  for (const r of results) {
    const runtimeMs =
      typeof r.perfStats?.runtime === 'number'
        ? r.perfStats.runtime
        : typeof r.startTime === 'number' && typeof r.endTime === 'number'
          ? Math.max(0, r.endTime - r.startTime)
          : 0;
    const sec = Number((runtimeMs / 1000).toFixed(2));
    if (sec > maxFileSeconds) maxFileSeconds = sec;
    slowFiles.push({ file: r.name ?? 'unknown', seconds: sec });
    if (typeof r.startTime === 'number' && r.startTime < minStart) minStart = r.startTime;
    if (typeof r.endTime === 'number' && r.endTime > maxEnd) maxEnd = r.endTime;
  }

  if (typeof raw.wallSeconds === 'number') totalWallSeconds = raw.wallSeconds;
  else if (typeof raw.durationMs === 'number') totalWallSeconds = Number((raw.durationMs / 1000).toFixed(2));
  else if (Number.isFinite(minStart) && maxEnd > minStart) totalWallSeconds = Number(((maxEnd - minStart) / 1000).toFixed(2));
  else totalWallSeconds = Number(slowFiles.reduce((a, b) => a + b.seconds, 0).toFixed(2));

  slowFiles.sort((a, b) => b.seconds - a.seconds);
  return {
    totalWallSeconds,
    maxFileSeconds,
    fileCount: results.length,
    topSlowFiles: slowFiles.slice(0, 15),
  };
}

export function evaluateHealth(metrics, standards = DEFAULT_STANDARDS) {
  const breaches = [];
  const warnings = [];

  if (metrics.codebase.ratio > standards.alertRatio) {
    breaches.push(`Test-to-prod LOC ratio is ${metrics.codebase.ratio}x (ceiling ${standards.maxRatio}x, alert ${standards.alertRatio}x; ${metrics.codebase.testLoc} test LOC vs ${metrics.codebase.prodLoc} prod LOC).`);
  } else if (metrics.codebase.ratio > standards.maxRatio) {
    warnings.push(`Test-to-prod LOC ratio is ${metrics.codebase.ratio}x (above ${standards.maxRatio}x target, below ${standards.alertRatio}x trigger).`);
  }

  if (metrics.codebase.microFilePct > standards.maxMicroFilePct) {
    breaches.push(`Micro-file fragmentation is ${metrics.codebase.microFilePct}% (${metrics.codebase.microFiles}/${metrics.codebase.specFiles} files <= ${standards.microFileMaxLines} LOC and <= ${standards.microFileMaxTests} test; ceiling ${standards.maxMicroFilePct}%).`);
  }

  if (metrics.unitReport) {
    const cap = metrics.unitSharded ? standards.maxShardSeconds : standards.maxUnshardedSeconds;
    if (metrics.unitReport.totalWallSeconds > cap) {
      breaches.push(`Unit test wall time is ${metrics.unitReport.totalWallSeconds}s (ceiling ${cap}s${metrics.unitSharded ? ' per shard' : ''}).`);
    }
  }

  if (metrics.dbReport) {
    if (metrics.dbReport.totalWallSeconds > standards.maxDbSeconds) {
      breaches.push(`DB test wall time is ${metrics.dbReport.totalWallSeconds}s (ceiling ${standards.maxDbSeconds}s).`);
    }
    if (metrics.dbReport.maxFileSeconds > standards.maxDbFileSeconds) {
      const slowest = metrics.dbReport.topSlowFiles[0];
      breaches.push(`Slowest DB test file took ${metrics.dbReport.maxFileSeconds}s (${slowest?.file ?? 'unknown'}; ceiling ${standards.maxDbFileSeconds}s).`);
    }
  }

  if (metrics.mobileReport && metrics.mobileReport.totalWallSeconds > standards.maxMobileSeconds) {
    breaches.push(`Mobile Jest wall time is ${metrics.mobileReport.totalWallSeconds}s (ceiling ${standards.maxMobileSeconds}s).`);
  }

  if (metrics.allowlist && typeof metrics.allowlist.baseline === 'number' && metrics.allowlist.total > metrics.allowlist.baseline) {
    breaches.push(`Legacy test-hygiene allowlist grew from ${metrics.allowlist.baseline} to ${metrics.allowlist.total}.`);
  }

  if (metrics.snapshot && metrics.snapshot.status !== 'ok') {
    breaches.push(`Boat CI snapshot health is ${metrics.snapshot.status}${metrics.snapshot.detail ? ` (${metrics.snapshot.detail})` : ''}.`);
  }

  return { ok: breaches.length === 0, breaches, warnings };
}

export function formatMarkdown(metrics, evaluation, standards = DEFAULT_STANDARDS) {
  const c = metrics.codebase;
  const lines = [
    '## Test and CI health report',
    '',
    evaluation.ok
      ? 'Status: **PASS** (all configured CI and test hygiene standards met).'
      : `Status: **TRIGGER PURGE AUDIT** (${evaluation.breaches.length} standard(s) crossed).`,
    '',
    '| Signal | Measured | Standard |',
    '|---|---:|---:|',
    `| Test-to-prod LOC ratio | ${c.ratio}x (${c.testLoc.toLocaleString()} / ${c.prodLoc.toLocaleString()}) | <= ${standards.maxRatio}x (alert ${standards.alertRatio}x) |`,
    `| Micro-file fragmentation | ${c.microFilePct}% (${c.microFiles}/${c.specFiles}) | <= ${standards.maxMicroFilePct}% |`,
  ];
  if (metrics.unitReport) {
    const cap = metrics.unitSharded ? standards.maxShardSeconds : standards.maxUnshardedSeconds;
    lines.push(`| Unit test wall time | ${metrics.unitReport.totalWallSeconds}s | <= ${cap}s |`);
  }
  if (metrics.dbReport) {
    lines.push(`| DB test wall time | ${metrics.dbReport.totalWallSeconds}s (max file ${metrics.dbReport.maxFileSeconds}s) | <= ${standards.maxDbSeconds}s (max file <= ${standards.maxDbFileSeconds}s) |`);
  }
  if (metrics.mobileReport) {
    lines.push(`| Mobile Jest wall time | ${metrics.mobileReport.totalWallSeconds}s | <= ${standards.maxMobileSeconds}s |`);
  }
  if (metrics.allowlist) {
    lines.push(`| Legacy lint allowlist | ${metrics.allowlist.total} | non-increasing |`);
  }
  if (metrics.snapshot) {
    lines.push(`| Boat CI snapshot | ${metrics.snapshot.status} | ok |`);
  }
  if (evaluation.breaches.length) {
    lines.push('', '### Breached standards');
    for (const b of evaluation.breaches) lines.push(`- ${b}`);
  }
  if (evaluation.warnings.length) {
    lines.push('', '### Warnings');
    for (const w of evaluation.warnings) lines.push(`- ${w}`);
  }
  if (c.topLargestTests.length) {
    lines.push('', '### Largest test files (top 10)');
    for (const t of c.topLargestTests.slice(0, 10)) lines.push(`- \`${t.file}\` (${t.lines} LOC)`);
  }
  lines.push('', 'Run the `test-purge` skill to execute the 6-stage prune and over-cut review.');
  return lines.join('\n') + '\n';
}

function checkSnapshotGh(repoSlug) {
  try {
    const out = execFileSync(
      'gh',
      ['run', 'list', '-R', repoSlug, '--workflow', 'ci-snapshot.yml', '-L', '1', '--json', 'status,conclusion,url,createdAt'],
      { encoding: 'utf8' },
    );
    const runs = JSON.parse(out);
    if (!runs.length) return { status: 'missing', detail: 'no ci-snapshot.yml runs found' };
    const latest = runs[0];
    if (latest.status === 'completed' && latest.conclusion === 'success') {
      return { status: 'ok', detail: latest.url };
    }
    if (latest.status !== 'completed') return { status: 'ok', detail: `in progress (${latest.url})` };
    return { status: 'failed', detail: `${latest.conclusion} (${latest.url})` };
  } catch (e) {
    return { status: 'unknown', detail: e.message };
  }
}

function main() {
  const args = process.argv.slice(2);
  let repoRoot = '.', configPath = '.github/test-standards.json';
  let unitReportPath = '', dbReportPath = '', mobileReportPath = '', allowlistPath = '';
  let allowlistBaseline, snapshotStatus = '', snapshotGhRepo = '';
  let unitSharded = false, json = false, markdown = false;

  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--config') configPath = args[++i];
    else if (args[i] === '--unit-report') unitReportPath = args[++i];
    else if (args[i] === '--unit-sharded') unitSharded = true;
    else if (args[i] === '--db-report') dbReportPath = args[++i];
    else if (args[i] === '--mobile-report') mobileReportPath = args[++i];
    else if (args[i] === '--allowlist') allowlistPath = args[++i];
    else if (args[i] === '--allowlist-baseline') allowlistBaseline = Number(args[++i]);
    else if (args[i] === '--snapshot-status') snapshotStatus = args[++i];
    else if (args[i] === '--check-snapshot-gh') snapshotGhRepo = args[++i];
    else if (args[i] === '--json') json = true;
    else if (args[i] === '--markdown') markdown = true;
    else if (args[i].startsWith('--')) throw Error(`unknown option ${args[i]}`);
    else repoRoot = args[i];
  }

  const root = resolve(repoRoot);
  const fullConfigPath = resolve(root, configPath);
  const standards = {
    ...DEFAULT_STANDARDS,
    ...(existsSync(fullConfigPath) ? JSON.parse(readFileSync(fullConfigPath, 'utf8')) : {}),
  };

  const metrics = {
    codebase: scanCodebase(root, standards),
    unitSharded,
    unitReport: unitReportPath ? parseTestReport(resolve(root, unitReportPath)) : null,
    dbReport: dbReportPath ? parseTestReport(resolve(root, dbReportPath)) : null,
    mobileReport: mobileReportPath ? parseTestReport(resolve(root, mobileReportPath)) : null,
    allowlist: allowlistPath
      ? { total: loadAllowlist(allowlistPath, root).total, baseline: allowlistBaseline }
      : null,
    snapshot: snapshotStatus
      ? { status: snapshotStatus }
      : snapshotGhRepo
        ? checkSnapshotGh(snapshotGhRepo)
        : null,
  };

  const evaluation = evaluateHealth(metrics, standards);
  if (json) console.log(JSON.stringify({ standards, metrics, evaluation }, null, 2));
  else if (markdown) console.log(formatMarkdown(metrics, evaluation, standards));
  else {
    console.log(formatMarkdown(metrics, evaluation, standards));
  }
  if (!evaluation.ok) process.exitCode = 2;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(`check-test-health: ${e.message}`); process.exitCode = 1; }
}
