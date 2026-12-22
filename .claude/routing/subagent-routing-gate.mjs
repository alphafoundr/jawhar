#!/usr/bin/env node
// Subagent routing gate — Claude Code PreToolUse hook on the Agent tool.
//
// Why this exists: on 2026-10-25 a HealsFit census found 121 subagent dispatches
// split 76% Sonnet, 21% Opus (through general-purpose) and 2.5% Haiku. The
// historical policy favored cheaper workers. The 2026-11-01 policy instead
// delegates to Sol through T3; native Claude children are tagged Sonnet only.
//
// Policy: Sol first; native children use tagged Sonnet only.
//   - an explicit subagent_type is required; general-purpose is refused
//   - sonnet-high, or the claude/sonnet fallback, needs a "[sonnet: <reason>]" tag
//     at the start of the description, reason one of SONNET_REASONS
//   - pinned agents take no model override; Opus work stays in the session
//   - one escalation per task: a second [sonnet: escalation] for a task already
//     escalated (same project, same description once round markers and tags are
//     stripped) is refused; the task comes back to the orchestrating session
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
//     its .claude/settings.json (scripts/install-routing-kit.mjs does both). When a
//     project copy exists, the user-level copy defers to it so nothing runs twice.
//
// Contract: stdin is the hook JSON (.tool_name, .tool_input).
//   allow  -> exit 0, silent
//   block  -> exit 2, reason on stderr (Claude Code feeds it back to the model)
// Any error inside the gate allows the call: a broken gate must not stop work.
//
// Ledger: one JSON line per dispatch in ~/.claude/logs/subagent-dispatch.jsonl.
// `node subagent-routing-gate.mjs report [days]` prints the split and every
// Sonnet escalation.

import { readFileSync, appendFileSync, mkdirSync, existsSync } from "node:fs";
import { homedir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const LOG_DIR = join(homedir(), ".claude", "logs");
const LEDGER = join(LOG_DIR, "subagent-dispatch.jsonl");
const SONNET_REASONS = ["debug", "approach", "visual", "review", "escalation"];
const ESCALATION_WINDOW_DAYS = 14;
const ESCALATED_TWICE = "This task was already escalated to Sonnet once. A second Sonnet attempt is not the fix: " +
  "bring it back to the orchestrating session, find out why it failed, then re-dispatch sol-medium " +
  "with the cause and the decision written into the brief.";
const PINNED = new Set(["sonnet-high"]);
const TAG = /^\s*\[sonnet:\s*([a-z-]+)\s*\]/i;
// Agent types load when a session starts. A cloud session starts on the repo's default
// branch and checks out its lane branch afterwards, so .claude/agents may be missing
// while this gate (re-read from settings) still runs. The built-in "claude" type with a
// model alias gives the same routing.
const SOL = " Use T3 delegate_task route sol-medium (default) or sol-high for complex work.";
const FALLBACK = " If sonnet-high is unavailable, use subagent_type \"claude\" with model \"sonnet\" plus the same tag.";

if (process.argv[2] === "report") report(Number(process.argv[3]) || 7);
else gate();

function deferToProjectCopy(input) {
  const projectDir = process.env.CLAUDE_PROJECT_DIR || input.cwd;
  if (!projectDir) return false;
  // .claude/routing, not .claude/hooks: some repos keep .claude/hooks out of git for laptop-only hooks
  const projectGate = join(projectDir, ".claude", "routing", "subagent-routing-gate.mjs");
  const self = fileURLToPath(import.meta.url);
  return existsSync(projectGate) && resolve(projectGate).toLowerCase() !== resolve(self).toLowerCase();
}

function gate() {
  let input;
  try {
    input = JSON.parse(readFileSync(0, "utf8"));
  } catch {
    process.exit(0);
  }
  try {
    if (deferToProjectCopy(input)) process.exit(0);
    if (input.tool_name === "RemoteTrigger") gateLane(input);
    if (input.tool_name === "Workflow") gateWorkflow(input);
    const call = input.tool_input || {};
    const type = call.subagent_type || "";
    const model = String(call.model || "").toLowerCase();
    const description = String(call.description || "");
    const tag = (description.match(TAG) || [])[1]?.toLowerCase() || null;
    const wantsSonnet = type === "sonnet-high" || model.includes("sonnet");

    let refusal = null;
    if (!(type === "sonnet-high" || (type === "claude" && model === "sonnet"))) {
      refusal = "Native Agent accepts only tagged sonnet-high or its claude/sonnet fallback.";
    } else if (model && PINNED.has(type)) {
      refusal = `${type} is pinned to its model; drop the model parameter and pick the agent type instead.`;
    } else if (model.includes("opus")) {
      refusal = "Opus work stays in the orchestrating session, not in a subagent. " +
        "Do it here, or delegate through T3.";
    } else if (wantsSonnet && !SONNET_REASONS.includes(tag)) {
      refusal = sonnetTagRefusal(tag);
    } else if (wantsSonnet && tag === "escalation" && alreadyEscalated(input.cwd || process.cwd(), description)) {
      refusal = ESCALATED_TWICE;
    }

    log({
      at: new Date().toISOString(),
      session: input.session_id || null,
      cwd: input.cwd || process.cwd(),
      type: type || null,
      model: model || null,
      tag,
      description,
      refused: Boolean(refusal),
    });

    if (refusal) {
      process.stderr.write("Subagent routing gate: " + refusal + SOL + FALLBACK + "\n");
      process.exit(2);
    }
  } catch {
    // fall through: allow
  }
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

  let refusal = null;
  if (model !== "claude-sonnet-5-6" || body.job_config?.ccr?.session_context?.effort !== "high") {
    refusal = "Cloud routines require model claude-sonnet-5-6 and effort high.";
  }

  log({
    at: new Date().toISOString(),
    session: input.session_id || null,
    cwd: input.cwd || process.cwd(),
    type: "cloud-lane",
    model,
    tag,
    description: name,
    refused: Boolean(refusal),
  });
  if (refusal) {
    process.stderr.write("Subagent routing gate: " + refusal + "\n");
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
  log({ at: new Date().toISOString(), cwd: input.cwd || process.cwd(),
    type: "workflow", model: null, description: "Workflow", refused });
  if (refused) {
    process.stderr.write("Subagent routing gate: Workflow agent() requires literal model claude-sonnet-5-6 and effort high." + SOL + "\n");
    process.exit(2);
  }
  process.exit(0);
}

function sonnetTagRefusal(tag) {
  if (tag === "brief") {
    return "Briefs are written by the orchestrating session, which already holds the context; " +
      "a subagent has to re-read all of it first ([sonnet: brief] was retired on 2026-10-26). " +
      "Write the brief here, then dispatch sol-medium with it.";
  }
  return "Sonnet is for Claude-native work or when Codex is unavailable. Start the description with " +
    `[sonnet: <reason>], reason one of: ${SONNET_REASONS.join(", ")}. ` +
    "If none fits, dispatch sol-medium, sharpening the brief if it is vague. " +
    "Use [sonnet: escalation] after sol-high failed or when Codex is unavailable.";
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
  if (!existsSync(LEDGER)) return false;
  const key = taskKey(description);
  if (!key) return false;
  const since = Date.now() - ESCALATION_WINDOW_DAYS * 86400000;
  const project = String(cwd).toLowerCase();
  return readFileSync(LEDGER, "utf8").split("\n").some((line) => {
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
  try {
    mkdirSync(LOG_DIR, { recursive: true });
    appendFileSync(LEDGER, JSON.stringify(entry) + "\n");
  } catch {
    // the ledger is best effort
  }
}

function report(days) {
  if (!existsSync(LEDGER)) {
    console.log(`No ledger yet at ${LEDGER}`);
    return;
  }
  const since = Date.now() - days * 86400000;
  const rows = readFileSync(LEDGER, "utf8").split("\n").filter(Boolean)
    .map((l) => { try { return JSON.parse(l); } catch { return null; } })
    .filter((r) => r && Date.parse(r.at) >= since);
  const allowed = rows.filter((r) => !r.refused);
  const tier = (r) => {
    const prefix = r.type === "cloud-lane" ? "cloud lane: " : "";
    if (r.type === "sonnet-high" || (r.model || "").includes("sonnet")) return prefix + "sonnet";
    if (r.type === "haiku-max" || (r.model || "").includes("haiku")) return prefix + "haiku";
    return r.type;
  };
  const counts = {};
  for (const r of allowed) counts[tier(r)] = (counts[tier(r)] || 0) + 1;
  console.log(`Last ${days} days: ${allowed.length} dispatches, ${rows.length - allowed.length} refused`);
  for (const [k, v] of Object.entries(counts).sort((a, b) => b[1] - a[1])) {
    console.log(`  ${k.padEnd(16)} ${String(v).padStart(4)}  ${Math.round((100 * v) / allowed.length)}%`);
  }
  const reasons = {};
  for (const r of allowed.filter((r) => r.tag)) reasons[r.tag] = (reasons[r.tag] || 0) + 1;
  if (Object.keys(reasons).length) console.log("Sonnet reasons:", reasons);
  const escalations = allowed.filter((r) => r.tag === "escalation");
  if (escalations.length) {
    console.log("\nEscalations:");
    for (const r of escalations) console.log(`  ${r.at.slice(0, 10)}  ${r.description}`);
  }
}
