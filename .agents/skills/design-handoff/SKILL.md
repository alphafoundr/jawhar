---
name: design-handoff
description: Use when asked to prepare a component or screen for developers or write a handoff spec, and when anyone says the app or code does not match Figma, the design file or a mockup — open it before comparing or changing anything.
---

# Design Handoff

> **Rule 0 — Figma is the source of truth, and design starts there.** When Figma and code disagree,
> Figma is right and code moves — but "Figma is the source of truth" is not "every value in Figma is
> intentional": a stale or plainly wrong Figma value is still a decision to be *made in Figma* before
> code follows. And a source of truth that no parity check verifies is only a preference.
> **Typography is the one exception**: type is chosen in the browser and pushed to Figma.

## Overview

A handoff is two artifacts: a **parity table** that compares every design property with the code,
row by row, and a **handoff spec** a developer can build from without opening Figma. Both carry the
date and version of the design they were made from, because a spec is a snapshot — it has no live
binding to the design and goes stale silently when either side changes.

**The failure this skill exists to prevent** (baseline, no skill, same component, same Figma export):
asked to "prepare the PricingCard for developer handoff", agents refactored the code and wrote JSDoc —
no handoff document at all. Comparing the design by eye, one agent found 4 of the 6 differences and
changed nothing; another found all 6 and applied every Figma value, including one where Figma might
well have been the stale side, without saying so. Same input, opposite outcomes, nothing re-checkable
left behind.

## Step 1 — Establish the design source and its date

- **Figma via MCP** (Figma plugin, `figma-use`): read the component set, its variables and the frames
  for each breakpoint; take a screenshot of each variant as the visual reference.
- **An export or spec file**: note its export date and file key.
- **A screenshot or mockup only**: there are no values to compare — measure what you can, mark every
  row `APPROX`, and say so in the spec header.

Record in the header: design file, node or export, **date**, and the code commit the comparison ran
against (`git rev-parse --short HEAD`).

Before comparing, check the design side is comparable: variables bound (not raw values), auto-layout
on the component, layers named by function, nesting ≤ 3 levels. Raw values or detached instances on
the design side are **design-side defects** — list them; a parity check against raw values can only
compare numbers, not intent.

## Step 2 — Build the parity table, one row per property

Enumerate from the **design side**: every property of every variant × state × breakpoint the design
defines (fill, border, radius, padding, gap, type size/weight/line-height, shadow, icon, width
behaviour, motion, layout order). Then resolve the code side for each row — follow `var()` chains to
the token and its value, per mode. Rows the code has and the design does not are added at the end.

| Property | Variant / state / breakpoint | Design (token → value) | Code (token → value, file:line) | Class |
|---|---|---|---|---|

Classify every row, by these conditions:

- **MATCH** — same resolved value (and the same token where both sides name one).
- **CODE DRIFT** — they differ and nothing below applies. Code moves to the design value.
- **CODE MISSING** — the design defines it (a state, a breakpoint rule, a behaviour); code has nothing.
  Code gains it.
- **DESIGN MISSING** — code has a state or rule the design never specified. Design needs it; code is
  not removed.
- **AMBIGUOUS** — the design value may be the stale side. Any one of: code's value was changed
  **after** the design's date (git log on that line); DESIGN.md records the code value as a `LAW` or a
  logged decision newer than the design; the design value fails accessibility or breaks a DESIGN.md
  `LAW`; the design references something the project does not have (an icon library, a font, a
  component). **Never applied** — it is a decision to be made in Figma, and it goes to the owner with
  both values and the evidence.

**Count before you conclude:** rows in the table = design properties enumerated + code-only rows.
State the counts per class. A parity check that cannot show its denominator is an eyeball.

Save the table next to the spec as data as well (`<component>.parity.json`: property, context, design
token/value, code token/value/location, class) so the next handoff re-checks the same rows.

## Step 3 — Act on the table, according to what was asked

- **"Prepare for handoff" / "write the spec"** → write the spec; the table's CODE DRIFT and CODE
  MISSING rows become the implementation work list inside it. Do not change code unless asked.
- **"It doesn't match Figma, fix it" / "sort it out"** → change code for CODE DRIFT and CODE MISSING
  rows only, then re-run the table and show the counts moving. AMBIGUOUS rows stay untouched and go to
  the owner. DESIGN MISSING rows go to the owner as Figma work.
- Either way, a changed value that is a design decision, not a code bug, is recorded through
  `living-design-md`.

## Step 4 — Write the spec

Use [`references/spec-template.md`](references/spec-template.md) — header with sources and dates,
purpose and when-not-to-use, anatomy, variants × states matrix, tokens by name with resolved values
per mode, layout and spacing, responsive behaviour per breakpoint, interaction and motion,
accessibility (roles, names, keyboard, focus, computed contrast), content rules and edge cases, assets
from the project's own icon system, code references (component path, Code Connect mapping if one
exists), the parity summary, and open questions.

Write for someone building it, not for someone reading about it: no paragraph restating what the
screen "does" beyond one line, no generic best-practice prose.

## Step 5 — Validate before it leaves

- Every token named in the spec exists in the token source, and every value matches its token.
- Every state in the design appears in the matrix; every AMBIGUOUS row appears in open questions.
- Run the acceptance checklist in the template (components from the system, tokens not raw values,
  focus visible, errors not colour-only, copy per voice, responsive rules present).
- A spec generated by a tool (e.g. `/design:design-handoff`) is a draft: validate it against the
  parity table before sending — generated specs over-document and name tokens as plain strings.

**Staleness rule:** the spec is valid for the design date and commit in its header. When either side
changes, re-run Steps 1–2 against the saved `parity.json` and refresh the spec — never edit the spec
by hand to match a new design.

## Common mistakes

| Mistake | Fix |
|---|---|
| "Handoff" done as a code refactor, no spec | Two artifacts: parity table + spec |
| Comparing by eye, some differences missed | Enumerate every design property; state the counts |
| Every Figma value applied, including stale ones | AMBIGUOUS conditions; never applied, sent to owner |
| Every difference sent to the owner, nothing fixed | CODE DRIFT/MISSING are code bugs — fix when asked to match |
| Code-only states deleted to "match" the design | DESIGN MISSING — the design gains them |
| Spec without dates or source | Header: design file, date, code commit |
| Spec edited by hand after the design changed | Re-run the parity table, then refresh |
| A Figma library the project doesn't use gets installed to match | AMBIGUOUS — the owner decides, in Figma or via `icon-system` |

## Related skills

Rule 0 and the parity gate: `figma-system-builder`. Many call sites to move at once:
`value-preserving-migration` (a CODE DRIFT sweep is an intended change — declare it). Icons the design
references: `icon-system`. Contrast numbers in the spec: `accessibility-testing`. Decisions a fix
introduces: `living-design-md`.
