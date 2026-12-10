---
name: design-system-completeness
description: Use when verifying a design system or token set is complete and nothing is missing — before shipping a token migration/rename, after building semantics, or when asked "is this complete / what's missing / did we cover everything / verify the design system". Triggers include "audit completeness", "check coverage", "is anything missing", "verify the system against the taxonomy".
---

# Design System Completeness

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> Completeness is measured against what Figma specifies, not against what code happens to contain. A token family that exists in code and not in Figma is not evidence of completeness — it is an unowned value.


## Overview
A completeness check answers **"what's missing"** — which is *not* the same question as "does what's
here look coherent." The defining failure: you enumerate the tokens that exist, they form a tidy
self-consistent set, you call it complete — while whole property families the UI actually uses (icons,
links, focus rings, text selection, overlays) never had a token to begin with, so they are **invisible
to any "review what's here" pass**. They have no row to show up in.

## The one rule that prevents the miss
**Drive from the taxonomy checklist, never from the existing token list.** Walk each axis below and ask
"is every *used* member present?", searching the real UI for usage. Do **not** start from the tokens you
have and check they look fine — the existing set is the thing *under test*, not the spec. Anchoring on
what exists is exactly how implicit usage (a `currentColor` icon, a `::selection` rgba, a focus ring in
a `box-shadow`) stays missing. *(This skill exists because that anchoring shipped a token migration that
silently dropped icon/link/focus/selection/overlay.)*

## The completeness sweep — each axis is a checklist, checked against real usage
*"Usage" depends on project stage: an **existing product** → grep the actual UI code (patterns below);
**greenfield / design-first** → check against the planned screens and component list, say so in the
report, and re-run against real code once it exists. Never skip an axis because there's nothing to grep.*
1. **Property axis** — `background · text · icon · border · link · focus · overlay · selection`. For
   each: is there a family, AND is every *used* instance tokenized? Grep the UI for the implicit usage
   that proves a property is in play — a value found here but not tokenized is a **gap**, not an omission:
   - icon → `currentColor`, `stroke=` / `fill=`, inline `svg`
   - link → `<a`, `text-decoration`, `:visited`
   - focus → `:focus-visible`, `outline`, focus `box-shadow`
   - selection → `::selection`
   - overlay → modal/drawer/scrim backgrounds, `rgba(0, 0, 0,` / `backdrop`
2. **Role axis** — `neutral · brand · info · success · warning · danger` (+ product roles) present on
   each property that needs them.
3. **Emphasis axis** — `bold / subtle / subtlest` wherever visual hierarchy exists (not collapsed to one).
4. **State axis** — `default` + the interaction states components actually use
   (`hovered / pressed / selected / focused / disabled`). A state set in component CSS but not tokenized
   is a gap — harvest it.
5. **Dimension families** — `spacing / border-radius / size / border` all aliasing **one** `dimension-{n}`
   primitive scale; no independent raw px.
6. **Tiers / aliasing** — primitives → semantics → optional component tier; **no semantic or component
   token holds a raw hex/px** (only genuinely computed alpha/overlay may); no duplicate value+purpose.
7. **Promotion candidates** *(the missing-semantic radar)* — scan component tokens (`btn-*`, `card-*`)
   and per-component CSS colour overrides, **including one-off dark-mode overrides**, for any value or
   relationship that **repeats across components or encodes a brand/role/emphasis/elevation concept**.
   Each is a **latent semantic** — flag it and **suggest promoting it up a tier**, named by
   context·role·emphasis·state (e.g. a `card-title` dark override → `text-neutral-bold-on-elevated`), so
   the pattern lives once at the semantic layer and every component aliases it. A component token that
   isn't genuinely local is an incompleteness in the *semantic* tier, not a finished thing. (Heavy use of
   per-component dark overrides = the semantic layer is under-built — recommend richer semantics, not more
   component tokens.)
8. **Type** — text styles cover heading + body roles, size/line-height bound to tokens.
9. **Theme parity** — every semantic resolves in **every mode** (light/dark/…); none mode-missing.
10. **Platform parity** — multi-platform pipelines (web + native) emit every token to each target.
11. **Build succeeds** — run the production build (not the dev server, which tolerates what the
    production compiler rejects); completeness is measured on an artifact that ships. TypeScript,
    ESLint, and every token gate were once all green while production deploys failed for a day
    because a CSS `composes` declaration on a non-simple selector panicked the bundler — no
    token-level check can see this when every token is correct. **A design system that cannot
    build is not complete at any percentage.** Treat a red build as a blocking gap that outranks
    every other axis, not as a row in the table.

## Output: a gap report
A table — **Axis · Expected · Present · GAP (specific missing items) · Severity** — then a one-line
verdict: `COMPLETE`, or `N gaps` highest-severity first. Name the **exact** missing tokens
(`color-icon-neutral-bold-default`), never "needs more states".

## Related skills
Pair with **interface-inventory** (usage → components), **design-tokens** (the taxonomy & naming this
verifies against), and **accessibility-testing** (its focus/contrast sweep overlaps the property check).

When the audit surface is larger than one pass can hold, load
[auditing-at-scale.md](references/auditing-at-scale.md) for the dispatch method: the mechanical baseline
to establish before spending any model time, file-partitioning for coverage-by-construction plus
cross-cutting lenses, the finding contract (verbatim snippet + proposed token + tokenExists), mechanical
re-verification of what comes back, and why "violation" and "missing token" must be separate lists.

## Common Mistakes
| Mistake | Fix |
|---|---|
| Listing what exists and judging coherence | Walk the taxonomy checklist against **usage**; coherence ≠ completeness |
| Anchoring on the current token set | Drive from the axis checklists; the existing set is under test, not the spec |
| Missing implicit property families (icon/link/focus/selection/overlay) | Grep for `currentColor` / `::selection` / `:focus-visible` / scrims / `<a>` — implicit usage still needs a token |
| "States are a component concern" | A component that sets a hover/disabled colour reveals a missing **state token** |
| Component tokens / per-component dark overrides treated as finished | A value that repeats or is brand-driven is a **latent semantic** — flag it for promotion (name by context·role·emphasis·state) |
| Checking one theme or one platform | Parity is completeness — every mode, every target |
| Trusting green token gates without verifying the production build | A design system that cannot build is not complete at any percentage — run production build (not dev server); outranks every other axis |
