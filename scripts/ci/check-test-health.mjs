#!/usr/bin/env node
// CI test-health standard monitor and automatic purge trigger (Khalid, 2026-12-19).
// Vendor unchanged as scripts/ci/check-test-health.mjs.
//
// Exit codes:
//   0  all configured standards passed
//   2  one or more standards crossed -> open or update Test & CI Purge Audit issue
//   1  usage or config error, or a named input that could not be measured and no standard was crossed
//
// An input you name is never read as healthy when it cannot be measured. Its status is `missing` (no file),
// `incompatible` (unreadable or an unknown format) or `incomplete` (no timing for some or all of it).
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
  maxBrowserFiles: 20,
  maxMicroFilePct: 5,
  microFileMaxLines: 40,
  microFileMaxTests: 1,
};

const CODE_EXT_RE = /\.(?:[cm]?[jt]sx?|py|dart|go|rs|rb|java|kt|swift)$/i;
const TEST_FILE_RE = /(?:^|\/)(?:[^/]+\.(?:test|spec)\.[^/]+|(?:__tests__|e2e|fixtures)\/.+)$/i;
const TEST_FOLDER_RE = /(?:^|\/)tests?\//i;
// A "tests" folder below a Next.js src/app is a product route (athlete performance tests, a teacher
// application test): its pages are production code. Its *.test files still count as tests.
const APP_ROUTE_RE = /(?:^|\/)src\/app\//i;
const isTestCode = rel => TEST_FILE_RE.test(rel) || TEST_FOLDER_RE.test(`${rel.split(APP_ROUTE_RE)[0]}/`);
const TEST_SPEC_RE = /(?:^|\/)[^/]+\.(?:test|spec)\.[^/]+$/i;
const BROWSER_SPEC_RE = /(?:^|\/)(?:e2e|browser-test|tests\/browser)\/.+\.(?:spec|test)\.[cm]?[jt]sx?$|\.(?:e2e|browser)\.(?:spec|test)\.[cm]?[jt]sx?$/i;
const BROWSER_SUPPORT_RE = /(?:^|\/)(?:fixtures|support|helpers?|lib)\//i;
export const isBrowserTestFile = rel => BROWSER_SPEC_RE.test(rel) && !BROWSER_SUPPORT_RE.test(rel);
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
  let specFiles = 0, microFiles = 0, browserSpecFiles = 0;
  const largestTests = [];
  const microList = [];
  const browserSpecList = [];

  for (const { full, rel } of files) {
    const content = readFileSync(full, 'utf8');
    const lines = content ? content.replace(/\r/g, '').split('\n').length : 0;
    if (isTestCode(rel)) {
      testFiles++;
      testLoc += lines;
      largestTests.push({ file: rel, lines });
      if (isBrowserTestFile(rel)) {
        browserSpecFiles++;
        browserSpecList.push(rel);
      }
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
    browserSpecFiles,
    ratio,
    microFiles,
    microFilePct,
    topLargestTests: largestTests.slice(0, 20),
    sampleMicroFiles: microList.slice(0, 20),
    sampleBrowserSpecs: browserSpecList.slice(0, 30),
  };
}

// Playwright JSON: suites nest, and each spec holds one test per project with one result per attempt.
function playwrightFiles(suites) {
  const files = new Map();
  let unrun = 0, timed = 0;
  const walk = (suite, parentFile) => {
    const file = suite.file ?? parentFile ?? suite.title ?? 'unknown';
    for (const spec of suite.specs ?? []) {
      for (const t of spec.tests ?? []) {
        if (!t.results?.length) unrun++;
        for (const r of t.results ?? []) {
          if (typeof r.duration !== 'number') { unrun++; continue; }
          timed++;
          files.set(spec.file ?? file, (files.get(spec.file ?? file) ?? 0) + r.duration);
        }
      }
    }
    for (const child of suite.suites ?? []) walk(child, file);
  };
  for (const suite of suites) walk(suite);
  return { files, unrun, timed };
}

const seconds = ms => Number((ms / 1000).toFixed(2));
const unmeasured = (status, message) => ({ status, message, totalWallSeconds: null, maxFileSeconds: null, fileCount: 0, topSlowFiles: [] });

export function parseTestReport(reportPath) {
  if (!existsSync(reportPath)) return unmeasured('missing', `no report at ${reportPath}`);
  let raw;
  try {
    raw = JSON.parse(readFileSync(reportPath, 'utf8'));
  } catch (e) {
    return unmeasured('incompatible', `${reportPath} is not readable JSON (${e.message})`);
  }
  const summaryMs = typeof raw?.wallSeconds === 'number' ? raw.wallSeconds * 1000
    : typeof raw?.durationMs === 'number' ? raw.durationMs : undefined;
  const slowFiles = [];
  let wallMs = summaryMs, untimed = 0, minStart = Infinity, maxEnd = 0;

  if (Array.isArray(raw?.testResults)) {
    for (const r of raw.testResults) {
      const runtimeMs = typeof r.perfStats?.runtime === 'number' ? r.perfStats.runtime
        : typeof r.startTime === 'number' && typeof r.endTime === 'number' ? Math.max(0, r.endTime - r.startTime)
          : undefined;
      if (runtimeMs === undefined) untimed++;
      else slowFiles.push({ file: r.name ?? 'unknown', seconds: seconds(runtimeMs) });
      if (typeof r.startTime === 'number' && r.startTime < minStart) minStart = r.startTime;
      if (typeof r.endTime === 'number' && r.endTime > maxEnd) maxEnd = r.endTime;
    }
    if (wallMs === undefined && Number.isFinite(minStart) && maxEnd > minStart) wallMs = maxEnd - minStart;
  } else if (Array.isArray(raw?.suites)) {
    const { files, unrun, timed } = playwrightFiles(raw.suites);
    for (const [file, ms] of files) slowFiles.push({ file, seconds: seconds(ms) });
    untimed = unrun + (raw.errors?.length ?? 0) + (timed ? 0 : 1);
    wallMs ??= typeof raw.stats?.duration === 'number' ? raw.stats.duration : undefined;
  } else if (summaryMs === undefined) {
    return unmeasured('incompatible', `${reportPath} has neither testResults (Jest, Vitest) nor suites (Playwright)`);
  }

  if (wallMs === undefined && slowFiles.length) wallMs = slowFiles.reduce((a, b) => a + b.seconds * 1000, 0);
  slowFiles.sort((a, b) => b.seconds - a.seconds);
  const complete = !untimed && wallMs !== undefined;
  return {
    status: complete ? 'ok' : 'incomplete',
    ...(complete ? {} : { message: `${reportPath} has no timing for ${untimed || 'any'} test entry(ies); totals are at best a lower bound` }),
    totalWallSeconds: wallMs === undefined ? null : seconds(wallMs),
    maxFileSeconds: slowFiles.length ? slowFiles[0].seconds : null,
    fileCount: slowFiles.length,
    topSlowFiles: slowFiles.slice(0, 15),
  };
}

export function evaluateHealth(metrics, standards = DEFAULT_STANDARDS) {
  const breaches = [];
  const warnings = [];
  const problems = [...(metrics.problems ?? [])];
  for (const [input, report] of [['unit report', metrics.unitReport], ['DB report', metrics.dbReport], ['mobile report', metrics.mobileReport]]) {
    if (report?.status && report.status !== 'ok') problems.push({ status: report.status, input, message: report.message });
  }
  if (metrics.dbReport?.status === 'ok' && metrics.dbReport.maxFileSeconds === null) {
    problems.push({ status: 'incomplete', input: 'DB report', message: 'no per-file timing, so the file ceiling was not checked' });
  }
  if (metrics.codebase.prodLoc === 0) problems.push({ status: 'incomplete', input: 'codebase', message: 'no production code found, so the ratio means nothing' });
  if (metrics.allowlist && metrics.allowlist.baseline === undefined) warnings.push('No --allowlist-baseline, so allowlist growth was not checked here.');

  if (metrics.codebase.ratio > standards.alertRatio) {
    breaches.push(`Test-to-prod LOC ratio is ${metrics.codebase.ratio}x (ceiling ${standards.maxRatio}x, alert ${standards.alertRatio}x; ${metrics.codebase.testLoc} test LOC vs ${metrics.codebase.prodLoc} prod LOC).`);
  } else if (metrics.codebase.ratio > standards.maxRatio) {
    warnings.push(`Test-to-prod LOC ratio is ${metrics.codebase.ratio}x (above ${standards.maxRatio}x target, below ${standards.alertRatio}x trigger).`);
  }

  if (metrics.codebase.microFilePct > standards.maxMicroFilePct) {
    breaches.push(`Micro-file fragmentation is ${metrics.codebase.microFilePct}% (${metrics.codebase.microFiles}/${metrics.codebase.specFiles} files <= ${standards.microFileMaxLines} LOC and <= ${standards.microFileMaxTests} test; ceiling ${standards.maxMicroFilePct}%).`);
  }

  if (typeof standards.maxBrowserFiles === 'number' && (metrics.codebase.browserSpecFiles ?? 0) > standards.maxBrowserFiles) {
    breaches.push(`Browser/E2E spec count is ${metrics.codebase.browserSpecFiles} (ceiling ${standards.maxBrowserFiles} for 1 E2E VM under Critical Tests Only; run test-purge).`);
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

  const worst = ['missing', 'incompatible', 'incomplete'].find(status => problems.some(p => p.status === status));
  const status = breaches.length ? 'breached' : worst ?? 'pass';
  return { ok: status === 'pass', status, breaches, warnings, problems };
}

const shown = value => (value === null ? 'not measured' : `${value}s`);

export function formatMarkdown(metrics, evaluation, standards = DEFAULT_STANDARDS) {
  const c = metrics.codebase;
  const lines = [
    '## Test and CI health report',
    '',
    evaluation.ok
      ? 'Status: **PASS** (all configured CI and test hygiene standards met).'
      : evaluation.breaches.length
        ? `Status: **TRIGGER PURGE AUDIT** (${evaluation.breaches.length} standard(s) crossed).`
        : `Status: **${evaluation.status.toUpperCase()}** (health is unknown: ${evaluation.problems.length} input(s) could not be measured).`,
    '',
    '| Signal | Measured | Standard |',
    '|---|---:|---:|',
    `| Test-to-prod LOC ratio | ${c.ratio}x (${c.testLoc.toLocaleString()} / ${c.prodLoc.toLocaleString()}) | <= ${standards.maxRatio}x (alert ${standards.alertRatio}x) |`,
    `| Browser / E2E spec files | ${c.browserSpecFiles ?? 0} | <= ${standards.maxBrowserFiles} (1 E2E VM) |`,
    `| Micro-file fragmentation | ${c.microFilePct}% (${c.microFiles}/${c.specFiles}) | <= ${standards.maxMicroFilePct}% |`,
  ];
  if (metrics.unitReport) {
    const cap = metrics.unitSharded ? standards.maxShardSeconds : standards.maxUnshardedSeconds;
    lines.push(`| Unit test wall time | ${shown(metrics.unitReport.totalWallSeconds)} | <= ${cap}s |`);
  }
  if (metrics.dbReport) {
    lines.push(`| DB test wall time | ${shown(metrics.dbReport.totalWallSeconds)} (max file ${shown(metrics.dbReport.maxFileSeconds)}) | <= ${standards.maxDbSeconds}s (max file <= ${standards.maxDbFileSeconds}s) |`);
  }
  if (metrics.mobileReport) {
    lines.push(`| Mobile Jest wall time | ${shown(metrics.mobileReport.totalWallSeconds)} | <= ${standards.maxMobileSeconds}s |`);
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
  if (evaluation.problems?.length) {
    lines.push('', '### Not measured');
    for (const p of evaluation.problems) lines.push(`- \`${p.status}\` ${p.input}: ${p.message}`);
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
  const problems = [];
  const fullConfigPath = resolve(root, configPath);
  let config = {};
  if (existsSync(fullConfigPath)) {
    try {
      config = JSON.parse(readFileSync(fullConfigPath, 'utf8'));
    } catch (e) {
      problems.push({ status: 'incompatible', input: 'config', message: `${configPath}: ${e.message}` });
    }
  } else if (args.includes('--config')) {
    problems.push({ status: 'missing', input: 'config', message: `no file at ${configPath}; built-in standards were used` });
  }
  const standards = { ...DEFAULT_STANDARDS, ...config };

  let allowlist = null;
  if (allowlistPath) {
    if (!existsSync(resolve(root, allowlistPath))) {
      problems.push({ status: 'missing', input: 'allowlist', message: `no file at ${allowlistPath}` });
    } else {
      try {
        allowlist = { total: loadAllowlist(allowlistPath, root).total, baseline: allowlistBaseline };
      } catch (e) {
        problems.push({ status: 'incompatible', input: 'allowlist', message: `${allowlistPath}: ${e.message}` });
      }
    }
  }
  if (Number.isNaN(allowlistBaseline)) problems.push({ status: 'incompatible', input: 'allowlist baseline', message: 'not a number' });

  const metrics = {
    codebase: scanCodebase(root, standards),
    unitSharded,
    unitReport: unitReportPath ? parseTestReport(resolve(root, unitReportPath)) : null,
    dbReport: dbReportPath ? parseTestReport(resolve(root, dbReportPath)) : null,
    mobileReport: mobileReportPath ? parseTestReport(resolve(root, mobileReportPath)) : null,
    allowlist,
    problems,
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
  if (!evaluation.ok) {
    for (const p of evaluation.problems) console.error(`check-test-health: ${p.status} ${p.input}: ${p.message}`);
    process.exitCode = evaluation.breaches.length ? 2 : 1;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(`check-test-health: ${e.message}`); process.exitCode = 1; }
}
