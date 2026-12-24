# Progress, the juz grid as built (2026-12-24)

These images come from the Flutter widget itself, at 390 by 844 points and twice the pixels, with the
demo data of the drawings. The drawings are `progress-a-*.png` in
`docs/design/explorations/2026-12-22-layout-a-corrections/screens/`. The code is
`lib/widgets/hifz/juz_progress_view.dart`, shown only in a build with `--dart-define=NEW_DESIGN=true`.

| Image | Drawing |
|---|---|
| `light-en.png`, `dark-en.png`, `light-ar.png` | `progress-a-juz-grid-*` |
| `nothing-due-light-en.png`, `nothing-due-light-ar.png` | `progress-a-nothing-due-*` |
| `no-page-yet-light-en.png`, `no-page-yet-dark-ar.png` | none |
| `loading-light-en.png` | none |
| `large-text-light-en.png`, `large-text-light-ar.png` (text at 200%) | none |

## Differences from the drawings

- A back arrow stands before the title, so the title starts further in. The screen opens on top of
  Home until the tab bar comes with Today.
- The tab bar and the status bar are not in the images.
- Between 1.9% and 3.1% of the pixels below the title differ clearly from the drawing. The grid, the
  rows and the buttons stand in the same place, and what remains is how Flutter and Figma draw the
  edges of letters and dashes.

## Chosen without a drawing

- With no memorised page, the text under "Due now" says when a juz joins the reviews.
- Loading shows a spinner under the title. A failed load shows a sentence and "Retry".
- Above 160% text size, "Review" goes under the juz name. The grid takes fewer columns when a word no
  longer fits its cell.
- A screen reader hears "Juz 2, Slipping. 1 of 20 pages memorised" for a cell and "Review Juz 2" for a
  button.
