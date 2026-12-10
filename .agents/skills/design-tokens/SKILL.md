---
name: design-tokens
description: Use when creating, structuring, naming, or auditing design-system tokens — primitive and semantic color, dimension (spacing/radius/size/border), or type — whether emitting Figma variables or a tokens.json/CSS pipeline. Triggers include "set up tokens", "generate primitives/semantics", "name these tokens", "build a color/spacing scale", or reviewing tokens for consistency and contrast.
---

# Design Tokens

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference.
>
> A token's name and value are decided in Figma and land here as a pipeline, not the reverse. When this skill's taxonomy and a Figma variable disagree, fix the variable in Figma first, then regenerate — do not quietly encode a different value in `tokens.json`. **Typography is the one exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the browser and pushed to Figma as text styles. See the type section below.


## Overview
A token system is **two tiers with one taxonomy**: **primitives** (raw values, named by *what they
are*) that **semantics** (named by *what they're for*) **alias**. Changing a primitive cascades.
Without an enforced taxonomy, every agent invents a *different* competent structure — defeating the
point of tokens. This skill imposes one structure so output is consistent across people and projects.

This skill is self-contained: the structural rules and the dimension scale below are the reusable
defaults. Concrete *color* values are project-specific — you supply the brand color and the ramps
generate around it; do not hardcode another product's hexes.

## Authority — whose rules win
Precedence, highest first:

1. **The human's explicit instruction** in this conversation.
2. **This skill's structural rules** — the taxonomy, two-tier aliasing, the property checklist, the
   validation pass.
3. **A host tool's *mechanical* conventions** — naming casing, scope patterns, collection layout, how
   to call the API.
4. Tool defaults.

Tool skills (`figma-use`, `figma-generate-library`, Token Studio, Style Dictionary…) instruct you to
**match the file's existing conventions**. That instruction governs **mechanics, not taxonomy**. It
never authorises:

- a semantic aliasing another semantic,
- a semantic holding a raw value,
- a missing property family,
- names outside `property.role.emphasis.state`.

**A file that does those things has defects, not conventions.** Copying them propagates the defect
and makes it look sanctioned.

**When a local pattern conflicts with a rule here, say so out loud.** Name the conflict, name the rule
you're applying, and let the human overrule you. Silently adopting the local pattern is the failure
mode — it's how a system inherits a broken idea that nobody can trace back to a decision.

> *Worked example.* A file had every `icon/*` semantic aliasing its `text/*` twin. `figma-use` says
> match existing conventions; this skill says semantics alias primitives. The correct move was to
> surface the conflict. The move actually taken — follow the local pattern and add two more coupled
> tokens to it — silently welded shut the ability to ever give icons their own optical weight.

## Reference material
| Doc | Load when |
|---|---|
| [dual-mode-color.md](references/dual-mode-color.md) | building or auditing a ramp that serves light **and** dark mode — chroma vs saturation, where the tint lives per mode, accent tails, gradients, measured data from two shipping systems |
| [property-semantics.md](references/property-semantics.md) | naming a token or deciding its family — icons vs text, ink-on-fill, action vs destination, interaction states |
| [failure-modes.md](references/failure-modes.md) | auditing an **existing** token system — the bugs that look correct in review because nothing errors: shorthands dropped whole, `color-mix()` blanked, size-only type scales, drift checks that diff generated against generated, emitted-but-unconsumed tokens misread as dead, transient vs sustained state conflation |

## Color propositions are decided on rendered UI — the proposal protocol
Whenever a color value is being *chosen or changed* — a new ramp, a re-tint, a saturation move,
anything a human must approve (as opposed to a value-preserving rebind) — run this protocol
unprompted; do not wait to be asked for visuals:

1. **Build the test bed before asking anything.** In the design tool, create (or reuse) a
   dedicated exploration page holding ~5 realistic, content-complete UI sections — e.g. a
   dashboard with stat cards + list rows in every state, pricing tiers with buttons, a card
   grid, a form with default/focused/placeholder/disabled inputs, a marketing band. Real copy,
   real components, both modes. Swatch rows and chroma charts support the math; **the human
   decides on these frames, never on swatches alone.**
2. **Variations, lettered, one axis at a time.** Generate 3–4 candidates that walk the single
   decision axis (e.g. chroma peak ×1.0 / ×0.65 / ×0.45 / ×0.28), apply each to a full copy of
   the test bed, label them A/B/C/…, and ask for a pick. Bracket the sweet spot — don't build
   the obvious extreme the human can already imagine (pure neutral, full saturation).
3. **Dual-mode structure ships in the first proposal.** If the ramp serves light + dark, the
   density rule (~5–6 fine steps per surface tail; step count is an output) and the rest of
   dual-mode-color.md are applied in the *initial* ramp, not offered later as an upgrade.
4. **Derive, never eyeball.** New steps come from the measured curve — L structural, hue fixed
   per family, C interpolated, S computed. RGB midpoints and hand-picked hexes are not
   acceptable, even as placeholders.
5. **Annotation never introduces foreign hues.** Flagging "new" steps in a chart about grays
   with the brand orange makes annotation read as data. Mark with labels, outlines, or weight;
   paint marks with the literal values under discussion.
6. **Screenshot every canvas write immediately, at a resolution where labels are readable,**
   and name every frame at creation. A full-page thumbnail is verification theater — inspect
   the node you just made before reporting it.

## Typography propositions — same protocol, its own axes, in this order
Run each axis on the rendered bed, lettered, one at a time. The bed is the type-critical version of
the UI test bed: hero with the signature headline, section title + paragraphs + subhead + list +
pull quote, cards, a stats row with numerals, buttons in sizes and states, inputs with helper/error
text, a popup, a mobile-density card, a creative type moment.

1. **Family strategy** — which faces play which roles (A ships-today … D alternatives).
2. **Body face, side by side — never by tab-switching.** Equal-size columns at 16 / 14 / 13 / 12
   with *measured* metrics computed in the page (x-height, cap height, average width, characters
   per 65ch via canvas `measureText`), an optical-equivalence row, the mobile density card, and the
   headline pairing. **Judge on long text.** A display grotesque reads fine in a two-line lede and
   fails in a paragraph — a short sample will approve the wrong face. The usual outcome is a rule,
   not a family: *the display face for what is glanced at, the text face for what is read.*
3. **Scale as triples** (size + leading + tracking per step), several candidates applied live with
   a generated scale table. **Size depends on the face**: a taller-x-height face re-bases one size
   down (16 → 15); when the reading face changes, the rebase goes with it.
4. **Weight reservation.** The heaviest cut earns its place by being rare: one H1 per page, upright
   bold with the italic signature a step lighter. A second bold on the page is either a named
   exception ("the page's single statement section — and then not the hero") or a violation.

Mechanics learned the hard way — **this is the named typography exception to Rule 0.** The Figma
Plugin API cannot load local or brand font files: the sandbox exposes its own font list (1,938
families in the case that taught us this, and neither brand face), `loadFontAsync` throws for
anything it cannot resolve, and cloned text can only be recoloured. An agent therefore cannot set,
measure or compare type in a face Figma does not have — the work is not merely awkward there, it is
impossible.

So **type is chosen in the browser**, which is also simply the better tool for it: build the bed in
**HTML with the real webfont files embedded as data URIs**, where the shipping faces render exactly
and `document.fonts` plus computed styles make every candidate measurable. Then hand Figma the
result as text styles, built where the fonts exist. The browser is the authority for type; Figma
receives it. Colour, variables and components are unaffected and stay Figma-first. Verify with `document.fonts` and computed styles, not screenshots. Three CSS traps: a
container that sets a `--font` variable must also set `font-family: var(--font)` (inheritance does
not re-read the variable); a `font: inherit` shorthand later in the cascade silently undoes a role
rule; the same URL does not reload — cache-bust before reading state, or a stale tab click reads as
a broken default.

## A complete token deliverable has these layers, in order
Produce all of them. Omitting a layer (especially the dimension-primitive layer or the validation
pass) is the most common failure.

1. **Scope** — what does the system actually need? If auditing an existing UI, **inventory it first**
   (catalog every instance of a component → typed properties → focused sets; use the
   `interface-inventory` skill if present). Don't invent scales the product won't use. *Don't inflate —
   start 3–4 stops, expand on demand.*
2. **Primitive colors** — `color.{family}.{scale}`, numeric ramp 50→900 (light→dark).
   - **gray = full ramp**, anchored `50` = near-white, `900` = darkest. The workhorse
     (bg/text/border/icon).
   - **Neutral temperature — one decision, ask before building the gray ramp(s).** If the product has
     (or will have) light + dark modes, the neutral hue strategy is a *brand value* the taxonomy can't
     derive — elicit it as a single question with a default:
     - **Shared-hue (default):** ONE gray ramp; both modes alias it, each from its opposite tail.
       Same temperature in both modes = one material, lit differently (e.g. warm ivory light / warm
       charcoal dark). Simplest, and keeps dark mode looking *dark* rather than tinted.
     - **Shifted-tone (opt-in):** TWO ramps when the modes intentionally differ in temperature. Name
       them by **what they are** (`gray-warm` / `gray-cool`), never by where they're used
       (`gray-light` / `gray-dark`) — modes decide usage, in the semantic layer.
   - **Density where the mode lives.** Each mode needs **~5–6 finely-spaced steps in the tail it uses
     for surfaces** (steps close enough that stacked surfaces differ subtly); the middle of the ramp
     can stay coarse. "About 10 steps" only works for single-mode products — for dual-mode, step
     count is an *output* of this rule. Add half-steps (`150`, `750`, `850`…) at the tails instead of
     inflating the whole ramp uniformly.
   - **Channel-decomposed storage (recommended for CSS pipelines):** emit primitives as bare
     `H S% L%` triplets (hex stays the human-readable source; the generator derives triplets). This
     makes alpha variants free at point of use (`hsl(var(--gray-500) / 0.5)`) and lets the whole
     neutral system be re-tempered by shifting one hue/saturation, without re-picking every hex.
   - **Think in chroma, write in saturation.** `chroma = (1 − |2L − 1|) × S × 255`. `S` is a share of
     the colour *available at that lightness*, not an amount — `260 7% 8%` and `260 20% 97%` carry the
     same tint. Design the chroma curve (a hill: 0 at white → peak in the midtones → 0 at black) and
     let `S` fall out. Never compare two `S` values at different lightnesses. **Desaturating a grey
     raises its luminance** (blue is only 7% of perceived brightness), so any saturation change needs
     a contrast re-check.
   - **Modes re-alias; they never transform values.** A uniform lightness shift gives mud; a lightness
     mirror (`L → 100−L`) inverts elevation, turning the lightest card into the darkest. Name surfaces
     by **elevation** so one name serves both modes. Dark's lightest surface never reaches pure black.
   - **Tint placement is mode-asymmetric** — light mode puts the tint in the *paper*, dark mode puts it
     in the *ink*; both borrow the ramp's light tail. See
     [dual-mode-color.md](references/dual-mode-color.md) before choosing dark-surface chroma.
   - **brand = ~5 steps** (100/300/500/700/900), `500` = the brand color.
   - **accents** (success/warning/danger/info) = **3–5 steps for single-mode**. **Dual-mode accents
     need both tails** — a deep step (~L12–17) for the dark subtle background, a light step (~L70–80)
     for dark ink, and a dark-enough step (~L24–38) for light ink (`500` is usually too light to carry
     text on a near-white canvas). Missing tails are why people paste raw vivid values into dark slots.
     Never let brand compete with accents (keep success-green distinct from a green brand, etc.).
3. **Semantic colors** — `color.{property}.{role}.{emphasis}.{state}`, each **aliasing** a primitive:
   - **property:** background · text · icon · border · link · focus · overlay · selection — **this is a
     completeness checklist, not a menu.** Build *every property the UI uses*, including ones currently
     expressed implicitly: an icon on `currentColor` still needs `icon`; a `::selection` rgba still needs
     `selection`; a focus ring, link underline, or modal scrim still need `focus` / `link` / `overlay`.
     Building only the 2–3 properties that already have token names (`background/text/border`) and
     leaving the rest as magic values is the most common silent gap.
   - **role:** neutral · brand · info · success · warning · danger · inverse · **on-{fill}**
     (`on-brand` = ink sitting on a brand fill — a *relationship*, so it is **mode-invariant**, unlike
     `inverse` which flips per mode. Ship two: a light ink for dark fills, a dark ink for light fills.)
   - **emphasis:** bold · subtle · subtlest *(create hierarchy — do not skip this axis)*
   - **state:** default · hovered · pressed · selected · focused · disabled · visited
     *(`hovered`/`pressed` are **transient** — never bind a resting element to them. Build hover even
     for touch-only platforms: the token belongs to the system, the platform decides if it can fire
     one. On touch, `pressed` is hover's equivalent.)*
   - **Semantics alias primitives — never other semantics.** `icon/… → text/…` is the usual violation;
     it looks like de-duplication but structurally forbids the families from ever diverging, and they
     must (optical mass, and different WCAG floors: 4.5:1 for text vs 3:1 for non-text graphics). See
     [property-semantics.md](references/property-semantics.md).
   - **Selection is a state, not an emphasis level** — put it on the neutral background family, not on
     an elevation token, so nav items, tabs and sidebar rows share one token. Actions get brand
     tokens; destinations get neutral + `selected`. The test: does it *do* something or *go* somewhere?
   - Build **one mode first** (e.g. dark), name the collection mode, add the other mode as a second
     mode that re-aliases primitives. **Modes are pure semantic remapping:** a primitive never changes
     value across modes — switching mode may only change *which* primitive a semantic aliases. That
     includes dark-mode text: alias opaque steps from the light tail of the ramp (`gray-50/100/200`…),
     not `rgba(255,255,255, .x)` washes — alpha whites render muddy over tinted surfaces and break the
     aliasing rule. RGBA only for overlays/scrims/selection. *(Flatter intent names like
     `bg.surface-2` / `text.secondary` are acceptable for smaller systems — but keep the **emphasis**
     and **state** axes somewhere, or interaction states drift into component code.)*
   - **Brand may express differently per mode — through aliasing, never a forked ramp.** Dark mode
     legitimately points brand ink at lighter steps and large brand fills at a lighter, less-chromatic
     step. White-ink action buttons are bracketed by contrast into near-identical values across modes;
     the escape is dark ink on a bright fill, not a second palette. See dual-mode-color.md §7.
4. **Dimension primitives** — **one** scale all of spacing/radius/size/border share: `dimension-{n}`
   where **value = n × 4px** (root `dimension-1` = 4px); half-steps `dimension-{n}-5`, hairline
   `dimension-0-25` = 1px. Bands: **fine** +2px (0→24), **balanced** +4px (28→64), **coarse** +8px
   (72→96), plus `dimension-999` (full/pill). **Do not jump straight to a spacing scale — semantics
   alias these**, so one change cascades.
5. **Semantic dimensions** — alias the dimension primitives. Recommended default scale:

   | `border-radius-*` | none | sm | md | lg | xl | 2xl | full |
   |---|---|---|---|---|---|---|---|
   | px | 0 | 4 | 8 | 12 | 16 | 24 | 999 |

   | `spacing-*` | none | xxs | xs | sm | md | lg | xl | 2xl | 3xl | 4xl | 5xl | 6xl | 7xl |
   |---|---|---|---|---|---|---|---|---|---|---|---|---|---|
   | px | 0 | 2 | 4 | 6 | 8 | 12 | 16 | 20 | 24 | 32 | 40 | 48 | 56 |

   | `size-*` (fixed w/h; **starts at 12, not 0**) | xs | sm | md | lg | xl | 2xl | 3xl | 4xl | 5xl |
   |---|---|---|---|---|---|---|---|---|---|
   | px | 12 | 16 | 20 | 24 | 32 | 40 | 48 | 56 | 64 |

   `border-*` is **meaning**-named, not scale: `none` (0) · `thin` (1) · `default` (2) · `thick` (4).
6. **Type → text styles, not variables.** Bind dimension/number values to size + line-height.
   Headings 1:1 contextual (`heading/display|title|subtitle|body`); body t-shirt × weight
   (`font/body/{size}/{weight}`), 3–5 sizes. Add a usage description to each style.
7. **Refactor pass** — normalize any ad-hoc names to the taxonomy above; values unchanged.
8. **Validation report** *(required — agents skip this)* — check and state results for:
   **completeness** (drive from the property checklist in step 3, not from the tokens you built — grep
   the UI for `currentColor`, `::selection`, `:focus-visible`/`outline`, scrim `rgba(0,0,0,`, and `<a>`;
   any implicit usage with no token is a gap — see the `design-system-completeness` skill if present.
   *If no UI exists yet (greenfield): check each property against the planned screens/components instead,
   state that the check was plan-based, and re-run the sweep once real UI exists*),
   **contrast/WCAG** — **resolve, never read names.** Walk every semantic through its alias chain to a
   concrete colour **per mode**, then compute. Names lie: an audit done this way found all seven accent
   roles in a shipping system at contrast **1.00** in dark mode (the "subtle background" held the same
   value as its own text) while every token *name* looked correct. Check, at minimum: every text/icon
   pairing against **both** the canvas **and** its own role background; **3:1** for UI-component and
   icon-only surfaces (1.4.11) as distinct from 4.5:1 for text (1.4.3); gradients on their **worst
   stop**, never the average. The `accessibility-testing` skill computes these.
   **naming consistency** (every token fits the taxonomy),
   **aliasing** (no semantic holds a raw hex/px, **and none aliases another semantic** — each references
   a primitive; the only exception is genuinely computed overlays/alphas),
   **duplication** (no two tokens with the same value+purpose).
   **Prove the writes.** Read each mutation back in the same pass and report before→after. "Wrote it"
   and "silently no-op'd" look identical if you only log successes.
   **Deprecate before deleting.** Sweep every page/node/style for bindings first, and check whether the
   collection is exposed for publishing — an unreferenced token may still have external consumers.

## When a component needs a value the semantics don't have — promote, don't proliferate
Before minting a **component token** (Tier 3: `btn-*`, `card-*`), run the escalation ladder. Most
"I need something custom *here*" is a **missing semantic**, not a true one-off — and naming the need
usually reveals it:

1. **Use the global semantic** if one fits.
2. **Promote to a semantic** when the need is *not* unique to this component. Ask *"what is this colour
   FOR?"* — the answer (context · role · emphasis · state) **is** a semantic name
   (`text-neutral-bold-on-elevated`, `background-brand-subtle-hovered`). Promote if **≥2 components**
   would want it, or it encodes a brand/role/emphasis/elevation concept. Create it once; components alias it.
3. **Component token only when genuinely local** and non-recurring — and it still **aliases** a
   semantic/primitive **per mode**, never a raw hex.

**Dark-mode divergence is the usual trigger.** When a component must differ in dark (a card title that
shouldn't be the global white `text` in dark), that's a per-mode alias: light → semantic A, dark →
semantic/primitive B. First check it isn't a missing semantic the *whole* dark theme wants — proliferating
per-component dark overrides means the semantic layer is under-built.

**Already made a component token (or a one-off CSS override)?** Reverse the ladder: if its value or
relationship repeats or is brand-driven, it's a **latent semantic** — **suggest promoting it** to a
semantic and re-aliasing the component. Components are brand-specific too; they still ride the system.

## Notation is the team's choice; the structure is not
Segments may join with dots (`color.background.brand.bold.default`, Token Studio) or kebab
(`--color-background-brand-bold-default`, CSS). Keep the **segments and their order** regardless.

## Mechanics: don't hand-build variables
Use the existing Figma plugin skills to *write* the result — **`figma-generate-library`** (variables/
collections/modes), **`figma-use`** (Plugin API). Or emit a `tokens.json` for a build step that
generates CSS (and/or native) — when a generated artifact must byte-match a baseline, regenerate and
diff rather than hand-editing. This skill governs the *taxonomy and completeness*; those do the writing.

## Common Mistakes (from real baseline runs)
| Mistake | Fix |
|---|---|
| Jumping to a spacing scale (`space.md`), no dimension primitives | Build the `dimension-{n}` root first; spacing/radius/size **alias** it |
| Ad-hoc semantic names (`bg.surface`, `brand.solid-hover`) | Use `property.role.emphasis.state`; fold hover into the **state** segment |
| Dropping the **emphasis** axis (bold/subtle/subtlest) | Keep it — it's how UI hierarchy is expressed |
| No validation pass | Always end with the completeness/contrast/naming/aliasing/duplication report |
| Built only `background`/`text`/`border` (the named families); `icon`/`link`/`focus`/`selection`/`overlay` left as `currentColor` or magic rgba | Property axis is a **completeness checklist** — sweep the UI for implicit usage; every used property gets a family |
| Minting a `card-title-color` component token (or one-off dark override) for a need other components share | **Promote to a semantic** named by context·role·emphasis·state; component tokens are for genuinely local, non-recurring values and must still alias per mode |
| Inflating ramps "to be safe" | Accents 3–5 steps; expand only when the system demands it |
| One ~10-step gray ramp serving both light *and* dark mode (each mode left with ~3 usable surface steps) | **Density where the mode lives** — ~5–6 fine steps per mode tail, coarse middle; add tail half-steps, don't inflate uniformly |
| Dual ramps named by usage (`gray-light` / `gray-dark`) | Name by what they **are** (`gray-warm` / `gray-cool`); the semantic layer decides where each is used |
| Building dual-temperature ramps (or a single ramp) without asking | Neutral temperature is a **brand decision** — elicit shared-hue vs shifted-tone (default: shared-hue) before generating |
| Dark-mode text as `rgba(255,255,255, .x)` washes | Alias opaque steps from the ramp's light tail; alpha is for overlay/scrim/selection only |
| Hardcoding `white`/`black` on a colored fill | Use an `on-{fill}` token (mode-invariant), not `inverse` (which flips per mode) |
| Semantic token (incl. dark-mode) holds a raw hex/px | Every semantic must reference a primitive; add the primitive if missing. A raw value is usually **hiding** a defect, not just untidy |
| `icon/*` aliasing `text/*` "because the values match" | Semantics alias **primitives**. Aliasing forbids optical compensation forever — real systems diverge icon from text in most rows |
| Copying a file's off-taxonomy pattern because the tool skill said "match existing conventions" | That instruction covers **mechanics, not taxonomy**. Surface the conflict, state which rule you're applying, let the human decide |
| Comparing two `S` values at different lightnesses | Compare **chroma** = `(1 − |2L − 1|) × S × 255`. `S` is a share of what's available, not an amount |
| Making dark surfaces achromatic because "dark mode is desaturated" | Only below L≈8%. The *visible* dark surfaces of one reference are `60 2%`; another ships `0 0%`. It's a brand choice — **ask** |
| Generating dark mode by mirroring or shifting lightness | Modes re-alias by role. Mirroring inverts elevation; shifting gives mud |
| Expressing selection with an elevation token (`surface-2`) | Selection is a **state** on the neutral background family; elevation retuning will break it |
| Selection shown by background alone | Carry it on ≥2 channels — background **and** ink weight |
| Binding a resting element to `hovered`/`pressed` | Those are transient. A resting appearance needs `default` or `selected` |
| Skipping hover tokens "because it's mobile" | The token belongs to the system; the platform decides if it fires. `pressed` is touch's hover |
| Judging a gradient by its midpoint | Contrast is governed by the **worst stop** |
| Assuming gradients can't be mode-aware | Bind **per stop** — stop-level aliases often work where paint-level binding refuses |
| Reporting success from a write you didn't read back | Log before→after per mutation; silent no-ops look identical to successes |
| Presenting a ramp/palette proposal as swatch rows and asking for approval | Build the ~5-section UI test bed, apply every lettered candidate to it; the human decides on rendered UI |
| Marking "new"/"changed" steps in a gray chart with a brand color | Annotation must not introduce hues foreign to the subject — flag via labels/outlines/weight, paint marks with literal values |
| Proposing a dual-mode ramp at legacy density, offering tail half-steps "later" | Density-where-the-mode-lives is part of the FIRST proposal; step count is an output of the rule |
