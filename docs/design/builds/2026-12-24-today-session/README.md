# Today, the three tabs and the session as built (2026-12-24)

These images come from the Flutter widgets, at 390 by 844 points, with the demo data of the drawings.
The Today images with text at 200% are taller, so the whole page shows. The drawings have the same file names in
`docs/design/screens/core/images/`. The code is `lib/widgets/jawhar/`, `lib/screens/today_screen.dart`,
`lib/screens/daily_session_screen.dart` and `lib/screens/new_app_shell.dart`, shown only in a build with `--dart-define=NEW_DESIGN=true`.

`today-rest-day-*`, `today-load-failed-*`, `today-whole-pages-*`, the `text-200` images and the dark
images of "done" and "nothing due" have no drawing.

## Today: differences from the drawings

- The status bar, the home indicator and the "Demo data" line are not in the images.
- Between 0.9% and 2.0% of the pixels differ clearly from the English drawings, and between 1.7% and
  3.2% from the Arabic ones. What remains is how Flutter and Figma draw the edges of letters.
- The card for a new user stands 2 to 3 points taller than drawn.

## Today: chosen without a drawing

- A fifth kind of review, "Whole page", stands under the four drawn kinds when pages are due. The
  engine asks for older pages to be recited whole, and no drawing covers it.
- A rest day and a failed load use the black card.
- "Continue reading" follows the daily portion the person set, else the page that was open last.
  Without either it says "Open the mushaf" and "Page 1".
- The step names of a finished step say "Skipped", "Nothing today" or "Done outside the app" when that
  is what happened.
- A window wider than 768 points shows the same three tabs at the side.
- Above 130% text size the four answers stand two by two. The tab names stop growing at 150%.

## The session: differences from the drawings

- The three dots at the end of the header are new. They hold "Skip this step", for a person who learned
  the verses elsewhere. No drawing gives another way past a step.
- The Hafs text is the one the app carries offline, in modern spelling ("الَّذِي"). The drawings use the
  spelling of the mushaf ("ٱلَّذِى"), which the app has only after a page was downloaded. Lines break at
  other words for this reason. The Warsh text has the spelling of its mushaf.
- "Complete the verse" shows the first 70% of the words, as the card is stored. The drawing shows fewer.
- Up to 5.5% of the pixels differ. It is 8% with the notes open and 11% in the Arabic "Understand" screen,
  where the text breaks its lines at other words. Frames, bars, buttons and cards stand in the same place.

## The session: chosen without a drawing

- Whole pages get a grey card. It shows the first words, and the answer is the page.
- "Previous verse" and a card that asks for two verses share the blue card.
- After the answer, a similar-verses card names the verse and shows the other one.
- The plan's repetitions are shared between the verses, with three as the least for each.
- "Easy" on similar verses that are not a card yet marks them as mastered. The other answers keep them
  for practice.
- A verse without its meaning on the device says so. Audio that cannot play says so too.
- In a low window, and with text at 200% on a phone, the header and the buttons scroll with the content.
- The basmala before verse 1 is no longer shown as a part of that verse.
