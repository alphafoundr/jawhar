# Dual-mode colour — the method

> Part of the [design-tokens skill](../SKILL.md). Load when building or auditing a colour ramp that
> serves light **and** dark mode. The method here is universal; every concrete value is evidence from
> a measured system, not a prescription. Supply your own hue.

---

## 1. Chroma is the honest unit — saturation is only notation

```
chroma = (1 − |2L − 1|) × S × 255
```

`S` is a percentage **of the chroma available at that lightness**, not an amount of colour. The
multiplier collapses at both ends of the lightness axis, so the same visible tint needs wildly
different `S` values:

| L | multiplier | `S` for chroma ≈ 3 |
|---|---|---|
| 4% | 0.08 | 15% |
| 8% | 0.16 | 7% |
| 17% | 0.34 | 3.5% |
| 50% | 1.00 | 1.2% |
| 90% | 0.20 | 6% |
| 97% | 0.06 | 20% |

`260 7% 8%` and `260 20% 97%` carry the **same** tint. A ramp whose `S` column looks chaotic can have
a perfectly smooth chroma curve.

**Design the chroma curve; let `S` fall out of it.** Never compare two `S` values at different
lightnesses and conclude anything.

Two corollaries that bite:

- **Desaturating a grey RAISES its luminance.** Blue contributes only 7.2% of perceived brightness
  (green contributes 71.5%), so removing a violet/blue cast shifts weight into green and the colour
  gets brighter. *Any* saturation change requires a contrast re-check — this silently breaks WCAG.
- **At L=100% and L=0%, saturation does nothing.** No room is left to hold colour. Same reason the
  deepest darks resist tinting.

## 2. Lightness builds structure, hue is fixed, saturation rides a curve

- **Hue** — set once per family; does not vary by mode.
- **Lightness** — every surface, text level and border is a lightness step. This *is* the ramp.
- **Saturation** — not a free variable. It follows a curve tied to lightness, decided once.

The chroma curve is a hill: 0 at white, rising through the midtones, back toward 0 at black. Its peak
height is the brand's tint strength — that number is yours to choose.

## 3. Modes re-alias; they never transform numbers

Two failure modes worth being able to name:

- **Uniform lightness shift** (`L − 25` everywhere) — not dark mode, just mud. Text hits the floor and
  stops separating while surfaces sit in mid-grey.
- **Lightness mirror** (`L → 100 − L`) — closer, but it **inverts elevation**. A card that was the
  lightest thing at L100 becomes the darkest at L0, so raised surfaces stop reading as raised.

A mode switch changes *which primitive a semantic points at*. It is never arithmetic on values.

Consequences:

- **Name surfaces by elevation, not lightness**, so one set of names serves both modes — `bg-000` is
  "most elevated" in *both*, even though it is the lightest value in one and a mid-dark value in the other.
- **Dark's lightest surface never reaches pure black** (Claude L17%, Notion L13%). Pure black surfaces
  read as holes punched in the screen.
- **Muted/secondary text converges near mid-lightness in both modes** — often the one step both modes
  share. Claude's `text-400` is L47 light / L57 dark. If a dual-mode ramp has no such convergence, it
  is probably built wrong.

## 4. Where the tint lives — the asymmetry

The least obvious rule, and the one that most changes results.

> **Light mode puts the tint in the paper. Dark mode puts it in the ink.**

Both modes draw tint from the **light tail of the same ramp**. In light mode that tail *is* the
surfaces. In dark mode the light tail is borrowed for text and borders, while surfaces come from the
near-achromatic dark tail.

The rationale is physical: light mode's tint simulates paper, and paper has a colour. Dark mode
simulates the absence of light, and darkness does not. A tinted near-black reads as a colour cast or
a miscalibrated display, and it competes with accents.

Measured, in chroma out of 255:

| | light surfaces | dark surfaces | dark ink |
|---|---|---|---|
| Claude.ai | 0 – 6.2 | 0.9 – 1.7 | 2.1 – 11.9 |
| Notion | 0 – 2.8 | 0 (canvas) – 2.2 | ~3 – 12 |

**The two references disagree on whether the dark canvas carries tint.** Claude's *visible* dark
surfaces are `60 2%`; Notion's canvas is literally `0 0%`. Tinted darks are therefore a legitimate
brand choice, not an error. What both agree on:

- tint decays as lightness falls,
- only the deepest steps (below L≈8%) go achromatic,
- dark-mode **ink** is where the warmth/character actually lives.

> **Do not generalise "achromatic below L8%" into "achromatic dark surfaces."** That produces a dark
> mode with no character and is not what either reference ships. Ask the designer how much tint they
> want in the dark surfaces; both answers are defensible.

Guide bands, not laws:

| role | chroma |
|---|---|
| dark surfaces | 0 – 2 |
| light surfaces | 0 – 6 |
| borders, both modes | 3 – 8 |
| text & icons, both modes | 6 – 13 |
| achromatic floor step | L≈4%, for scrims/overlays |

## 5. Density where the mode lives — and the middle bites

Each mode needs ~5–6 finely-spaced steps in the tail it uses for surfaces; the middle stays coarse.
Step count is an **output** of this rule — a dual-mode neutral ramp typically lands at 16–19 steps.

The trap: **light-mode ink lives in the ramp's dark tail, and dark-mode ink lives in its light tail.**
If you space the middle coarsely for surfaces, verify that ink levels still land on real steps.

Prefer collapsing ink to **3–4 emphasis levels per mode** (Claude ships three) over adding steps to
accommodate six hand-picked values.

## 6. Accent families need both tails too

A single-mode accent ramp (`50/100/400/500/600/900`) cannot serve dual mode. It is missing:

- a **deep** step (~L12–17, moderate saturation) for the dark-mode subtle background,
- a **light** step (~L70–80) for dark-mode ink,
- a **dark-enough** step (~L24–38) for light-mode ink — `500` is usually too light to carry text on a
  near-white canvas.

When those are absent, people paste raw vivid values into the dark slots. A real audit found **all
seven** accent roles in a shipping system at **contrast 1.00** in dark mode — the "subtle background"
held the identical value to its own text, so every badge rendered as a solid block with invisible
text. Light mode failed AA on all seven too. Nobody had noticed, because the token *names* were right.

**Pair rule:** `text/{role}` must clear 4.5:1 against **both** the canvas **and** its own
`background/{role}/subtle`. Checking only against the canvas hides badge failures completely.

## 7. Brand primitives are mode-invariant — brand *expression* is not

The primitive ramp is one object shared by both modes: Notion ships `#2783de` for blue in *both*
modes, Claude.ai keeps one terracotta. What legitimately changes per mode is **which step each brand
semantic aliases** — and it *should* change. Expect, and design for, the brand reading calmer in dark:

- **ink** (`text/brand`, `icon/brand`) aliases a *lighter* step in dark (`300`/`400` instead of
  `600`/`700`) so it clears the dark canvas;
- **large fills** alias a lighter, less-chromatic step in dark — Material's dark primary is a lighter
  tone for exactly this reason: saturated colour vibrates on near-black and fatigues at size;
- **washes** alias the deep tail (`900`/`950`) or a low alpha in dark, the pale tail (`25`/`50`) in
  light.

This is the whole point of having modes. The only prohibited shape is a **second primitive ramp named
by mode** (`Brand (dark mode)/*`) — that forks the identity into two palettes nobody keeps in sync.
One ramp; if dark needs a step the ramp lacks (a softer mid-tone for big fills, say), add the step to
the ramp.

**The filled action button is the exception — and it's physics, not policy.** A fill with *light* ink
must clear:

- **4.5:1** against its own label (WCAG 1.4.3), and
- **3:1** against the canvas (WCAG 1.4.11, non-text contrast).

Those two bracket the fill into a narrow luminance window (~0.12–0.18 for white ink), so a white-ink
action button ends up nearly identical in both modes whether or not that was the intent, and "make it
lighter in dark mode" is impossible *while the ink stays white*. The escape is to switch the **ink**,
not bend the ramp: a **bright** fill — the ramp's most chromatic steps, `300–500` — takes **dark** ink
and opens the whole light half of the ramp. Measured on one warm-orange brand: white ink only clears
AA from step `600` downward (the browns); dark ink clears it on everything from `500` upward, at
5.6–7.2:1. If a brand wants its action buttons to look like *the brand colour*, dark ink is usually
how. Ship both roles — `bold` (dark fill + light ink) and `bright` (light fill + dark ink) — and pick
per **backdrop**, never per instance. A gradient that straddles the two windows (e.g. `400 → 600`)
fails *both* inks at one end; check the worst stop against each ink before assuming either works.

Roles with headroom — subtle washes, gradient-on-type, bright accents, brand ink — are where genuine
per-mode divergence lives. Spend the divergence there.

## 8. Gradients

- **Contrast is governed by the worst stop, never the average.** A gradient is only as legible as its
  weakest point. Evaluate every stop against the intended ink.
- **Gradients can be mode-aware even when a tool's paint-level binding refuses them** — bind *per
  stop*. In Figma, `gradientStops[i].boundVariables.color` accepts variable aliases even though
  `setBoundVariableForPaint` rejects gradient paints. Verify the equivalent in any other tool before
  concluding gradients must be static.
- **Architecture:** primitives → per-mode **stop semantics** (`gradient/{family}/{role}/{from|to}`) →
  one paint style per role whose stops bind those semantics. One style serves both modes; no
  duplicated nodes, no style-swapping.
- **Roles worth having:** `bold` (dark fill + light ink), `bright` (light fill + dark ink), `subtle`
  (wash, neutral ink on top), `text` (gradient applied to type).
- **Washes are legitimately below 3:1 against the canvas.** Document that they are not control
  surfaces — do not "fix" them into something louder.

## 9. The separation budget — check it before adopting a flat ground

Two adjacent regions are told apart by some combination of **surface difference**, **border**, and
**shadow**. Those three are one budget. If a design hands you a flat ground — a panel whose background
equals the page canvas, which is a common and deliberate modern look — the surface term goes to zero and
the border is left carrying *all* of the separation on its own.

That is the moment to check whether your border ramp can actually pay for it, because it usually cannot:

- Border tokens sit low by design. They are meant to whisper next to a surface step, not to replace one.
- Once the surface step is gone, the border needs roughly the non-text contrast minimum (3:1) to read as
  a real edge. Most neutral border ramps top out well below that against their own canvas.
- Measured on one shipping system after adopting a flat `background/base` for a sidebar: **1.46:1** in
  light and **1.88:1** in dark, with the *strongest* rung of the border ramp already in use. There was
  nothing left to reach for — the ramp had no louder step, so no token substitution could fix it.

**Do this before adopting the flat ground, not after.** Compute the border-vs-canvas ratio at the
intended token. If it lands under ~3:1 and the border is the only separation, you have four options and
should pick deliberately:

1. Keep a surface step — reject the flat ground for this element and say why.
2. Add a rung to the border ramp above the current strongest, scoped to load-bearing edges.
3. Reintroduce separation through elevation (shadow) rather than line.
4. Accept a soft edge as an explicit design decision, recorded, for a non-load-bearing divider.

What you must not do is treat it as a token-substitution problem and hunt for a stronger border token
that does not exist. The failure is architectural: the design removed a term from the budget without
topping up another. Surfacing that trade-off is the job — silently shipping a 1.46:1 edge is not.

**Guard** — in the contrast pass, assert separately for any element whose background resolves *equal to*
its parent's: its border must clear 3:1 against that shared ground. Elements with a distinct surface step
are exempt. This catches the flat-ground adoption at the moment it happens.
