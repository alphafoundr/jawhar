#!/usr/bin/env node
// Deterministic PR test-delta & budget-ceiling gate (modeled on pingdotgg/t3code PR #49340).
// Vendor unchanged as scripts/ci/test-delta.mjs.
//
// Usage:
//   node scripts/test-delta.mjs [--base <ref>] [--head <ref>] [--diff-file <path>]
//     [--max-cases 8] [--max-lines 150] [--strict] [--json] [--comment-file <path>]
//
// --base defaults to the repo's default branch. With --diff-file, pass --base and --head too: policy files are
// compared as parsed JSON, and a changed one that cannot be read on both sides fails.
//
// Loosening a ceiling or growing the allowlist needs an entry added to that same file by the same change:
//   "budgetExceptions": [{ "field": "unit.maxTotalSeconds", "value": 650, "reason": "...",
//                          "approvedBy": "Khalid", "date": "YYYY-MM-DD" }]
// For the allowlist, field is the rule id and value the file. A removed ceiling takes "value": null.
import { readFileSync, writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

export const COMMENT_MARKER = '<!-- alphafoundr-test-delta -->';
export const DEFAULT_MAX_CASES = 8;
export const DEFAULT_MAX_LINES = 150;

const TEST_OR_FIXTURE_RE = /(?:^|\/)(?:[^/]+\.(?:test|spec)\.[cm]?[jt]sx?|(?:__tests__|tests?|e2e|fixtures)\/.+\.[cm]?[jt]sx?)$/i;
const TEST_FILE_RE = /(?:^|\/)[^/]+\.(?:test|spec)\.[cm]?[jt]sx?$/i;
const BROWSER_TEST_RE = /(?:^|\/)(?:e2e\/[^/]+\.(?:test|spec)\.[cm]?[jt]sx?$|[^/]+\.(?:browser\.test|e2e\.test|spec)\.[cm]?[jt]sx?$)/i;
const TEST_CASE_RE = /^\s*(?:it|test)(?:\.(?:only|skip|concurrent|sequential|effect|scoped|live|each|for))?\s*(?:\(|`)/;
// Case sensitive on purpose: `Contest.kt` is not a test.
const KOTLIN_TEST_RE = /^(?!.*\/src\/main\/).*(?:Test\.kt|(?:^|\/)src\/(?:test|androidTest)\/.+\.kt)$/;
const KOTLIN_CASE_RE = /^\s*@(?:Test|ParameterizedTest|RepeatedTest)\b/;
const DART_TEST_RE = /_test\.dart$/;
const DART_SUPPORT_RE = /(?:^|\/)(?:test|integration_test)\/.+\.dart$/;
const DART_CASE_RE = /^\s*(?:test|testWidgets|testGoldens|blocTest(?:<.*>)?)\s*\(/;
const CEILING_FILE_RE = /(?:^|\/)(?:time-budget\.json|test-hygiene-allowlist\.json|test-standards\.json)$/i;
const CEILING_KEY_RE = /^(?:max[A-Za-z]*(?<!Why)|alertRatio|seconds)$/;
// These two define what a micro-file is, so lowering them is the loosening.
const FLOOR_KEYS = new Set(['microFileMaxLines', 'microFileMaxTests']);
// What check-test-health applies when test-standards.json leaves a key out; a test keeps the two equal.
export const STANDARD_DEFAULTS = {
  maxRatio: 0.75, alertRatio: 0.80, maxShardSeconds: 60, maxUnshardedSeconds: 90, maxDbSeconds: 360,
  maxDbFileSeconds: 60, maxMobileSeconds: 90, maxBrowserFiles: 20, maxMicroFilePct: 5, microFileMaxLines: 40, microFileMaxTests: 1,
};

const normEntry = e => String(e).replace(/\\/g, '/').replace(/^\.\//, '');

function parsePolicy(text) {
  try {
    const value = JSON.parse(text);
    return value && typeof value === 'object' && !Array.isArray(value) ? value : null;
  } catch {
    return null;
  }
}

const exceptionsOf = policy => (Array.isArray(policy?.budgetExceptions) ? policy.budgetExceptions : []).filter(e =>
  e && typeof e.field === 'string' && e.value !== undefined && typeof e.reason === 'string' && e.reason.trim() &&
  e.approvedBy === 'Khalid' && /^\d{4}-\d{2}-\d{2}$/.test(e.date));

// Every ceiling in a budget file, keyed by its path. Slow-file rows are keyed by file and title, not position.
function ceilingsOf(node, path = '', inCeiling = false, inList = false, out = new Map()) {
  if (Array.isArray(node)) {
    node.forEach((row, i) => {
      const id = row?.file ? [row.file, row.title].filter(Boolean).join('::') : i;
      ceilingsOf(row, `${path}[${id}]`, inCeiling, true, out);
    });
  } else if (node && typeof node === 'object') {
    for (const [key, value] of Object.entries(node)) {
      if (!path && key === 'budgetExceptions') continue;
      ceilingsOf(value, path ? `${path}.${key}` : key, inCeiling || CEILING_KEY_RE.test(key) || FLOOR_KEYS.has(key), inList, out);
    }
  } else if (inCeiling) {
    out.set(path, { value: node, inList });
  }
  return out;
}

// Compares one policy file's old and new text field by field. `before` is null for a new file.
export function comparePolicy(path, before, after, renames = new Map()) {
  const head = parsePolicy(after);
  if (!head) return [`${path}: not a valid JSON object.`];
  const base = before === null ? null : parsePolicy(before);
  const seen = new Set(exceptionsOf(base).map(e => JSON.stringify(e)));
  const fresh = exceptionsOf(head).filter(e => !seen.has(JSON.stringify(e)));
  const out = [];
  const loosened = (field, value, what) => {
    if (fresh.some(e => e.field === field && e.value === value)) return;
    out.push(`${path}: ${what} without a budgetExceptions entry added by this change for field ${JSON.stringify(field)}, value ${JSON.stringify(value)} (approvedBy Khalid, date, reason).`);
  };
  const isAllowlist = /test-hygiene-allowlist\.json$/i.test(path);
  const isStandards = /test-standards\.json$/i.test(path);
  if (before !== null && !base) {
    loosened('baseline', 'repair', 'the old file is not valid JSON, so nothing can be compared,');
    return out;
  }
  if (isAllowlist) {
    // A first baseline lists the legacy violations once.
    if (!base && fresh.some(e => e.field === 'baseline' && e.value === 'initial')) return out;
    for (const [rule, list] of Object.entries(head)) {
      if (rule === 'budgetException' || rule === 'budgetExceptions') continue;
      if (!Array.isArray(list) || list.some(e => typeof e !== 'string')) { out.push(`${path}: ${rule} must be a list of files.`); continue; }
      const old = new Set((Array.isArray(base?.[rule]) ? base[rule] : []).map(normEntry));
      const now = new Set(list.map(normEntry));
      for (const entry of now) {
        const movedFrom = renames.get(entry);
        if (old.has(entry) || (movedFrom && old.has(movedFrom) && !now.has(movedFrom))) continue;
        loosened(rule, entry, `legacy allowlist grew: ${rule} now lists ${entry}`);
      }
    }
    return out;
  }
  // A budget file without `enforce` is enforced.
  if (head.enforce !== undefined && typeof head.enforce !== 'boolean') out.push(`${path}: enforce must be true or false.`);
  if (base && base.enforce !== false && head.enforce === false) loosened('enforce', false, 'enforce turned off');
  const effective = policy => ceilingsOf(isStandards ? { ...STANDARD_DEFAULTS, ...policy } : policy);
  const now = effective(head);
  const old = base || isStandards ? effective(base ?? {}) : null;
  for (const [field, { value, inList }] of now) {
    if (typeof value !== 'number' || !Number.isFinite(value)) { out.push(`${path}: ${field} must be a number.`); continue; }
    if (!old) continue;
    const was = old.get(field);
    if (!was) {
      if (inList) loosened(field, value, `new slow exemption ${field} = ${value}`);
    } else if (FLOOR_KEYS.has(field) ? value < was.value : value > was.value) {
      loosened(field, value, `${field} ${FLOOR_KEYS.has(field) ? 'lowered' : 'raised'} from ${was.value} to ${value}`);
    }
  }
  // Removing a slow row tightens the budget; removing any other ceiling lifts it.
  for (const [field, { inList }] of old ?? []) if (!now.has(field) && !inList) loosened(field, null, `${field} removed`);
  return out;
}

export function parseDiff(diffText) {
  const files = [];
  let current = null;
  for (const rawLine of diffText.replace(/\r/g, '').split('\n')) {
    const header = rawLine.match(/^diff --git a\/(.+?) b\/(.+)$/);
    if (header) {
      current = {
        oldPath: header[1],
        path: header[2],
        isNew: false,
        isDeleted: false,
        addedLines: [],
        removedLines: [],
      };
      files.push(current);
      continue;
    }
    if (!current) continue;
    if (rawLine.startsWith('new file mode ') || rawLine === '--- /dev/null') {
      current.isNew = true;
    } else if (rawLine.startsWith('deleted file mode ') || rawLine === '+++ /dev/null') {
      current.isDeleted = true;
    } else if (rawLine.startsWith('+') && !rawLine.startsWith('+++')) {
      current.addedLines.push(rawLine.slice(1));
    } else if (rawLine.startsWith('-') && !rawLine.startsWith('---')) {
      current.removedLines.push(rawLine.slice(1));
    }
  }
  return files;
}

export function analyzeDiff(diffText, options = {}) {
  const maxCases = options.maxCases ?? DEFAULT_MAX_CASES;
  const maxLines = options.maxLines ?? DEFAULT_MAX_LINES;
  const files = parseDiff(diffText);

  let addedCases = 0, removedCases = 0, addedLines = 0, removedLines = 0;
  const newTestFiles = [];
  const newBrowserFiles = [];
  const touchedTestFiles = [];
  const ceilingViolations = [];

  const renames = new Map(files.filter(f => f.oldPath !== f.path).map(f => [f.path, f.oldPath]));

  for (const f of files) {
    const kotlin = KOTLIN_TEST_RE.test(f.path), dart = DART_TEST_RE.test(f.path);
    if (kotlin || dart || DART_SUPPORT_RE.test(f.path) || TEST_OR_FIXTURE_RE.test(f.path)) {
      touchedTestFiles.push(f.path);
      const aNonBlank = f.addedLines.filter(l => l.trim().length > 0).length;
      const rNonBlank = f.removedLines.filter(l => l.trim().length > 0).length;
      addedLines += aNonBlank;
      removedLines += rNonBlank;
      if (kotlin || dart || TEST_FILE_RE.test(f.path)) {
        const caseRe = kotlin ? KOTLIN_CASE_RE : dart ? DART_CASE_RE : TEST_CASE_RE;
        for (const l of f.addedLines) if (caseRe.test(l)) addedCases++;
        for (const l of f.removedLines) if (caseRe.test(l)) removedCases++;
        if (f.isNew) {
          newTestFiles.push(f.path);
          if (BROWSER_TEST_RE.test(f.path)) newBrowserFiles.push(f.path);
        }
      }
    }

    // Both names: a policy file moved away is gone for the check that reads it.
    const policy = [f.oldPath, f.path].find(p => CEILING_FILE_RE.test(p));
    if (policy) {
      if (f.isDeleted || f.oldPath !== f.path && CEILING_FILE_RE.test(f.oldPath)) {
        ceilingViolations.push(`${f.oldPath}: a policy file was deleted or moved.`);
        continue;
      }
      const created = f.isNew || f.oldPath !== f.path;
      const after = options.readPolicy?.('head', f.path) ?? (f.isNew ? f.addedLines.join('\n') : null);
      const before = created ? null : options.readPolicy?.('base', f.oldPath) ?? null;
      if (after === null || (!created && before === null)) {
        ceilingViolations.push(`${f.path}: cannot compare the old and new file; run with --base and --head.`);
      } else {
        ceilingViolations.push(...comparePolicy(f.path, before, after, renames));
      }
    }
  }

  const netCases = addedCases - removedCases;
  const netLines = addedLines - removedLines;
  const reasons = [];
  if (netCases >= maxCases) reasons.push(`+${netCases} net test cases (bar: +${maxCases})`);
  if (netLines >= maxLines) reasons.push(`+${netLines} net test lines (bar: +${maxLines})`);
  if (newTestFiles.length > 0) reasons.push(`${newTestFiles.length} new standalone test file(s)`);
  if (newBrowserFiles.length > 0) reasons.push(`${newBrowserFiles.length} new browser/E2E test file(s)`);

  const flagged = reasons.length > 0;
  const comment = flagged ? formatComment({ netCases, netLines, addedCases, removedCases, addedLines, removedLines, newTestFiles, newBrowserFiles, reasons }) : '';

  return {
    netCases,
    netLines,
    addedCases,
    removedCases,
    addedLines,
    removedLines,
    newTestFiles,
    newBrowserFiles,
    touchedTestFiles,
    reasons,
    flagged,
    ceilingViolations,
    comment,
  };
}

export function formatComment(result) {
  const lines = [
    COMMENT_MARKER,
    '### Test delta check',
    '',
    `This PR crossed the test-growth review bar: ${result.reasons.join('; ')}.`,
    '',
    `| Metric | Delta |`,
    `|---|---:|`,
    `| Net test cases | ${result.netCases >= 0 ? '+' : ''}${result.netCases} (+${result.addedCases} / -${result.removedCases}) |`,
    `| Net test & fixture lines | ${result.netLines >= 0 ? '+' : ''}${result.netLines} (+${result.addedLines} / -${result.removedLines}) |`,
    `| New test files | ${result.newTestFiles.length} |`,
    `| New browser/E2E files | ${result.newBrowserFiles.length} |`,
    '',
  ];
  if (result.newTestFiles.length) {
    lines.push('New test files:');
    for (const f of result.newTestFiles.slice(0, 15)) lines.push(`- \`${f}\``);
    if (result.newTestFiles.length > 15) lines.push(`- ...and ${result.newTestFiles.length - 15} more`);
    lines.push('');
  }
  lines.push(
    '**Critical tests only (Keep Bar, Khalid, 2026-12-31):** every committed test must answer **yes** to both questions:',
    '1. Does it catch a realistic regression that TypeScript, lint, and existing tests miss?',
    '2. Would normal users hit that failure and require a hotfix, or does it guard a high-consequence boundary (auth, RLS, tenant isolation, billing, privacy/data loss, migrations, security)?',
    '',
    'Browser/E2E tests are not critical by default (cap: <= 20 critical browser specs fitting on 1 E2E VM). Subtraction-only trim pass before marking ready: `delete` throwaway fix proofs (record repro output and write `Tests kept: none`), `fold` 1-test micro-files into an existing domain suite, `trim` redundant `.each` rows, or `move-down` pure logic out of browser/jsdom specs and source scans into ESLint.',
  );
  return lines.join('\n') + '\n';
}

const git = (args, cwd) => execFileSync('git', args, { cwd, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024, stdio: ['ignore', 'pipe', 'pipe'] });

// The default branch as origin names it: `next` in some repos, `main` in most.
export function detectDefaultBranch(cwd = process.cwd()) {
  const exists = ref => {
    try { git(['rev-parse', '--verify', '--quiet', `${ref}^{commit}`], cwd); return true; } catch { return false; }
  };
  try {
    const ref = git(['symbolic-ref', '--quiet', '--short', 'refs/remotes/origin/HEAD'], cwd).trim();
    if (exists(ref)) return ref;
  } catch { /* a CI checkout often has no origin/HEAD */ }
  return ['origin/main', 'origin/next', 'origin/master'].find(exists) ?? 'origin/main';
}

function main() {
  const args = process.argv.slice(2);
  let base = '', head = 'HEAD', diffFile = '', commentFile = '';
  let maxCases = DEFAULT_MAX_CASES, maxLines = DEFAULT_MAX_LINES;
  let json = false, strict = false;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--base') base = args[++i];
    else if (args[i] === '--head') head = args[++i];
    else if (args[i] === '--diff-file') diffFile = args[++i];
    else if (args[i] === '--max-cases') maxCases = Number(args[++i]);
    else if (args[i] === '--max-lines') maxLines = Number(args[++i]);
    else if (args[i] === '--comment-file') commentFile = args[++i];
    else if (args[i] === '--json') json = true;
    else if (args[i] === '--strict') strict = true;
    else throw Error(`unknown option ${args[i]}`);
  }
  // A saved diff says nothing about which commits it came from, so its policy files are read only with --base.
  const fromGit = !diffFile || Boolean(base);
  base ||= detectDefaultBranch();
  const diffText = diffFile
    ? readFileSync(diffFile, 'utf8')
    : git(['-c', 'core.quotePath=false', 'diff', '--unified=0', '--no-ext-diff', '--no-textconv', '--src-prefix=a/', '--dst-prefix=b/', `${base}...${head}`]);
  let mergeBase;
  const readPolicy = !fromGit ? undefined : (side, path) => {
    try {
      mergeBase ??= git(['merge-base', base, head]).trim();
      return git(['show', `${side === 'base' ? mergeBase : head}:${path}`]);
    } catch {
      return null;
    }
  };
  const result = analyzeDiff(diffText, { maxCases, maxLines, readPolicy });
  if (commentFile) writeFileSync(commentFile, result.comment);
  if (json) console.log(JSON.stringify(result, null, 2));
  else {
    console.log(`test-delta: cases=${result.netCases >= 0 ? '+' : ''}${result.netCases} lines=${result.netLines >= 0 ? '+' : ''}${result.netLines} newFiles=${result.newTestFiles.length} browserFiles=${result.newBrowserFiles.length} flagged=${result.flagged}`);
    for (const v of result.ceilingViolations) console.error(`::error::${v}`);
  }
  if (result.ceilingViolations.length > 0 || (strict && result.flagged)) process.exitCode = 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(`test-delta: ${e.message}`); process.exitCode = 1; }
}
