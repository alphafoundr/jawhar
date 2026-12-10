---
name: icon-system
description: 'Use when project icons need to become a system: choosing or forking an icon library, sweeping scattered icons, or inconsistent or wrongly-coloured icons. Triggers: Lucide, Heroicons, Phosphor, Iconify, Font Awesome.'
---

# Icon System

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> The forked icon set is owned **in Figma** — that is what makes binding fills to your own colour tokens at source possible. A set you cannot bind in Figma cannot satisfy Rule 0.


## Overview

An icon set is not a dependency you install. It is **an artifact you own**, in one place, that Figma
and code both resolve to — by the same names.

Every project has icons before anyone decides on them: a package someone imported, a few pastes from
Iconify, a hand-drawn `<svg>` at 3am, a 🔥 standing in for a flame. This skill makes the next icon
come from one place, and makes the *four hundredth* one impossible to add any other way.

**The rule this skill exists for:** *a library you do not own cannot be bound to your tokens.* A
remote, read-only library ships its glyphs at its own baked colour and gives you nowhere to bind them
at source. Every fresh instance arrives at that colour; the fix is an override on each instance; the
override is what keeps coming undone. People call this "the black keeps coming back" and treat it as
a discipline problem. It is an ownership problem. **Fork the library into your own file, bind once at
the source, and the failure cannot recur.**

This applies at every stage. Greenfield: fork before you place the first icon. Brownfield with 400
scattered icons: census, fork, relink, sweep, gate — in that order, because each step makes the next
one mechanical.

## Step 0 — Census both sides before you decide anything

You cannot choose a strategy for a state you have not measured, and the state is almost never what
the team believes it is. Produce these numbers **first**, for design and code separately:

**In the design file** — per page, not for the file as a whole (one page is usually the whole
problem):
- instances resolving to the intended library · instances resolving to *another* library · local
  components someone drew here · detached vectors · nodes named like an icon-CDN slug (`mdi:home`,
  `ph:heart`) — the signature of a paste
- **the paint audit**: for every vector inside an icon, is its fill *bound to a variable* or a raw
  value? Group the raw ones by hex. A cluster at one hex is the library's own default, and it is the
  finding — not a mistake anyone made.

**In code:**
- imports from any icon package · call sites of your own primitive (if one exists) · inline `<svg>`
  on the icon grid · emoji inside JSX · raw colour on any icon
- **classify every inline `<svg>` by its `viewBox`, not by its name.** One on the icon grid
  (`0 0 24 24`) is an icon that escaped. A `0 0 1214 366` is a logo, and a `0 0 1000 1000` is an
  animation rig — those are correct as they are and must never be swept. Getting this wrong is how a
  sweep eats a brand mark.

Report the two sides separately. They are usually in wildly different states, and the mixed number
hides which half needs the work.

## Step 1 — Four questions, then decide the rest yourself

Only these are the owner's. Ask them together, with a recommendation, once:

1. **Which library?** Brand identity — never yours to pick. If one is already in use, the question is
   only whether to keep it.
2. **Where does it live, and do we own it?** A published library in another Figma file · a
   node-modules package · loose SVGs in a repo folder · a purchased set nobody has imported yet. This
   determines whether a fork is a fork, a vendor step, or already done.
3. **Which style, if the set ships several?** Outlined / solid / duotone / two-tone. **Pick exactly
   one** (see Step 2) and name the exceptions.
4. **The appearance changes the sweep will cause.** A stroked set replaced by a filled one reads
   heavier at 16–24px. A colour emoji replaced by a monochrome glyph loses its colour. Both are
   real, both are visible, and both are *decisions*, not consequences. Batch them into one question —
   never a drip of one glyph at a time.

Everything else — the primitive's API, the registry format, the gate's rules, which file owns what —
is yours. Decide it and state it in a line.

## Step 2 — Fork the library, one style deep

Copy the glyphs into a file you control. In Figma that means a dedicated page of **local components**;
in code, a checked-in registry of path data. Both, and they must agree by name.

1. **Fork the whole library, not the subset in use.** A partial fork leaves the gap through which an
   unbound upstream instance walks back in. With a concurrent import pool it costs about a minute
   per 1,500 glyphs, so the economy of forking less is imaginary.
2. **Fork one style, not the variant axis.** If the upstream glyph is a component set with
   `Outlined / Solid / Duotone`, the fork keeps **one component per glyph** with no variant property.
   This is not tidiness. A variant axis is a switch that swaps in shapes which were never bound to
   anything, so flipping a style reintroduces the library's baked colour on a glyph that looked
   correct a second ago. Removing the axis removes the failure.
3. **Name the exceptions explicitly.** Brand marks usually ship filled while the rest of your set is
   outlined. Fork those from the other style, list them by name in the map, and say why. An
   unexplained exception gets "fixed" by the next person.
4. **Bind every PAINT at source, once — and verify against the wrong number.** Every stroke *and*
   every vector-region fill bound to your icon colour semantic. A stroked set is stroked *almost*
   everywhere: ten glyphs in 1,509 carried region fills instead, a strokes-only sweep reported
   **0 unbound**, and 19 paints stayed on the upstream library's remote variable — the failure the
   fork exists to remove, surviving inside the fork. **Count REMOTE bindings, not unbound ones**:
   a paint left on someone else's variable is bound. Require **0 paints resolving outside your own
   local variables**.
5. **The code package can be AHEAD of the design library.** Icon packages rename their *files* while
   keeping the old export name working, so a name-to-file join leaves forked glyphs looking
   unexported when they are not (40 of 1,509 in one run). Join on **the export name too**: a fork
   glyph `circle-help` claims the export `CircleHelp` wherever that export now lives. Resolve each
   export name to exactly **one** glyph, own-name first, or the map says two different things about
   the same import.
6. **Keep the library's own names, verbatim.** The name a designer sees in the assets panel is the
   string a developer types. That identity is the entire value of the fork; a rename scheme destroys
   it and buys nothing.
7. **Handle duplicate names before they bite.** Large sets reuse names across categories. Keep both,
   suffix the second, and record **which upstream key is which** — name-matching alone silently picks
   the wrong one, and the wrong one looks plausible.

**Write down the membership test.** Every library has a mechanical signature that identifies its
glyphs without needing its catalogue — the exact variant-axis names, a naming convention, a key
prefix. Write it as a predicate and reuse it in the census, the sweep, and the gate. Without one you
are matching on names, and names lie.

Figma Plugin-API mechanics, measured costs, and the traps: [references/forking-the-library.md](references/forking-the-library.md).

## Step 3 — Relink what already exists, and prove nothing moved

Pointing existing instances at the fork is a mass migration; run it under
`value-preserving-migration`. The shipping appearance is the fixed point. Two things are
icon-specific and non-negotiable:

- **Capture a per-shape paint signature before each swap, compare after, restore on drift.** A
  component swap silently drops per-instance colour overrides. In a production run this was a no-op
  for 3,006 of 3,026 instances and *saved* the other 20 — and there was no way to tell which 20 in
  advance. A bulk swap without this is a bulk appearance change you did not review.
- **Count with the write pass, not the survey.** A read-only enumeration that loads many pages in one
  call under-reports (409 vs the real 805 on one page). Trust the pass that actually touched things.

Verify by re-running the census: it must report **zero** instances still resolving to the upstream
library. Not "almost zero".

## Step 4 — One primitive in code, keyed by the library's names

```tsx
<Icon name="chevron-right" />          // grid size, currentColor
<Icon name="fire" size={18} />
<Icon name="checkmark" title="Done" /> // meaningful: role="img" + <title>; omit → aria-hidden
```

- **`name` is the library's own set name.** A swap in the design file and a swap in code are then the
  same edit, and a designer can tell a developer what to type.
- **The registry is generated from the fork, never hand-authored.** Path data + fill rule, keyed by
  name, checked in. Hand-adding a glyph is how a traced approximation ships.
- **Know whether your set is filled or stroked, and say so in the primitive's doc comment.** It
  decides where colour goes (`fill` vs `stroke`), whether `strokeWidth` means anything, and where a
  gradient can attach. Do not infer it from a Figma panel: a filled set can still report a
  `strokeWeight` as dead residue, and a whole team can spend a year believing a filled set is
  stroked.
- **Colour comes from the cascade** (`currentColor` + an `icon/*` semantic), never a prop default and
  never a raw value. Icon colour is its own property family — it is not text colour with a different
  name (see `../design-tokens/references/property-semantics.md`).
- **Size comes from a dimension token**, not a magic number, and the primitive's default is the grid
  size the library draws on.

## Step 5 — The gate, and its allow-list

A rule nothing enforces is a rule that expires with the person who wrote it. The gate **fails** on:

1. an import from any icon package, **by name** (list them — `lucide-react`, `react-icons`,
   `@heroicons/*`, phosphor, feather, tabler, `@iconify/*`, MUI icons)
2. a hand-rolled inline `<svg>` **on the icon grid** (classify by `viewBox`, per Step 0)
3. an `<Icon name>` that does not resolve in the registry
4. a registry glyph with **no library key** — this is what makes an invented glyph impossible
5. **a stale allow-list entry**: an exemption that claims N inline SVGs where the file now has fewer

Rule 5 is the one people leave out, and it is the one that pays. Every allowance carries a **count**
and a **written reason**; when the sweep lands, the entry stops matching and the gate tells you to
retire it. Without the count, a whole-file exemption written for one situation silently absorbs
everything added later.

**Emoji-as-icon starts as a warning**, with the count printed. It is a visible appearance change, so
it stays a warning until the owner takes Step 1 question 4 — then it becomes a failure.

Full gate contract: [references/the-icon-gate.md](references/the-icon-gate.md).

## Step 6 — Write the rules into DESIGN.md

The system is not finished until the rules are somewhere an agent reads **before** it adds an icon.
Add an **Iconography** section to `DESIGN.md` (or wherever the project keeps its agent-facing design
rules — `AGENTS.md`, `CLAUDE.md`, the docs site's icons page) covering, in this order: the library and
where the fork lives · the rules in the design tool · the rules in code · colour · how to add a glyph
· the gate command. Copy-paste template with placeholders:
[references/design-md-sections.md](references/design-md-sections.md).

Two properties make it work. It must state **where the fork is** — a rule that says "use the icon
library" without a file key and page name gets guessed at. And it must say **what to do when the
glyph you want is missing**, because that is the exact moment someone draws one.

## Common Mistakes

| Mistake | Fix |
|---|---|
| Treating the remote library as the source of truth | You cannot bind what you do not own — fork it (Step 2) |
| Forking the whole variant axis | One style, one component, no switch back to an unbound shape |
| Fixing the colour on the instances | Bind at source in the fork; instance overrides are the symptom |
| Binding `strokes` and calling the sweep complete | Region fills live in `vectorNetwork.regions[].fills` — walk those too |
| Proving the bind with `unbound === 0` | A paint on the upstream library's variable IS bound — count **remote** bindings |
| Forking only the glyphs in use | The gap is where an unbound upstream instance walks back in |
| Redrawing a glyph the upstream library ships broken | Fork it faithfully, flag it in the map, fail the gate on use |
| Sweeping every inline `<svg>` | Classify by `viewBox` — logos, hero artwork and animation rigs are not icons |
| Matching library glyphs by name | Use the structural membership test; large sets reuse names |
| Bulk `swapComponent` with no before/after paint check | Signature per shape, compare, restore (Step 3) |
| Renaming glyphs to fit your conventions | The library's names *are* the design↔code contract |
| Adding a glyph by hand-writing path data | Export from the fork; require a library key or the gate fails it |
| An allow-list of file paths with no counts | Count + reason per entry; a stale entry is itself a failure |
| Sweeping emoji silently | It changes what a member sees — batch it as one decision |
| "The icons are stroked" as an assumption | Read one glyph's actual geometry before choosing fill vs stroke |
| Icon colour aliased to the text semantic | Icons are their own property family — they need their own optical weight |
