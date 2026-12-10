# The Iconography section for DESIGN.md

Step 6's deliverable. Add this to `DESIGN.md` — or to whichever file the project's agents actually
read before writing UI (`AGENTS.md`, `CLAUDE.md`, `.cursorrules`, the docs site's icons page). If the
project has more than one, put the section in the one that is loaded automatically and cross-link
from the others; a rule in a file nobody opens is decoration.

Replace every `<…>` placeholder with the project's real value. **Do not ship the placeholders** — a
rule that says "use the icon library" without naming the file is a rule that gets guessed at, and
guessing is what produced the mess in the first place.

---

## `## Iconography — <the forked set>, and nothing else`

> Icons come from **<Library Name vX.Y>**, forked into <where>. One set, one style, one primitive.
> Not a suggestion: `<gate command>` fails the build on anything else.
>
> - **Design:** `<file key>` → page `<page name>` (`<node id>`) — <N> local components
> - **Code:** `<path/to/Icon.tsx>` → registry `<path/to/registry.json>` — <N> glyphs
> - **The names are the same on both sides.** The string in the assets panel is the string you type.

### `### In the design file`

1. **Insert from the local <page name> page.** Assets panel → this file's components. Never the
   remote library, never a search that reaches outside this file.
2. **Never re-import upstream.** An instance pointing at the published library is a leak: it comes
   back unbound and cannot be themed. If you find one, re-point it at the fork.
3. **Never detach.** A detached icon stops following the fork and stops being an icon — it is now a
   drawing that happens to look like one.
4. **Never paste from an icon CDN** (Iconify, an SVG download, another file's copy). If the glyph is
   missing, see *Adding a glyph*.
5. **Duplicate names carry a suffix.** `<name>` and `<name>-2` are different upstream glyphs with the
   same name. Check `<map file>` before assuming which one you want — matching by name picks wrong.
6. **Re-run the census after a batch of design work:** `<census command>`.

### `### In code`

1. **One primitive.** Nothing else renders an icon.

   ```tsx
   import { Icon } from '<import path>';

   <Icon name="chevron-right" />              // <grid>px, currentColor
   <Icon name="fire" size={18} />             // sized from a dimension token
   <Icon name="trophy" className={s.badge} /> // coloured by class
   <Icon name="checkmark" title="Done" />     // meaningful: role="img" + <title>
   ```

   Omitting `title` renders the icon `aria-hidden` — correct beside a visible label, wrong when the
   icon *is* the label.

2. **Never add an icon package.** `<the list>` — the gate fails on all of them by name.
3. **Never hand-write an inline `<svg viewBox="0 0 <grid> 0 0 <grid>">`.** That is how <N> icons got
   into this codebase without anyone choosing them.
4. **Never use an emoji as an icon in JSX.** (Emoji in a log string is fine.)
5. **Never put a raw colour on an icon.** No hex, no `rgba()`, no `stroke="#…"`. Colour comes from
   the cascade — see below.

### `### Colour`

> State the two facts that decide everything else, and the one that bit this project.

- **These glyphs are <filled | stroked>.** `<the irrelevant prop>` does nothing on them. A gradient
  goes on `<fill | stroke>`, never the other one.
- **Colour comes from an `icon/*` semantic through `currentColor`** — `<--icon-neutral-default>`,
  `<--icon-success-default>`, `<--icon-brand-default>`. Icon colour is its own property family; it is
  not text colour under another name, and aliasing the two welds shut the ability to give icons their
  own optical weight.
- **Every icon semantic resolves in both modes.** A mode-missing icon token is a glyph that vanishes
  on one theme.
- **<The failure this project had, in one sentence>** — e.g. *"icons used to arrive at the library's
  own `#0E0E0E` because the upstream library was read-only and could not be bound at source; the fork
  binds every fill once, so a fresh instance is correct by construction."* Write the real one. A rule
  with its history attached survives; a bare prohibition gets re-litigated.

### `### Adding a glyph the registry does not have`

> This is the exact moment someone draws one. Make the legal path shorter than the illegal one.

1. **Search the fork first** — <N> glyphs against the registry's <M>. It is almost certainly there.
2. Export it from the fork: `<the export command or snippet>`. Not by tracing, not from a CDN.
3. Add it to `<registry path>` in `<the format>`.
4. Add its **upstream library key** to `<map path>`. *The gate fails any glyph with no key* — this is
   what makes an invented glyph impossible, so it is not optional.
5. Run `<gate command>`.

### `### The gate`

> `<gate command>` — also runs as part of `<aggregate command>`.
>
> Fails on: a foreign icon import · a new hand-rolled <grid>-grid `<svg>` · an `<Icon name>` that does
> not resolve · a registry glyph with no library key · a stale allow-list entry. Emoji-as-icon is
> <a warning while that sweep is open | a failure>.
>
> Run it before claiming any icon work is finished.

### `### Files`

| Path | What it is |
|---|---|
| `<Icon.tsx>` | the only icon primitive |
| `<registry.json>` | exported path data, keyed by library set name |
| `<map.json>` | glyph name → upstream library key; provenance for the gate |
| `<verify-icons>` | the gate |

---

## Why these sections and not fewer

Each one exists because its absence produced a specific failure:

| Section | Without it |
|---|---|
| Where the fork lives (key + page) | Agents guess, or reach for the remote library and reintroduce unbound instances |
| "Never detach" / "never paste" | The two ways a glyph leaves the system, both of which look fine in review |
| Filled vs stroked, stated | A team spends months putting colour on the property that does nothing |
| Colour is its own family | `icon/*` gets aliased to `text/*` and can never diverge again |
| **Adding a glyph**, with the export step | Somebody traces one, and it ships |
| The library key requirement | The registry becomes a place to put anything |
| The gate command | The rules survive exactly as long as the person who wrote them |
