# Property semantics — icons, ink-on-fill, and component state

> Part of the [design-tokens skill](../SKILL.md). Load when deciding what a token should be *called*
> and which property family it belongs to — especially for icons, buttons, and navigation.

---

## 1. Never alias a semantic to another semantic

Semantics alias **primitives**. `icon/… → text/…` is the most common violation, because the two hold
identical values *today* and it looks like sensible de-duplication.

It is not de-duplication. It is a structural decision that the two families may never diverge — and
they must. Point every semantic at a primitive. Whether two semantics happen to point at the **same**
primitive is then a live design choice instead of a fact welded into the graph.

The same applies to `link/*`, `icon/*`, `border/*` and any other family tempted to "just reuse text".

## 2. Icons are not text

**Optical mass.** A 1.5–2px icon stroke carries more visual weight than a text stem at the same size,
so at equal lightness the icon reads heavier. Real systems compensate by pulling icons **toward the
middle of the ramp**.

Notion, measured:

| | text (light / dark) | icon (light / dark) |
|---|---|---|
| Primary | `#2c2c2b` / `#f0efed` | `#383836` / `#e6e5e3` |
| Secondary | `#7d7a75` / `#ada9a3` | `#8e8b86` / `#ada9a3` |
| Tertiary | `#a19e99` / `#7d7a75` | `#ada9a3` / `#7d7a75` |
| Disabled | `#d4d3cf` / `#383836` | `#d4d3cf` / `#494846` |

**Five of eight cells differ**, and not in any pattern an alias could express — sometimes light,
sometimes dark, never both. In HSL the shift is ~4–6 lightness points toward the middle, in both
modes.

Note the direction is **counterintuitive**: in light mode the compensated icon is *lighter* than its
label, not darker.

**Different WCAG floors.** Text is 1.4.3 at 4.5:1; non-text graphics are 1.4.11 at 3:1. An icon-only
control and a text label have genuinely different minimums. A shared token forces you to
over-constrain one or under-constrain the other.

**Different contexts.** Icons appear on brand fills, inside inputs, as status glyphs, in dense
toolbars — places text does not go.

> **Rule:** every `icon/*` semantic points at a primitive. Applying optical compensation is optional;
> being *able* to is not. Also check role coverage — if `text/*` has `positive`/`caution`/`accent`
> and `icon/*` does not, that is a completeness gap.

## 3. Ink on a filled surface is a relationship, not a colour

Ink sitting on a brand fill needs its own role — `text/on-brand/*`, `icon/on-brand/*` — and it is
**mode-invariant**, because the fill beneath it is mode-invariant.

Keep it distinct from `inverse`, which flips per mode ("the opposite of this mode's text"). Using
`inverse` on a brand button works until the modes diverge, then silently inverts.

Notion validates the pattern: every `Inv` token holds the same value in both modes, because it is
defined relative to the thing it sits on rather than to the theme.

Provide **two** on-fill inks, because fills come in two weights:

- `*/on-brand/default` — light ink, for dark brand fills (`bold`)
- `*/on-brand/inverse` — dark ink, for light brand fills (`bright`)

## 4. Action versus destination

The test: **does it *do* something, or *go* somewhere?**

| | tokens |
|---|---|
| **Action** — button, FAB, submit | brand family + emphasis axis |
| **Destination** — nav item, tab, sidebar row | neutral family + `selected` state |

One UI region often contains both. A mobile bottom bar is typically **four destinations plus one
centre action**. They must not share a token family — if four nav items were brand-filled, nothing
would read as primary.

**Selection is a state, not an emphasis level.** It belongs on the neutral background family
(`background/selected/*`) where sidebar rows, tabs, segmented controls and nav items all share it.
Do not express selection with an elevation token (`surface-2`, `surface-3`) — they will drift apart
the moment elevation is retuned.

**Give nav items a transparent rest state.** Selection is then always measured against the canvas,
and one selection token serves every form factor — desktop sidebar and mobile bar alike. If
unselected items carry their own fill, the selection token has to be re-tuned per context and the
system forks. (It also breaks directionally: a selection value calibrated against the canvas can end
up *darker* than a filled rest state in dark mode, making the selected item read as recessed.)

**Selection must carry on at least two channels** — background **and** ink weight (icon + label
promoted to `bold`). A lightness shift alone is weak and fails for low-vision users.

## 5. Interaction states

`hovered` and `pressed` are **transient**. They describe a moment, not an appearance. Binding a
resting element to `pressed` makes the design and the built component disagree about what the user is
doing — a real and easy mistake when the tokens first appear in the picker.

**Build hover even for touch-only surfaces.** The token belongs to the *system*; the platform decides
whether it can fire one. Omitting it forks tokens per platform, which is exactly what a design system
exists to prevent. On touch, **`pressed` is the equivalent of hover**, and `focused` still matters for
keyboard and switch-control users.

Minimum state set for any interactive surface:

```
default · hovered · pressed · selected (+ selected/hovered, selected/pressed) · disabled · focused
```

Disabled needs **ink** tokens (`text/neutral/disabled`, `icon/neutral/disabled`) more often than it
needs a disabled *background*. Disabled ink is exempt from WCAG contrast minimums; aim for ~2.5–3:1
so it reads as unavailable rather than invisible.

## 6. Ink follows the fill's luminance window

A filled surface takes **light** ink or **dark** ink — which one is a property of the fill's
luminance, not a style choice. Compute it per mode: `text/on-fill/bold` (light) and
`text/on-fill/inverse` (dark) against the fill's resolved value in light *and* dark.

- **Text and icons get different answers.** Text needs 4.5:1, icons 3:1. White on a WhatsApp
  green failed as a label (3.12) and passed as a glyph (≥3). A sweep that applies 4.5 to
  everything forces dark icons onto fills that officially carry white ones — check the icon floor
  for shapes.
- **A token can straddle.** `background/brand/solid-hovered` aliased `600` in light (white ink) and
  `500` in dark (dark ink) — no mode-invariant ink could serve it. The fix is to **re-alias the
  token** so both modes sit in one window, never to pick an ink per instance. Hover on a bright
  fill *lightens* (`500 → 400`, `400 → 300`), which keeps it in the dark-ink window.
- **Write the pairing into the token's description** (`pairs with text/on-fill/inverse`) — the
  contract is otherwise invisible in the picker.
- A flipping *wash* (pale tint in light, deep shade in dark) correctly carries **neutral** inks,
  which flip with it. Don't "fix" those to an invariant on-fill ink.

## 7. Third-party brand colours are not accents

Discord purple, WhatsApp green, the X black: they look like status colours in a census and are
nothing of the kind. They must not be mapped onto `danger/success/info`, and they must not become
a new accent ramp. Give them their own family — `Colors/Social/{discord, whatsapp, x, …}`
primitives holding the *shipped* values, aliased by `component/social-icon/*` semantics — so the
raw-value rule holds without pretending they are part of the system's palette. Unify drifted
duplicates on whichever value clears the ink it ships with.

## 8. Semantic misuse hides as a convenient value

The failure: reaching for a `selected` background semantic to express a `filled` form-field state,
because the value looked right. It DID look right — that is the entire problem. The name was wrong,
and the wrongness is invisible until someone re-aliases `selected` for a selection redesign and
every filled field in the product changes with it.

**The question is never "does this value look right", it is "does this token's NAME describe why
this element has this value."** A token borrowed for its value silently couples two unrelated
concepts, and the coupling only surfaces when one of them is changed by someone who has no way
to know the other exists.

If no existing name describes the reason, the finding is a **MISSING semantic** — the same verdict
`value-preserving-migration` classifies a sweep site under, where the missing token is the finding
rather than the obstacle. Never paper over an absent semantic by borrowing an accidental twin.
