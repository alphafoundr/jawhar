---
name: auditing-at-scale
description: How to audit token authenticity across a large codebase with parallel agents without producing an unusable pile of unverified claims.
---

# Auditing token authenticity at scale

> Part of the [design-system-completeness skill](../SKILL.md). Load when the audit surface is too
> large for one pass — many files, many agents, a report someone downstream has to act on. Pairs
> with the completeness taxonomy in `SKILL.md`, which tells you *what* to look for; this file is
> about *how* to run that search at scale and trust the result.

A completeness or authenticity sweep at file-by-file scale is a reading exercise. At repo scale it
becomes a dispatch problem: many agents, each fast and confident, each capable of being wrong in a
way that looks identical to being right. The method below is what separates a report you can act on
from a pile of claims. Worked example throughout, and the numbers are from one real run over 338
source files: **18 agents across two workflows, 3.64M tokens, 5 transient network failures, 795 raw
findings, 791 mechanically verified, 408 truncated-and-reported.** The two workflows are not an
accident of planning — see step 6 on why the retry is deliberately a separate run.

## 1. Establish the mechanical baseline first

Before dispatching a single agent, run the checks a script settles better than a model. Models are
good at judgment (is this raw hex a violation or a legitimate one-off?) and bad at exhaustive
counting (did I check all 338 files?). Do the counting first so agents spend their judgment budget
where it belongs.

**Declared vs. referenced.** Diff the token names declared in the source of truth against the names
actually interpolated in generated output.

```bash
# declared cssVars in tokens.json
grep -oE '"cssVar":\s*"--[a-zA-Z0-9-]+"' tokens/tokens.json | sort -u > /tmp/declared.txt
# referenced var(--x) across the app (excludes tokens.generated.css itself)
grep -rohE 'var\(--[a-zA-Z0-9-]+' src --include='*.css' --include='*.jsx' \
  | sed 's/var(//' | sort -u > /tmp/referenced.txt
comm -23 /tmp/declared.txt /tmp/referenced.txt   # declared, never referenced
comm -13 /tmp/declared.txt /tmp/referenced.txt   # referenced, never declared — before excluding runtime locals, see step 2 on A4
```

**Per-file tokenisation ratio.** Count raw literals against token references, per file, not
aggregated — an aggregate hides the two files that are 90% raw inside a repo that's 95% tokenised.

```bash
for f in $(git ls-files '*.css'); do
  raw=$(grep -ocE '#[0-9a-fA-F]{3,8}|:\s*[0-9]+px' "$f")
  tok=$(grep -ocE 'var\(--' "$f")
  echo "$raw	$tok	$f"
done | sort -rn
```

**Raw-value census.** A flat count of every hex and bare `px` value still in the codebase, grouped by
value, is what turns "there might be some raw colours" into a number an agent partition can be sized
against. In this repo that census is what surfaced 180 raw line-heights and 135 raw letter-spacings
against 1074 tokenised font-sizes — the hole in the type axis (font-size tokenised, its two partners
mostly not) was visible in the count before any agent opened a file.

This baseline does three things: it gives you the denominator (how many files, how many raw values,
so you can size partitions and later check nothing was skipped), it catches the purely mechanical
gaps a model would eventually find but slower, and it gives you an independent number to check each
agent's findings against — an agent that reports zero raw hex in a file the census says has eleven is
wrong, immediately, no re-reading required.

## 2. Partition for coverage-by-construction, then add cross-cutting lenses

Split the file list into N roughly equal partitions (by line count, not file count — a 2000-line CSS
file and a 40-line one are not equal work) and dispatch one agent per partition. This gives you
coverage *by construction*: every file belongs to exactly one partition, so "did we check
everything" is answerable by unioning the partition manifests, not by trusting recall.

Partitioning alone has a structural blind spot: it cannot catch the same semantic role styled
differently in two files, because each file is graded against itself, in isolation, by an agent that
never sees the other file. A card border that's `--border-default` in one component and a raw
`rgba(0,0,0,0.08)` in another is invisible to both per-file passes — each file looks locally fine.

Add cross-cutting lens passes on top of the partition: one agent per axis (typography, surfaces,
motion, interaction state) that greps for a role across the *whole* tree rather than a role within
one file. The lens pass is what caught A1 in this repo — `--transition-base` is a duration+easing
pair (`200ms ease-out`), and grepping every `animation:` / `transition:` shorthand across the tree in
one pass surfaced that `.animate-fade-in` and seven other rules interpolate it into a shorthand that
also supplies an easing keyword, producing `animation: fadeIn 200ms ease-out ease-out` — two timing
functions, invalid at computed-value time, the whole declaration dropped. A per-file partition would
have graded `src/index.css:598-606` as "uses a token, correct" and moved on; nothing in a single file
told you the token's *shape* was wrong for the slot it was poured into. Cross-cutting lenses exist
because some defects are only visible in aggregate.

## 3. The finding contract

Every finding an agent returns must carry exactly these fields, no exceptions:

- **file** — repo-relative path
- **line** — 1-indexed, pointing at the actual offending line, not the enclosing rule's opening brace
- **snippet** — the VERBATIM text at that location, copy-pasted, not paraphrased or reconstructed from memory
- **proposed token** — the specific semantic token that should replace the raw value
- **tokenExists** — a boolean the agent sets by having actually looked

Each field buys something specific and none of them are decorative:

- `file` + `line` is what makes step 4 possible at all — without a precise address you can't
  mechanically recheck a claim, only re-trust it.
- `snippet` is the falsifiability hinge. A model can misremember a value; it is much harder for a
  model to *fabricate* a verbatim string that happens to also exist at the stated line. Requiring the
  literal text converts "the model says X" into "the file says X, and the model copied it correctly"
  — two different claims with two different failure rates.
- `proposed token` is the fix, but treating it as automatically true is exactly the mistake C2
  exists to prevent — see step 5.
  `tokenExists` forces the agent to state, per finding, whether it actually checked the fix against
  emitted tokens or is pattern-matching a plausible-sounding name. Models confidently propose
  `--tracking-3xl`, `--scrim`, `--transition-quick` — names that fit the naming convention perfectly
  and were never declared anywhere. The flag doesn't stop the hallucination, but it gives you a field
  to mechanically audit rather than having to re-derive intent from prose.

## 4. Mechanically verify every returned finding

Re-open the file at the stated line and byte-compare the snippet. This is cheap — one read per
finding — and it is what converts "the agent claims" into "the file confirms." In this run: 795
findings in, 791 confirmed by re-reading the file, a 99.5% hit rate that only means something because
every single one was actually checked, not sampled.

**The multi-line-snippet false-reject.** The 4 rejects in this run were not wrong findings — they
were snippets that merged two source lines into one string (the agent's extraction concatenated a
selector line and a declaration line without a newline), so a naive exact-match against the file's
single-line content failed. The underlying violation was real in all 4 cases. Do not discard a
finding on a raw string mismatch: normalise whitespace and check whether the snippet's tokens appear
as a contiguous subsequence of the file's lines at (line, line+1) before rejecting. A finding that
fails byte-match but passes normalised-subsequence match is confirmed, not rejected — only a finding
that matches nothing nearby is an actual false positive.

**A4, as an audit-design concern, belongs here too.** If any partition or lens is doing an
"unused/ghost token" scan (declared-but-never-referenced, the second half of step 1's diff), it must
exclude runtime-injected custom properties before reporting a variable as dead. A variable set from
JSX (`style={{ '--identity-color': x }}`) or via `element.style.setProperty('--x', …)` will never
appear in a static grep for `var(--x)` inside CSS, because its *consumer* is CSS that reads it but its
*producer* is JavaScript — grep for both assignment forms before flagging. Skipping this step in this
repo would have reported 45 ghost variables; 34 of them were legitimate runtime locals. A 75%
false-positive rate on an unused-token report is not a rounding error — it is the kind of result that
teaches the next reader to stop trusting the audit, which defeats the audit's purpose more thoroughly
than not running it at all.

## 5. Separate "violation" from "missing token"

A confirmed finding (step 4 passed) still splits into two categories, and conflating them is the
single most common way an audit report becomes useless:

- **Violation** — `tokenExists: true`. The fix is real, declared, emitted, and just not applied at
  this call site. This is a find-and-replace.
- **Missing token** — `tokenExists: false`. There is no semantic token for this value yet. "Fixing"
  this by inventing a plausible name and using it anyway just moves the gap one level down — now
  there's a reference to a token that doesn't exist, which is worse than a raw value, because it
  *looks* fixed.

Check `tokenExists` against the actual emitted artefact, not against the agent's confidence:
`grep -F -- '--proposed-name' src/styles/tokens.generated.css` (or the Android equivalent), because a
generated-vs-generated drift check (`npm run check:tokens --check`) diffs two outputs of the same
emitter and is blind to a token the emitter itself silently skips — a token absent from both sides of
that diff reports "no drift" forever. Query the emitted file directly, not the diff tool.

The missing-token list is the more valuable output of the whole exercise. The violation list is
mechanical cleanup; the missing-token list is unfinished design-system work — new semantics that need
naming, scoping, and adding to `tokens/tokens.json` before any code can reference them correctly. Ship
both lists, but don't let the second one hide inside the first as if it were the same kind of fix.

## 6. Operational reality

Wide dispatch has two failure modes that have nothing to do with finding quality, and both need a
plan before you launch, not after.

**Cap output per agent, and report the drop count.** An agent told to "find every violation" in a
2000-line file with heavy raw-value use will keep finding them past whatever limit your report can
usefully display. If you cap findings per agent (say, 100) without also having the agent report how
many it *stopped* reporting, a capped run and a genuinely clean file produce an identical zero-findings
tail — silent truncation reads as "clean." Have each agent report both its count and its drop count
explicitly. In this run: 408 findings were truncated and reported as such, distinct from the 795 that
were returned in full — the report says "408 more exist past the cap" instead of implying the file was
otherwise spotless.

**Transient failures are not audit failures — retry only what failed.** Network resets
(`ECONNRESET`) killed 5 of the 12 agents dispatched in the first wave, before they returned anything.
The correct response is not to re-run the whole dispatch — the 7 agents that completed had already
spent 2.03M tokens, and re-running them re-bills that cost for zero new information. Note also what
the failures were *not*: the dead transcripts were 110–180kb while the survivors ran to 590kb–1MB, so
this was network, not context exhaustion. Check that before you "fix" a partition that was never
too big.
Identify the specific partitions whose agents died with no output, and dispatch a second, smaller wave
covering only those partitions. Merge the results into the same report. A retry wave is cheap in
proportion to how narrowly it's scoped — scope it to the actual gap, not the whole run.

## 7. Apply the finding contract to your own write-up

The step that is easiest to skip is the one where you turn verified findings into a document. A report
or a skill file is not exempt from step 4 just because a human wrote it.

This document's first draft failed its own rule in five places, and the failures are instructive
because none of them looked wrong:

- A **detection command that returned zero** on a codebase with 48 live instances. The regex used
  `[^)]*`, which cannot cross the `)` of a nested `var()` — and nearly every real violation puts the
  arithmetic after a `var()`. A grep that reports clean is worse than no grep, because it converts an
  open question into a false all-clear.
- A **blast radius stated without checking for shadowing**: "117 usages, none animate" was wrong,
  because a page stylesheet redefined the selector unscoped. The true finding was more interesting
  than the false one.
- Three **counts and file lists quoted from memory** that no longer matched the tree.

So: before shipping any document that carries a number or a command as evidence, run every command
against the target and paste the real output. If a claim cannot be re-derived by someone running your
commands, either make it falsifiable or delete it. The credibility of the whole report rests on the
reader being able to spot-check any line of it and find you were right.

**The general rule:** the confidence of a claim should come from the check that produced it, never from
how reasonable it sounds. Reasonable-sounding is exactly the failure mode this whole method exists to
defeat — first in the codebase, then in the agents, and finally in yourself.

## 8. A find-and-replace that reports success is not a find-and-replace that worked

A scripted edit has a failure mode a hand edit does not: the search string does not match,
the script replaces nothing, and it prints whatever success message you wrote.

The one that bit this pass: a Python `s.replace(old, new)` against a file with CRLF line
endings, using a search string written with LF. Zero matches, file rewritten unchanged,
`print("migration written")` on stdout. The migration then silently did nothing, and it was
the unit test — not the script — that caught it.

Two rules that cost nothing:

- **Assert the replacement count.** `if old not in s: raise` / `n = s.count(old)`. If a
  script edits N files it should say which N and how many hits each, and fail loudly on
  zero. Never print a success message you did not verify.
- **Prefer an editing tool that errors on no-match** over string replacement in a script.
  Reach for scripted replacement when the edit is genuinely uniform across many files, and
  even then, count.

**A detector that misses a known instance is worthless, and its count is worse than no count** —
because a low number reads as good news.

A census script counting CSS `composes` collisions reported 67 rules where the truth was 130. The
cause was that a preceding CSS comment broke the regex anchor, so roughly half the rules were
never seen. The script exited 0 and its number was believed.

Two rules follow:

- **Validate every detector against a KNOWN positive before trusting its count.** You almost
  always have one: the instance that made you write the detector. If the detector cannot find
  that, its zero means nothing. This is the auditing-side twin of `value-preserving-migration`'s
  prove-the-gate-can-fail step — the same principle applied to a detector rather than a gate.
- **Blank comments and string literals while PRESERVING newlines before regex-scanning source.**
  Replacing them with empty output shifts every line number; replacing each character with a
  space keeps offsets and line numbers intact while removing the text that breaks anchors.

The general shape, and it is the same one as the grep that returned zero matches on a dirty
tree: *a silent no-op is indistinguishable from success unless you check.* Both failures
here produced clean-looking output while doing nothing. Every automated step in an audit
needs an answer to "how would I know if this did nothing?" — before you run it, not after
something downstream goes wrong.

## 9. The filters that hide most of the work

Three times in one migration, a sweep reported a category "done" because its own filter
excluded the majority of that category. Each cost a full extra pass.

**Skipping any declaration containing `var()`.** The instinct is sound — do not re-tokenise
what is already tokenised — and it silently excludes the single most common real shape:

```css
padding: 2px var(--space-2xs);   /* someone tokenised one axis and not the other */
```

142 components were hiding behind that one filter. Convert per COMPONENT, not per
declaration: split the value, leave `var()`/`calc()`/`auto`/`0` parts alone, rewrite the
rest. This alone moved the codebase from 92% to 98% semantic.

**Only looking at CSS.** 130 raw values lived inside JSX `style={{ }}` objects, invisible to
every stylesheet grep because they are JavaScript. They hid behind a *different* finding
too: 38 class names looked like broken markup — styled nowhere — but each element carried an
inline style doing the work, which is why the CSS census kept reporting those files clean.
React's bare-number form counts as well (`fontSize: 11` becomes `11px` at render), so a
regex looking only for quoted units misses it.

**Excluding `@media` blocks — and then forgetting to.** Breakpoint overrides must stay
literal or a stepped scale applies twice. The first pass excluded them correctly; a later
pass written from the same template did not, and immediately tried to re-tokenise mobile
overrides that an earlier commit had restored on purpose.

The general shape: **after any sweep reports a category clean, re-run the census that
originally found it.** If the number did not go to roughly zero, your filter is eating the
work — not the codebase being cleaner than you thought.

## 10. Guard the docs, not just the artifacts

A drift check that compares `tokens.json` to its generated output says nothing about the
prose describing either. In this repo the docs had drifted in the most credible-looking way
possible: a hardcoded `(659 lines)` that was wrong within a day, a "used in 64 places" count
taken before the sweep that took it to 108, and a "leading is now 14 tokens" claim written
two tokens before the count changed. All three read as authoritative, and one was repeated
across two files.

Two mechanical checks cover most of it: every emitted token is mentioned somewhere, and
every value quoted beside a token matches what the generator emits. Wire it beside the
existing token check.

**Then make your checker conservative, or it will be silenced.** The first version of this
one reported 49 problems of which most were its own fault: it compared a Stage-mode row
against the light value, `2px` against `0.125rem`, and read a scale TABLE — which lists
steps by name rather than by full token — as undocumented. A check that cries wolf gets an
`|| true` within a week, and a silenced check is worse than none. Accept a match against any
mode, normalise units, treat a documented family as covering its steps. The cost is a missed
edge case; the benefit is that every failure it reports is real.

**And prove it is not vacuous.** A new checker that passes on its first run has told you
nothing. Inject the defect it is meant to catch — a wrong value, a misspelled token — confirm
it exits non-zero naming the specific problem, then revert. Same rule as the detection greps
in §1: *how would I know if this did nothing?*

## 11. Counts in prose need the command that produced them

Every quantitative claim that rotted in this migration had one thing in common: no way to
re-derive it. The claims that survived all carried their grep.

Either delete the number, or write the command next to it:

```
`--tracking-micro` … (verify: `grep -rn "var(--tracking-micro)" src --include='*.css' | wc -l` → 108)
```

A number with a command is self-healing — the next reader runs it and sees the drift. A
number without one is a fact with an expiry date and no label.

## 12. "Raw chromatic paints" is five classes, and only one of them wants a token

A census of unbound chromatic solids (chroma ≥ 40) on one product returned ~780 paints. Tokenizing
them as "status colours" would have been wrong for four-fifths of them. Classify by **context**
before mapping by **value**:

| class | how to recognise it | treatment |
|---|---|---|
| semantic status (danger/success/warning) | sits on a badge, dot, destructive button | alias the existing accent semantics; ink per the luminance window |
| third-party brand (Discord, WhatsApp, X…) | next to a platform logo or "Rejoint Discord" copy | `Colors/Social/*` primitives + `component/social-icon/*` semantics, shipped values preserved — **never** the accent ramps, never "info" |
| legacy brand art | multi-tone illustrations, icon strokes, muscle maps still on the *pre-rebrand* orange | a separate, visible decision (snap to ramp by nearest step, or skip if not in production) |
| illustration / emoji | component names like `streamline-emojis:*`, `noto:*` | never tokenize — artwork is not UI |
| editor chrome | `COMPONENT_SET` strokes `#8a38f5` | exclude from the census |

Count the raw *neutral* paints separately (they were ~4× the chromatic count) — they are a sweep
against the gray ramp, a different job. When you run that sweep, split it three ways before
binding anything: **opaque near-exact** (within ~8 RGB of a ramp step — bind to the primitive,
role assignment comes later), **opaque far** (legacy tinted neutrals from a previous brand — a
decision, not a snap), and **alpha** (washes, scrims, hairlines). The alpha class was the largest
of the three on one product (1,899 of ~2,860) and maps onto `alpha/ink|surface/{n}` by alpha
percentage, never onto an opaque step.

## 13. What ink sits on what: the nearest-filled-ancestor census

"Which text tokens are used on brand fills?" cannot be answered by listing a container's
descendants — text inside a nested card on a gradient band is *not* on the gradient. The precise
test: walk up from each text/icon to the **first ancestor with a visible, non-transparent fill**;
that node is what the ink sits on. Group by (host fill token or raw hex) × (ink token), resolve
the host per mode, and compute which ink clears it in *both* modes. This census found that a
"solid brand fill with light ink" defect the token gate reported had **zero** real hosts, while 17
raw status fills the gate could never see were mis-inked.

The same classification step applies before rebinding a **gradient** role: one `from→to`
semantic served button fills *and* ~1,600 gradient icons, ~380 gradient headlines, ~600 dots.
Census by node class (container fill / outline stroke / text / vector / shape) first; move only
the class the decision was about.
