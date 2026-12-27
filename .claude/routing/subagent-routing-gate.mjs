#!/usr/bin/env node
// Subagent routing gate — Claude Code PreToolUse hook on the Agent tool.
//
// Why this exists: on 2026-10-25 a HealsFit census found 121 subagent dispatches
// split 76% Sonnet, 21% Opus (through general-purpose) and 2.5% Haiku. The
// historical policy favored cheaper workers. Since 2026-11-01 delegated work goes
// through T3; native Claude children are tagged Sonnet only.
//
// Policy: T3 first, on the route docs/delegation.md names; native children use tagged Sonnet only.
//   - an explicit subagent_type is required; general-purpose is refused
//   - sonnet-high, or the claude/sonnet fallback, needs a "[sonnet: <reason>]" tag
//     at the start of the description, reason one of SONNET_REASONS
//   - pinned agents take no model override; Opus work stays in the session
//   - one escalation per task: a second [sonnet: escalation] for a task already
//     escalated (same project, same description once round markers and tags are
//     stripped) is refused; the task comes back to the orchestrating session
//   - Khalid's explicit request skips all of it (r52): a prompt, workflow script or routine with the
//     line 'Explicit request: Khalid, <date>: "<exact words>"' runs on the model and type Khalid named
//
// 2026-10-26: "brief" was dropped as a Sonnet reason. It was 31 of 60 gated Sonnet
// dispatches in two days, at ~$4.70 each against ~$1.50 for a Haiku dispatch. The
// orchestrator already holds the context a brief is written from; a subagent
// has to re-read all of it first.
//
// Cloud lanes are covered twice:
//   - the lane session's own model: the laptop coordinator creates lanes with the
//     RemoteTrigger tool, so this gate also reads job_config.ccr.session_context.model.
//     Claude-only routines and Workflow agent() require Sonnet 5.6 high.
//   - subagents inside a cloud session: user-level hooks do not run there, so each
//     repo used by cloud lanes commits a copy of this file in .claude/routing/, wired in
//     its .claude/settings.json (scripts/install-routing-kit.mjs does both). On a machine that
//     wires the user-level copy, the project copy steps aside, so a copy that has gone stale
//     can never overrule the current rules (r52). Copies from before r52 do not know this, and
//     the user-level copy still defers to them until they are replaced.
//
// Contract: stdin is the hook JSON (.tool_name, .tool_input).
//   allow  -> exit 0, silent
//   block  -> exit 2, reason on stderr (Claude Code feeds it back to the model)
// Any error inside the gate allows the call: a broken gate must not stop work.
//
// Ledger: one JSON line per dispatch in ~/.claude/logs/subagent-dispatch.jsonl.
// `node subagent-routing-gate.mjs report [days]` prints the split and every
// Sonnet escalation.

import {
  chmodSync, closeSync, constants, existsSync, fchmodSync, fstatSync, lstatSync, mkdirSync,
  openSync, readFileSync, writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import { dirname, join, parse, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const O_NOFOLLOW = constants.O_NOFOLLOW ?? 0;
const IS_POSIX = process.platform !== "win32" && typeof process.getuid === "function";

const LOG_DIR = join(homedir(), ".claude", "logs");
const LEDGER = join(LOG_DIR, "subagent-dispatch.jsonl");
const SONNET_REASONS = ["debug", "approach", "visual", "review", "escalation"];
const ESCALATION_WINDOW_DAYS = 14;
const ESCALATED_TWICE = "This task was already escalated to Sonnet once. A second Sonnet attempt is not the fix: " +
  "bring it back to the orchestrating session, find out why it failed, then dispatch again " +
  "with the cause and the decision written into the brief.";
const PINNED = new Set(["sonnet-high"]);
const TAG = /^\s*\[sonnet:\s*([a-z-]+)\s*\]/i;
// Agent types load when a session starts. A cloud session starts on the repo's default
// branch and checks out its lane branch afterwards, so .claude/agents may be missing
// while this gate (re-read from settings) still runs. The built-in "claude" type with a
// model alias gives the same routing.
// The route is not named here: routes change every few days and copies of this file live in other repos.
const ROUTE = " Delegate through T3 delegate_task, on the route docs/delegation.md in alphafoundr-skills names for this work.";
// The same line and the same reading as explicit-request.mjs, kept inline because this file is installed alone.
const EXPLICIT_LINE = /(?:^[ \t>*#/-]*|[.!?:;]["')\]]?[ \t]+)Explicit request:[ \t]*([^\n]*)/gim;
const EXPLICIT_QUOTE = /["\u201c\u00ab]\s*([^"\u201c\u201d\u00ab\u00bb<\n][^"\u201c\u201d\u00ab\u00bb\n]*)["\u201d\u00bb]/;
const EXPLICIT_HELP = ' Only if Khalid asked for this model: add Explicit request: Khalid, <date>: "<exact words>" to the prompt, ' +
  "and every routing rule is skipped.";
// Marks a project copy that steps aside for the user-level gate. deferToProjectCopy() looks for it.
const STEPS_ASIDE = "project-copy-steps-aside-r52";
const FALLBACK = " If sonnet-high is unavailable, use subagent_type \"claude\" with model \"sonnet\" plus the same tag.";
const WEB_LOOKUP_TYPE = /^(web[-_]?fetch|web[-_]?search|web[-_]?lookup|fetch|browse)$/i;
const DIRECT_LOCAL_TYPE = /^(explore|plan)$/i;
// Kept inline so scripts/install-routing-kit.mjs can copy this file standalone into project repos.
const ANSI_ESC_SEQ = /\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[PX^_][\s\S]*?(?:\x1b\\|\x07)|\x1b\[[0-?]*[ -/]*[@-~]|\x1b[@-Z\\-_]|\x1b/g;
const UNSAFE_CTRL_CHARS = /[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f-\u009f\u200b-\u200f\u202a-\u202e\u2066-\u2069\ufeff]/g;
const HTTP_CLI_SEG = /\b(?:curl|wget|http|httpie)\b[^;\n|&]*/gi;
const HTTP_CLI_AUTH_FLAG = /((?:^|\s)(?:--(?:proxy-)?user|--oauth2-bearer|--cookie|--http-passw(?:or)?d|--proxy-password|--ftp-password|--password)\s*(?:=|\s)\s*|(?:^|\s)-(?:u|b)\s+)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s"',;}\]]+)|((?:^|\s)-u)(?:[^\s"'-][^\s"']*:[^\s"']+|"[^"\r\n]*:[^"\r\n]*"|'[^'\r\n]*:[^'\r\n]*')|((?:^|\s)-b)(?:[^\s"'-][^\s"']*=[^\s"']+|"[^"\r\n]*=[^"\r\n]*"|'[^'\r\n]*=[^'\r\n]*')/gi;
const SENSITIVE_RULES = [
  [/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]*?-----END [A-Z0-9 ]*PRIVATE KEY-----|-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[^\r\n"']*/gi, "[REDACTED_KEY]"],
  [/\b(?:sk-ant-[\w-]{12,}|sk-(?:proj-|svcacct-)?[A-Za-z0-9_-]{20,}|(?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,}|gh[posur]_[A-Za-z0-9_]{16,}|github_pat_[A-Za-z0-9_]{20,}|figd_[A-Za-z0-9_-]{12,}|A(?:KIA|SIA)[A-Z0-9]{16}|xox[baprs]-[A-Za-z0-9-]{10,}|AIza[0-9A-Za-z_-]{20,}|npm_[A-Za-z0-9]{20,}|pypi-[A-Za-z0-9_-]{20,}|eyJ[A-Za-z0-9_-]{10,}\.eyJ[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b/g, "[REDACTED]"],
  [/(?<=[a-z][a-z0-9+.-]*:\/\/)[^\s:@/"']+:[^\s@/"']+(?=@)/gi, "[REDACTED]"],
  [/(?<=\b(?:proxy-)?authorization\s*:\s*)(?:(?:basic|bearer|digest|token|apikey|aws4-hmac-sha256)\s+)?(?:"[^"]*"|'[^']*'|[^\s"',;}\]]+)/gi, "[REDACTED]"],
  [/(?<=\b(?:x-api-key|x-auth-token|x-access-token|x-figma-token|x-secret-key|api-key|private-token)\s*:\s*)(?:"[^"]*"|'[^']*'|[^\s"',;}\]]+)/gi, "[REDACTED]"],
  [/(?<=\b(?:set-)?cookie\s*:\s*)(?:"[^"]*"|'[^']*'|[^\s"']+(?:;\s*[^\s"']+)*)/gi, "[REDACTED]"],
  [/(?<=\bBearer\s+)(?!\[REDACTED)[^\s"',;}\]]+/gi, "[REDACTED]"],
  [/(?<=\bBasic\s+)(?!\[REDACTED)(?:[A-Za-z0-9+/=]{12,}|[A-Za-z0-9+/]{6,}={1,2}|(?=[^\s]*(?:[0-9+/=]|[A-Z][a-z]|[a-z][A-Z]))[A-Za-z0-9+/=]{8,}|[^\s"',;}\]]+:[^\s"',;}\]]+)/g, "[REDACTED]"],
  [/(\b(?:--(?:proxy-)?user|--oauth2-bearer|--cookie|--http-passw(?:or)?d|--proxy-password|--ftp-password|--password|--passphrase|--auth-token|--secret-string)\s*(?:=|\s)\s*)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s"',;}\]]+)/gi, "$1[REDACTED]"],
  [/(\b-u\s+)(?:"[^"\s]+:[^"]*"|'[^'\s]+:[^']*'|[^\s"',;}\]]+:[^\s"',;}\]]+)/g, "$1[REDACTED]"],
  [/(\b-b\s+)(?:"[^"\r\n]*=[^"\r\n]*"|'[^'\r\n]*=[^'\r\n]*'|[^\s"']*=[^\s"']+)/g, "$1[REDACTED]"],
  [/(\bsshpass\s+-p\s*)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\S+)/gi, "$1[REDACTED]"],
  [/(\b(?:mysql|mariadb)\b[^;\n|&]*?\s-p)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s"',;}\]]+)/gi, "$1[REDACTED]"],
  [/(\bdocker\s+login\b[^;\n|&]*?\s(?:-p|--password)\s*(?:=|\s)\s*)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|\S+)/gi, "$1[REDACTED]"],
  [/(["'](?:[a-z0-9_.-]*(?:password|passwd|passphrase|secret|token|api[-_]?key|access[-_]?key|private[-_]?key|auth(?:orization)?|cookie|session[-_]?id|credential|bearer|client[-_]?secret))["']\s*:\s*)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^,\s}\]]+)/gi, '$1"[REDACTED]"'],
  [/(?<=\b[A-Z0-9_]*(?:TOKEN|API_?KEY|ACCESS_?KEY|SECRET|PASSWORD|PASSWD|PASSPHRASE|PRIVATE_?KEY|SIGNING_?KEY|AUTHORIZATION|COOKIE|CREDENTIAL|PGPASSWORD|MYSQL_PWD|BEARER)[A-Z0-9_]*\s*[=:]\s*)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s"',;}\]]+)/gi, "[REDACTED]"],
  [/(?<=(?:^|[\s;|&])(?:[A-Z0-9_]*_)?KEY=)(?:"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'|[^\s"',;}\]]+)/g, "[REDACTED]"],
  [/(\b(?:[\w./-]*vault\.mjs)\s+(?:set|get|run|delete|export|import))\s+(?![)\]}]|and\b|to\b|with\b)[^;\n|&)]+/gi, "$1 [REDACTED_INVOCATION]"],
  [/(\b(?:op\s+(?:read|item|signin|inject)|pass\s+(?:show|insert|edit|generate)|security\s+(?:find|add)-(?:generic|internet)-password|secret-tool\s+(?:lookup|store)))\s+[^;\n|&)]+/gi, "$1 [REDACTED_INVOCATION]"],
  [/\b(?!git@(?:github|gitlab|bitbucket)\.)[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}\b/g, "[REDACTED_EMAIL]"],
  [/(?<!\w)\+\d{1,3}[\s.-](?:\(\d{1,4}\)[\s.-]?)?(?:\d[\s.-]?){7,12}\d\b/g, "[REDACTED_PHONE]"],
  [/(?<!\w)(?:\(\d{3}\)\s*\d{3}[\s.-]\d{4}|\b\d{3}[-.\s]\d{3}[-.\s]\d{4}\b)/g, "[REDACTED_PHONE]"],
  [/(?<!\d)\d{3}-\d{2}-\d{4}(?!\d)/g, "[REDACTED_ID]"],
  [/(?<![0-9A-Fa-f-])(?:\d{4}[-\s]){3}\d{3,4}(?![0-9A-Fa-f-])/g, "[REDACTED_CARD]"],
];

function redact(text, max = 400) {
  let out = String(text ?? "").replace(ANSI_ESC_SEQ, "").replace(UNSAFE_CTRL_CHARS, "");
  out = out.replace(HTTP_CLI_SEG, (seg) =>
    seg.replace(HTTP_CLI_AUTH_FLAG, (_, a, b, c) => `${a || b || c}[REDACTED]`));
  for (const [re, rep] of SENSITIVE_RULES) out = out.replace(re, rep);
  out = out.replace(/[\r\n\t]+/g, " ").replace(/ {2,}/g, " ").trim();
  return max > 0 ? out.slice(0, max) : out;
}

function hasSensitive(text) {
  const cleaned = String(text ?? "").replace(ANSI_ESC_SEQ, "").replace(UNSAFE_CTRL_CHARS, "")
    .replace(/[\r\n\t]+/g, " ").replace(/ {2,}/g, " ").trim();
  return redact(cleaned, 0) !== cleaned;
}

function ownedByCurrentUser(st) {
  return !IS_POSIX || st.uid === process.getuid();
}

function ensurePrivateDir(dir) {
  try {
    const target = resolve(dir);
    if (IS_POSIX && /^(\/|\/tmp|\/var\/tmp|\/dev\/shm)$/.test(target)) return false;
    const { root } = parse(target);
    const parts = target.slice(root.length).split(/[\\/]+/).filter(Boolean);
    if (!parts.length) return false;
    let cur = root;
    const missing = [];
    for (let i = 0; i < parts.length; i++) {
      cur = join(cur, parts[i]);
      let st = null;
      try { st = lstatSync(cur); } catch (e) { if (e?.code !== "ENOENT") return false; }
      if (!st) {
        missing.push(cur);
        for (let j = i + 1; j < parts.length; j++) { cur = join(cur, parts[j]); missing.push(cur); }
        break;
      }
      const darwinSystemLink = process.platform === "darwin" && i === 0 && /^\/(tmp|var|etc)$/.test(cur);
      if (st.isSymbolicLink() && !darwinSystemLink) return false;
      if (!darwinSystemLink && !st.isDirectory()) return false;
    }
    if (missing.length) {
      const anchor = dirname(missing[0]);
      const anchorSt = lstatSync(anchor);
      if (anchorSt.isSymbolicLink() || !anchorSt.isDirectory()) return false;
      if (IS_POSIX && (!ownedByCurrentUser(anchorSt) || (anchorSt.mode & 0o002) !== 0)) return false;
    }
    for (const seg of missing) {
      try { mkdirSync(seg, { mode: 0o700 }); } catch (e) { if (e?.code !== "EEXIST") return false; }
      const st = lstatSync(seg);
      if (st.isSymbolicLink() || !st.isDirectory() || !ownedByCurrentUser(st)) return false;
      if (IS_POSIX) {
        if ((st.mode & 0o777) !== 0o700) chmodSync(seg, 0o700);
        if ((lstatSync(seg).mode & 0o077) !== 0) return false;
      }
    }
    const st = lstatSync(target);
    if (st.isSymbolicLink() || !st.isDirectory() || !ownedByCurrentUser(st)) return false;
    if (IS_POSIX) {
      if ((st.mode & 0o777) !== 0o700) chmodSync(target, 0o700);
      const verified = lstatSync(target);
      if (verified.isSymbolicLink() || !verified.isDirectory() || !ownedByCurrentUser(verified)) return false;
      if ((verified.mode & 0o077) !== 0) return false;
    }
    return true;
  } catch {
    return false;
  }
}

function appendPrivateLog(filePath, content) {
  if (!filePath || filePath === "/dev/null" || /^nul$/i.test(filePath)) return true;
  try {
    const target = resolve(filePath);
    if (!ensurePrivateDir(dirname(target))) return false;
    let existing = null;
    try { existing = lstatSync(target); } catch (e) { if (e?.code !== "ENOENT") return false; }
    if (existing && (existing.isSymbolicLink() || !existing.isFile() || !ownedByCurrentUser(existing))) return false;
    const fd = openSync(target, constants.O_WRONLY | constants.O_CREAT | constants.O_APPEND | O_NOFOLLOW, 0o600);
    try {
      const fst = fstatSync(fd);
      if (!fst.isFile() || !ownedByCurrentUser(fst)) return false;
      if (IS_POSIX && (fst.mode & 0o777) !== 0o600) {
        fchmodSync(fd, 0o600);
        if ((fstatSync(fd).mode & 0o077) !== 0) return false;
      }
      writeFileSync(fd, content, "utf8");
      return true;
    } finally {
      closeSync(fd);
    }
  } catch {
    return false;
  }
}

function readPrivateFile(filePath) {
  try {
    const st = lstatSync(filePath);
    if (st.isSymbolicLink() || !st.isFile() || !ownedByCurrentUser(st)) return null;
    const fd = openSync(filePath, constants.O_RDONLY | O_NOFOLLOW);
    try {
      const fst = fstatSync(fd);
      if (!fst.isFile() || !ownedByCurrentUser(fst)) return null;
      return readFileSync(fd, "utf8");
    } finally {
      closeSync(fd);
    }
  } catch {
    return null;
  }
}

if (process.argv[2] === "report") report(Number(process.argv[3]) || 7);
else gate();

// One of the two copies runs: the user-level one where it is wired, the project one everywhere else.
function deferToOtherCopy(input) {
  const self = fileURLToPath(import.meta.url);
  // .claude/routing, not .claude/hooks: some repos keep .claude/hooks out of git for laptop-only hooks
  if (/[\\/]\.claude[\\/]routing[\\/][^\\/]+$/.test(self)) return userGateWired();
  const projectDir = process.env.CLAUDE_PROJECT_DIR || input.cwd;
  if (!projectDir) return false;
  const projectGate = join(projectDir, ".claude", "routing", "subagent-routing-gate.mjs");
  return existsSync(projectGate) && !readFileSync(projectGate, "utf8").includes(STEPS_ASIDE);
}

function userGateWired() {
  try {
    const dir = process.env.CLAUDE_CONFIG_DIR || join(homedir(), ".claude");
    const groups = JSON.parse(readFileSync(join(dir, "settings.json"), "utf8")).hooks?.PreToolUse || [];
    return groups.some((g) => /\bAgent\b/.test(g.matcher || "") && (g.hooks || []).some((h) => {
      const file = String(h.command || "").replaceAll("\\", "/").match(/^node "?(.+\/hooks\/subagent-routing-gate\.mjs)"?/)?.[1];
      return file && existsSync(file);
    }));
  } catch {
    return false;
  }
}

function explicitQuote(text) {
  for (const [, line] of String(text ?? "").matchAll(EXPLICIT_LINE)) {
    const quote = line.match(EXPLICIT_QUOTE)?.[1].trim() || "";
    if (/\bkhalid\b/i.test(line.replace(EXPLICIT_QUOTE, " ")) && /\p{L}{2}/u.test(quote)) return quote;
  }
  return null;
}

// Every string in a tool input, so the line is found wherever the prompt sits in it.
function strings(value) {
  if (typeof value === "string") return [value];
  return value && typeof value === "object" ? Object.values(value).flatMap(strings) : [];
}

function gate() {
  let input;
  try {
    input = JSON.parse(readFileSync(0, "utf8"));
  } catch {
    process.exit(0);
  }
  try {
    if (deferToOtherCopy(input)) process.exit(0);
    const call = input.tool_input || {};
    const quote = [...strings(call), input.tool_name === "Workflow" ? workflowSource(call) : ""].map(explicitQuote).find(Boolean);
    if (quote) allowExplicit(input, quote);
    if (input.tool_name === "RemoteTrigger") gateLane(input);
    if (input.tool_name === "Workflow") gateWorkflow(input);
    const type = call.subagent_type || "";
    const model = String(call.model || "").toLowerCase();
    const description = String(call.description || "");
    const tag = (description.match(TAG) || [])[1]?.toLowerCase() || null;
    const wantsSonnet = type === "sonnet-high" || model.includes("sonnet");

    let refusalCode = null;
    let refusal = null;
    let appendRoutingHint = true;
    if (WEB_LOOKUP_TYPE.test(type)) {
      refusalCode = "unsupported_web_lookup";
      refusal = `Native Agent subagent_type "${type}" is not allowed. Read documentation and web pages directly in this session with WebFetch or WebSearch (or preview_* when browser interaction is requested); do not spawn a subagent for a web lookup.`;
      appendRoutingHint = false;
    } else if (type === "haiku-max" || model.includes("haiku")) {
      refusalCode = "retired_model";
      refusal = "Haiku is retired and not allowed in a native Agent. Use tagged sonnet-high for Claude-native work or delegate through T3.";
    } else if (model.includes("opus")) {
      refusalCode = "opus_subagent";
      refusal = "Opus work stays in the orchestrating session, not in a subagent. " +
        "Do it here, or delegate through T3.";
    } else if (model && PINNED.has(type)) {
      refusalCode = "pinned_model_override";
      refusal = `${type} is pinned to its model; drop the model parameter and pick the agent type instead.`;
    } else if (!(type === "sonnet-high" || (type === "claude" && model === "sonnet"))) {
      refusalCode = type ? "disallowed_subagent_type" : "missing_subagent_type";
      refusal = DIRECT_LOCAL_TYPE.test(type)
        ? `Native Agent subagent_type "${type}" is not allowed. Do routine codebase lookups directly in this session with Read, Grep, or Glob; native Agent accepts only tagged sonnet-high or its claude/sonnet fallback.`
        : "Native Agent accepts only tagged sonnet-high or its claude/sonnet fallback.";
    } else if (wantsSonnet && !SONNET_REASONS.includes(tag)) {
      refusalCode = tag === "brief" ? "retired_sonnet_brief" : "invalid_sonnet_tag";
      refusal = sonnetTagRefusal(tag);
    } else if (wantsSonnet && tag === "escalation" && alreadyEscalated(input.cwd || process.cwd(), description)) {
      refusalCode = "second_escalation";
      refusal = ESCALATED_TWICE;
    }

    const fullMessage = refusal ? "Subagent routing gate: " + refusal + (appendRoutingHint ? ROUTE + FALLBACK + EXPLICIT_HELP : "") : null;

    log({
      at: new Date().toISOString(),
      session: input.session_id ? redact(input.session_id, 120) : null,
      cwd: redact(input.cwd || process.cwd(), 240),
      type: type ? redact(type, 80) : null,
      model: model ? redact(model, 80) : null,
      tag: tag ? redact(tag, 40) : null,
      ...(refusal ? {
        descriptionLength: description.length,
        hadSensitiveInput: hasSensitive(description),
        refusalCode,
        refusalReason: redact(fullMessage, 400),
      } : {
        description: redact(description, 200),
      }),
      refused: Boolean(refusal),
    });

    if (fullMessage) {
      process.stderr.write(redact(fullMessage, 800) + "\n");
      process.exit(2);
    }
  } catch {
    // fall through: allow
  }
  process.exit(0);
}

// Khalid named the model or the agent type (r52): record the quote and let it run.
function allowExplicit(input, quote) {
  const call = input.tool_input || {};
  const lane = call.body?.job_config?.ccr?.session_context?.model;
  log({
    at: new Date().toISOString(),
    session: input.session_id ? redact(input.session_id, 120) : null,
    cwd: redact(input.cwd || process.cwd(), 240),
    type: input.tool_name === "Workflow" ? "workflow" : input.tool_name === "RemoteTrigger" ? "cloud-lane" : redact(call.subagent_type || "", 80) || null,
    model: redact(String(call.model || lane || "").toLowerCase(), 80) || null,
    description: redact(call.description || call.body?.name || "", 200),
    explicit: redact(quote, 200),
    refused: false,
  });
  process.exit(0);
}

// A cloud lane's session model, set when the coordinator creates or re-arms a routine.
function gateLane(input) {
  const call = input.tool_input || {};
  const body = call.body || {};
  const model = String(body.job_config?.ccr?.session_context?.model || "").toLowerCase();
  if (!["create", "update"].includes(call.action)) process.exit(0);
  const name = String(body.name || "");
  const tag = (name.match(/\[sonnet:\s*([a-z-]+)\s*\]/i) || [])[1]?.toLowerCase() || null;

  let refusalCode = null;
  let refusal = null;
  if (model !== "claude-sonnet-5-6" || body.job_config?.ccr?.session_context?.effort !== "high") {
    refusalCode = "invalid_cloud_lane_model";
    refusal = "Cloud routines require model claude-sonnet-5-6 and effort high." + EXPLICIT_HELP;
  }

  log({
    at: new Date().toISOString(),
    session: input.session_id ? redact(input.session_id, 120) : null,
    cwd: redact(input.cwd || process.cwd(), 240),
    type: "cloud-lane",
    model: model ? redact(model, 80) : "",
    tag: tag ? redact(tag, 40) : null,
    ...(refusal ? {
      descriptionLength: name.length,
      hadSensitiveInput: hasSensitive(name),
      refusalCode,
      refusalReason: redact("Subagent routing gate: " + refusal, 400),
    } : {
      description: redact(name, 200),
    }),
    refused: Boolean(refusal),
  });
  if (refusal) {
    process.stderr.write(redact("Subagent routing gate: " + refusal, 800) + "\n");
    process.exit(2);
  }
  process.exit(0);
}

// The Workflow tool sends `script`, or `scriptPath`, which wins over it. A saved workflow called by
// `name` alone is not read here.
function workflowSource(call) {
  if (call.scriptPath) {
    try { return readFileSync(call.scriptPath, "utf8"); } catch { return ""; }
  }
  return String(call.script || call.code || call.source || "");
}

// The index of the character that closes the string opening at `i`, following template nesting.
// Returns source.length when nothing closes it.
function stringEnd(source, i) {
  const quote = source[i];
  for (i++; i < source.length; i++) {
    if (source[i] === "\\") i++;
    else if (source[i] === quote) return i;
    else if (quote === "`" && source[i] === "$" && source[i + 1] === "{") {
      let depth = 1;
      for (i += 2; i < source.length; i++) {
        if (/["'`]/.test(source[i])) i = stringEnd(source, i);
        else if (source[i] === "{") depth++;
        else if (source[i] === "}" && --depth === 0) break;
      }
    }
  }
  return source.length;
}

// The arguments of every agent() call, with comments dropped and string contents emptied, so a
// prompt holding brackets, quotes or the word "model:" cannot change the result. Only the literal
// after `model:` or `effort:` is kept. A script that calls agent() and cannot be read to its end
// yields one empty call, which the caller refuses.
function agentCalls(source) {
  let code = "", unread = false;
  for (let i = 0; i < source.length; i++) {
    const c = source[i];
    if (c === "/" && source[i + 1] === "/") {
      while (i < source.length && source[i] !== "\n") i++;
      code += "\n";
    } else if (c === "/" && source[i + 1] === "*") {
      const end = source.indexOf("*/", i + 2);
      i = end < 0 ? source.length : end + 1;
    } else if (c === "/" && /(?:^|[(,=:[!&|?{};>]|\breturn)\s*$/.test(code)) {
      const regex = source.slice(i).match(/^\/(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n[])+\//);
      if (regex) i += regex[0].length - 1;
      code += "/";
    } else if (c === '"' || c === "'" || c === "`") {
      const end = stringEnd(source, i);
      if (end === source.length) unread = true;
      code += /\b(?:model|effort)\s*:\s*$/.test(code) ? source.slice(i, end + 1) : c + c;
      i = end;
    } else code += c;
  }
  if (unread && /\bagent\s*\(/.test(source)) return [""];
  return [...code.matchAll(/\bagent\s*\(/g)].map((match) => {
    const start = match.index + match[0].length;
    let depth = 1, end = start;
    for (; end < code.length && depth; end++) depth += code[end] === "(" ? 1 : code[end] === ")" ? -1 : 0;
    return code.slice(start, end - 1);
  });
}

// Workflow is code: require literal pins on every agent() call, never inherited
// or computed model settings. Non-agent workflows need no model selection.
function gateWorkflow(input) {
  const call = input.tool_input || {};
  const agents = agentCalls(workflowSource(call));
  const refused = agents.some((args) =>
    !/\bmodel\s*:\s*["']claude-sonnet-5-6["']/.test(args) ||
    !/\beffort\s*:\s*["']high["']/.test(args) ||
    (args.match(/\bmodel\s*:/g) || []).length !== 1 ||
    (args.match(/\beffort\s*:/g) || []).length !== 1);
  const message = "Subagent routing gate: Workflow agent() requires literal model claude-sonnet-5-6 and effort high." + ROUTE + EXPLICIT_HELP;
  log({
    at: new Date().toISOString(), cwd: redact(input.cwd || process.cwd(), 240),
    type: "workflow", model: null, description: "Workflow", refused,
    ...(refused ? { refusalCode: "invalid_workflow_agent_pin", refusalReason: redact(message, 400) } : {}),
  });
  if (refused) {
    process.stderr.write(redact(message, 800) + "\n");
    process.exit(2);
  }
  process.exit(0);
}

function sonnetTagRefusal(tag) {
  if (tag === "brief") {
    return "Briefs are written by the orchestrating session, which already holds the context; " +
      "a subagent has to re-read all of it first ([sonnet: brief] was retired on 2026-10-26). " +
      "Write the brief here, then dispatch it.";
  }
  return "A native Sonnet child is for Claude-native work or when T3 has no route. Start the description with " +
    `[sonnet: <reason>], reason one of: ${SONNET_REASONS.join(", ")}. ` +
    "Use [sonnet: escalation] after a High worker failed.";
}

/** "HealsFit · lane 1.9 r5 [sonnet: escalation]" and "... lane 1.9 r4 ..." are the same task. */
function taskKey(text) {
  return String(text)
    .replace(/\[sonnet:[^\]]*\]/gi, " ")
    .replace(/\b(r|round|attempt|retry|try|fix)\s*-?\s*\d+\b/gi, " ")
    .replace(/[^\p{L}\p{N}.]+/gu, " ")
    .trim()
    .toLowerCase();
}

function alreadyEscalated(cwd, description) {
  const raw = readPrivateFile(LEDGER);
  if (raw === null) return false;
  const key = taskKey(description);
  if (!key) return false;
  const since = Date.now() - ESCALATION_WINDOW_DAYS * 86400000;
  const project = redact(cwd, 240).toLowerCase();
  return raw.split("\n").some((line) => {
    try {
      const r = JSON.parse(line);
      return !r.refused && r.tag === "escalation" && Date.parse(r.at) >= since &&
        String(r.cwd).toLowerCase() === project && taskKey(r.description) === key;
    } catch {
      return false;
    }
  });
}

function log(entry) {
  appendPrivateLog(LEDGER, JSON.stringify(entry) + "\n");
}

function report(days) {
  const raw = readPrivateFile(LEDGER);
  if (raw === null) {
    console.log(`No ledger yet at ${LEDGER}`);
    return;
  }
  const since = Date.now() - days * 86400000;
  const rows = raw.split("\n").filter(Boolean)
    .map((l) => { try { return JSON.parse(l); } catch { return null; } })
    .filter((r) => r && Date.parse(r.at) >= since);
  const allowed = rows.filter((r) => !r.refused);
  const refusedRows = rows.filter((r) => r.refused);
  const tier = (r) => {
    const prefix = r.type === "cloud-lane" ? "cloud lane: " : "";
    if (r.type === "sonnet-high" || (r.model || "").includes("sonnet")) return prefix + "sonnet";
    if (r.type === "haiku-max" || (r.model || "").includes("haiku")) return prefix + "haiku";
    return redact(r.type || "unknown", 40);
  };
  const counts = {};
  for (const r of allowed) counts[tier(r)] = (counts[tier(r)] || 0) + 1;
  console.log(`Last ${days} days: ${allowed.length} dispatches, ${refusedRows.length} refused`);
  for (const [k, v] of Object.entries(counts).sort((a, b) => b[1] - a[1])) {
    console.log(`  ${redact(k, 40).padEnd(16)} ${String(v).padStart(4)}  ${Math.round((100 * v) / allowed.length)}%`);
  }
  if (refusedRows.length) {
    const refCounts = {};
    for (const r of refusedRows) {
      const code = redact(r.refusalCode || "unspecified", 80) || "unspecified";
      refCounts[code] = (refCounts[code] || 0) + 1;
    }
    console.log("Refusal codes:");
    for (const [k, v] of Object.entries(refCounts).sort((a, b) => b[1] - a[1])) {
      console.log(`  ${k.padEnd(28)} ${String(v).padStart(4)}`);
    }
  }
  const explicit = allowed.filter((r) => r.explicit);
  if (explicit.length) {
    console.log(`On Khalid's explicit request: ${explicit.length}`);
    for (const r of explicit) {
      console.log(`  ${redact(String(r.at || "").slice(0, 10), 16)}  ${redact(`${r.type || "no type"} ${r.model || ""}`, 80)}  "${redact(r.explicit, 160)}"`);
    }
  }
  const reasons = {};
  for (const r of allowed.filter((r) => r.tag)) {
    const t = redact(r.tag, 40);
    reasons[t] = (reasons[t] || 0) + 1;
  }
  if (Object.keys(reasons).length) console.log("Sonnet reasons:", reasons);
  const escalations = allowed.filter((r) => r.tag === "escalation");
  if (escalations.length) {
    console.log("\nEscalations:");
    for (const r of escalations) console.log(`  ${redact(String(r.at || "").slice(0, 10), 16)}  ${redact(r.description || "", 200)}`);
  }
}
