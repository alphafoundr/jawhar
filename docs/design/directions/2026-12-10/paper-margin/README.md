# Paper Margin

Identity direction 1 of 2 for Jawhar, explored against
`docs/briefs/2026-12-10-jawhar-visual-direction.md`. All names and numbers on the screens are demo
data, and each screen says so in its status bar.

## Character

Paper Margin takes its form from the printed Madinah mushaf. It is bookish, not nostalgic. Content
is ruled, not boxed: hairlines and one double-rule frame replace every card, and the frame is used
only around Quran text. The interface is set in a text serif, not a grotesque, so a label looks
like a running head and not like a control panel. It is warm, not sweet: uncoated paper, brown-black
ink and one lapis blue, with no green and no gold. It is still, not empty: Today reads like a
contents page, with sabaq, sabqi and manzil as three typeset rows. The Quran text sits on the
lightest surface in the lightest frame, and everything else stays on the paper.

## The one risk

Markazi Text is a book face with a small x-height. Interface text is set at 18px where a sans would
sit at 15px, and the 13.5px small-caps labels may look thin on a low-density Android phone or on
Windows at 100% scaling. This needs a test on those two screens before the direction is chosen.

## Files

| File | What it holds |
|---|---|
| `palette.json` | The named roles with light and dark values |
| `contrast.py` | Computes every text pair and writes `contrast.md` and `tokens.css` |
| `contrast.md` | The contrast table: 38 text pairs, lowest 5.43:1, none under 4.5:1 |
| `type.md` | The type choice and the reason |
| `logo.svg`, `logo-on-dark.svg` | The diamond evolved into an ink line with one lapis facet |
| `fonts/` | Markazi Text (variable) with its SIL Open Font License |
| `src/` | Screen templates |
| `screens/` | The built HTML and the PNG renders at 390 by 844, 2x |

Screens: `today.png`, `session-understand.png`, `session-memorise.png`, `mushaf.png`,
`mushaf-dark.png`, and `sheet.png` (logo, type and palette on one sheet).

## Decisions inside this direction

- The accent is used for four things only: the primary action, the current step, the play control
  and the page you are on.
- The repetition count is a row of pen strokes, not a ring or a progress bar.
- The surah heading is two hairlines and the name. The printed cartouche is not imitated.
- The mark is an outline. Below 24px it needs a heavier cut, which this exploration did not draw.
