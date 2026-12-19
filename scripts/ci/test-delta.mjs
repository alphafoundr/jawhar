#!/usr/bin/env node
// Deterministic PR test-delta & budget-ceiling gate (modeled on pingdotgg/t3code PR #49340).
// Vendor unchanged as scripts/ci/test-delta.mjs.
//
// Usage:
//   node scripts/test-delta.mjs [--base <ref>] [--head <ref>] [--diff-file <path>]
//     [--max-cases 8] [--max-lines 150] [--strict] [--json] [--comment-file <path>]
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
const CEILING_FILE_RE = /(?:^|\/)(?:time-budget\.json|test-hygiene-allowlist\.json|test-standards\.json)$/i;
const KHALID_EXCEPTION_RE = /\bKhalid,\s*\d{4}-\d{2}-\d{2}\b/;
const NUMERIC_CEILING_KEY_RE = /"(maxFiles|maxTotalSeconds|maxRatio|alertRatio|maxShardSeconds|maxUnshardedSeconds|maxDbSeconds|maxDbFileSeconds|maxMobileSeconds|maxMicroFilePct|seconds|maxSeconds)"\s*:\s*(\d+(?:\.\d+)?)/;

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

  for (const f of files) {
    if (TEST_OR_FIXTURE_RE.test(f.path)) {
      touchedTestFiles.push(f.path);
      const aNonBlank = f.addedLines.filter(l => l.trim().length > 0).length;
      const rNonBlank = f.removedLines.filter(l => l.trim().length > 0).length;
      addedLines += aNonBlank;
      removedLines += rNonBlank;
      if (TEST_FILE_RE.test(f.path)) {
        for (const l of f.addedLines) if (TEST_CASE_RE.test(l)) addedCases++;
        for (const l of f.removedLines) if (TEST_CASE_RE.test(l)) removedCases++;
        if (f.isNew) {
          newTestFiles.push(f.path);
          if (BROWSER_TEST_RE.test(f.path)) newBrowserFiles.push(f.path);
        }
      }
    }

    if (CEILING_FILE_RE.test(f.path) && !f.isDeleted) {
      const hasException = f.addedLines.some(l => KHALID_EXCEPTION_RE.test(l));
      if (!hasException) {
        if (/test-hygiene-allowlist\.json$/i.test(f.path)) {
          const addedEntries = f.addedLines.filter(l => /^\s*"[^"]+\.[cm]?[jt]sx?"\s*,?\s*$/.test(l)).length;
          const removedEntries = f.removedLines.filter(l => /^\s*"[^"]+\.[cm]?[jt]sx?"\s*,?\s*$/.test(l)).length;
          if (addedEntries > removedEntries) {
            ceilingViolations.push(`${f.path}: legacy allowlist grew by +${addedEntries - removedEntries} entry/entries without a dated Khalid exception (Khalid, YYYY-MM-DD).`);
          }
        } else {
          // Check numeric ceiling increases in time-budget.json or test-standards.json.
          const oldNums = new Map();
          for (const l of f.removedLines) {
            const m = l.match(NUMERIC_CEILING_KEY_RE);
            if (m) oldNums.set(m[1], Math.max(oldNums.get(m[1]) ?? -Infinity, Number(m[2])));
          }
          for (const l of f.addedLines) {
            const m = l.match(NUMERIC_CEILING_KEY_RE);
            if (m && oldNums.has(m[1]) && Number(m[2]) > oldNums.get(m[1])) {
              ceilingViolations.push(`${f.path}: ${m[1]} raised from ${oldNums.get(m[1])} to ${m[2]} without a dated Khalid exception (Khalid, YYYY-MM-DD).`);
            }
          }
        }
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
    '**Keep Bar check before merge:** every committed test must answer **yes** to both questions:',
    '1. Does it catch a realistic regression that TypeScript, lint, and existing tests miss?',
    '2. Would normal users hit that failure and require a hotfix, or does it guard a high-consequence boundary (auth, RLS, tenant isolation, billing, privacy/data loss, migrations, security)?',
    '',
    'If a test only proves a narrow or cosmetic fix, record the repro output in Verification, delete the throwaway test, and note `Tests kept: none`. Prefer folding pure helper tests into existing domain suites instead of creating 1-test micro-files.',
  );
  return lines.join('\n') + '\n';
}

function main() {
  const args = process.argv.slice(2);
  let base = 'origin/main', head = 'HEAD', diffFile = '', commentFile = '';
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
  const diffText = diffFile
    ? readFileSync(diffFile, 'utf8')
    : execFileSync('git', ['diff', '--unified=0', `${base}...${head}`], { encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 });
  const result = analyzeDiff(diffText, { maxCases, maxLines });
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
