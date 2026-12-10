# Cut Stone

Identity direction 2 of 2 for Jawhar, explored against
`docs/briefs/2026-12-10-jawhar-visual-direction.md`. All names and numbers on the screens are demo
data, and each screen says so in its status bar.

## Character

Cut Stone takes its form from the name: jawhar, a cut jewel. It is lapidary, not luxurious. Panels
are cut, not rounded: two opposite corners are taken off every panel and the primary button, the
way a stone is faceted, and nothing has a shadow. It is precise, not technical: a light, wide sans
with large quiet numerals, on pale limestone instead of white. It is one colour, not a palette: a
deep garnet marks what to do next and nothing else. It is modern, not cold: the neutrals lean warm
and the dark theme is a red-brown charcoal with no pure black. The Quran text sits on the one
polished face of each screen.

## The one risk

Garnet sits close to red. An error message next to the primary button can read as the same colour,
above all for people with a colour vision deficiency. The palette moves error towards orange
(`#A83210` against accent `#7A1F3D`), and every error must carry an icon and words. This needs a
check with a colour-blindness simulator before the direction is chosen.

## Files

| File | What it holds |
|---|---|
| `palette.json` | The named roles with light and dark values |
| `contrast.py` | Computes every text pair and writes `contrast.md` and `tokens.css` |
| `contrast.md` | The contrast table: 38 text pairs, lowest 5.04:1, none under 4.5:1 |
| `type.md` | The type choice and the reason |
| `logo.svg`, `logo-on-dark.svg` | The diamond evolved into eight flat facets, one catching the light |
| `fonts/` | Readex Pro (variable) with its SIL Open Font License |
| `src/` | Screen templates |
| `screens/` | The built HTML and the PNG renders at 390 by 844, 2x |

Screens: `today.png`, `session-understand.png`, `session-memorise.png`, `mushaf.png`,
`mushaf-dark.png`, and `sheet.png` (logo, type and palette on one sheet).

## Decisions inside this direction

- The accent is used for four things only: the primary action, the current step, the play control
  and the page you are on.
- The diamond shape appears in three places: the mark, the three markers of today's portion and the
  play control. The light facet in the mark is kept for the finished-session moment.
- The logo's facet tones are tints of the accent and belong to the logo only. They are not palette
  roles and carry no text.
- The cut corner maps to Flutter's `BeveledRectangleBorder`, so it needs no custom painter.
