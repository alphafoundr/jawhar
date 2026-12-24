# Today and the three tabs as built (2026-12-24)

These images come from the Flutter widgets, at 390 by 844 points, with the demo data of the drawings.
Images with text at 200% are taller, so the whole page shows. The drawings have the same file names in
`docs/design/screens/core/images/`. The code is `lib/widgets/jawhar/`, `lib/screens/today_screen.dart`
and `lib/screens/new_app_shell.dart`, shown only in a build with `--dart-define=NEW_DESIGN=true`.

`today-rest-day-*`, `today-load-failed-*`, `today-whole-pages-*`, the `text-200` images and the dark
images of "done" and "nothing due" have no drawing.

## Differences from the drawings

- The status bar, the home indicator and the "Demo data" line are not in the images.
- Between 0.9% and 2.0% of the pixels differ clearly from the English drawings, and between 1.7% and
  3.2% from the Arabic ones. What remains is how Flutter and Figma draw the edges of letters.
- The card for a new user stands 2 to 3 points taller than drawn.

## Chosen without a drawing

- A fifth kind of review, "Whole page", stands under the four drawn kinds when pages are due. The
  engine asks for older pages to be recited whole, and no drawing covers it.
- A rest day and a failed load use the black card.
- "Continue reading" follows the daily portion the person set, else the page that was open last.
  Without either it says "Open the mushaf" and "Page 1".
- The step names of a finished step say "Skipped", "Nothing today" or "Done outside the app" when that
  is what happened.
- A window wider than 768 points shows the same three tabs at the side.
- Above 130% text size the four answers stand two by two. The tab names stop growing at 150%.
