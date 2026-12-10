---
name: interface-inventory
description: Use when auditing an existing UI before building or systematizing components — cataloging every instance of a component type, deciding what variants/properties a component needs, or turning a messy set of real-world buttons/cards/inputs into a clean component spec. Triggers include "inventory the buttons in X", "audit this UI", "what variants does this need", "before we build the component".
---

# Interface Inventory

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> The inventory's output is therefore a **Figma component spec**, not a code refactor plan. It exists to tell Figma which variants and states genuinely have to exist before anyone builds them — in either surface.


## Overview
An interface inventory is the **discovery step before building**: catalog every instance of one
component type across a product, surface the drift, and collapse it into a small set of **focused
component sets** with a **Figma-component-ready property spec**. The output is not a code API and not a
gallery — it's the spec the team builds the Figma component set from. This skill is self-contained.

## The output is a build-ready spec, not a React API
The common failure is producing a *code component's props* (`variant`, `size`, `loading`...) without
typing each to **Figma's component-property kinds**. Type them — that's what lets someone build the
component set directly:

| Figma property kind | Use for | Example (button) |
|---|---|---|
| **variant** | mutually-exclusive visual options | `style` = primary/secondary/tertiary/outline/ghost; `size` = sm/md/lg; `state` = default/hover/pressed/disabled/focus |
| **boolean** | on/off toggles of a layer | `leading icon`, `trailing icon` (default off) |
| **text** | editable string content | the button label |
| **instance-swap** | swap a nested component | which icon glyph |

## A complete inventory has these parts
1. **Scope** — one component type (e.g. button). Audit a real product (theirs, a chosen app, or your
   own). For a team, split the product between people.
2. **Gather every instance** — screenshot each occurrence into a table row (use vision on the
   screenshots directly — no separate GPT). Capture even pre-login/edge states; variety hides there.
3. **Document each instance/set** with three things:
   - **component name**
   - **properties — each tagged with its Figma kind** (variant / boolean / text / instance-swap), plus
     the states and sizes observed
   - **descriptive use** (what it does / where it appears)
4. **Surface the drift** — line up primary → secondary → … so inconsistencies cluster ("50 shades of
   grey"); note the consolidation targets (duplicate styles, bespoke one-offs, status-encoded-in-color).
5. **Cluster into focused component _sets_** — collapse the many instances into a few *specific*
   functional sets (e.g. `button`, `button-icon`, `button-media`, `button-auth`), **not one "bare
   mouth" mega-component**. Keep text-buttons and icon-buttons separate sets — you're building for
   teammates to use. Show each set with real example instances. Drop sets the product doesn't use
   (and say so) rather than building empty ones.
6. **Hand off to the build** — the typed `style / state / size` + text/boolean/instance-swap structure
   *is* the build spec. Carry it forward with: build the workhorse set first; use the state set
   `default → hover → pressed → disabled → focus` (focus = a container frame + ring, with border
   tokens kept distinct from background tokens); bind every value to the system's **semantic tokens**
   (never raw hexes/px, never the audited product's literal values); derive the icon-only and other
   sets by duplicating and trimming.

## Mechanics
Use vision directly on the screenshots. Use the Figma plugin (`figma-generate-library` / `figma-use`)
to assemble the inventory frame and pull in example instances if building the artifact in Figma.

## Common Mistakes (from real baseline runs)
| Mistake | Fix |
|---|---|
| Output is a React/code component API (`props`) | Produce a **Figma-component-set spec**: properties typed to variant/boolean/text/instance-swap |
| Listing properties without their Figma **kind** | Tag every property: variant vs boolean vs text vs instance-swap |
| Cataloging by axis only (a variant gallery) | Also cluster into named **component sets** with example instances |
| Merging icon + text buttons into one mega-set | Keep focused sets (`button`, `button-icon`, …) — specific > general |
| Stopping at the catalog | Carry the typed `style/state/size` structure into the component build |
