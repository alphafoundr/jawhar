---
name: design-system-capture
description: 'Use whenever a styling decision surfaces: Khalid says a page is "not our pattern", a treatment repeats with no token, or you are about to invent a style. Captures it in DESIGN-SYSTEMS.md. Triggers: not our pattern, house style, record this pattern.'
---

# Design System Capture

> **Rule 0 — Figma is the source of truth, and design starts there.** Design decisions
> originate in Figma and flow outward to code; code implements them and never authors
> them. When the two disagree, Figma is right and code moves — but a stale Figma value
> is still a decision that must be *made* in Figma before code follows, and the
> disagreement is an intended change to batch deliberately, never a silent edit. A
> source of truth that no parity gate checks is only a preference. **Typography is the one
> exception**: the Figma Plugin API cannot load local or brand fonts, so type is chosen in the
> browser — where the real faces render and are measurable — and pushed to Figma as text styles.
>
> Capture records what tokens cannot express. If a treatment *can* be expressed as a Figma variable or component property, it belongs in Figma instead — `DESIGN-SYSTEMS.md` is not a place to park decisions that dodge the source of truth.


## Overview

The token system encodes values (colours, sizes, ramps) and the gates enforce them mechanically. But a design system is more than its tokens: it accumulates **treatments and idioms** — "hero headlines are all caps", "the first paragraph under a hero is Platform Regular when small", "the brand tutoies", "no arrow glyphs in CTAs". These live in no token, so no gate can catch an agent that misses them. They live here: **`DESIGN-SYSTEMS.md`** (repo root, next to `DESIGN.md`).

The failure this skill exists to prevent is real: the /coaching page was built with correct tokens and green gates, and it still didn't look like the brand — because the casing, the face weights and the voice were undocumented patterns that lived only in Khalid's eye and in a handful of existing pages.

**The rule: if you notice a pattern, or Khalid corrects one, it goes into `DESIGN-SYSTEMS.md` in the same commit as the work that revealed it.** An undocumented pattern is a defect waiting to reproduce.

## The file

`DESIGN-SYSTEMS.md` — one section per domain (typography treatments, section patterns, voice, component idioms, …). Every entry has the same five fields:

```markdown
### T2 — Hero first paragraph, set small, is Platform Regular

**Rule:** The first body paragraph under a hero H1, when set small, is Platform
(display family) at Regular weight — NOT the Aeonik text tier.
**Recipe:** `font-family: var(--type-family-display); font-weight: var(--type-weight-regular);`
with the size/leading/tracking from the `text` triple it sits at.
**Where:** every landing hero; /coaching heroDesc.
**Status:** LAW (Khalid, 2026-08-29).
**Captured from:** /coaching audit — the page shipped Aeonik and read off-brand.
```

- **ID** — stable, prefixed by domain (T = typography, V = voice, S = section patterns, C = component idioms). Never renumber; retired entries stay with a strikethrough.
- **Status** — `LAW (Khalid, date)` when Khalid stated or confirmed it; `PATTERN (verified N pages, date)` when you inferred it from the code yourself; `PROPOSAL (date)` when it's your suggestion awaiting Khalid.
- **Captured from** — the work or correction that surfaced it. This is the audit trail.

## What to capture

- **Type treatments** that tokens don't express: casing, which face/weight a context uses, where the gradient signature appears, what a first paragraph is set in.
- **Section and layout idioms** that repeat across pages: the eyebrow → heading → copy rhythm, the DOM order of label and heading, spacing rhythms between sections.
- **Voice and copy rules**: tutoiement, banned glyphs (arrows in CTAs), how CTAs are phrased, which words the brand uses.
- **Component idioms**: "compose the button, never re-declare it", how a card is assembled, when a section uses glass vs solid.
- **Anti-patterns**: the thing someone actually shipped once and had to remove. An entry that says "don't do X — this happened" prevents the next occurrence.

## What NOT to capture

- **Anything a token already enforces.** "Brand text is `--text-brand-default`" belongs to DESIGN.md — restating values here creates a second source of truth that drifts.
- **One-offs.** A treatment used by exactly one page and not intended to spread is that page's business, not a system pattern. If Khalid wants it to spread, he'll say so — then it's an entry.
- **Vague taste.** "Make it feel premium" is not capturable. A rule must be concrete enough that two agents applying it independently produce the same markup. If you can't write the recipe, you don't understand the pattern yet — ask.
- **Mechanical rules with a better home.** If a rule can be enforced by a gate or a lint, it belongs in the gate (like `tokens:raw`) or the component (like `Headline` owning its caps) — the file records the decision and points at the enforcement, it doesn't replace it.

## Process

1. **Verify before writing.** A pattern claimed from memory is a guess. Grep the existing pages for the treatment before you record it: `grep -rn "text-transform" --include="*.module.css"` and friends. If the pages disagree, write the entry with what Khalid stated as the Rule and note the drift in Where — the disagreement itself is worth capturing, because fixing it is now a task.
2. **Write the entry in the same commit** as the code that applies (or reveals) the pattern. A capture that lands later is a capture that gets forgotten.
3. **Prefer enforcement over prose.** When a pattern can move into a component (`Headline` owning its caps) or a gate, do that too, and mark the entry as enforced-by. Prose is the floor, not the ceiling.
4. **Conflicts go to Khalid.** If a new pattern contradicts an existing entry or a DESIGN.md law, do not silently pick a winner — surface it, capture the decision, then apply it.
5. **Keep DESIGN.md and this file in their lanes.** DESIGN.md = generated token reference + the nine usage laws (edit via `tokens/docs.mjs`). DESIGN-SYSTEMS.md = the living registry of treatments and idioms. Cross-link, don't duplicate.
