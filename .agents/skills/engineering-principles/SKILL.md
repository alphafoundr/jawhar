---
name: engineering-principles
description: Seven engineering rules with a test for each, chosen from what went wrong in this work. Read when planning or reviewing code, after a second failed fix, when writing or keeping a test, when parallel agents share a file, lock or database, when writing a script that can be re-run, and when adding a guard, a wrapper or a second boolean.
---

# Engineering principles

Adapted from seven of pstack's principle skills. Each has a trigger and a test. Name the principle you applied and the choice it changed.

## Attack the premise

**When:** two fixes that share one assumption have failed the same check.
Write the assumption down in one sentence. Find an observation that would come out differently if it were false, and make it before writing a third fix. Look at how the failures are distributed, not only how large they are.

## Test behaviour, not implementation

**When:** you write, change or keep a test.
A test claims something the code's users can observe: a return value, an error they branch on, state they can read back, what an outside system receives. Judge each test against two imagined edits. Break the behaviour: if the test still passes, it proves nothing. Change the internals and keep every result: if the test fails, it is pinned to the implementation. Keep a test that catches the first and survives the second. A test that pins a count of files, frames or entries, or a list every lane must edit, fails the second edit.

## Separate before serializing shared state

**When:** concurrent agents might write the same file, branch, key, lock or database.
First ask whether they need one shared object or are publishing independent facts. Default to one file, key, branch or state directory per agent and merge where the state is read. Only when one shared target is a real invariant, serialize by structure: a lock file, a single writer, sequential phases. An instruction in a brief is not concurrency control.

## Make operations idempotent

**When:** you write a command, a lifecycle step or a loop that can crash, be retried or be re-run.
Derive each step from the state that exists, not from what the last run meant to do. Anything a run leaves behind (a lock, a marker file, a half-written record) must be recognisable as stale by the next run, for example by carrying its process id and start time. Write to a temporary path and rename.
**Test:** what happens if this runs twice, or the last run died at any point?

## Migrate callers, then delete

**When:** a new internal API replaces an old one and nobody outside the team depends on the old one. Until real users are on the product, that is every internal API.
Migrate the callers and delete the old path in the same batch. Do not keep a compatibility layer or preserve the old path's exact errors unless a named consumer needs them. Update tests to the new contract and delete tests that only protect the old internals.

## Subtract before you add

**When:** sequencing an addition, a refactor or a rewrite.
Remove dead code and redundant checks first, then build on the simpler base. Design for observed use. No validator, guard or security step beyond what the spec asks for at this phase.

## Model the domain

**When:** stateful logic grows an if/else chain, or a second boolean must stay in sync with the first.
Put the domain in a data structure: a state machine for a lifecycle, a discriminated union for variants, a registry in place of branching spread over files. The right structure makes the invalid state impossible to write. Keep plain code when the shape is clear, local and unlikely to grow.
