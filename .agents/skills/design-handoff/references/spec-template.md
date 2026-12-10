# Handoff spec template

Save as `docs/handoff/<component-or-screen>.md`, with `<component-or-screen>.parity.json` beside it.
Fill every slot or delete the section with a one-line reason; never ship a placeholder.

```markdown
# <Component> — handoff spec

| | |
|---|---|
| Design source | <Figma file key / node id, or export path> |
| Design date | <YYYY-MM-DD — export date or Figma version> |
| Code compared | <commit short sha>, <component path> |
| Spec version | <n> — <YYYY-MM-DD> (refreshed, not rewritten, when either side changes) |
| Parity | <n> rows: <n> MATCH · <n> CODE DRIFT · <n> CODE MISSING · <n> DESIGN MISSING · <n> AMBIGUOUS |

## Purpose
<One line: what it is for.> Use for <…>. **Not** for <…> — use <other component> instead.

## Anatomy
<Named parts, outer to inner: container → badge → title → price → list → action.>

## Variants × states

| Variant | default | hover / pressed | focus-visible | disabled | loading | error | empty |
|---|---|---|---|---|---|---|---|
| <variant> | <spec> | <spec> | <spec> | <spec or n/a + why> | … | … | … |

## Tokens

| Part | Property | Token | Light | Dark |
|---|---|---|---|---|
| container | background | `--color-surface` | #ffffff | #1f1d1a |

## Layout & spacing
<Padding, gaps, alignment, width behaviour (hug / fill / fixed), min/max sizes.>

## Responsive
| Breakpoint | Change |
|---|---|
| < 640px | <e.g. single column, featured item first> |

## Interaction & motion
<What moves, property, duration, easing; reduced-motion behaviour.>

## Accessibility
- Role / element: <…>; accessible name: <…>
- Keyboard: <tab order, activation keys>
- Focus: <style, token>
- Contrast (computed, per mode): <pair — ratio — pass/fail>
- Announcements: <live regions, if any>

## Content rules & edge cases
<Copy source, casing, max length and truncation, long content, missing data, localisation.>

## Assets
<Icons by name from the project's icon system; images with sizes and formats.>

## Code references
<Component path, props interface, Code Connect mapping if one exists, stories/tests.>

## Implementation work list
<The CODE DRIFT and CODE MISSING rows, one line each: property — from → to — file:line.>

## Open questions
<Every AMBIGUOUS and DESIGN MISSING row: both values, the evidence, who decides, where (Figma).>
```

## Acceptance checklist (run before the spec is sent)

From Nick Babich's "Output Quality Criteria" (2026-06-04):

- [ ] All components exist in the design system (no custom one-offs)
- [ ] Spacing uses tokens, not arbitrary pixel values
- [ ] Color values reference tokens, not hex codes
- [ ] Typography uses defined text styles
- [ ] Interactive elements have visible focus states
- [ ] Error states include both icon and text (not color alone)
- [ ] Copy follows voice and tone guidelines
- [ ] Pattern matches the documented equivalent (form, empty state, etc.)
- [ ] No deprecated components used
- [ ] Mobile layout follows responsive guidelines

Plus: every token in the spec exists in the token source; the parity counts add up to the row total;
every AMBIGUOUS row is in Open questions.

## parity.json row shape

```json
{
  "property": "border-radius",
  "context": { "variant": "featured=false", "state": "default", "breakpoint": "all" },
  "design": { "token": "radius/lg", "value": "16px" },
  "code": { "token": null, "value": "12px", "location": "src/components/PricingCard/PricingCard.module.css:4" },
  "class": "CODE DRIFT"
}
```
