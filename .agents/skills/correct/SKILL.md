---
name: correct
description: Find the mistakes agents keep repeating in this repo and make each one impossible. Architecture first, then types, then a lint or hook whose error names the fix, then a test, and written rules last. Prove each check fails on a real past mistake. Use when Khalid says "correct", asks how to stop a repeat, or corrects the same thing a second time.
---

# Correct

The operator keeps correcting agents in this repo for the same mistakes. Change the repo so the next agent can't make them.

Assume every contributor is an agent that sees only the files it opened, copies the nearest example, and takes the shortest path that compiles. Design the repo so a change that looks right from one file is right for the whole repo.

## Find the mistake classes

First, read recent commits, reverts, review comments, agent instruction files, the saved memory notes, the owner's corrections in the chat record, and comments that explain workarounds. Group the mistakes into classes. A class counts once it has happened twice. `failure-audit` counts corrections, guard blocks, approval stops and whole suites run on the host per model and week; run it before and after a fix to see whether the class stopped.

## Fix each class at the highest level that works

1. **Eliminate it with architecture.** Give each piece of state one owner and each task one supported way. Hide internals so the wrong import fails. Replace hand-synced lists with one source of truth. Delete old ways and dead code an agent would copy.
2. **Enforce it with types so the bad state can't be written.** If bad code still compiles, add a lint or CI check whose error names the file, type, or function to use instead. If the pattern is already common, fail only when a change adds more.
3. **Test the behavior.** Fix or delete any test that still passes when the behavior it checks breaks, or that fails when only the internals change.
4. **Write docs or agent rules last, only for judgment calls.** Nothing fails when an agent skips them.

## Fix and prove

Then fix the most frequent classes now, one commit each. Prove each new check fails on a real past mistake. Run the same command locally and in CI. Exceptions go on the offending line with a reason, an expiry date, and a human's approval.

A check blocks the mistake and tells the agent the right way. It never stops work to wait for a person's approval (Khalid, 2026-11-24). If the only enforcement you can find is an approval prompt, keep the rule as text and say so.

## Keep the rule table

Last, keep a table in the agent instruction file (`AGENTS.md`) that pairs each rule with what enforces it. A rule that holds in every project belongs to the library: the text in `rules/parts`, the enforcement in `hooks/`, and both reach other machines only through the installer. When the operator corrects you, fix the mistake and add the rule. If the rule was already there and nothing enforces it, that's a repeat, so fix it at the highest level in the same change. Drop a rule once its mistake can't happen.

**Reply:** each class with its evidence, the level you picked, and why a higher level didn't work.
