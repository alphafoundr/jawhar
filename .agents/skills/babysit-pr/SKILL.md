---
name: babysit-pr
description: Monitor a pull request through review and CI. Use when the user asks to monitor, watch, or babysit a PR.
---

# Babysit PR

## Waiting

Never write your own polling or `sleep` loop. Use one watcher per PR, never
both:

- **In T3 Code.** Handle current checks and comments first, then call
  `watch_pull_request` and end your turn. Only the thread that owns the PR
  watches it; a delegated child never does. Call `unwatch_pull_request` before
  handing off, blocking, or asking the user a question.
- **Outside T3 Code.** Run `scripts/pr-wait <pr> [--repo owner/name] [--until ready|green|any-change]`
  from this skill's directory, by absolute path (exit 0 = ready/merged,
  1 = needs action, 2 = bad input). In Claude Code run it under the Monitor
  tool. Restart it after each push or exit 1; if it says another pid watches
  the PR, do not start a second one.

If a wake needs no action, end your turn silently (never post "still waiting").
If watching fails on GitHub rate limits, check
`gh api rate_limit --jq .resources.graphql` and use REST endpoints
(`gh api repos/<owner>/<repo>/pulls/<n>` and `.../commits/<sha>/check-runs`)
when GraphQL is low.

## Reviews and CI

- Act only on checks and comments newer than the latest push. Verify every bot
  finding against the code before changing anything, and separate real breaks
  from CI flakes.
- CI runs on Boat and bills per run. CI confirms a fix; it never finds one:
  read `gh run view <id> --log-failed`, reproduce the failing command locally,
  fix it, then push. Never re-run a failed job unchanged.
- Read `.macroscope/check-run-agents/*.md` if present before replying to
  Macroscope findings.
- CodeRabbit is advisory: fix real bugs it catches, but never wait for it or
  hold a merge on it.
- Dismiss false positives or low-value asks with a written reason and resolve
  the thread (`leaving-pr-comments`, plain unslop prose).
- Keep the PR small: prove each fix, keep a permanent test only if it clears
  the repo's Keep Bar, and record the rest as `Tests kept: none` in the PR
  Verification. Prefer deleting or narrowing code. If review fixes start
  growing the PR meaningfully, stop immediately and check with the user.

## Base branch and merge

- Run `git fetch` and check `main` before calling the PR ready or merging
  (`watch_pull_request` alerts on conflicts, not `BEHIND`). Rebase if `BEHIND`,
  `DIRTY`, or if new base commits touch this PR's files.
- If another PR makes this one obsolete, unwatch, report it, and ask before
  closing unless closure was authorized.
- Merge only if explicitly requested or the project's rules allow it;
  otherwise unwatch and report that the PR is ready.
