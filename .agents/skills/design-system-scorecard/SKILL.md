---
name: design-system-scorecard
description: Assess any project at any stage: score design-system adoption per layer, detect blocking gate failures, and route to the next skill to run. Use for any question about how complete, healthy, mature or production-ready the design system is, where tokens or component coverage stand, what to work on next in it, or which design-system skill to run first in an unfamiliar codebase.
---

# Design System Scorecard

## Rule 0 — Figma is the source of truth, and design starts there

**Design decisions originate in Figma and flow outward to code.** Figma is where a token is named,
where its value is decided, and where a component's variants and states are specified. Code
*implements* that decision; it never authors one. When Figma and code disagree, **Figma is right
and code moves** — the drift is a code bug, not a Figma bug.

That governs direction. It is not a licence, and three qualifiers keep it from being applied stupidly:

- **"Figma is the source of truth" is not "every value currently in Figma is intentional."** A stale
  or plainly wrong Figma value is still a decision that has to be *made* — in Figma — before code
  follows. When an audit surfaces drift, review it in Figma, set it deliberately there, then sweep
  code to match. Never propagate a value into code merely because Figma holds it, and never guess
  which side is fresher. (Lived example: a `text/brand` variable holding a neutral grey. Pushing
  Figma's value into code would have shipped grey brand text everywhere.)
- **It does not license silent appearance changes.** The fixed point in `value-preserving-migration`
  is about *mechanical sweeps*: while one runs, the shipping render is the fixed point so the diff
  is provably free of unintended change. Rule 0 governs where the *intended* change is decided. A
  Figma/code disagreement is therefore an intended change to batch and land deliberately — never a
  reason to edit values mid-sweep.
- **It is unenforceable without a parity gate.** A source of truth that nothing checks is a
  preference. Build a mechanical Figma↔code check early — resolved value, per variable, per mode —
  and carry its drift count as a first-class layer on the board. Name-matching is not enough on its
  own: the two naming schemes drift apart, so keep an explicit bridge file.

**The one named exception — typography.** The Figma Plugin API **cannot load local or brand font
files**. The sandbox exposes only its own font list, `loadFontAsync` throws for anything it cannot
resolve, and cloned text can only be recoloured — so an agent cannot set, measure or compare type in
a face Figma does not have. Type is therefore chosen in the **browser**, which is also the better
tool for it: the real webfont files render exactly, and `document.fonts` plus computed styles make
every candidate measurable. The result is then pushed into Figma as text styles. This is a tooling
limitation, not a loophole — it applies to **type only**; colour, variables and components stay
Figma-first.

**Consequence for the build order:** Figma is not a late sync step. Foundations and components are
designed in Figma *first*, and code is generated or written against them.

## Overview

A design system is not a single maturity number. It is **a stack of verifiable layers**, where a
failure at any foundational layer caps the integrity of everything built above it.

This toolkit's own `auditing-at-scale.md` warns that an aggregate hides the two files that are 90%
raw inside a repo that is 95% tokenised. A scorecard that produces a single blended headline number
is in direct tension with that doctrine. We resolve that tension through four non-negotiable rules:

1. **Score per layer, never one blended figure.** The headline exists to summarise a list that is
   still printed, never to replace it. A working board was 45 scannable rows; the percentage sat on
   top of them as a reading aid.
2. **Hard-gate the headline.** A red production build, an unclassified contrast failure, or a gate
   that cannot execute CAPS the total regardless of the layers above it. Four healthy layers (tokens
   98%, primitives 96%, molecules 91%, organisms 89%) average to 94% while the production build has
   been failing for a day. The naive number reads like success. The capped number reads low (e.g. 40%
   in the worked example) and returns one instruction: fix the build. Nothing below a failing build is
   reliably measurable.
3. **Re-derive every count. Never read a stored budget.** The budget is the claim; the census is the
   evidence. A stored budget is a snapshot of yesterday's aspirations, rotting the moment a new file
   is committed.
4. **Measure from a clean clone.** Green-on-my-machine is the most expensive lie available to an
   agent. Uncommitted workspace residue invalidates every measurement on contact.

## Provenance

This skill exists because of a real failure. Asked "how complete is the design system, and are the
gates green?", an agent measured the working tree, which held substantial uncommitted work, and
reported ALL GATES GREEN with a raw-value budget of 138. On a clean checkout of the same branch
there were 48 gate failures, and the real raw count was 78 across three separately stale budget
classes. Every number was defensible and every number was wrong. Both were reported to a user before
being caught and retracted.

The failure mode is not ignorance — it is **a plausible number produced from the wrong tree.**

A second failure: types, lint, and every token gate were green while production deploys failed for a
day because a CSS `composes` on a non-simple selector panicked the bundler. The production build is
an axis that no token gate replaces. A design system that cannot build is not 94% complete.

## When to run it

- **Entering an unfamiliar repository:** Assess baseline health and derive which skill to execute
  first without guessing the project's maturity stage.
- **Before merging a large sweep:** Verify that a multi-file migration did not introduce silent gate
  regressions or unverified layers.
- **CI release verification:** Generate a deterministic board artifact to validate release readiness
  across all themes and modes.

## The layers

Every layer represents an independent contract. Each is classified by how it is measured:

| Layer | What is counted | Method | Output |
|---|---|---|---|
| **Hard Gates** | Production build exit code, test execution, gate mutation tests | Mechanical | PASS / FAIL (Caps score) |
| **Primitives / Tokens** | Raw literals (hex, px, bare ms) vs primitive token usages | Mechanical | Census % (0–100%) |
| **Icons** | Stray SVGs, icon packages, un-vendored icon glyphs vs primitive | Mechanical | Census % (0–100%) |
| **Semantics** | Direct primitive usages in UI vs semantic token aliases | Mechanical | Census % (0–100%) |
| **Theme Parity** | Mode matrix: every semantic token defined across all themes | Mechanical | Parity % (0–100%) |
| **Molecules** | Shared component base reach; whether base tokens reach leaves | Mechanical + Structure | Reach % or UNVERIFIED |
| **Organisms** | Composite component consistency, slot contracts, layout tokens | Judgment / Audit | Audit % or UNVERIFIED |
| **Accessibility** | Computed contrast across both modes, focus rings, tap targets | Mechanical + Runtime | Pass % or UNVERIFIED |
| **Figma Parity** | Resolved value per variable per mode, Figma vs code, through an explicit name bridge | Mechanical | Drift count + In-sync % |
| **Figma Coverage** | Inventory items that exist as real Figma components, not just in code | Mechanical | Coverage % (0–100%) |

**An unscored layer reports UNVERIFIED, never a guessed number.** An honest gap in the board beats
an invented row. If a layer cannot be verified mechanically or through an explicit judgment pass,
record `UNVERIFIED` and omit it from the layer numerator.

### Mechanical vs judgment layers
- **Mechanical layers (Hard Gates, Primitives, Icons, Semantics, Theme Parity):** Scored entirely by
  AST parsers, ripgrep queries, and binary execution. They require zero human interpretation and
  must be 100% reproducible across agent runs.
- **Judgment layers (Molecules, Organisms, Accessibility):** Scored by structural composition
  audits, DOM inspection, and visual state verification. Molecules require checking whether shared
  component bases reach their leaf DOM elements or are silently bypassed with local styles. If a
  judgment pass has not been executed, mark the layer `UNVERIFIED`.

## The router

The scorecard turns project evaluation into an immediate next action. It is the primary entry point
for the design system toolkit:

```
assess  ->  score by layer  ->  ordered gap list  ->  dispatch
```

A percentage that does not end in a next command is a vanity metric. If the scorecard finds:
*"Tokens 98%, molecules unverified, build red"*, the output is unambiguous: *"Fix the build first
— nothing below it is measurable. Then run component-composition."*

Use ONLY these existing skills in the dispatch table:

| Lowest broken layer | Specific gap signature | Dispatch skill |
|---|---|---|
| **Hard Gates** | Bundler panic, CSS composition crash, syntax breakdown | `component-composition` |
| **Hard Gates** | Build broken by infrastructure or external dependencies | *No skill owns this — fix the build, then re-score* |
| **Hard Gates** | Verification gates missing, vacuous, or failing silently | `design-system-completeness` |
| **Primitives / Tokens** | Unbound raw hex, bare px dimensions, orphan scales | `design-tokens` |
| **Primitives / Tokens** | Missing Figma variable foundations or unmapped tokens | `figma-system-builder` |
| **Icons** | Stray SVGs, icon packages, un-vendored icon glyphs | `icon-system` |
| **Semantics** | High primitive usage in components, missing semantic layer | `interface-inventory` |
| **Semantics** | Bulk token migration needed across hundreds of call sites | `value-preserving-migration` |
| **Theme Parity** | Dark mode tokens missing, broken theme switching matrix | `design-tokens` |
| **Molecules** | Shared component base does not reach leaf elements; state gaps | `component-composition` |
| **Organisms / Hierarchy** | Inconsistent complex components, monolithic UI patterns | *UNVERIFIED — no skill yet; report the gap* |
| **Accessibility** | Contrast ratio failures, dark mode luminance inversion | `accessibility-testing` |
| **Figma Parity** | Figma and code disagree on resolved values; no parity gate exists at all | `figma-system-builder` |
| **Figma Coverage** | Components exist in code but not in Figma — the source of truth is behind | `interface-inventory`, then `figma-system-builder` |
| **Documentation** | Outdated token docs, missing migration guides in DESIGN.md | `design-system-docs` |
| **Figma Sync** | Code tokens drift from Figma library; master file detached | `figma-master-file-migration` |

> The organism/template/page rung is a known, deliberate hole in the toolkit rather than an
> oversight. When an audit surfaces complex page composition defects, report the gap honestly
> rather than routing to an ill-fitting component skill.

## The workflow

### Step 0 — Clean worktree measurement
Score from a committed state, not from the working tree. Create a throwaway worktree at the commit
under test (`git worktree add --detach <path> <sha>`) and run every census and gate there. If the
caller genuinely wants the working tree scored, that is a different question with a different answer:
label the whole board **PROVISIONAL — DIRTY TREE**, print `git status --porcelain` in the board
header, and never let a provisional board be quoted as a status.

### Step 1 — Hard gate verification
Execute the production build (`npm run build`, `flutter build`, or equivalent) and run the gate
suite. If the production build fails, cap the headline score to a low bound (see
`references/scoring-model.md`) and route immediately to the build fix. Mutation-test the gate by
verifying it rejects an injected synthetic defect.

### Step 2 — Re-derive the mechanical census
Run fresh greps and AST queries to count raw literals against token references per layer. Do not
read stored budget JSON files or historical reports. Compute the raw-to-token ratio per file and
per layer (see `references/scoring-model.md`).

### Step 3 — Score or mark UNVERIFIED
For layers requiring structural analysis or visual inspection (Molecules, Organisms, Computed A11y),
execute the specific verification commands. If unverified, record `UNVERIFIED`. Never interpolate.

### Step 4 — Generate the board artifact
Render the full scannable markdown table carrying every row, census count, proof command, and
status (see `references/board-artifact.md`).

### Step 5 — Emit the dispatch decision
Print the headline summary, state active caps, and output the single command for the next skill.

## Common mistakes

| Mistake | Fix |
|---|---|
| Reporting an aggregate average without the per-layer board | The board is the deliverable; the percentage is merely its summary |
| Scoring 94% while the production build is broken | Hard-gate the headline; a broken build invalidates higher layers |
| Reading counts from a stored `budget.json` | Re-derive every count with a fresh mechanical census |
| Scoring a dirty working directory without the provisional tag | Use a clean throwaway worktree; never quote a dirty tree as final status |
| Guessing a score for uninspected molecule/organism layers | Report UNVERIFIED; an honest missing row beats an invented percentage |
| Treating zero findings as proof of gate health | Inject a deliberate defect to prove the gate can fail before trusting it |
| Emitting a score without a dispatch command | Map the lowest gap to the exact closing skill in the dispatch table |
| Blending light and dark mode into one contrast score | Evaluate modes independently; a failure in either mode fails the check |
| Routing organism gaps to `component-composition` | `component-composition` is the molecule rung; report organism gaps as unowned |
| Trusting an allowlist without per-file violation counts | Allowlist entries without counts silently absorb newly introduced raw values |
| Assuming a component library is adopted because it is imported | Audit leaf elements; styling overrides frequently bypass component bases |
| Scoring code-side layers only, and calling the system healthy | Figma is the source of truth (Rule 0) — a 98% tokenised codebase drifting from Figma on 30 variables is not 98% healthy |
| Treating every current Figma value as intentional | Rule 0 sets *direction*, not correctness. A stale Figma value is a decision still to be made, in Figma, before code follows |
| Skipping icon-system census when scoring primitives | Icons contain hundreds of raw fills; fork and bind them as a dedicated tier |
