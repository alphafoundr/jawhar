---
name: figma-plugin-api-gotchas
description: Figma Plugin API behaviours that silently corrupt a design-system build, with safe patterns and assertions for each.
---

# Figma Plugin API gotchas

Part of [figma-system-builder](../SKILL.md), whose execution contract covers output channels, phasing and idempotency, and whose architecture checklist covers collection/scope/codeSyntax shape. This file covers behaviours that pass both of those checks — clean return, right counts, right shape — and still leave the file wrong. Each failed silently for someone; the assertion is what would have caught it before the next script built on top of it.

## B1. figma.currentPage resets on every plugin invocation

**What you expect / What actually happens** — Persistent state across calls looks reasonable: same file, same session. It isn't. `figma.currentPage` resets to the file's first page on every fresh call, and inside one call `setCurrentPageAsync` is a single pointer, not a stack — a second, unawaited switch just relocates it.

**How it shows up** — A "phase 2 continues from phase 1" script quietly runs against the first page instead of the colours page. Nothing errors; the page accepts the same calls and the counts look right. The wrongness is which page absorbed them.

**The safe pattern**
```js
async function runOnPage(page) {
  await figma.setCurrentPageAsync(page);
  return doWorkOn(page);              // resolve fully before switching again
}
for (const page of targetPages) await runOnPage(page);
```

**Assertion** — Return `{ workedOnPageId: figma.currentPage.id, expectedPageId: page.id }` from every phase script. Don't infer which page you hit from which one you meant to set.

## B2. Section children report section-relative coordinates

**What you expect / What actually happens** — `node.x`/`node.y` are canvas-absolute everywhere else in the API. Inside a `SectionNode` they aren't: a child at `(40, 40)` in a section sitting at canvas `(2000, 500)` is really at `(2040, 540)` but still reports `(40, 40)`.

**How it shows up** — A frame-spacing script using `lastNode.x + lastNode.width + gap` stacks new frames directly on old ones the moment the referenced frames live inside a section, because the arithmetic silently mixes absolute and section-relative values.

**The safe pattern**
```js
function absolutePosition(n, x = n.x, y = n.y, p = n.parent) {
  return p?.type === 'SECTION' ? absolutePosition(n, x + p.x, y + p.y, p.parent) : { x, y };
}
```
Prefer `node.absoluteBoundingBox` where the node type exposes it — already canvas-absolute.

**Assertion** — Diff `.absoluteBoundingBox.x` against `.x` for a sample of section children. A nonzero delta means the script needs absolute coordinates, not raw `.x`.

## B3. findAll / findAllWithCriteria stop at instance boundaries

**What you expect / What actually happens** — Both look like a full tree walk, reaching text inside an instance the way the layers panel does. Both stop at the `INSTANCE` node instead — you get the instance, not its overridden children — unless you recurse into `instance.children` yourself.

**How it shows up** — A rebind pass reports success and zero errors after rewriting every frame drawn directly on the canvas, while text inside `Button`/`Badge` instances keeps the deprecated variable. The token audit still finds it in use after the migration is declared complete, usually in a different session than the one that ran it.

**The safe pattern**
```js
function findAllDeep(n, pred, out = []) {
  if (pred(n)) out.push(n);
  n.children?.forEach(c => findAllDeep(c, pred, out));
  return out;
}
```

**Assertion** — Run both the built-in traversal and `findAllDeep` over the same subtree. A nonzero count delta on any page containing instances means the built-in call missed nodes.

## B4. component.clone() drops componentPropertyReferences on children

**What you expect / What actually happens** — Cloning looks complete: geometry, content, and the wiring that lets a child text layer or icon slot follow a component property (`componentPropertyReferences`) all appear to carry over, because the clone keeps the *resolved* content — same text, same swapped icon. What it actually drops is the live reference on the child. Nothing about the clone signals this; the property is simply absent, not broken.

**How it shows up** — Clone a validated `Button` to seed `Button/Danger`, ship it. Weeks later someone sets the new component's `Label` property and nothing moves, because `characters` is now a static string matching the old label rather than a bound field. The break surfaces in a session far removed from the clone that caused it, usually reported as "the component is ignoring its own property."

**The safe pattern**
```js
function reattachRefs(src, clone, keyMap) {
  const refs = src.componentPropertyReferences;
  if (refs) clone.componentPropertyReferences =
    Object.fromEntries(Object.entries(refs).map(([field, key]) => [field, keyMap.get(key) ?? key]));
  src.children?.forEach((c, i) => reattachRefs(c, clone.children[i], keyMap));
}
```
Rewire immediately after cloning, before any other edit touches the clone — there is no later recovery path once the reference is gone.

**Assertion** — Walk the clone and confirm every node that had a source reference still has one, on the same field name. That alone isn't proof: mutate the property on a throwaway test instance too, and read back the affected node's rendered value. If it didn't change, the reference isn't live regardless of what the field reports.

## B5. Re-swapping an INSTANCE_SWAP to its current value resets overrides

**What you expect / What actually happens** — Setting an `INSTANCE_SWAP` property to the component it already holds looks like a no-op — safe to call defensively, e.g. as part of a "normalize every swap to canonical ID" sweep. It isn't. `setProperties` re-runs the swap machinery regardless of whether the target actually changed, replacing the swapped subtree from the library source and discarding every local override on it, including ones unrelated to the swap itself, such as a hand-bound colour variable on an icon fill. The property still points at the same component afterward; the instance underneath it is not the same instance.

**How it shows up** — This is the exact mechanism that put a foreign colour variable on an icon in this codebase. A pass meant to normalize instance-swap values touched already-correct instances, reset their icon fills to the library default, and the default happened to carry a binding that didn't belong here. Nothing errored; the icon rendered a plausible colour, and the wrong binding surfaced only on a later, unrelated variable-usage audit.

**The safe pattern**
```js
const current = instance.componentProperties[swapKey].value;   // node ID
if (current !== desiredId) instance.setProperties({ [swapKey]: desiredId });
// else: leave it alone — re-asserting a matched value is not a no-op
```

**Assertion** — Snapshot each instance's local overrides (bound-variable IDs on children's fills/strokes) before the pass, diff after. An instance whose swap value didn't change but whose overrides did is a B5 hit — fail the phase and name the instance.

## B6. Setting reactions on an instance replaces, not merges

**What you expect / What actually happens** — Adding a hover reaction via `setReactionsAsync` looks like it should layer onto whatever the main component already defines. `reactions` is a single list, not a merge target: the call replaces the instance's whole inherited list with exactly the array passed. Any reaction the main component defined that isn't re-listed is gone from this instance only.

**How it shows up** — A pass adding a hover state for a demo silently deletes click-through navigation on every button it touches. The diff shows only additions, never a removal, so review misses it — there is no line to flag.

**The safe pattern**
```js
const existing = instance.reactions ?? [];
await instance.setReactionsAsync([...existing, newReaction]);   // read off the instance first
```

**Assertion** — Re-read `instance.reactions` after the call; confirm the length grew by exactly what was added and every trigger type present before (`ON_CLICK`, `ON_HOVER`, …) is still present after.

## B7. INSTANCE_SWAP defaultValue is a node ID, not a component key

**What you expect / What actually happens** — Components are addressed by a 40-character published key elsewhere in the API (`importComponentByKeyAsync`), so `defaultValue` looks like it should take that key too. It takes a file-local node ID (`"2:22"`) instead — a key passed where an ID is expected simply fails to resolve.

**How it shows up** — Creation code adapted from paint- or variable-binding code (which does use keys) sets `defaultValue: iconComponentKey`. No error is thrown; the swap picker shows a blank default and new instances start with no visible icon until someone manually re-picks one.

**The safe pattern**
```js
const icon = figma.currentPage.findOne(n => n.name === 'icon/check' && n.type === 'COMPONENT');
mainComponent.addComponentProperty('Icon', 'INSTANCE_SWAP', icon.id);   // node ID, not icon.key
```

**Assertion** — `await figma.getNodeByIdAsync(defaultValue)` should resolve to a `COMPONENT` or `COMPONENT_SET` in the same file. `null` means it was seeded with a key.

## B8. Tokenised line-height and mode-correct ratio line-height are mutually exclusive

**What you expect / What actually happens** — Binding `lineHeight` or `letterSpacing` to a variable looks like it should behave the way `fontSize` does: set the variable, the value follows, still expressible as a ratio the way unbound text accepts `150%` directly. It doesn't. A bound field is always applied in `PIXELS`, never `PERCENT`, regardless of the variable's own declared unit. Writing `{ unit: 'PERCENT', value: 150 }` onto a bound field silently drops the binding; re-binding it forces `PIXELS` again. No state in Figma today holds both a binding and a percentage at once — this is a platform limit, not a scripting mistake, and there is no code-side workaround. It extends the SKILL.md type rule (bind size + line-height + family + weight to text styles): binding line-height buys a code token at the cost of the ratio.

**The trade-off — pick one per type step, and record which.** *Tokenise:* line-height becomes a fixed pixel number per mode (`Desktop: 24px`, `Mobile: 22px`) — clean for Dev Mode and code export, but the ratio to font-size freezes, so if font-size changes later outside that mode's fixed steps, line-height won't follow and nothing flags the drift. *Ratio:* line-height correctly tracks font-size as a proportion, matching the type scale's intent, but it is no longer a variable — no export, no cross-mode diff can see it, and it becomes a plain number kept in sync by hand. Different steps may choose differently — display sizes tolerate frozen pixels better than body copy does. Whichever side wins, **write the decision and the reason into the text style's description or the validation report** (e.g. `"bound to --leading-lg, 24px @ Desktop — frozen, not ratio; revisit if base size changes"`); nothing else in the file records which trade-off was taken.

**How it shows up** — A migration binds every style's `lineHeight` to a variable. A later, unrelated script — fixing letter-spacing, say — reads the current `PIXELS` value and "restores" it to the spec's `PERCENT` value, because that's what the file showed pre-tokenisation. That write unbinds the variable with no error; the next token audit reports it declared-but-unused despite having been bound commits earlier.

**The safe pattern**
```js
await figma.variables.setBoundVariableForField(textNode, 'lineHeight', lineHeightVar);  // always PIXELS
if (!textNode.boundVariables?.lineHeight) textNode.lineHeight = { unit: 'PERCENT', value: 150 };
// else: leave it — a percent write here silently unbinds an already-tokenised node
```

**Assertion** — `console.assert(textNode.boundVariables?.lineHeight)` and `console.assert(textNode.lineHeight.unit === 'PIXELS')`, re-run after every later phase, not just the one that created the binding. Regressions come from subsequent, unrelated writes to the same field, not from the binding call itself.

## B9. setBoundVariableForPaint leaves the paint's cached RGB in place

**What you expect / What actually happens** — After `setBoundVariableForPaint(paint, 'color', variable)`, the paint's `color` field looks like it should update to the resolved value, the way a CSS custom property updates every consumer. It doesn't. The call returns a *new* paint object with `boundVariables.color` correctly set — SKILL.md's migration ladder already flags that you must reassign this new object into the array — but that object's own `color` field still carries whatever RGB was there before, often the prior literal, or `{0,0,0}` on a fresh paint. The canvas renders from that cached field and does not resolve the binding per frame. The binding itself is correct anywhere something actually reads it — library mode switches, Dev Mode's panel, `resolvedType` lookups — only the drawn pixels lag.

**Corollary, and the dangerous part:** if the resolved colour happens to be close to the stale cached one, a visual review passes cleanly. A semantic token aliased one step off in the ramp can sit in a file for months, pass every screenshot-based check, and surface only when someone reads the resolved value directly or a mode switch forces a real repaint.

**How it shows up** — A rebind pass re-points 40 fills, reassigns the returned paint objects into `fills` exactly as documented, and a screenshot-diff validator comes back clean — because the screenshot is drawn from the same stale cache the binding never touched. Colours diverge from spec only the next time Figma is forced to re-resolve them, by which point the change has shipped.

**The safe pattern**
```js
const rgb = variable.valuesByMode[modeId];                               // {r,g,b,a} for this mode
const bound = figma.variables.setBoundVariableForPaint({ ...node.fills[0] }, 'color', variable);
node.fills = [{ ...bound, color: { r: rgb.r, g: rgb.g, b: rgb.b } }, ...node.fills.slice(1)]; // write the cache too
```

**Assertion** — Don't validate by screenshot alone; a pixel diff can't see this by construction. Read `node.fills[0].color` back and compare numerically, per channel, against `valuesByMode[modeId]` resolved through the full alias chain.

## B10. Variant properties can be bound to STRING variables

**What you expect / What actually happens** — A `VARIANT` property (`State: Default/Hover/Pressed`) looks fixed to a literal string per instance, unlike colour or dimension properties. It isn't: the same alias mechanism applies — `figma.variables.createVariableAlias(stringVariable)` as the property's value in `setProperties`. The `STRING` variable's per-mode value must match a variant option exactly, case-sensitive.

**How it shows up** — Not a bug so much as a missed capability: teams manually re-set `Theme`/`Density` on every instance to track the file's mode, unaware the alias path exists, and carry that as ongoing manual upkeep instead of a one-time binding.

**The safe pattern**
```js
const themeVar = await figma.variables.getVariableByIdAsync(themeStringVarId);  // STRING, "Light"/"Dark"
instance.setProperties({ Theme: figma.variables.createVariableAlias(themeVar) });
```

**Assertion** — Read back the bound properties and confirm `Theme` references the variable, not a literal. Switch the variable's mode locally and re-read the resolved variant to confirm it changed unassisted.

## B11. Switch the variant before applying content properties

**What you expect / What actually happens** — `setProperties({...})` looks safe to call with a variant switch and content overrides (text, boolean, instance-swap) in one object, order-independent within that object. It isn't: switching `VARIANT` changes which underlying tree the instance points at, and content properties resolve against whichever tree is current *at the moment they're applied* — not guaranteed to be the new one.

**How it shows up** — One call — `setProperties({ Size: 'Large', Label: 'Continue', Icon: iconId })` — where `Label` sometimes lands on the `Large` variant's text layer and sometimes silently no-ops against the `Default` variant's now-discarded layer. The failure is intermittent and reads as a flaky script rather than an ordering bug.

**The safe pattern**
```js
instance.setProperties({ Size: 'Large' });                     // variant switch, own call, awaited
instance.setProperties({ Label: 'Continue', Icon: iconId });   // content, separate call after
```

**Assertion** — Read back the actual node (`instance.findOne(n => n.name === 'Label')`) and confirm its value matches what was set. A clean return from `setProperties` also happens on a silent stale-tree hit, so the return value alone proves nothing.

## B12. `importVariableByKeyAsync` inside the owning file returns a stuck remote wrapper

**What you expect / What actually happens** — Importing a variable by key from inside the file that publishes it should hand back the local variable. It hands back an object whose `variableCollection.remote` stays `true` — a self-referencing import wrapper that never settles (re-checked minutes later, unchanged).

**How it shows up** — A rebind pass reports 0 errors and 0 unknowns, yet an independent re-census by `collection.remote` still shows thousands of "remote" bindings — almost exactly the count just "fixed".

**The safe pattern** — Never import as the terminal step when already in the owning file. Call `figma.variables.getLocalVariablesAsync()` once, build `key → local variable object`, and bind to that object. A rename map (ghost name → target key) still resolves through this path.

**Assertion** — After the pass, count bindings whose variable's `variableCollection.remote === true`; it must be zero.

## B13. Build indices with one bulk call, never per-id awaits

**What you expect / What actually happens** — `getVariableByIdAsync(id)` in a loop over ~500 ids looks harmless. It is ~500 sequential round trips *before any real work*, and it blew past the runner's execution budget — surfacing as `"MCP server connection lost"`, indistinguishable from a flaky network, four runs in a row. A same-size read-only census succeeded, which is how the index-building (not the writes) was isolated as the cause.

**The safe pattern** — `const all = await figma.variables.getLocalVariablesAsync()` once; derive `byId`, `byName`, `byKey` maps in memory.

## B14. Changing a text node's fills does NOT need `loadFontAsync` — and loading an absent family aborts the whole script

**What you expect / What actually happens** — Rule 8 ("load fonts before touching text") reads as covering fills. It doesn't: `node.fills = …` and `setRangeFills` both succeed with the font unloaded. What *fails* is an explicit `loadFontAsync` for a family the plugin runtime lacks (custom faces like Aeonik/Platform): `"font family does not exist"` — and because scripts are atomic, that one throw discards every rebind in the run.

**The safe pattern** — Pre-load fonts only for typography edits (`characters`, `fontSize`, `fontName`, spacing). For paint rebinds, don't load anything; wrap per-node text writes in `try/catch` and count failures so a genuine font requirement shows up as a number, not an abort.

## B15. Parallel per-page scripts race with component inheritance — key the second pass on state, not on change

**What you expect / What actually happens** — Fan-out is one script per page (B-rule: set the page once). A sweep that flags "containers I just rebound" and then fixes their children misses every instance whose *component* was rebound by a concurrent script on the Components page: by the time this page's walk reaches them, the instance's fill already reads as the new value, so it is never flagged, and its overridden child inks stay stale. On one migration that was ~95 labels left light on a bright fill after a pass that reported 0 leftovers.

**The safe pattern** — After the fan-out completes, run an idempotent pass on every page keyed on **what the fill is** (`stop.boundVariables.color.id ∈ targetSet`), not on what this script changed. Report leftovers by the same state-based census.

## B16. Verifying small things: inline `node.screenshot()`, and when a screenshot can't tell you anything

- `await node.screenshot({ maxDimension })` returns the PNG inline from a `use_figma` script — no separate tool call, and it composes with node lookup in one step.
- Figma does not upscale: a 40 px badge comes back as a 40 px image. For anything that small, verification is a **readback** — the bound token name, the resolved hex, the computed contrast — not a picture.
- `COMPONENT_SET` nodes carry Figma's own purple dashed outline as a real stroke (`#8a38f5` / `#9747FF`). It is editor chrome; exclude it from any raw-paint census or it reads as a brand violation on every component set.

## B17. `resize()` silently flips that axis's auto-layout sizing mode to FIXED

**What you expect / What actually happens** — You set `primaryAxisSizingMode = 'AUTO'` so a card hugs its content, then call `resize(240, 1)` to pin only the width. `resize` writes **both** axes, and writing a height on an auto-layout frame switches the primary axis back to `FIXED`. The frame stays 1 px tall no matter what you append. Nothing throws; the returned node ID looks fine; the bug only shows up in a screenshot, where the content is clipped to a sliver.

**The safe pattern** — Set sizing modes **after** `resize()` and after the children are appended, never before:

```js
c.resize(240, 1);
c.appendChild(child);
c.counterAxisSizingMode = 'FIXED';   // keep the 240 width
c.primaryAxisSizingMode = 'AUTO';    // and hug the height
```
Then assert it: `return set.children.map(v => ({ n: v.name, h: Math.round(v.height) }))`. A height of 1 is the signature.

## B18. `query()` attribute values collide with type tokens — `TEXT[name=Text]` matches nothing

**What you expect / What actually happens** — `v.query('TEXT[name=Text]').first()` returns `null` for a text node genuinely named `Text`, so the next line dies with `cannot set property 'componentPropertyReferences' of null` and the atomic script discards everything. The selector grammar resolves the bare value `Text` as the node-type token, not as a string. `[name=Title]`, `[name=Label]`, `[name=Body]` all work — the collision is only with words that are also type names (`Text`, `Frame`, `Component`, `Instance`, `Ellipse`, …).

**The safe pattern** — Never name a node after its own type. Use a role name (`Anchor`, `Initials`, `Message`, `Eyebrow`) and query that. The component *property* may still be called `Text`; only the node name has to avoid the collision.

## B19. `addComponentProperty(..., 'INSTANCE_SWAP', value)` takes the component's **`id`**, not its `key`

**What you expect / What actually happens** — Every other place you hand a component across a boundary wants the publishable `key`, so you reach for it here too:

```js
set.addComponentProperty('Icon', 'INSTANCE_SWAP', iconComponent.key);   // throws
// Error: Property value is incompatible with component property type
```

The message reads like a *type* problem, so the natural next move is to try a node, a variant, or a remote key — all of which fail the same way. The property's default value is a **node id**, and nothing in the error says so.

A probe settles it in one call. Local and remote components behave identically — this is not a remote-library restriction:

| passed | result |
|---|---|
| `local.key` | FAIL |
| `local.id` | **OK** |
| `existingLocal.key` | FAIL |
| `existingLocal.id` | **OK** |

**The safe pattern**

```js
const icon = page.findOne(n => n.type === 'COMPONENT' && n.name === 'Icon / plus');
const prop = set.addComponentProperty('Icon', 'INSTANCE_SWAP', icon.id);   // id, not key
inst.componentProperties = { [prop]: icon.id };
```

**The corollary that actually costs time:** a component from a **remote** library has an `id` that is only valid while it is imported into the current document, so it cannot serve as a durable instance-swap default. If the icons you want to swap live in a remote set, vendor one locally first and point the default at that. This is the same argument `icon-system` makes for owning the family — here it shows up as a hard API wall rather than a preference.

## B20. A hidden `INSTANCE` exposes **zero children** — reveal it before you read or write inside it

**What you expect / What actually happens** — You sweep a variant to recolour its icon glyphs and find nothing:

```js
v.query('VECTOR').toArray()        // []
inst.findOne(n => n.type === 'VECTOR')  // null
inst.children.length               // 0   ... while inst.visible === false
```

Nothing throws. `findOne`, `findAll`, `query` and `children` all agree that the subtree is empty, so the sweep reports success on a set where every hidden icon kept its old colour. This bites hardest on exactly the nodes you most want to reach: the optional leading/trailing icons behind a BOOLEAN property are hidden in most variants by definition, so a "recoloured all 120 glyphs" run can silently touch 20.

**The safe pattern** — toggle, act, restore:

```js
for (const inst of v.query('INSTANCE').toArray()) {
  const was = inst.visible;
  inst.visible = true;                       // children materialise
  for (const g of inst.query('VECTOR').toArray()) bindStroke(g, iconToken);
  inst.visible = was;                        // put it back
}
```

**Assert the count, don't trust the run.** `value-preserving-migration`'s rule applies verbatim: a sweep that finds nothing is indistinguishable from a sweep that worked, unless you check. Return the number of glyphs touched and compare it to the number you expected (`variants × icon slots`), not to zero.

## B21. `swapComponent` inside a variant set PROPAGATES to the siblings — and bypasses your safety net

**What you expect / What actually happens** — You loop every variant of a 60-variant set, find each icon instance still pointing at the old main, and swap it under the capture-compare-restore net from `icon-system`. The loop reports **2 swapped**. The set has **120** icon instances.

Nothing failed. Figma propagated the first swap across the whole variant set, because sibling variants share structure — so by the time the loop reached variant 2, its instances already pointed at the new component and no longer matched the filter. The other 118 were swapped by Figma, which means they never passed through your net:

- **118 were resized** to the new main's grid (24 px, from a set drawn at 24) — the two the loop touched were the only ones your explicit `resize(16, 16)` reached.
- **72 silently lost their per-instance colour override** and fell back to the fork's source binding, which is *correct-looking* — it is your own token — and therefore invisible in review. A Primary button's icon quietly stopped being dark-on-gradient.

The loop's own counter said everything was fine. The safety net was real, correct, and applied to 1.7% of the population.

**The rule** — *never verify a mass edit with the counter of the loop that performed it.* Derive the expected population from **structure** (variants × slots) and re-measure the whole thing afterwards:

```js
// after the swap pass — not inside it
let ok = 0; const bad = [];
for (const variant of set.children) {
  const want = nm(variant.query('TEXT').first().fills[0].boundVariables.color.id).replace(/^text\//, 'icon/');
  for (const inst of variant.query('INSTANCE').toArray()) {
    const was = inst.visible; inst.visible = true;                 // B20
    const sizeOk = Math.round(inst.width) === 16;
    for (const v of inst.query('VECTOR').toArray()) {
      const b = v.strokes[0]?.boundVariables?.color;
      (sizeOk && b && nm(b.id) === want) ? ok++ : bad.push(variant.name);
    }
    inst.visible = was;
  }
}
return { ok, badCount: bad.length };            // ok must equal variants × slots
```

**Two corollaries.** Expect the ink each variant *should* have to be derivable — deriving it from the sibling label's own bound token (`text/x` → `icon/x`) is what turned an invisible regression into a list of 24. And when that derivation names a token that does not exist yet (`icon/on-brand/inverse`), treat the miss as a finding: a variant whose icon has no legal token is telling you the semantic layer has a hole, not that the variant is fine.
