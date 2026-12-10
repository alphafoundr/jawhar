# Jawhar identity directions, 2026-12-10

Two directions explored against `docs/briefs/2026-12-10-jawhar-visual-direction.md`, for Khalid to
pick one or a mix. `comparison.png` puts both on one sheet.

## The two directions

| | [Paper Margin](paper-margin/README.md) | [Cut Stone](cut-stone/README.md) |
|---|---|---|
| Source of the form | The printed Madinah mushaf: margin, frame, running heads | The name: a cut jewel, facets, one face that catches light |
| In one line | Bookish, ruled, serif, lapis on paper | Lapidary, cut-cornered, light sans, garnet on limestone |
| Page and text, light | `#F5EEDF` paper, `#2B2219` ink | `#EFECE6` limestone, `#1F1B1A` |
| Page and text, dark | `#1C1814`, `#EDE3D0` | `#181516`, `#ECE6DF` |
| The one accent | Lapis `#27457F` (dark `#A9BEEE`) | Garnet `#7A1F3D` (dark `#EDA3B6`) |
| Lowest text contrast | 5.43:1 over 38 pairs | 5.04:1 over 38 pairs |
| Interface type | Markazi Text, serif, Latin and Arabic, OFL | Readex Pro, sans, Latin and Arabic, OFL |
| Shape | Hairlines and a double-rule frame, 3px radius | Two cut corners on panels and the primary button, no radius |
| Logo | The diamond as an ink line with one lapis facet | The diamond as eight flat facets, one light |
| Today | A contents page: three typeset rows | A strand: three markers down one line |
| Repetition count | Pen strokes | A large light numeral over a seven-part bar |
| Surah heading | Two hairlines and the name | A long hexagon, like a cut stone seen from above |
| The one risk | A book serif at small sizes on low-density screens | Garnet sits close to the error red |

Both keep what the audit keeps: the mushaf page with verse markers, sabaq, sabqi and manzil, Lucide
icons and the page strip. Both follow the relaunch design: three tabs (Today, Mushaf, Progress), one
primary action on Today with reading as a quieter row, and a session that shows the meaning before
the memorise step. Neither uses green and gold, a crescent, a pattern, a shadow, a streak or a
badge, and the highlight behind the verse being played is one flat colour.

## What each folder holds

A palette with named roles (`palette.json`), the script that computes its contrast (`contrast.py`)
and the result (`contrast.md`), the type choice (`type.md`), the logo as SVG, and five screens as
HTML and PNG: Today, Session understand, Session memorise, Mushaf light, Mushaf dark. The session
is drawn as two screens because the brief asks for the meaning step and the memorise step.

## Content and sources

- Quran text: Madani page 562, Surah Al-Mulk verses 1 to 12, with its real 15-line layout. The
  words are the tanzil.net Uthmani text, unchanged (Tanzil Quran Text, Creative Commons Attribution
  3.0, tanzil.net). The line breaks are from the Quran Foundation API, the app's content source.
  `fetch_page.py` joins the two and stops if their word counts differ. The result is
  `quran-page-562.json`.
- Meaning: M.A.S. Abdel Haleem's translation, from the file the app bundles,
  `assets/data/translations/en_85.json`, verbatim.
- Demo data: the profile initial, the plan (Al-Mulk 1 to 5, pages 601 to 604, pages 582 to 586),
  the minutes, the repetition count and the reading position. The surah names on those pages were
  checked against the Quran Foundation API.
- Reciter: Mishari Rashid al-Afasy, from the app's reciter list. No photo is shown.
- Fonts: Markazi Text, Readex Pro and Amiri Quran are under the SIL Open Font License 1.1.

## Rebuild

```bash
python3 paper-margin/contrast.py && python3 cut-stone/contrast.py   # tables and tokens.css
python3 build.py                                                    # src/*.html to screens/*.html
PLAYWRIGHT=<path to node_modules/playwright> node render.mjs        # PNGs, fails on overflow
```

`render.mjs` needs a Playwright whose version matches a Chromium already installed. Nothing was
installed for this work.

## Not covered

- No Arabic-locale screen was drawn, so right-to-left mirroring is untested.
- No Warsh page, tablet layout, Progress screen, onboarding or finished-session screen.
- The states in the brief's section 4 (loading, empty, offline, error) are not drawn.
- The mushaf is set in Amiri Quran, not the app's KFGQPC Hafs font. See each `type.md`.
- Focus rings and 3:1 control boundaries are not drawn. Filled controls pass through their fill.
