#!/usr/bin/env node
// Usage capture — numbers-only usage records from Claude Code transcripts.
//
// Why this exists: on 2026-10-26 a usage audit read only the laptop's transcripts, so every cloud
// lane (117 dispatches in two days) was invisible although it draws on the same plan. Cloud machines
// are thrown away after the run, so their transcripts must leave the machine before it goes.
//
// Two uses:
//   1. Stop hook in a cloud session (wired by scripts/install-routing-kit.mjs, copied to
//      .claude/routing/). It extracts this session's records and pushes them as usage.jsonl on the
//      branch usage/<session-id>, built with git plumbing: the working tree, the index and the lane
//      branch are never touched. Off the cloud it does nothing. It always exits 0: a Stop hook that
//      exits 2 would keep the session from stopping.
//   2. A module: scripts/usage-report.mjs imports extractFiles() to read the laptop's transcripts
//      with the same code, so laptop and cloud records are directly comparable.
//
// A record holds timestamps, model ids, token counts, tool names (shell commands reduced to a
// test/build/other bucket), output sizes in characters, and the subagent type and routing tag.
// Never prompts, commands, paths, file contents or tool output.

import { readFileSync, existsSync, readdirSync, writeFileSync, mkdtempSync, rmSync } from "node:fs";
import { join, dirname, basename, resolve } from "node:path";
import { tmpdir } from "node:os";
import { execFileSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const TEST_BUILD = /\b(test|tests|pytest|vitest|jest|playwright|build|tsc|lint|eslint|gradle|gradlew|cargo|maven|mvn|webpack|vite|next|tail|logs?)\b/i;
const TAG = /\[sonnet:\s*([a-z-]+)\s*\]/i;

export function toolBucket(name, input) {
  const inp = input && typeof input === "object" ? input : {};
  if (name === "Read") return "limit" in inp || "offset" in inp || "pages" in inp ? "Read (partial)" : "Read (whole file)";
  if (name === "Bash" || name === "PowerShell") return TEST_BUILD.test(String(inp.command || "")) ? "Shell: test/build/log" : "Shell: other";
  if (name === "Agent" || name === "Task" || name === "SendMessage") return "Subagent result";
  if (name?.startsWith("mcp__")) return "MCP: " + name.split("__")[1];
  return name || "?";
}

const chars = (c) => typeof c === "string" ? c.length
  : Array.isArray(c) ? c.reduce((n, x) => n + (typeof x?.text === "string" ? x.text.length : 0), 0) : 0;

/**
 * One transcript file -> records. `meta` is the subagent's .meta.json when there is one.
 * Streamed copies of one API message (same id) are collapsed into one request.
 */
export function extractFile(path, { since = 0, source = "laptop", project = "" } = {}) {
  const sub = /[\\/]subagents[\\/]/.test(path);
  let meta = {};
  const metaPath = path.replace(/\.jsonl$/, ".meta.json");
  if (sub && existsSync(metaPath)) {
    try { meta = JSON.parse(readFileSync(metaPath, "utf8")); } catch { /* no meta */ }
  }
  const agentType = sub ? meta.agentType || "?" : null;
  const tag = sub ? (String(meta.description || "").match(TAG) || [])[1]?.toLowerCase() || null : null;
  const thread = sub ? basename(path, ".jsonl") : "main";

  const out = [];
  const byMessage = new Map();
  let cost = null;
  for (const line of readFileSync(path, "utf8").split("\n")) {
    if (!line.startsWith("{")) continue;
    if (!line.includes('"assistant"') && !line.includes('"user"') && !line.includes('"cost-state"')) continue;
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (o.type === "cost-state") {
      if (!cost || (o.totalCostUSD || 0) > (cost.totalCostUSD || 0)) cost = o;
      continue;
    }
    const t = Date.parse(o.timestamp || "");
    if (!t || t < since) continue;
    const m = o.message && typeof o.message === "object" ? o.message : {};
    const session = o.sessionId || null;
    if (o.type === "assistant" && m.usage && typeof m.usage === "object") {
      const tools = (Array.isArray(m.content) ? m.content : []).filter((b) => b?.type === "tool_use")
        .map((b) => [b.id, toolBucket(b.name, b.input)]);
      const id = m.id || o.requestId || o.uuid;
      const seen = byMessage.get(id);
      if (seen) { seen.tools.push(...tools); continue; }
      const u = m.usage;
      const rec = {
        k: "req", source, project, session, thread, sub, agentType, tag, t, model: m.model || "?",
        in: u.input_tokens || 0, cw: u.cache_creation_input_tokens || 0, cr: u.cache_read_input_tokens || 0,
        out: u.output_tokens || 0, tools,
      };
      byMessage.set(id, rec);
      out.push(rec);
    } else if (o.type === "user" && Array.isArray(m.content)) {
      for (const b of m.content) {
        if (b?.type === "tool_result") out.push({ k: "res", source, project, session, thread, t, tool: b.tool_use_id, chars: chars(b.content) });
      }
    }
  }
  if (cost?.modelUsage) {
    const models = {};
    for (const [model, u] of Object.entries(cost.modelUsage)) {
      models[model] = Object.fromEntries(Object.entries(u).filter(([, v]) => typeof v === "number"));
    }
    out.push({ k: "cost", source, project, session: cost.sessionId || null, models });
  }
  return out;
}

export function extractFiles(paths, opts) {
  return paths.flatMap((p) => { try { return extractFile(p, opts); } catch { return []; } });
}

/** The main transcript and every subagent transcript of one session. */
export function sessionFiles(transcriptPath) {
  const files = [transcriptPath];
  const subDir = join(dirname(transcriptPath), basename(transcriptPath, ".jsonl"), "subagents");
  if (existsSync(subDir)) {
    for (const f of readdirSync(subDir)) if (f.endsWith(".jsonl")) files.push(join(subDir, f));
  }
  return files;
}

const isCloud = () => process.env.CLAUDE_CODE_REMOTE === "true" || process.env.USAGE_CAPTURE === "1" || existsSync("/root/.ccr");

/** Write records as usage.jsonl on usage/<session> without touching the working tree. */
export function pushRecords(repoDir, session, records, remote = "origin") {
  const scratch = mkdtempSync(join(tmpdir(), "usage-"));
  try {
    const file = join(scratch, "usage.jsonl");
    writeFileSync(file, records.map((r) => JSON.stringify(r)).join("\n") + "\n");
    const git = (args, input) => execFileSync("git", ["-C", repoDir, ...args], {
      input, encoding: "utf8", stdio: ["pipe", "pipe", "pipe"],
      env: { ...process.env, GIT_AUTHOR_NAME: "usage-capture", GIT_AUTHOR_EMAIL: "usage-capture@localhost",
        GIT_COMMITTER_NAME: "usage-capture", GIT_COMMITTER_EMAIL: "usage-capture@localhost" },
    }).trim();
    const blob = git(["hash-object", "-w", file]);
    const tree = git(["mktree"], `100644 blob ${blob}\tusage.jsonl\n`);
    const commit = git(["commit-tree", tree, "-m", `usage ${session}`]);
    git(["push", "--force", "--quiet", remote, `${commit}:refs/heads/usage/${session}`]);
    return commit;
  } finally {
    rmSync(scratch, { recursive: true, force: true });
  }
}

function hook() {
  try {
    if (!isCloud()) return;
    const input = JSON.parse(readFileSync(0, "utf8"));
    const session = String(input.session_id || "").replace(/[^\w-]/g, "");
    if (!session || !input.transcript_path || !existsSync(input.transcript_path)) return;
    const repo = process.env.CLAUDE_PROJECT_DIR || input.cwd;
    const project = basename(repo);
    const records = extractFiles(sessionFiles(input.transcript_path), { source: "cloud", project });
    if (!records.length) return;
    pushRecords(repo, session, records);
  } catch (e) {
    process.stderr.write(`usage-capture: ${String(e?.message || e).split("\n")[0]}\n`);
  }
}

if (process.argv[1] && fileURLToPath(import.meta.url).toLowerCase() === resolve(process.argv[1]).toLowerCase()) {
  hook();
  process.exit(0);
}
