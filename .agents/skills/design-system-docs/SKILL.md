---
name: design-system-docs
description: Use when creating or maintaining developer-facing design-system documentation — a docs page/site (e.g. a /design-system route or style guide) showing tokens, components, and usage. Triggers include "document the design system", "style guide page", "token reference for devs", "component docs", "design system website".
---

# Design System Docs

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> Docs generate from the token pipeline, and that pipeline's authority is Figma. Documenting a value that Figma does not hold creates a third source of truth.


## Overview
Design-system docs are a **generated artifact with a required table of contents** — not a hand-written
page. The two failure modes: (1) hand-copying token values into markup, so the docs drift and lie within
weeks; (2) shipping a competent site that **silently omits required sections** — the classic misses are
the **icons page, per-component lifecycle status, and the changelog/contribution path**. This skill fixes
the *shape*; the host project supplies the stack (any web framework works; the course default is a fixed
left nav + centered body, dark-mode, searchable).

## Rule 1 — Generate from the source of truth; never hand-copy a value
Docs render from the same artifacts the product consumes: the token source (`tokens.json` → a generated
manifest with name, tier, alias chain, resolved value per mode, description) and real component prop
types (docgen). Token **descriptions live in the token source**, versioned with the value. Add a **CI
freshness gate** — regenerate and fail on dirty diff — so docs can't lag. The only hand-written content
is guidance prose (decision guide, do/don'ts), which is opinion, not values, and can't drift.

## Rule 2 — The required table of contents (checklist — the ⚠ items are what gets omitted)
**Foundations** (one page per family, mirroring the token tiers):
1. **Semantic colors** — the landing page; grouped by role (text / background / border / status /
   interactive) because that's how a developer chooses.
2. **Primitives** — separate, de-emphasized, with a "never use directly in product code" banner and a
   **used-by reverse index** (expand a primitive → every semantic that aliases it).
3. **Typography** — live specimens at real size/weight/line-height.
4. **Dimensions** — spacing / radius / size / border as tables: token + px + ×base-unit + usage.
5. ⚠ **Icons** — the full in-system icon set, shown at each size, **keeping the icon library's own
   names** so design ↔ code map 1:1; state which library, where the fork lives, and how to add a
   glyph. The set itself is built and governed by the `icon-system` skill; this page renders it.
6. **Elevation/shadows** (preview on light *and* dark — the #1 parity failure) and ⚠ **Motion** —
   duration/easing tokens with a play control **plus the `prefers-reduced-motion` behavior documented**.

**Components** (one page per component, one uniform template):
7. Live default instance + one-line purpose + copyable import path.
8. **Variant × state matrix** — every style × every state (`default / hovered / pressed / focused /
   disabled` + component-specific like `loading`, `error`), rendered as **real mounted components**
   (forced-state classes for hover/focus), switchable or side-by-side per theme.
9. **Props/API table** — generated from the actual prop types, never typed by hand.
10. **Tokens consumed** — which semantics this component uses, each linking back to its token page.
11. **Usage** — do/don't pairs + a11y notes (keyboard behavior, focus handling).
12. ⚠ **Lifecycle status badge** per component — draft / beta / **stable** / deprecated (deprecated shows
    its replacement + migration note).

**System pages:**
13. **"Which token do I use?" decision guide** — scenario → answer; the one hand-written page.
14. ⚠ **Changelog** ("what's new" per token/component change) + **contribution path** (how to propose a
    new token/component and who approves — the governance seam).
15. **Global search** (token names **and resolved values**, so pasting a hex finds its token) + theme
    toggle for all previews.

If the system spans platforms (web + native), show the per-platform token name/snippet on each row
(`--color-…` / `Color.…`), generated from the same pipeline.

## Rule 3 — The token row (the per-token content model)
Every token renders as a row (not a bare grid tile):
**live swatch (both modes) · name (click = copy the paste-ready form, e.g. `var(--…)`) · alias reference
(clickable → jumps to the primitive) · resolved value(s) · usage description.**
Text/icon color tokens also get a **computed WCAG contrast badge** against their standard backgrounds
(compute it — see the `accessibility-testing` skill; never eyeball).

## Rule 4 — Docs are living, not launched
Wire into the workflow: regenerating docs is part of the token build; adding a component variant fails a
check until its matrix entry exists; deprecations stay visible (struck-through + replacement) until a
repo-wide usage grep is clean; review the hand-written guidance whenever the design rules change.

## Common Mistakes
| Mistake | Fix |
|---|---|
| Hand-typing token values into the docs page | Generate a manifest from the token source; CI freshness gate |
| Omitting icons / lifecycle badges / changelog | Rule 2 is a **checklist** — every numbered item present or explicitly N/A |
| Screenshot or static-styled component examples | Mount the real components; force pseudo-states with parallel classes |
| Token grid of bare swatches | Use the **row** model: swatch + name + alias reference + resolved + usage |
| Light-theme-only previews | Every preview renders in both modes; shadows and status colors regress in dark |
| Docs shipped once, never maintained | Freshness gate + variant-coverage check + deprecation flow (Rule 4) |
