# Forking an icon library

Mechanics for Step 2 and Step 3. The Figma numbers are measured on a 3,700-glyph commercial set
through a Plugin-API MCP; the *rules* hold for any tool.

## Which fork you are doing

| Where the library lives | The fork is | Watch for |
|---|---|---|
| Published Figma library, another file | Import each glyph, **clone**, keep the clone | Clones are local and bindable; the imports are not |
| npm package of components | Vendor the SVG source into the repo, generate a registry | Tree-shaking hides how many you actually use — count call sites, not the bundle |
| Loose SVGs in a folder | Already yours — normalise the grid, then bind | Mixed viewBoxes and stray `width`/`height` attributes |
| Purchased set, never imported | The easy case — fork before the first placement | Licence terms on redistribution: vendoring into a private repo is normally fine, publishing a Figma library from it may not be |

## Fork the WHOLE library, not the glyphs you currently use

The tempting economy is to fork only the icons the product uses today — a few hundred instead of a
few thousand. Don't. A partial fork makes *"is that glyph in the library?"* a question with two
different answers, and the first time a designer wants one that was left behind, the cheap move is
to place an unbound instance from upstream. That is precisely the failure the fork exists to remove,
re-entering through the gap the fork left. Fork everything, and the moment cannot occur.

The economy was never real anyway: see the concurrency note below. A 1,500-glyph fork is about a
minute.

## Figma: cloning a remote component into a local one

```js
const imported = await figma.importComponentByKeyAsync(variantKey);
const local = imported.clone();       // <- local COMPONENT, remote:false, bindable
local.name = upstreamName;            // verbatim
page.appendChild(local);
```

- **Import the *variant* key, not the component-set key.** A set drags in every style; the variant is
  the one you want and roughly a third of the payload.
- `clone()` is byte-identical geometry. Nothing needs re-drawing or re-positioning.
- **Import concurrently.** `importComponentByKeyAsync` is a network round trip and serialising it
  costs **~350 ms per glyph**; a `Promise.all` over a pool of ten brings it to **~50 ms** — measured,
  450 glyphs in 30 s. Clone and bind *after* the batch resolves, on the main thread, so the mutation
  order stays deterministic. Even so, the script must be **time-budgeted and idempotent** — skip
  names that already exist, return the index it stopped at, and make re-running it safe.
- **Only the keys need to cross the wire.** A key is a fixed 40 hex chars, so a batch concatenates
  with no delimiter and splits on arrival; the glyph's **name comes back on the imported component**
  (`imported.name`), so you never have to send it. That roughly halves the payload and removes the
  chance of a name/key misalignment.
- MCP responses are size-capped (~20 KB in one implementation). Harvest the `name|key` catalogue in
  batches of ~200 rows and carry it across calls.
- **`figma.clientStorage` may be unavailable** in a plugin-API MCP, so a "cache the catalogue in the
  file" strategy can fail outright. Plan for the catalogue to cross the conversation wire.
- An **unpublishable upstream glyph cannot be imported at all** — a malformed variant axis (two
  variants with the same name) blocks publishing upstream and there is no key to import. Record it as
  a known gap rather than hunting for it.

## Binding the fills

```js
const paint = figma.variables.setBoundVariableForPaint(clonedFill, 'color', variable);
node.fills = [paint, ...rest];   // setBoundVariableForPaint RETURNS a new paint — reassign it
```

Fills arrays are read-only: clone, modify, reassign.

**Bind every PAINT, not every stroke — and not every fill either.** A stroked set is stroked *almost*
everywhere. In a 1,509-glyph fork, ten glyphs turned out to carry **vector-region fills** instead
(`palette`, `tag`, `chart-scatter`, `vault`, …), because a region's paint lives in
`vectorNetwork.regions[i].fills`, not in `node.fills`. A sweep written as *"for every node with
strokes"* completed cleanly, reported 0 unbound, and left **19 paints still bound to the upstream
library's own remote variable** — the exact failure the fork exists to remove, now living *inside*
the fork. Walk strokes **and** every region's fills:

```js
for (const v of glyph.findAll(n => n.type === 'VECTOR')) {
  for (const s of v.strokes) { /* rebind */ }
  const vn = JSON.parse(JSON.stringify(v.vectorNetwork));
  vn.regions = (vn.regions ?? []).map(r => r.fills?.length ? { ...r, fills: r.fills.map(rebind) } : r);
  await v.setVectorNetworkAsync(vn);        // node.fills reports MIXED and writing it floods every region
}
```

Two traps inside that one:
- **A region with an empty `fills` array is the knock-out** that makes an outlined shape look
  outlined. Setting `node.fills = [paint]` writes *through to every region* and turns the glyph into
  a solid silhouette. Preserve empty regions exactly.
- **`node.fills` reads `figma.mixed`** whenever regions disagree, so an `if (fills !== figma.mixed)`
  guard silently skips precisely the glyphs that need the work.

**Verify by counting REMOTE bindings, not unbound ones.** `unbound === 0` is vacuous here: a paint
left on the upstream library's variable *is* bound. Resolve each paint's
`boundVariables.color.id` against the set of **local** variable ids and require **0 remote**. That
is the assertion that actually expresses "we own every colour in this set".

## Exporting a glyph into the code registry

Use the component's own SVG export, not its vector data:

```js
const bytes = await component.exportAsync({ format: 'SVG' });
let svg = ''; for (let i = 0; i < bytes.length; i++) svg += String.fromCharCode(bytes[i]);
// then lift each <path d="…"> and its fill-rule out of the string
```

**Do not read `vectorPaths` or `fillGeometry`.** Those are node-local coordinates: a shape nested at
an offset inside the frame comes out translated, renders off the grid, and looks *almost* right —
the worst kind of wrong. `exportAsync` gives you the flattened path already in grid coordinates.

Store `{ d, fillRule }` per path, keyed by glyph name, sorted, checked in. Store the glyph's upstream
key alongside it in the map — that key is what the gate uses to prove the glyph came from the library.

## Relinking existing instances

The safety net, in full:

```js
const shapesOf = (n) => { const o=[]; (function w(x){ if (x.type==='VECTOR'||x.type==='BOOLEAN_OPERATION') o.push(x);
                          if ('children' in x) x.children.forEach(w); })(n); return o; };

const sig = (n) => shapesOf(n).map(v => {
  if (v.fills === figma.mixed || !v.fills.length) return '-';
  const f = v.fills[0];
  if (f.type !== 'SOLID') return 'grad';
  const b = f.boundVariables && f.boundVariables.color;
  return b ? 'var:' + b.id : 'hex:' + [f.color.r, f.color.g, f.color.b].map(x => Math.round(x*255)).join(',');
}).join('|');

const before = sig(inst);
const saved  = shapesOf(inst).map(v => (v.fills !== figma.mixed && v.fills.length)
                                        ? JSON.parse(JSON.stringify(v.fills)) : null);
inst.swapComponent(target);
if (sig(inst) !== before) {                       // the swap dropped overrides
  const now = shapesOf(inst);
  if (now.length === saved.length) {
    now.forEach((v, i) => { if (saved[i]) v.fills = saved[i]; });
    if (sig(inst) === before) restored++;         // verified, not assumed
  }
}
```

The signature must record **binding identity, not resolved colour** — two shapes bound to different
variables can resolve to the same hex today and diverge in the other mode tomorrow.

## Traversal traps that produce wrong numbers

- **`findAllWithCriteria` descends into instances.** A "hand-drawn icon" check that looks for
  icon-sized frames containing vectors will report every frame that merely *contains* a legitimate
  icon instance. Filter to shapes with no `INSTANCE`/`COMPONENT` ancestor between themselves and the
  frame. One run cried wolf on 350+ healthy nodes before this.
- **Check variant count before deciding something is a foreign icon.** A 180-variant `Avatar` is a
  component that happens to be square. Variant count first, `remote` second.
- **`loadAsync()` on many pages in one call under-loads**; `setCurrentPageAsync` loads fully. Read
  passes that skip this silently halve their counts.
- **Page-level pins and page-node properties are invisible to child walks.** If the tool exposes
  them, read them separately.

## Glyphs the upstream library itself ships broken

Some will render wrong upstream and the fork will reproduce them faithfully — as it should. Two of
1,509 arrived with the outer contour's region carrying **no paint at all**, so they render as a
stray dot in the source file and in the fork alike.

Do not repair them by redrawing: the whole point of the fork is that nobody draws icons. Do not drop
them either, or the fork stops being a mirror and "is it in the library?" gets two answers again.
**Fork them, flag them in the map, and make the gate fail on any code use.** The library's shape is
upstream's business; whether the product ships a broken glyph is yours.

## The `-2` problem

Large sets reuse names across categories (`delete` in two places, `wheat` in two more). The fork must
keep both and suffix the duplicate, but the map has to record **which upstream key became which
local name** — otherwise a later relink matches by name and confidently picks the wrong glyph. Only
resolve by key for names you know are duplicated; the rest can match by name safely.

## Editing the call sites afterwards

Codebases that have lived a while have **mixed CRLF/LF line endings**. A multi-line literal
find-and-replace silently matches zero times in the CRLF files and the script reports success. Join
the search lines with `\r?\n` as a regex, and **assert the match count on every replacement** — the
whole point is that a silent no-op is indistinguishable from a clean sweep unless you check.
