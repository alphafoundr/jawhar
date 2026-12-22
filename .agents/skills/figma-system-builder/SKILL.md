---
name: figma-system-builder
description: Use when building or migrating a design-token/variable system inside Figma through an agent with Plugin-API access (an MCP that executes JavaScript in the file). Triggers include "set up variables/collections in Figma", "create the token system in Figma", "add modes (light/dark)", "migrate/rename Figma variables", "re-point/rebind variables", "sync tokens.json to Figma".
---

# Figma System Builder

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> This skill is therefore **step 2 and step 3 of the build order, not a late sync**. It runs before the components exist in code, not after them. If you are reaching for it to push code's values into Figma, you are running the pipeline backwards — the only exception is the initial harvest of a brownfield product that has no Figma system yet, and that harvest ends the moment the variables exist.


## Overview
Building a token system *inside Figma* via a Plugin-API runner has two failure surfaces: scripts that
are architecturally right but **fail in the runner** (wrong I/O assumptions — they error or run blind),
and structures that are competent but **invent their own shape** instead of landing the system's
taxonomy. This skill is the **execution contract + architecture checklist**. Naming comes from the token
taxonomy (use the `design-tokens` skill if present — `property/role/emphasis/state` as `/` groups); this
skill is how that taxonomy lands in Figma correctly and survivably.

Load [plugin-api-gotchas.md](references/plugin-api-gotchas.md) before writing any script that clones
components, swaps instances, sets reactions, binds paints, or writes line-height/letter-spacing. Those
APIs have behaviours that corrupt the file *silently* — `clone()` drops component property references,
re-swapping an `INSTANCE_SWAP` to the value it already holds resets its overrides, setting reactions
replaces inherited ones, and a bound paint keeps its stale cached RGB so the canvas shows the old colour
while the binding reads correct. Each one passes visual review.

## The execution contract (MCP Plugin-API runners)
1. **`return` is the only output channel.** `console.log` is never returned; `figma.notify()` throws
   ("not implemented") in most MCP runners. Every script ends with
   `return { createdIds, mutatedIds, counts, errors }` — subsequent scripts need those IDs.
2. **Phase scripts, not one mega-script:** ① primitives → ② semantic colors → ③ semantic dimensions →
   ④ type → ⑤ validation. **Validate before starting the next phase.** Failed scripts are atomic
   (nothing applied) — on error, stop and read it; never blind-retry.
3. **Idempotent upserts** keyed on `collection + variable name` — re-running a phase updates in place,
   never duplicates. Run a **pre-flight audit first** in any non-empty file (dump collections, modes,
   variables + IDs) so upserts adopt existing variables and renames happen before creation.
4. **`await` every async** (`getLocalVariableCollectionsAsync`, `getVariableByIdAsync`,
   `loadAllPagesAsync` before any cross-page `findAll`). One unawaited promise = silent half-applied state.

## Architecture checklist (create exactly this shape)
| Collection | Modes | Contents | Required settings |
|---|---|---|---|
| **Primitives** | single (`Value`) | raw colors, dimensions (n×4px scale), font families/styles/sizes | `scopes = []` on every var (unpickable) · `hiddenFromPublishing = true` |
| **Semantic colors** | theme (`Light`, `Dark`) | **every value an alias** to a primitive | narrow scopes + codeSyntax (below) |
| **Semantic dimensions** | single mode by default — add density modes (`Regular`/`Compact`) **only for mature teams**; ~99% should use explicit size variants instead | spacing / radius / size / border aliasing dimension primitives | narrow scopes (`GAP`, `WIDTH_HEIGHT`, `CORNER_RADIUS`, `STROKE_FLOAT`) + codeSyntax |
| **Typography** | platform (`Desktop`/`Mobile`) if type responds | size/line/family/weight variables | see type rule below |

- **Modes live at the collection level; split collections per concern** (theme vs density vs platform
  switch independently per frame). Never one collection with modes echoed on every group.
- **Every semantic variable gets:** narrow `scopes` (`TEXT_FILL`, `FRAME_FILL`, `STROKE_COLOR`… — the
  default `ALL_SCOPES` pollutes every picker) **and**
  `setVariableCodeSyntax('WEB', 'var(--the-real-css-name)')` so Dev Mode speaks the code vocabulary;
  add `ANDROID`/`iOS` syntax when native names exist.
- **Type rule:** variables alone are not the deliverable — **create text styles bound to those
  variables** (size + line-height + family + weight), with a usage description per style. Components
  consume the styles.

## Aliases & alpha
An alias **cannot carry extra alpha** — there is no "primitive @ 0.15" through an alias. Either create
dedicated alpha primitives (`color/alpha/black-50` = black @ 0.5) and alias those, or set the raw rgba
on the semantic and record it as a documented exception in the validation report.

## Migration ladder (files where components already bind variables)
Cheapest first — each step preserves more than the next:
1. **Rename** (same collection + type): preserves the variable ID → **every binding survives**. Always
   prefer; do renames before creating anything new.
2. **Rebind** (collection or type must change): create the new variable, then re-point every consumer —
   paints via `setBoundVariableForPaint` (**returns a NEW paint — reassign the array**), simple fields
   via `setBoundVariable`, text sub-fields (`fontSize`/`lineHeight`/`fontFamily`/`fontStyle`), local
   paint **styles**, and **variable→variable aliases** still pointing at the old one.
3. **Deprecate, never delete, in published libraries:** `hiddenFromPublishing = true` + description
   `DEPRECATED → new/name`; delete only in a later release after a consumer sweep is clean.

## Validation phase (required — the last script of every build/migration)
Resolve **every semantic through its alias chain in every mode** and return the table: name → resolved
value per mode vs expected. Also verify and report: no semantic holds a raw hex/px (except documented
alpha exceptions) · every variable has scopes + codeSyntax · **mode parity** (a value in every mode) ·
counts per collection. A build without this script is not done — this is what catches the wrong-primitive
alias while it's still one script old.

## Common Mistakes
| Mistake | Fix |
|---|---|
| `figma.notify()` / `console.log` for output | notify **throws**, console is invisible — `return` structured results with IDs |
| One mega-script, no checkpoints | Phase scripts (primitives → colors → dimensions → type) + validation between |
| Default `ALL_SCOPES` left on variables | Narrow scopes per property; primitives `scopes = []` |
| Type shipped as variables only | Text styles **bound to** the variables, with usage descriptions |
| Delete + recreate to rename/restructure | **Rename preserves bindings**; use the migration ladder |
| Alias with extra alpha | Dedicated alpha primitive, or raw rgba recorded as a documented exception |
| Inventing per-file naming | Land the system taxonomy (`design-tokens` skill): `property/role/emphasis/state` as `/` groups |
| No validation pass | Resolve every alias chain per mode; return the value table + parity check |
