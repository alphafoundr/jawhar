# The Quran page, the verse sheet and the player as built (2026-12-24)

These images come from the Flutter screen itself, at 390 by 844 points and twice the pixels. The
drawings are `mushaf-*.png` in `docs/design/screens/core/images/`. The code is
`lib/screens/mushaf_reading_view.dart` and `lib/widgets/reading/`, shown only in a build with
`--dart-define=NEW_DESIGN=true`. Screens 900 points wide and more keep the present tablet view.

| Image | Drawing |
|---|---|
| `reading-light-en.png`, `reading-dark-en.png`, `reading-light-ar.png` | `mushaf-reading-*` |
| `sheet-small-light-en.png`, `sheet-small-dark-en.png`, `sheet-small-light-ar.png` | `mushaf-verse-sheet-opens-small-*` |
| `sheet-half-light-en.png`, `sheet-half-dark-en.png`, `sheet-half-light-ar.png` | `mushaf-verse-sheet-pulled-up-*` |
| `sheet-full-light-en.png` | `mushaf-verse-sheet-full-height-light-en` |
| `loading-light-en.png`, `loading-light-ar.png` | `mushaf-reading-audio-loading-*` |
| `offline-light-en.png`, `offline-light-ar.png` | `mushaf-reading-offline-without-audio-*` |
| `warsh-page-562.png`, `warsh-page-562-sheet.png` | none |
| `large-text.png`, `large-text-sheet.png`, `large-text-sheet-dark-ar.png` (text at 200%) | none |
| `page-604.png` (three surahs on a page), `options-light-en.png` | none |
| `audio-settings-light-en.png`, `audio-settings-dark-ar.png` | none |

## Differences from the drawings

- The Quran text is spelled differently. The app's Hafs text is Tanzil "Simple", in modern spelling.
  The drawings show the Uthmani spelling of the printed mushaf. Lines therefore break at other words.
  The build does not change the text. It needs a decision.
- The last line of a page ends where the text ends. The drawing stretches it to both edges.
- The app's Arabic tafsir of verse 67:3 takes three lines and the drawing has four, so the small
  Arabic sheet is lower.
- The pulled up Arabic sheet has one more link, "التفسير المفصل". It opens the long Arabic tafsir that
  the app has today, and it needs a connection.
- The skip, play and pause icons come from the app's icon font and are slightly smaller than drawn.
- The English source credit breaks before "version", so the number stays with its word.
- The offline drawing marks verse 3. The app marks a verse only when it is chosen or being recited.
- With text at 200%, a long reciter name is cut after its second line.
- The status bar and the home indicator belong to the phone and are not in the images.
- The loading ring turns. The image shows its first moment, a short arc.

## Chosen without a drawing

- The surah name in the header opens the index, with search, surahs, juz and bookmarks.
- "Juz · Page" opens "Reading options": index, bookmark this page, verse by verse with translation,
  text size and appearance, reciter, audio settings and full screen.
- The reciter's name in the player opens the list of reciters. When the recitation is on another page,
  it goes to that page.
- Repeat, speed, synchronisation and the position in the recitation are in the audio settings.
- Letters fill the page between 12 and 28 px. A phone set to larger text gets larger letters, and the
  page then scrolls.
- At full height, with text above about 140%, and in a low window, the four actions stand at the end of
  the text and scroll with it.
- The audio settings keep their present design. The new rows are the position, mobile data, and the size
  of the downloaded audio with "Clear", which asks before it deletes. In these two images a value in
  the font JetBrains Mono shows as boxes, because the test does not load that font.
