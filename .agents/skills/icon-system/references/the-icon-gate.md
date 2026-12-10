# The icon gate

What the check in Step 5 must do, and how it stays honest. Runs in CI alongside the other token
gates; a project with one aggregate `tokens:all` script wires it in there.

## Inputs

- the generated registry (glyph name → path data)
- the library map (glyph name → upstream key) — the proof of provenance
- the source tree
- the allow-list

## Failures

**1. Foreign icon package, by name.** Match on the import specifier, not on usage:

```
lucide-react · react-icons · @heroicons/* · phosphor-react · @phosphor-icons/*
feather-icons · @tabler/icons* · @iconify/* · @mui/icons-material · font-awesome
```

Keep the list explicit and additive. A generic heuristic ("anything ending in `-icons`") both misses
real ones and flags innocent modules.

**2. A hand-rolled inline `<svg>` on the icon grid.** Classify by `viewBox`, never by filename or by
the presence of `<path>`:

| viewBox | verdict |
|---|---|
| the icon grid (`0 0 24 24`, or whatever the library draws on) | **fail** — an icon that escaped the primitive |
| a logo/wordmark aspect (`0 0 1214 366`) | pass — not an icon |
| a large square (`0 0 1000 1000`, `0 0 200 200`) | pass — animation rig, progress ring, artwork |
| none, with zero shapes | pass — a bare `<defs>` gradient block |
| the primitive's own file | pass — exempt it by path, it *is* the renderer |

Off-grid sizes near the icon range (a 20×20 control glyph) are judgement calls: allow-list them with
a reason rather than widening the rule, or the rule stops catching anything.

**3. An `<Icon name="…">` that does not resolve.** Read the JSX attribute raw. A name built from a
variable can't be checked statically — resolve what you can and report the dynamic ones as a count so
they are visible rather than silently skipped.

**4. A registry glyph with no library key.** This is the rule that makes an invented glyph impossible:
a hand-drawn path can be added to the registry, but it cannot be given a key that exists upstream.

**5. A stale allow-list entry.** An allowance claims a count; if the file now has *fewer* inline SVGs
than claimed, fail and say so:

```
✗ components/Card.tsx: allow-list claims 3 inline <svg> but found 0.
  Tighten or remove the entry — a stale allowance is a hole.
```

This is the rule most gates omit and the one that repays itself. Without it, an exemption written for
one situation quietly absorbs everything added to that file afterwards. Every licence expires when
its commit lands.

## Warnings

**Emoji standing in for an icon in markup.** Print the count and the top files. It stays a warning
while the sweep is an open decision, because promoting it to a failure before the owner has agreed to
the appearance change turns their build red for something they never chose. Flip it to a failure in
the same commit that lands the sweep.

Match emoji in rendered markup only — emoji in comments and log strings are fine and flagging them
trains people to ignore the gate.

## The allow-list

```js
const ALLOWED_INLINE_SVG = {
  'components/ui/Icon.tsx':  { count: 1, why: 'the icon primitive itself' },
  'components/Hero.tsx':     { count: 4, why: 'owned by the hero branch; sweep after it lands' },
  'components/ui/Accordion.tsx': { count: 1, why: '20×20 plus that CSS rotates 45° into a close cross — one glyph, one transform; the library plus is filled and changes the weight' },
};
```

Three properties:
- **a count**, so the entry expires (failure 5)
- **a reason a stranger can evaluate** — "not an icon" is not a reason; "1214×366 wordmark" is
- **a path, not a glob.** A glob is a permanent hole with no expiry.

## Output contract

Print the shape of the system every run, pass or fail:

```
{ "registryIcons": 71, "libraryKeysMapped": 120, "inlineSvgAllowances": 7,
  "emojiWarnings": 58, "failures": 0 }
```

Counts make a regression visible even on a green run — `registryIcons` dropping by two is a story.
A gate that prints only "PASS" cannot show you that.

## Prove the gate can fail

Before trusting it, mutate the tree and confirm each rule fires: add a package import, paste a
24-grid `<svg>`, rename a registry key, delete a library key, and delete a swept file's remaining
SVG while leaving its allowance. A gate that has never gone red is an assumption, not a check —
and rule 5 in particular is easy to write in a form that never triggers.
