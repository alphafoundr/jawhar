---
name: component-composition
description: 'Use when building or debugging design-system molecules: CSS modules that use composes, classes silently missing from the production bundle under Turbopack, focus-ring or placeholder state selectors. Triggers: composes, Turbopack, focus ring.'
---

# Component Composition

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> A component here **implements a spec that already exists in Figma** — its variants, states and tokens are read from there, not invented at the keyboard. A state that exists in code and not in Figma is drift, even when it looks right.


## Overview

A design system's molecule tier fails in a way tokens never do: the shared base is **correct**, the call
site **looks correct**, and the class never arrives at the element. Types, lint, and every token gate
are blind to it.

**For anything a bundler transforms, verify at the OUTPUT layer. Source-level review cannot see a silent drop.**

This principle is this skill's spine. It governs CSS Modules, but generalises across every compilation
step: Tailwind content-scan purging, CSS-in-JS static extraction, PostCSS `@apply`, styled-components
generated class names, and Sass `@extend`. When a compiler transforms declarations into class lists,
valid source is not proof of delivered styling. Verification must happen on the emitted artifact.

At the token tier, values are raw data. At the molecule tier, styles are assembled through bundler
mechanisms (`composes`, mixins, utilities). If the compiler drops a reference during resolution, the
DOM element renders unstyled without throwing a single runtime error or build diagnostic.

## The three faults

All three are compiler behaviour, not developer error. Each one is silent, and two of them leave the
source looking exactly right.

### 1. Self-name collision
A CSS Module class named `badge` declaring `composes: badge from global` causes the compiler to resolve
the identifier `badge` to the **local** scoped class rather than the global primitive. The global class
is silently dropped from the export map. No syntax error is emitted; no compiler warning is logged.

```css
/* BROKEN: local class name shadows global primitive */
.badge {
  composes: badge from global;
  background: var(--surface-badge);
}
```

**A local class may never share a name with a global class it composes.** Rename the local class to
`badgeBase`, `badgeRoot`, or a specific variant name to prevent the collision.

### 2. Unflattened transitive chains
Compilers like Turbopack do not flatten transitive composition chains across local rules. Given a parent
class `.btnSecondary { composes: btn btn-tertiary btn-small from global; }` and a leaf class
`.btnDanger { composes: btnSecondary; }`, the emitted export for `btnDanger` contains only its own
scoped hash and `btnSecondary`'s hash. It omits `btn`, `btn-tertiary`, and `btn-small`.

```css
/* BROKEN: leaf relies on parent to inherit global primitives */
.btnSecondary { composes: btn btn-tertiary btn-small from global; }
.btnDanger { composes: btnSecondary; color: var(--text-danger); }

/* FIXED: leaf declares all global primitives directly */
.btnDanger {
  composes: btnSecondary;
  composes: btn btn-tertiary btn-small from global;
  color: var(--text-danger);
}
```

Two declarations, not one: `from global` binds to the **whole declaration**, so a single line mixing a
local class with global ones asks the compiler for a global `btnSecondary` that does not exist. Local
and global composition are always separate lines.

**Every leaf must compose global primitives directly** rather than relying on inheritance through local parents.

### 3. A non-simple selector breaks the build
`composes` is legal only in a rule whose selector is a **single class**. `.a, .b { composes: x; }` and
`.parent .child { composes: x; }` are both invalid, and Turbopack panics on the first one it meets and
stops.

Stopping is what makes this expensive: the panic **hides every offender after the first**, so
fix-and-rerun reports a count of 1 when the real count is 2. **Census every site before you fix any
site.** This one reached production and broke deploys for a full day while lint, typecheck and every
token gate stayed green.

## The compiled proof

The export map emitted by the bundler is the **only place** where collisions and dropped chains are
observable. Source code looks identical in working and broken states.

```text
BEFORE:
  mediaTypeBadge: "admin-module__4WpgRW__mediaTypeBadge badge"                      <- control: global present, works
  badgeActive:    "admin-module__4WpgRW__badgeActive admin-module__4WpgRW__badge"   <- collision: global dropped
AFTER:
  badgeActive: "...badgeActive ...badgeBase badge"
  btnDanger:   "...btnDanger ...btnSecondary btn btn-tertiary btn-small"
```

In the uncompiled source, `badgeActive` declared its composition cleanly. In the emitted JavaScript
dictionary, `badge` was entirely absent. Only inspecting the compiled output layer exposed the silent drop.

## Reading the symptom: a missing class is not an override

The two look identical in a screenshot and lead to opposite fixes, so read the symptom before touching
anything.

- **What shipped:** status pills with the right token colours, no padding, no border-radius, and
  mixed-case text where the global `.badge` sets `text-transform: uppercase`.
- **The tell is the mixed case.** Nothing overrode `text-transform` — the rule never arrived.
  **A subset of properties applying is an override; none of them applying is a missing class.**
- **The fix you must not make:** adding padding, radius and `text-transform` to the leaf, because the
  source genuinely looks correct. It duplicates the primitive, buries the divergence permanently, and
  leaves both faults live for the next component that composes the same base.

## The workflow

**1. Census every site before you fix any site.** Sweep all module files for non-simple selectors,
shadowed names and transitive chains, and write down the totals. A fix-and-rerun loop against a
compiler that panics on the first offender tells you the count is 1 when it is 2.

**2. Name local classes so they cannot shadow.** No local class may share a name with a global it
composes. Suffix them — `badgeBase`, `cardSurface` — and the collision becomes structurally
impossible rather than a thing to remember.

**3. Compose globals directly on every leaf.** If a variant needs the base, the tier and the size,
its own rule lists all three. Never let a local parent carry globals downward; it doesn't.

**4. Read what the build emitted.** Diff the emitted class map against a call site you know works —
that control is the whole diagnostic. [references/output-layer.md](references/output-layer.md).

**5. Give each state its own mechanism.** Border carries the component's state, outline is keyboard
focus, and the states are ordered as a ladder. [references/state-encoding.md](references/state-encoding.md).

## The gate

A rule nothing enforces expires with the person who wrote it. Three checks, each mutation-tested:

1. **Non-simple selector** — a `composes` in any rule whose selector is not a single class.
2. **Self-name collision** — a local class name that shadows a global it composes.
3. **Unflattened chain** — a leaf composing a local parent that holds globals, without re-declaring them.

The passing line must name the census size:

```text
155 composes rules, every selector simple, no name shadows a global.
```

**A gate that prints only "OK" cannot be distinguished from a gate that scanned nothing.** And a gate
nobody has watched fail is not evidence — re-introduce each defect, watch the check go red with the
count you expect, then remove it.

## Common Mistakes

| Mistake | Fix |
|---|---|
| Giving a local class the same name as a global primitive | Suffix local classes (`badgeBase`, `badgeRoot`); never shadow globals |
| Relying on transitive composition across local classes | Declare all global classes directly on every leaf selector |
| Fixing panics one by one with fix-and-rerun | Census the entire codebase first; compiler panics hide downstream bugs |
| Re-declaring missing styles on broken leaf classes | Fix the bundler composition mapping; never duplicate primitive styles |
| Assuming passing lint/typecheck proves classes render | Inspect the emitted export map; source analysis cannot see compiler drops |
| Allowing gates to exit 0 without printing census count | Print scanned rule count ("155 composes rules"); prevent silent no-ops |
| Stacking box-shadow over focus-visible outlines | One mechanism per job; outline is keyboard focus and nothing else |
| Selecting empty inputs without a placeholder carrier | A state with no selector does not exist — give it one (`placeholder=" "`) |

## Related Skills

- `design-tokens` — the upstream foundation providing raw values that molecules compose
- `value-preserving-migration` — running large-scale codemods across transformed component call sites
- `accessibility-testing` — validating keyboard focus outlines and measured surface contrast
