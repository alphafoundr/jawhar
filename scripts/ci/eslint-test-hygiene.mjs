#!/usr/bin/env node
// Reusable ESLint 9 flat-config test-hygiene plugin + standalone Node CLI checker.
// Vendor unchanged as scripts/ci/eslint-test-hygiene.mjs.
//
// ESLint flat config usage:
//   import { testHygieneConfig } from './scripts/ci/eslint-test-hygiene.mjs';
//   export default defineConfig([..., ...testHygieneConfig({ allowlistPath: '.github/test-hygiene-allowlist.json' })]);
//
// Standalone CLI usage:
//   node scripts/eslint-test-hygiene.mjs [dir] [--allowlist .github/test-hygiene-allowlist.json] [--base-allowlist path] [--json]
import { createHash } from 'node:crypto';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { isAbsolute, join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

export const DEFAULT_MAX_MOCKS = 4;
export const DEFAULT_MAX_TIMEOUT_MS = 30_000;
export const DEFAULT_MAX_EACH_ROWS = 12;
export const DEFAULT_MICRO_MAX_LINES = 40;
export const RULE_IDS = [
  'max-module-mocks',
  'no-mock-calls-on-ui',
  'no-source-file-reads',
  'no-jsdom-axe-or-theme-loop',
  'no-sleep-polling-or-long-timeout',
  'no-unretired-proof-file',
];
export const BLOAT_RULE_IDS = [
  'no-micro-file',
  'no-test-in-loop',
  'no-wall-clock-in-tests',
  'no-bloated-each-table',
];
export const HARNESS_RULE_IDS = [
  'no-harness-serial-workers',
  'no-harness-sleep',
  'no-unit-retry',
];
export const ALL_RULE_IDS = [...RULE_IDS, ...BLOAT_RULE_IDS];
const ALLOWLIST_RULE_IDS = [...RULE_IDS, ...BLOAT_RULE_IDS, ...HARNESS_RULE_IDS];

const TEST_FILE_RE = /(?:^|\/)(?:[^/]+\.(?:test|spec)\.[cm]?[jt]sx?|__tests__\/(?:.+\/)?[^/]+\.[cm]?[jt]sx?|tests?\/[^/]+\.[cm]?[jt]sx?)$/i;
const E2E_FILE_RE = /(?:^|\/)(?:e2e\/|[^/]+\.(?:e2e|browser)\.[cm]?[jt]sx?$|[^/]+\.spec\.[cm]?[jt]sx?$)/i;
const HARNESS_FILE_RE = /(?:^|\/)(?:playwright[^/]*\.config\.[cm]?[jt]s|vitest[^/]*\.config\.[cm]?[jt]s|jest\.config\.[cm]?[jt]s|(?:e2e|browser-test|tests?)\/(?:support|helpers|fixtures)\/.*\.[cm]?[jt]sx?|apps\/paths\/.*\.[cm]?[jt]sx?|test-helpers\/.*\.[cm]?[jt]sx?|testing\/.*\.[cm]?[jt]sx?)$/i;
const UNIT_CONFIG_RE = /(?:^|\/)(?:vitest[^/]*\.config|jest\.config)\.[cm]?[jt]s$/i;
const PROOF_FILE_RE = /(?:^|\/)[^/]*(?:equivalence|proof)[^/]*\.(?:test|spec)\.[cm]?[jt]sx?$/i;
const MICRO_EXEMPT_NAME_RE = /(?:boundary|contract|smoke|migration|rls|security|isolation|health|day0)/i;
const IGNORE_DIRS = new Set([
  'node_modules', '.git', '.next', '.expo', 'dist', 'build', 'coverage',
  '.reports', 'playwright-report', 'test-results', 'vendor', 'generated', '.generated',
]);

const UI_PRIMITIVES = 'Icon|Tag|Button|Input|Badge|Card|Modal|Dialog|Avatar|Chip|Switch|Checkbox|Text|View|Pressable|TouchableOpacity';
const MODULE_MOCK_RE = /\b(?:vi\.mock|vi\.doMock|jest\.mock|Layer\.mock|mock\.module|sinon\.stub)\s*\(/g;
const UI_MOCK_CALLS_RE = new RegExp(`\\b(?:jest|vi)\\.mocked\\s*\\(\\s*(?:${UI_PRIMITIVES})\\b[^)]*\\)\\s*\\.mock\\.calls\\b`);
const STUB_BAG_RE = /\bEffect\.die\(\s*['"]unused['"]\s*\)/;
const SOURCE_READ_RE = /\b(?:readFileSync|readFile)\s*\([^;\n]*\.(?:tsx?|css|mjs|cjs)\b|\bts\.createSourceFile\s*\(|\bmoduleCss\s*\(/;
const AXE_CALL_RE = /\bawait\s+axe\s*\(|\baxe\s*\(\s*(?:container|view\.container|document|baseElement)\b/;
const THEME_LOOP_RE = /\[\s*['"]light['"]\s*,\s*['"]dark['"]\s*\]|\[\s*['"]dark['"]\s*,\s*['"]light['"]\s*\]/;
const WAIT_FOR_TIMEOUT_RE = /\bwaitForTimeout\s*\(/;
const SLEEP_PROMISE_RE = /new\s+Promise\s*\([^)]*setTimeout\s*\(/;
const POLLING_SLEEP_RE = /\bwhile\s*\([^)]*\)[^{]*\{[^}]*\bsleep\b/;
const LONG_TIMEOUT_RE = /(?:,\s*|timeout\s*:|setTimeout\s*\(\s*)(\d[\d_]*)\s*(?:\)|,|\})/g;
// Unconditional skips (`it.skip('name', ...)`, `describe.skip(...)`, bare `test.skip()`); allows Playwright
// conditional runtime skips (`test.skip(condition, 'reason')`).
const SKIP_CALL_RE = /\b(?:it|test|describe)\.skip\s*\(\s*(?:['"`]|\))/;
const TEST_CASE_LINE_RE = /^\s*(?:it|test)(?:\.(?:only|skip|concurrent|sequential|effect|scoped|live|each|for))?\s*(?:\(|`)/;
const TEST_CALL_IN_LOOP_RE = /^\s*(?:it|test)(?:\.(?:only|skip|concurrent|sequential|effect|scoped|live))?\s*\(/;
const WALL_CLOCK_EXPECT_RE = /\bexpect\s*\([^)]*\b(?:Date\.now|performance\.now|process\.hrtime)\s*\(/;
const FAKE_TIMER_RE = /\b(?:useFakeTimers|setSystemTime|mock\.timers)\b/;
const NODE_TEST_IMPORT_RE = /['"]node:test['"]/;
const HARNESS_SERIAL_RE = /\b(?:workers|maxWorkers)\s*:\s*1\b|\bfullyParallel\s*:\s*false\b/;
const UNIT_RETRY_RE = /\bretry\s*:\s*[1-9]\d*\b/;
const QUARANTINE_RE = /\/\/\s*quarantine:\s*(?:#\d+|\S{3,})/i;
const RETIRE_BY_RE = /\/\/\s*retire-by:\s*(\d{4}-\d{2}-\d{2})/i;
const KHALID_EXCEPTION_RE = /\bKhalid,\s*\d{4}-\d{2}-\d{2}\b/;
const MICRO_OK_RE = /\/\/\s*micro-ok:\s*\S/i;
const LOOP_OK_RE = /\/\/\s*(?:loop-ok|matrix-ok):\s*\S/i;
const MATRIX_OK_RE = /\/\/\s*matrix-ok:\s*\S/i;
const WALL_CLOCK_OK_RE = /\/\/\s*wall-clock-ok:\s*\S/i;
const TABLE_OK_RE = /\/\/\s*table-ok:\s*\S/i;
const SERIAL_OK_RE = /\/\/\s*(?:serial|workers-1):\s*\S/i;
const HARNESS_SLEEP_OK_RE = /\/\/\s*(?:wait-reason|allow-sleep):\s*\S/i;
const RETRY_OK_RE = /\/\/\s*retry-ok:\s*\S/i;

export const isTestFile = filePath => TEST_FILE_RE.test(String(filePath).replace(/\\/g, '/').replace(/^\.\//, ''));
export const isHarnessFile = filePath => {
  const rel = String(filePath).replace(/\\/g, '/').replace(/^\.\//, '');
  return HARNESS_FILE_RE.test(rel) && !TEST_FILE_RE.test(rel);
};

const normPath = (p, root = process.cwd()) => relative(root, resolve(root, p)).replace(/\\/g, '/');

const allowlistCache = new Map();
const sha256 = text => createHash('sha256').update(text).digest('hex');

export function loadAllowlist(allowlistPath, root = process.cwd()) {
  const empty = Object.fromEntries(ALLOWLIST_RULE_IDS.map(id => [id, new Set()]));
  if (!allowlistPath) return { rules: empty, budgetException: null, total: 0 };
  const abs = resolve(root, allowlistPath);
  if (!existsSync(abs)) return { rules: empty, budgetException: null, total: 0 };
  // Keyed by content: an edit can keep both the size and the modification time.
  const source = readFileSync(abs, 'utf8');
  const cacheKey = `${abs}|${sha256(source)}`;
  const cached = allowlistCache.get(cacheKey);
  if (cached) return cached;
  const raw = JSON.parse(source);
  let total = 0;
  for (const id of ALLOWLIST_RULE_IDS) {
    const list = Array.isArray(raw[id]) ? raw[id] : [];
    for (const item of list) {
      empty[id].add(String(item).replace(/\\/g, '/').replace(/^\.\//, ''));
      total++;
    }
  }
  const result = { rules: empty, budgetException: raw.budgetException ?? null, total };
  allowlistCache.set(cacheKey, result);
  return result;
}

export function checkAllowlistNotGrown(baseAllowlist, currentAllowlist) {
  const added = [];
  for (const id of ALLOWLIST_RULE_IDS) {
    const prev = baseAllowlist.rules[id] ?? new Set();
    const curr = currentAllowlist.rules[id] ?? new Set();
    for (const entry of curr) {
      if (!prev.has(entry)) added.push(`${id}: ${entry}`);
    }
  }
  if (!added.length) return { ok: true, added: [] };
  if (currentAllowlist.budgetException && KHALID_EXCEPTION_RE.test(String(currentAllowlist.budgetException))) {
    return { ok: true, added, exception: currentAllowlist.budgetException };
  }
  return {
    ok: false,
    added,
    message: `test-hygiene allowlist grew by ${added.length} entry/entries (${added.slice(0, 5).join(', ')}). Legacy allowlists may only shrink unless budgetException names Khalid and a date (YYYY-MM-DD).`,
  };
}

function lineNumberAt(text, index) {
  let line = 1;
  for (let i = 0; i < index; i++) if (text.charCodeAt(i) === 10) line++;
  return line;
}

function hasNearbyComment(lines, index, re, lookback = 1) {
  for (let k = Math.max(0, index - lookback); k <= index; k++) {
    if (re.test(lines[k]) || KHALID_EXCEPTION_RE.test(lines[k])) return true;
  }
  return false;
}

function stripLineStringsAndComments(line) {
  return line
    .replace(/\/\/.*$/, '')
    .replace(/'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"|`(?:\\.|[^`\\])*`/g, '""');
}

function countInlineArrayElements(text, openBracketIndex) {
  let depth = 0, paren = 0, brace = 0, inStr = null, esc = false;
  let count = 0, hasToken = false;
  for (let i = openBracketIndex; i < text.length; i++) {
    const c = text[i];
    if (inStr) {
      if (esc) { esc = false; continue; }
      if (c === '\\') { esc = true; continue; }
      if (c === inStr) inStr = null;
      continue;
    }
    if (c === '/' && text[i + 1] === '/') {
      while (i < text.length && text[i] !== '\n') i++;
      continue;
    }
    if (c === '/' && text[i + 1] === '*') {
      const end = text.indexOf('*/', i + 2);
      if (end < 0) return count;
      i = end + 1;
      continue;
    }
    if (c === "'" || c === '"' || c === '`') {
      inStr = c;
      if (depth === 1 && paren === 0 && brace === 0) hasToken = true;
      continue;
    }
    if (c === '[') {
      depth++;
      if (depth === 2 && paren === 0 && brace === 0) hasToken = true;
      continue;
    }
    if (c === ']') {
      depth--;
      if (depth === 0) {
        if (hasToken) count++;
        return count;
      }
      continue;
    }
    if (depth === 1) {
      if (c === '(') { paren++; hasToken = true; }
      else if (c === ')') paren = Math.max(0, paren - 1);
      else if (c === '{') { brace++; hasToken = true; }
      else if (c === '}') brace = Math.max(0, brace - 1);
      else if (c === ',' && paren === 0 && brace === 0) {
        if (hasToken) { count++; hasToken = false; }
      } else if (!/\s/.test(c)) {
        hasToken = true;
      }
    }
  }
  return count;
}

function findTestInLoopFindings(lines, { isE2e, isNodeTest }) {
  const findings = [];
  const loopStack = [];
  let braceDepth = 0;

  for (let i = 0; i < lines.length; i++) {
    const raw = lines[i];
    const trimmed = raw.trim();
    if (!trimmed || trimmed.startsWith('//')) continue;

    const clean = stripLineStringsAndComments(raw);
    const loopHeader = /^(?:for|while)\s*\(/.test(trimmed) || /\.forEach\s*\(/.test(clean);
    const opensBlock = clean.includes('{');

    if (TEST_CALL_IN_LOOP_RE.test(raw) && loopStack.length > 0) {
      const nested = loopStack.length >= 2;
      const top = loopStack[loopStack.length - 1];
      if (nested) {
        if (!hasNearbyComment(lines, top.lineIndex, MATRIX_OK_RE, 1) && !hasNearbyComment(lines, i, MATRIX_OK_RE, 1)) {
          findings.push({
            line: i + 1,
            message: 'Nested loop registers Cartesian-product test cases; pick representative combinations or add // matrix-ok: <reason>.',
          });
        }
      } else if (!isE2e && !isNodeTest) {
        if (!hasNearbyComment(lines, top.lineIndex, LOOP_OK_RE, 1) && !hasNearbyComment(lines, i, LOOP_OK_RE, 1)) {
          findings.push({
            line: i + 1,
            message: 'Do not register unit tests inside a loop; use a bounded it.each table or one representative case (or // loop-ok: <reason>).',
          });
        }
      }
    }

    if (loopHeader && opensBlock) {
      loopStack.push({ enterDepth: braceDepth, lineIndex: i });
    } else if (loopHeader && !opensBlock) {
      // Single-statement loop without `{`: check only the immediately next non-empty line.
      let nextIdx = i + 1;
      while (nextIdx < lines.length && (!lines[nextIdx].trim() || lines[nextIdx].trim().startsWith('//'))) nextIdx++;
      if (nextIdx < lines.length && TEST_CALL_IN_LOOP_RE.test(lines[nextIdx])) {
        const nested = loopStack.length >= 1;
        if (nested && !hasNearbyComment(lines, i, MATRIX_OK_RE, 1)) {
          findings.push({
            line: nextIdx + 1,
            message: 'Nested loop registers Cartesian-product test cases; pick representative combinations or add // matrix-ok: <reason>.',
          });
        } else if (!nested && !isE2e && !isNodeTest && !hasNearbyComment(lines, i, LOOP_OK_RE, 1)) {
          findings.push({
            line: nextIdx + 1,
            message: 'Do not register unit tests inside a loop; use a bounded it.each table or one representative case (or // loop-ok: <reason>).',
          });
        }
      }
    }

    for (const ch of clean) {
      if (ch === '{') braceDepth++;
      else if (ch === '}') {
        braceDepth = Math.max(0, braceDepth - 1);
        while (loopStack.length && braceDepth <= loopStack[loopStack.length - 1].enterDepth) {
          loopStack.pop();
        }
      }
    }
  }
  return findings;
}

export function analyzeHarnessFile(filePath, text, options = {}) {
  const rel = String(filePath).replace(/\\/g, '/').replace(/^\.\//, '');
  const allow = options.allowlist?.rules;
  const isAllowed = rule => Boolean(allow?.[rule]?.has(rel));
  const findings = [];
  const push = (rule, line, message) => {
    if (!isAllowed(rule)) findings.push({ file: rel, rule, line, message });
  };
  const lines = text.replace(/\r/g, '').split('\n');
  const isUnitCfg = UNIT_CONFIG_RE.test(rel);

  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    if (l.trim().startsWith('//')) continue;
    const code = l.replace(/\/\/.*$/, '');
    if (HARNESS_SERIAL_RE.test(code) && !hasNearbyComment(lines, i, SERIAL_OK_RE, 2)) {
      push(
        'no-harness-serial-workers',
        i + 1,
        'Avoid serial workers: 1 or fullyParallel: false in test harnesses; parallelize with isolated fixtures or add // serial: <reason>.',
      );
    }
    if ((WAIT_FOR_TIMEOUT_RE.test(code) || SLEEP_PROMISE_RE.test(code) || POLLING_SLEEP_RE.test(code)) && !hasNearbyComment(lines, i, HARNESS_SLEEP_OK_RE, 2)) {
      push(
        'no-harness-sleep',
        i + 1,
        'Avoid fixed sleeps or polling loops inside test harness helpers; use deterministic readiness waits or add // wait-reason: <reason>.',
      );
    }
    if (isUnitCfg && UNIT_RETRY_RE.test(code) && !hasNearbyComment(lines, i, RETRY_OK_RE, 2)) {
      push(
        'no-unit-retry',
        i + 1,
        'Keep unit test retry at 0; retries hide flakiness and multiply CI runtime (or add // retry-ok: <reason>).',
      );
    }
  }
  return findings;
}

export function analyzeTestFile(filePath, text, options = {}) {
  const rel = String(filePath).replace(/\\/g, '/').replace(/^\.\//, '');
  const maxMocks = options.maxMocks ?? DEFAULT_MAX_MOCKS;
  const maxTimeoutMs = options.maxTimeoutMs ?? DEFAULT_MAX_TIMEOUT_MS;
  const maxEachRows = options.maxEachRows ?? DEFAULT_MAX_EACH_ROWS;
  const microMaxLines = options.microMaxLines ?? DEFAULT_MICRO_MAX_LINES;
  const strictBloat = Boolean(options.strictBloat);
  const checkMicroFiles = Boolean(options.checkMicroFiles || (strictBloat && options.isNewFile));
  const today = options.today ?? new Date().toISOString().slice(0, 10);
  const allow = options.allowlist?.rules;
  const ignoreE2e = options.ignoreE2e ?? true;
  const isAllowed = rule => Boolean(allow?.[rule]?.has(rel));
  const findings = [];
  const push = (rule, line, message) => {
    if (!isAllowed(rule)) findings.push({ file: rel, rule, line, message });
  };

  const lines = text.replace(/\r/g, '').split('\n');

  // 1. max-module-mocks
  const mockMatches = [...text.matchAll(MODULE_MOCK_RE)];
  if (mockMatches.length > maxMocks) {
    push(
      'max-module-mocks',
      lineNumberAt(text, mockMatches[maxMocks].index),
      `${mockMatches.length} module mocks exceeds cap of ${maxMocks}. Test real behavior or move to an integration test.`,
    );
  }

  // 2. no-mock-calls-on-ui
  for (let i = 0; i < lines.length; i++) {
    if (UI_MOCK_CALLS_RE.test(lines[i])) {
      push('no-mock-calls-on-ui', i + 1, 'Do not assert .mock.calls on mocked UI primitives; assert rendered behavior instead.');
    }
    if (STUB_BAG_RE.test(lines[i])) {
      push('no-mock-calls-on-ui', i + 1, 'Avoid Effect.die("unused") stub bags; use real layers or focused test harnesses.');
    }
  }

  // 3. no-source-file-reads
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    if (l.trim().startsWith('//')) continue;
    if (SOURCE_READ_RE.test(l) || /\bmoduleCss\s*\(/.test(l)) {
      push('no-source-file-reads', i + 1, 'Do not read production .ts/.tsx/.css/.mjs source files inside tests; enforce architecture invariants in ESLint.');
    }
  }

  // 4. no-jsdom-axe-or-theme-loop
  const isE2e = ignoreE2e && E2E_FILE_RE.test(rel);
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    if (l.trim().startsWith('//')) continue;
    if (!isE2e && AXE_CALL_RE.test(l)) {
      push('no-jsdom-axe-or-theme-loop', i + 1, 'Do not run axe() in jsdom unit tests; jsdom cannot compute layout or contrast. Use real-browser E2E contrast checks.');
    }
    if (THEME_LOOP_RE.test(l) && /\b(?:for|each|map|forEach)\b/.test(l)) {
      push('no-jsdom-axe-or-theme-loop', i + 1, 'Do not duplicate tests across a ["light", "dark"] loop; verify behavior once and flip theme in real-browser E2E.');
    }
  }

  // 5. no-sleep-polling-or-long-timeout
  for (let i = 0; i < lines.length; i++) {
    const l = lines[i];
    if (l.trim().startsWith('//')) continue;
    if (WAIT_FOR_TIMEOUT_RE.test(l) || SLEEP_PROMISE_RE.test(l) || POLLING_SLEEP_RE.test(l)) {
      push('no-sleep-polling-or-long-timeout', i + 1, 'Avoid real-time sleeps and polling loops in tests; use condition waits or fake/injected clocks.');
    }
    if (SKIP_CALL_RE.test(l)) {
      const prev = i > 0 ? lines[i - 1] : '';
      if (!QUARANTINE_RE.test(l) && !QUARANTINE_RE.test(prev)) {
        push('no-sleep-polling-or-long-timeout', i + 1, 'Unreasoned .skip() requires a `// quarantine: #<issue>` comment on the same or previous line.');
      }
    }
    if (/\b(?:it|test|beforeAll|afterAll|beforeEach|afterEach|vi\.setConfig|jest\.setTimeout)\b|timeout\s*:/.test(l)) {
      for (const m of l.matchAll(LONG_TIMEOUT_RE)) {
        const ms = Number(m[1].replace(/_/g, ''));
        if (Number.isFinite(ms) && ms > maxTimeoutMs) {
          push('no-sleep-polling-or-long-timeout', i + 1, `Test timeout ${ms}ms exceeds ${maxTimeoutMs}ms ceiling; speed up the test or split slow work.`);
        }
      }
    }
  }

  // 6. no-unretired-proof-file
  if (PROOF_FILE_RE.test(rel)) {
    const header = lines.slice(0, 10).join('\n');
    const m = header.match(RETIRE_BY_RE);
    if (!m) {
      push('no-unretired-proof-file', 1, 'Equivalence/proof test files must not stay permanently in CI; delete after the refactor ships or add `// retire-by: YYYY-MM-DD` in the first 10 lines.');
    } else if (m[1] < today) {
      push('no-unretired-proof-file', 1, `Temporary proof file expired on ${m[1]} (today is ${today}); delete it now.`);
    }
  }

  // 7. no-micro-file (opt-in or enforced on newly added files in preflight)
  if (checkMicroFiles && !isE2e && !MICRO_EXEMPT_NAME_RE.test(rel)) {
    const header = lines.slice(0, 10).join('\n');
    if (!MICRO_OK_RE.test(header) && !KHALID_EXCEPTION_RE.test(header)) {
      const nonEmpty = lines.filter(l => {
        const t = l.trim();
        return t.length > 0 && !t.startsWith('//');
      }).length;
      const cases = lines.filter(l => TEST_CASE_LINE_RE.test(l)).length;
      if (nonEmpty <= microMaxLines && cases === 1) {
        push(
          'no-micro-file',
          1,
          `New 1-test micro-file (${nonEmpty} LOC <= ${microMaxLines}) pays full worker startup tax; fold this case into an existing domain suite or add // micro-ok: <reason>.`,
        );
      }
    }
  }

  if (strictBloat) {
    // 8. no-test-in-loop
    const isNodeTest = NODE_TEST_IMPORT_RE.test(text);
    for (const f of findTestInLoopFindings(lines, { isE2e, isNodeTest })) {
      push('no-test-in-loop', f.line, f.message);
    }

    // 9. no-wall-clock-in-tests
    if (!isE2e && !FAKE_TIMER_RE.test(text)) {
      for (let i = 0; i < lines.length; i++) {
        const l = lines[i];
        if (l.trim().startsWith('//')) continue;
        if (WALL_CLOCK_EXPECT_RE.test(l) && !hasNearbyComment(lines, i, WALL_CLOCK_OK_RE, 1)) {
          push(
            'no-wall-clock-in-tests',
            i + 1,
            'Do not assert real wall-clock elapsed time in unit tests; inject a clock or use fake timers (or // wall-clock-ok: <reason>).',
          );
        }
      }
    }

    // 10. no-bloated-each-table
    for (const m of text.matchAll(/\b(?:it|test|describe)\.each\s*\(\s*\[/g)) {
      const openIdx = m.index + m[0].length - 1;
      const line = lineNumberAt(text, m.index);
      if (hasNearbyComment(lines, line - 1, TABLE_OK_RE, 1)) continue;
      const count = countInlineArrayElements(text, openIdx);
      if (count > maxEachRows) {
        push(
          'no-bloated-each-table',
          line,
          `.each() table has ${count} literal rows (cap: ${maxEachRows}); keep representative boundary cases or add // table-ok: <reason>.`,
        );
      }
    }
  }

  return findings;
}

let lastAnalysisKey = '';
let lastAnalysisFindings = [];

function makeEslintRule(ruleId) {
  return {
    meta: {
      type: 'problem',
      docs: { description: `Alphafoundr test-hygiene rule: ${ruleId}` },
      schema: [{
        type: 'object',
        properties: {
          allowlistPath: { type: 'string' },
          maxMocks: { type: 'integer', minimum: 0 },
          maxTimeoutMs: { type: 'integer', minimum: 1000 },
          root: { type: 'string' },
        },
        additionalProperties: false,
      }],
    },
    create(context) {
      const opts = context.options[0] ?? {};
      const root = resolve(context.cwd ?? process.cwd(), opts.root ?? '.');
      const allowlist = loadAllowlist(opts.allowlistPath, root);
      return {
        Program(node) {
          const filename = context.filename ?? context.getFilename();
          if (!filename || filename === '<input>') return;
          const rel = normPath(filename, root);
          const sourceCode = context.sourceCode ?? context.getSourceCode();
          const text = sourceCode.getText();
          // All rules of one file share a pass. The key covers the content and everything that changes a verdict,
          // so a long-lived editor process never answers from an older file or policy.
          const strictBloat = BLOAT_RULE_IDS.includes(ruleId);
          const policy = [root, rel, opts.maxMocks, opts.maxTimeoutMs, strictBloat, new Date().toISOString().slice(0, 10),
            ALLOWLIST_RULE_IDS.map(id => [...allowlist.rules[id]].sort())];
          const key = `${sha256(text)}|${sha256(JSON.stringify(policy))}`;
          if (key !== lastAnalysisKey) {
            lastAnalysisKey = key;
            lastAnalysisFindings = analyzeTestFile(rel, text, {
              allowlist,
              maxMocks: opts.maxMocks,
              maxTimeoutMs: opts.maxTimeoutMs,
              strictBloat: true,
              checkMicroFiles: true,
            });
          }
          const findings = lastAnalysisFindings.filter(f => f.rule === ruleId);
          for (const f of findings) {
            context.report({
              node,
              loc: { start: { line: f.line, column: 0 }, end: { line: f.line, column: 1 } },
              message: f.message,
            });
          }
        },
      };
    },
  };
}

export const testHygienePlugin = {
  meta: { name: 'eslint-plugin-test-hygiene', version: '1.1.0' },
  rules: Object.fromEntries(ALL_RULE_IDS.map(id => [id, makeEslintRule(id)])),
};

// ESLint hashes these options into its cache key, so they must not name this machine's folders.
const portablePath = (path, from) => (isAbsolute(path) ? relative(from, path) || '.' : path).replace(/\\/g, '/');

export function testHygieneConfig(options = {}) {
  const root = options.root ? portablePath(options.root, process.cwd()) : undefined;
  const ruleOpts = {
    ...(options.allowlistPath
      ? { allowlistPath: portablePath(options.allowlistPath, resolve(root ?? '.')) }
      : {}),
    ...(options.maxMocks !== undefined ? { maxMocks: options.maxMocks } : {}),
    ...(options.maxTimeoutMs !== undefined ? { maxTimeoutMs: options.maxTimeoutMs } : {}),
    ...(root ? { root } : {}),
  };
  const files = options.files ?? [
    '**/*.test.{js,jsx,mjs,cjs,ts,tsx,mts,cts}',
    '**/*.spec.{js,jsx,mjs,cjs,ts,tsx,mts,cts}',
    '**/__tests__/**/*.{js,jsx,mjs,cjs,ts,tsx,mts,cts}',
  ];
  const activeRules = options.includeBloatRules ? ALL_RULE_IDS : RULE_IDS;
  return [{
    files,
    plugins: { 'test-hygiene': testHygienePlugin },
    rules: Object.fromEntries(activeRules.map(id => [`test-hygiene/${id}`, ['error', ruleOpts]])),
  }];
}

function walkFiles(dir, root, predicate, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (IGNORE_DIRS.has(entry.name)) continue;
      walkFiles(join(dir, entry.name), root, predicate, out);
    } else {
      const full = join(dir, entry.name);
      const rel = relative(root, full).replace(/\\/g, '/');
      if (predicate(rel)) out.push({ full, rel });
    }
  }
  return out;
}

function main() {
  const args = process.argv.slice(2);
  let dir = '.', allowlistPath = '', baseAllowlistPath = '', json = false, strictBloat = false, includeHarness = false, today;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--allowlist') allowlistPath = args[++i];
    else if (args[i] === '--base-allowlist') baseAllowlistPath = args[++i];
    else if (args[i] === '--today') today = args[++i];
    else if (args[i] === '--json') json = true;
    else if (args[i] === '--strict-bloat') strictBloat = true;
    else if (args[i] === '--include-harness') includeHarness = true;
    else if (args[i].startsWith('--')) throw Error(`unknown option ${args[i]}`);
    else dir = args[i];
  }
  const root = resolve(dir);
  const allowlist = loadAllowlist(allowlistPath, root);
  let allowlistCheck = { ok: true, added: [] };
  if (baseAllowlistPath) {
    const baseAllowlist = loadAllowlist(baseAllowlistPath, root);
    allowlistCheck = checkAllowlistNotGrown(baseAllowlist, allowlist);
  }
  const files = walkFiles(root, root, isTestFile);
  const findings = files.flatMap(({ full, rel }) =>
    analyzeTestFile(rel, readFileSync(full, 'utf8'), { allowlist, today, strictBloat, checkMicroFiles: strictBloat }),
  );
  const harnessFiles = includeHarness ? walkFiles(root, root, isHarnessFile) : [];
  for (const { full, rel } of harnessFiles) {
    findings.push(...analyzeHarnessFile(rel, readFileSync(full, 'utf8'), { allowlist }));
  }
  if (json) {
    console.log(JSON.stringify({ filesScanned: files.length, harnessFilesScanned: harnessFiles.length, allowlistTotal: allowlist.total, allowlistCheck, findings }, null, 2));
  } else {
    for (const f of findings) console.error(`${f.file}:${f.line} [${f.rule}] ${f.message}`);
    if (!allowlistCheck.ok) console.error(allowlistCheck.message);
    if (!findings.length && allowlistCheck.ok) {
      console.log(`test-hygiene: OK (${files.length} test files scanned${harnessFiles.length ? `, ${harnessFiles.length} harness files scanned` : ''}, ${allowlist.total} allowlisted legacy entries)`);
    }
  }
  if (findings.length || !allowlistCheck.ok) process.exitCode = 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(`test-hygiene: ${e.message}`); process.exitCode = 1; }
}
