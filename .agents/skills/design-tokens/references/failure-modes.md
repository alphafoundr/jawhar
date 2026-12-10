---
name: failure-modes
description: How a token system fails silently — shorthand collisions, invalid substitutions, incomplete type triples, self-diffing drift checks, platform-exclusive tokens misread as dead, state-shape conflation, framework-free utility classes, and cascade/contrast traps token audits miss.
---

# Failure modes — bugs that look correct in review

> Part of the [design-tokens skill](../SKILL.md). Load when auditing an existing token system.

No error, no build failure, no visible diff on a quick look — that's the common thread. SKILL.md's validation pass catches missing or wrong tokens; this catches tokens that are individually correct but combine into something the browser silently discards or a scan silently misreads.

## Composite tokens dropped whole inside a shorthand

**Symptom** — an animation/transition never plays; no console error; the element just appears or disappears instantly, and the CSS reads as reasonable.

**Why it happens** — a composite token stores two values with a space (`--transition-base: 200ms ease-out`). `animation: fadeIn var(--transition-base) ease-out;` expands to `fadeIn 200ms ease-out ease-out` — two timing functions on one sub-property, invalid per the shorthand grammar. An invalid custom-property substitution has no partial fallback: the whole declaration is dropped, not degraded.

**Detection** — `grep -rn "animate-fade-in" src --include=*.jsx --include=*.css | wc -l`. Here: **117** references across **54** files, against `src/index.css:599-605`, which defines both `.animate-fade-in` and `.animate-fade-in-scale` this way.

Then check for shadowing before you claim the usages are dead — this is the step that is easy to skip. `grep -rn "^\s*\.animate-fade-in" src --include=*.css` finds a *second*, unscoped definition at `src/pages/Ceremony.css:493` with literal values, valid, imported by three route components. Once any of those routes loads, it enters the global stylesheet and `.animate-fade-in` starts working app-wide — with the wrong animation. So the honest finding is not "117 dead": it is **22 `.animate-fade-in-scale` usages dead unconditionally**, and **94 `.animate-fade-in` usages whose behaviour depends on which route the user visited first**. Load-order-dependent is worse than dead, because it reproduces inconsistently.

Generalise: a broken global utility may be masked by an unscoped redefinition in a *page* stylesheet. Always grep for competing definitions of the selector before reporting the blast radius.

**Fix** — split the composite: `--duration-base: 200ms`, `--ease-base: ease-out`. A combined token is fine as a pure alias used *alone* in a shorthand — never alongside a literal filling the same slot.

**Guard** — a computed-style test, since the bug only exists at computed-value time: render `.animate-fade-in`, assert `getComputedStyle(el).animationDuration !== '0s'` (invalid shorthands resolve to the initial value).

## Bare arithmetic inside `color-mix()` computes to nothing

**Symptom** — an intended tinted background renders with no background at all; reads as "transparent by design" rather than a bug.

**Why it happens** — arithmetic outside `calc()` is invalid CSS. `color-mix(in srgb, var(--positive) 0.1 * 100%, transparent)` puts a literal `0.1 * 100%` where one percentage is expected — the function is invalid, and an invalid substitution computes to the initial value: silent blanking, no fallback.

**Detection** — `grep -rnE "color-mix\(.*[0-9.]+\s*\*\s*[0-9.]+\s*%" src --include=*.css`. Live here: **48 matches across 14 files**, every one currently invalid — e.g. `src/components/AICoachWidget/ActionCard.css:34`, `background: color-mix(in srgb, var(--positive) 0.1 * 100%, transparent);`.

Note the regex. The obvious form, `color-mix\([^)]*…`, returns **zero** matches on this exact codebase: `[^)]*` cannot cross the `)` that closes the inner `var(--positive)`, and virtually every real violation puts the arithmetic *after* a `var()`. A detection command that reports clean on a dirty tree is worse than no command — run yours against a known-bad line before trusting it.

**Fix** — never write an expression as a `color-mix()` percentage literal: pre-compute it (`0.1 * 100%` → `10%`) or wrap it (`calc(0.1 * 100%)`). Better — store the percentage as its own token (`--overlay-10`) so no arithmetic happens at the call site.

**Guard** — a stylelint rule (or grep CI step) failing any `color-mix(...)` argument matching `/[0-9.]+\s*\*\s*[0-9]/` outside `calc(`.

## A tokenised font-size is not a text style

**Symptom** — headings "don't look like the design" and no single rule is wrong — the browser's default `line-height` (~1.2) and `normal` tracking are filling gaps the scale never closed.

**Why it happens** — a type step is `size + line-height + tracking` together; tokenising size alone leaves the other two axes un-pinned.

**Detection** — compare axis reference counts, then raw literals still in play: `grep -rc "font-size:\s*var(" src --include=*.css` vs `grep -rc "line-height:\s*var(" src --include=*.css` vs `grep -rc "letter-spacing:\s*var(" src --include=*.css`, then `grep -rEc "line-height:\s*[0-9.]+(px|em)?[^;]*;" src --include=*.css | grep -v "var("` for the raw count. Measured here: **1074** tokenised font-sizes vs **6** tokenised line-heights and **6** tokenised letter-spacings, against **180** raw line-heights and **135** raw letter-spacings. The large-step rhythm tokens (`--leading-lg…display`, `--tracking-lg…display`) exist in `tokens.json` and are unreferenced in CSS.

Audit the scale itself for holes too, by diffing the axis key sets rather than eyeballing them:

```
node -e "const t=require('./tokens/tokens.json');const k=o=>Object.keys(o).filter(x=>!x.startsWith('\$'));
const f=k(t.font.size),tr=k(t.font.tracking);console.log(f.filter(x=>!tr.includes(x)))"
```

Here `font.size` and `font.leading` both carry all 12 steps, but `tracking` is missing **`xs`, `sm`, `base` and `3xl`** — four sizes at which tokenising tracking is impossible even for someone trying to do it right. Holes like this masquerade as developer sloppiness; they are scale bugs.

**Fix** — ship type as a triple per step, even when tracking is `0` for most sizes (explicit `0` ≠ absent). Audit for step-count parity across all three axes before calling the scale complete.

**Guard** — a script asserting every `font-*.{size}` key in `tokens.json` has a sibling `leading-*` and `tracking-*` key at the same step name; fail CI on any axis-count mismatch.

## A drift check that diffs generated output against itself proves nothing

**Symptom** — `npm run check:tokens` passes clean indefinitely while a token declared months ago has no CSS variable, no Kotlin field, nothing downstream.

**Why it happens** — `--check` regenerates artifacts from `tokens.json` and diffs against the committed copy. If an emitter silently skips a token, both sides of the diff are missing it identically — "no drift" is true and useless, since it can only ever compare generated-vs-generated.

**Detection** — `grep -n "buildAll\|normalize(" scripts/gen-tokens.mjs` to see whether `--check` is artifact-vs-artifact or declaration-vs-artifact. To prove the gap: delete one token's handling from an emitter, rerun the check, confirm it still exits 0.

**Fix** — this repo already has the real fix: `assertEmitCoverage()` in `scripts/gen-tokens.mjs`, called unconditionally from `buildAll()` before `--check` even branches. It walks every declared `$extensions.cssVar` / `android:true` / `android.extended` and asserts the name actually appears in the emitted artifact — declaration-vs-artifact, immune to both-sides-agree.

**Guard** — keep the assertion inside `buildAll()`, not gated behind `--check`, so a plain `npm run gen:tokens` catches it too. It throws with the exact path and reason; don't let a refactor move it behind the flag.

## Cross-platform tokens look dead on every single-platform audit

**Symptom** — an "unused token" sweep of web flags `--nav-item-radius` as dead. Someone deletes it; Android breaks, or re-adds an equivalent under a new name next release.

**Why it happens** — note the precise shape, because it is not "the token is missing on web". `--nav-item-radius` is declared in `tokens.json:441` with *both* `cssVar` and `android: true`, and it is duly **emitted to both platforms** — `src/styles/tokens.generated.css:307` and `AfDimens.navItemRadius`. What it has on web is no **consumer**: `grep -rn "var(--nav-item-radius)" src --include=*.css` returns nothing, deliberately, because every nav state shares one radius so the pill never changes shape mid-transition. Emitted-but-unconsumed is indistinguishable from dead to any grep that only counts references.

**Detection** — separate the two questions. `grep -n -- "--nav-item-radius:" src/styles/tokens.generated.css` answers *is it emitted*; `grep -rn "var(--nav-item-radius)"` answers *is it consumed*. Only the pair is meaningful. Then read `$extensions` before concluding anything.

**Fix** — a token with no consumer on some platform needs a documented consumer contract in the token itself — a `note` extension stating who consumes it, who does not, and why. This repo goes one better and pins the decision with a regression test (`NavItem.test.jsx` asserts the token never reappears in `NavItem.css`), so the next person to "fix" the unused token fails CI instead of shipping a shape change. Without either, every future audit re-derives "unused" from zero context.

**Guard** — the dead-token audit must read `$extensions.android` / `$extensions.web` before reporting a candidate, and must bucket — never silently drop — any token whose declared platforms exclude the one being scanned.

## Selection conflated with hover/pressed alpha washes

**Symptom** — a selected row reads as merely hovered in dark mode, or a resting selected state shifts shade depending on what's beneath it, which a sustained state should never do.

**Why it happens** — `--bg-hover`/`--bg-pressed` are alpha washes by design (`$alpha` over the canvas ink), correct because they composite over any surface for a transient state. `--bg-selected` needs the opposite shape — an opaque ramp step — because a selected row must read identically under anything, including a further hover wash layered on top.

**Detection** — `grep -n '"selected"\|"hover"\|"pressed"' tokens/tokens.json`. `$alpha` in the value means a transient wash; `$ref` to a primitive means an opaque step. A `selected` token resolving to `$alpha` is the bug. This repo's `--bg-selected`/`-selected-hover`/`-selected-pressed` (`tokens.json:159-161`) already resolve to `$ref` — use that shape as the reference elsewhere.

**Fix** — model transient vs sustained interaction as different value **shapes**, not different values of one shape. Hover/pressed stay alpha washes; selected states alias opaque ramp steps, one or two deeper than the resting surface. Reusing `--bg-hover` for "selected, close enough" passes light-mode review and reads wrong in dark, because alpha-over-tint and opaque-step diverge exactly where the tint is strongest.

**Guard** — a token-shape lint asserting every `*.selected*` state resolves to `$ref`/opaque `$rgba`, never a fractional `$alpha`; run alongside `assertEmitCoverage()`.

## Utility classNames from a framework the project never installed

**Symptom** — a component renders flat (no background, padding, radius) as if its stylesheet failed to load, while siblings on the same page look fine.

**Why it happens** — JSX authored or pasted with Tailwind-style classes (`flex`, `items-center`, `gap-3`, `rounded-lg`, `text-gray-400`) in a project with no Tailwind dependency and no CSS defining those names. `className` accepts any string; nothing errors.

**Detection** — `grep -n "tailwind" package.json` (no match), then `grep -rlE 'className="[^"]*\b(flex|items-center|gap-[0-9]|rounded-(lg|full|md)|p-[0-9]|text-gray-[0-9]+)\b' src --include=*.jsx`, which returns exactly four files here — `ProjectCompletionWizard.jsx`, `properties/PropertyManagerModal.jsx`, `AllTasks.jsx`, `DesignSystem.jsx` — and none of those class names is defined in any stylesheet (`grep -rn '^\.flex\s*{\|^\.gap-\|^\.rounded-' src/index.css src/styles/*.css` returns zero hits).

**Fix** — replace the utility strings with the project's token-backed classes and component CSS (component CSS lives alongside its JSX). Adopting utility classes for real is a dependency decision — needs explicit approval, not an accidental copy-paste import.

**Guard** — a CI check extracting every literal `className` from JSX and verifying it resolves to a selector defined somewhere in the compiled CSS; fail on any class with zero matches.

## Specificity and `!important` beat token intent

*(A7 — a cascade bug wearing a token's clothes: the token value is correct and the override still doesn't render.)*

**Symptom** — a focus ring built from a correct token never appears, or `a:hover` keeps painting over a component class's override, and the diff looks correct in review because the values are right.

**Why it happens** — `a:hover` carries specificity `(0,1,1)`, beating a plain class like `.nav-item--row` at `(0,1,0)` regardless of source order. This repo also carries a global reset, `src/index.css:128`: `*:focus { outline: none !important }` — any non-`!important` author `outline` loses to it unconditionally, at any specificity.

**Detection** — `grep -n "outline:\s*none\s*!important" src/index.css` finds the global rule; then check whether a component fights it with a plain `outline`. The workaround is already documented inline at `src/components/ui/NavItem.css:235`, `src/pages/Focus.css:1960`, `src/pages/Store.css:194` and `src/components/Settings/AITab.css:44` — each explains the ring uses `box-shadow` because the reset doesn't touch it.

**Fix** — when a token-driven state doesn't render, check the cascade before re-checking the token's value. For focus rings, route through `box-shadow` (or a pseudo-element), not `outline`.

**Guard** — an accessibility-testing pass rendering each interactive component and asserting `getComputedStyle(el, ':focus-visible').boxShadow` is non-empty after focus — a token correctly defined in source is not evidence it was ever applied.

## The large-text contrast cliff hides inside a single brand token

*(A8 — the token is correct at the size it was checked against; the failure is reusing it elsewhere.)*

**Symptom** — a brand accent passes contrast at 24px, ships, gets reused on a 14px badge, and fails AA — nobody re-checks because "it's the same token, already checked."

**Why it happens** — WCAG's large-text exception (3:1 vs 4.5:1, for ≥24px or ≥18.66px bold) is a cliff: a colour at 3.9:1 is compliant above the threshold and non-compliant the instant it drops below. A single token carries no "only safe above 24px" metadata.

**Detection** — for any token whose only recorded ratio sits between 3:1 and 4.5:1, find every usage and its font-size/weight: `grep -rn "var(--brand-primary)\|var(--action-text)" src --include=*.css`, then check the `font-size`/`font-weight` in the same rule block. Any hit under 18.66px-bold/24px-regular using a sub-4.5:1 token is a live failure.

**Fix** — ship two tokens for a marginal hue: the decorative one (large type, icons, fills) and an ink-grade twin computed to clear 4.5:1 for body/caption use. This repo does this for `--info` — `tokens.json:241`'s note reads "500-as-text fails AA on white (4.2:1)", resolved with `brand-600` (`#9D74FF`) instead of the fill-grade `500`. Never reuse a fill-grade step as text colour without re-deriving contrast at the size it will render at.

**Guard** — extend the accessibility-testing contrast pass to record, per resolved colour, the minimum font-size/weight it was validated at, then fail if the same token is later applied below that threshold anywhere in the codebase.

## The value is right and the token is still wrong

A migration sweep picks tokens by matching values. That is necessary and not sufficient —
several classes of declaration have a *correct* nearest token that is the wrong answer.

**`font-size` on an emoji is a dimension, not typography.** 21 rules sized a glyph with
`font-size`, and their values matched `--size-*` almost exactly (24px = `--size-lg`, 32px =
`--size-xl`) while sitting 8–19% from any type step. Snapping them to `--font-*` would have
been precise and wrong. Detect by selector (`emoji|icon|glyph|avatar|marker`) *and* by exact
`--size-*` hit at ≥20px, because names lie and an exact dimension match at icon scale does not.

**`line-height: 1` is never drift.** 31 rules carried it, all on single-glyph elements where
the glyph box *is* the line box. Every automated pass read them as untokenised and tried to
pair them with their size step, which would have grown a 20px emoji's line box by half. If
your scale has no way to say "none", add one — `--leading-4xl` also resolves to `1`, but
reaching for it on an emoji asserts something false.

**Size-paired tracking is wrong for numerals.** Pairing a negative `letter-spacing` with its
font-size step is right for text. Applied to a clock at `--font-base` it produced
`--tracking-base`, which is an explicit `0em`, silently removing a −0.5px tightening from a
readout inside a fixed-width pill. The compact variant was worse: `--tracking-xs` is
*positive*, flipping tightening into loosening. Numerals want the numeral role regardless of
their size.

**`em` is not `rem`.** `em` resolves against the PARENT, so converting it to an absolute
token is not value-preserving — and it destroys the relationship it existed to express.
Editor content at `1.75em` keeps its hierarchy whether the note renders in a compact panel
or full screen. Exclude `em` from any size sweep and say why in the file.

**The root font-size cannot be a rem-based token.** `html { font-size: var(--font-base) }`
where `--font-base` is `1rem` is circular: `rem` is defined *by* that declaration. It
survives only because the spec resolves `rem` against the initial 16px for the root element,
which is an accident to depend on.

## A documented exception with no token is an invitation

A token group's own note said the timer numerals "run lighter than regular (font-weight 300)
and deliberately have no token." Two things went wrong. The declared `@font-face` axis
started at 400, so the raw 300 those numerals carried clamped to 400 and never rendered as
designed. And because there was no token, an automated sweep read the note, applied
`font-weight: 300` to four more rules, and produced 400 everywhere instead — looking like a
regression while faithfully following the documentation.

If an exception is real enough to document, it is real enough to name. Prose tells a human
what to do; a token tells the sweep.

**Corollary — check that the platform can express the value.** The axis in that story was
never clipped at the source: requesting `wght@100..900`, `wght@200..800` and `wght@300..700`
from Google's css2 endpoint returns byte-identical woff2 files, because the served font
carries the full axis and only the CSS descriptor changes. A range in `@font-face` is a
*declaration of what you permit*, not a property of the file. Widening it cost nothing;
believing the comment cost a shipped regression.
