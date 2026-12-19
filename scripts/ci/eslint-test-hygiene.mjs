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
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

export const DEFAULT_MAX_MOCKS = 4;
export const DEFAULT_MAX_TIMEOUT_MS = 30_000;
export const RULE_IDS = [
  'max-module-mocks',
  'no-mock-calls-on-ui',
  'no-source-file-reads',
  'no-jsdom-axe-or-theme-loop',
  'no-sleep-polling-or-long-timeout',
  'no-unretired-proof-file',
];

const TEST_FILE_RE = /(?:^|\/)(?:[^/]+\.(?:test|spec)\.[cm]?[jt]sx?|(?:__tests__|tests?)\/[^/]+\.[cm]?[jt]sx?)$/i;
const E2E_FILE_RE = /(?:^|\/)(?:e2e\/|[^/]+\.(?:e2e|browser)\.[cm]?[jt]sx?$|[^/]+\.spec\.[cm]?[jt]sx?$)/i;
const PROOF_FILE_RE = /(?:^|\/)[^/]*(?:equivalence|proof)[^/]*\.(?:test|spec)\.[cm]?[jt]sx?$/i;
const IGNORE_DIRS = new Set([
  'node_modules', '.git', '.next', '.expo', 'dist', 'build', 'coverage',
  '.reports', 'playwright-report', 'test-results', 'vendor', 'generated', '.generated',
]);

const UI_PRIMITIVES = 'Icon|Tag|Button|Input|Badge|Card|Modal|Dialog|Avatar|Chip|Switch|Checkbox|Text|View|Pressable|TouchableOpacity';
const MODULE_MOCK_RE = /\b(?:vi\.mock|vi\.doMock|jest\.mock|Layer\.mock)\s*\(/g;
const UI_MOCK_CALLS_RE = new RegExp(`\\b(?:jest|vi)\\.mocked\\s*\\(\\s*(?:${UI_PRIMITIVES})\\b[^)]*\\)\\s*\\.mock\\.calls\\b`);
const STUB_BAG_RE = /\bEffect\.die\(\s*['"]unused['"]\s*\)/;
const SOURCE_READ_RE = /\b(?:readFileSync|readFile)\s*\([^;\n]*\.(?:tsx?|css|mjs|cjs)\b|\bts\.createSourceFile\s*\(|\bmoduleCss\s*\(/;
const AXE_CALL_RE = /\bawait\s+axe\s*\(|\baxe\s*\(\s*(?:container|view\.container|document|baseElement)\b/;
const THEME_LOOP_RE = /\[\s*['"]light['"]\s*,\s*['"]dark['"]\s*\]|\[\s*['"]dark['"]\s*,\s*['"]light['"]\s*\]/;
const WAIT_FOR_TIMEOUT_RE = /\bwaitForTimeout\s*\(/;
const SLEEP_PROMISE_RE = /new\s+Promise\s*\([^)]*setTimeout\s*\(/;
const POLLING_SLEEP_RE = /\bwhile\s*\([^)]*\)[^{]*\{[^}]*\bsleep\b/;
const LONG_TIMEOUT_RE = /(?:,\s*|timeout\s*:\s*|setTimeout\s*\(\s*)(\d[\d_]*)\s*(?:\)|,|\})/g;
const SKIP_CALL_RE = /\b(?:it|test|describe)\.skip\s*\(/;
const QUARANTINE_RE = /\/\/\s*quarantine:\s*(?:#\d+|\S{3,})/i;
const RETIRE_BY_RE = /\/\/\s*retire-by:\s*(\d{4}-\d{2}-\d{2})/i;
const KHALID_EXCEPTION_RE = /\bKhalid,\s*\d{4}-\d{2}-\d{2}\b/;

const normPath = (p, root = process.cwd()) => relative(root, resolve(root, p)).replace(/\\/g, '/');

const allowlistCache = new Map();

export function loadAllowlist(allowlistPath, root = process.cwd()) {
  const empty = Object.fromEntries(RULE_IDS.map(id => [id, new Set()]));
  if (!allowlistPath) return { rules: empty, budgetException: null, total: 0 };
  const abs = resolve(root, allowlistPath);
  if (!existsSync(abs)) return { rules: empty, budgetException: null, total: 0 };
  const cached = allowlistCache.get(abs);
  if (cached) return cached;
  const raw = JSON.parse(readFileSync(abs, 'utf8'));
  let total = 0;
  for (const id of RULE_IDS) {
    const list = Array.isArray(raw[id]) ? raw[id] : [];
    for (const item of list) {
      empty[id].add(String(item).replace(/\\/g, '/').replace(/^\.\//, ''));
      total++;
    }
  }
  const result = { rules: empty, budgetException: raw.budgetException ?? null, total };
  allowlistCache.set(abs, result);
  return result;
}

export function checkAllowlistNotGrown(baseAllowlist, currentAllowlist) {
  const added = [];
  for (const id of RULE_IDS) {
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

export function analyzeTestFile(filePath, text, options = {}) {
  const rel = String(filePath).replace(/\\/g, '/').replace(/^\.\//, '');
  const maxMocks = options.maxMocks ?? DEFAULT_MAX_MOCKS;
  const maxTimeoutMs = options.maxTimeoutMs ?? DEFAULT_MAX_TIMEOUT_MS;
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
      const root = opts.root ?? context.cwd ?? process.cwd();
      const allowlist = loadAllowlist(opts.allowlistPath, root);
      return {
        Program(node) {
          const filename = context.filename ?? context.getFilename();
          if (!filename || filename === '<input>') return;
          const rel = normPath(filename, root);
          const sourceCode = context.sourceCode ?? context.getSourceCode();
          const text = sourceCode.getText();
          const key = `${root}|${opts.allowlistPath ?? ''}|${opts.maxMocks ?? ''}|${opts.maxTimeoutMs ?? ''}|${rel}|${text.length}`;
          if (key !== lastAnalysisKey) {
            lastAnalysisKey = key;
            lastAnalysisFindings = analyzeTestFile(rel, text, {
              allowlist,
              maxMocks: opts.maxMocks,
              maxTimeoutMs: opts.maxTimeoutMs,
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
  meta: { name: 'eslint-plugin-test-hygiene', version: '1.0.0' },
  rules: Object.fromEntries(RULE_IDS.map(id => [id, makeEslintRule(id)])),
};

export function testHygieneConfig(options = {}) {
  const ruleOpts = {
    ...(options.allowlistPath ? { allowlistPath: options.allowlistPath } : {}),
    ...(options.maxMocks !== undefined ? { maxMocks: options.maxMocks } : {}),
    ...(options.maxTimeoutMs !== undefined ? { maxTimeoutMs: options.maxTimeoutMs } : {}),
    ...(options.root ? { root: options.root } : {}),
  };
  const files = options.files ?? [
    '**/*.test.{js,jsx,mjs,cjs,ts,tsx,mts,cts}',
    '**/*.spec.{js,jsx,mjs,cjs,ts,tsx,mts,cts}',
    '**/__tests__/**/*.{js,jsx,mjs,cjs,ts,tsx,mts,cts}',
  ];
  return [{
    files,
    plugins: { 'test-hygiene': testHygienePlugin },
    rules: Object.fromEntries(RULE_IDS.map(id => [`test-hygiene/${id}`, ['error', ruleOpts]])),
  }];
}

function walkTests(dir, root, out = []) {
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (IGNORE_DIRS.has(entry.name)) continue;
      walkTests(join(dir, entry.name), root, out);
    } else {
      const full = join(dir, entry.name);
      const rel = relative(root, full).replace(/\\/g, '/');
      if (TEST_FILE_RE.test(rel)) out.push({ full, rel });
    }
  }
  return out;
}

function main() {
  const args = process.argv.slice(2);
  let dir = '.', allowlistPath = '', baseAllowlistPath = '', json = false, today;
  for (let i = 0; i < args.length; i++) {
    if (args[i] === '--allowlist') allowlistPath = args[++i];
    else if (args[i] === '--base-allowlist') baseAllowlistPath = args[++i];
    else if (args[i] === '--today') today = args[++i];
    else if (args[i] === '--json') json = true;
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
  const files = walkTests(root, root);
  const findings = files.flatMap(({ full, rel }) =>
    analyzeTestFile(rel, readFileSync(full, 'utf8'), { allowlist, today }),
  );
  if (json) {
    console.log(JSON.stringify({ filesScanned: files.length, allowlistTotal: allowlist.total, allowlistCheck, findings }, null, 2));
  } else {
    for (const f of findings) console.error(`${f.file}:${f.line} [${f.rule}] ${f.message}`);
    if (!allowlistCheck.ok) console.error(allowlistCheck.message);
    if (!findings.length && allowlistCheck.ok) {
      console.log(`test-hygiene: OK (${files.length} test files scanned, ${allowlist.total} allowlisted legacy entries)`);
    }
  }
  if (findings.length || !allowlistCheck.ok) process.exitCode = 1;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(`test-hygiene: ${e.message}`); process.exitCode = 1; }
}
