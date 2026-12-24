# The new look in a running app (2026-12-24)

A release build of 93c3499 with `NEW_DESIGN=true` ran on an Android 15 emulator (Pixel 8). A new person
went through the first open, two days of sessions, the Quran page, the verse sheet and Progress.

| Picture | What it shows |
|---|---|
| `session-en-light.png` | Today, Understand, Memorise, the rating, the last review card, the end |
| `mushaf-en-light.png` | Today when done, Progress, the page, the verse sheet, tafsir notes, playback |
| `arabic-dark-warsh.png` | Day two in Arabic, dark and Warsh, and Today at a large text size |
| `still-old-look.png` | Screens that no drawing covers yet: the first open, the surah list, the settings |

## What worked

The whole session, leaving and coming back at the same repetition, one verse of audio in the session,
playback with the highlight on the page (Hafs and Warsh), the switch of reciter with the riwaya, a
restart without internet with nothing lost, the message for audio that is not downloaded, the next
day's portion and review, and large text.

## What was wrong

1. The last review card of a day asked for the verse after today's portion. Fixed.
2. On the second day a card asked for the whole page, with only six of its verses learned. Fixed: the
   card names and shows the verses learned so far.
3. The surah list and the settings still have the old look. In Arabic the list shows English surah names.
4. A pause mark on the first line of a surah touches the basmala (Al-Baqarah, page 2). The font places
   the marks high, as in the approved drawing. This belongs to the work on the 15 printed lines.
5. Arabic quotations inside the English tafsir stand at the left and in the text font.

## Limits

The emulator stops when Flutter draws with Impeller, through Vulkan and through OpenGL. Its own
program ends with signal 4, and Android's Settings app runs fine on it. The walk used a test build with
`io.flutter.embedding.android.EnableImpeller` set to `false`. So Impeller, which the released app
uses, was not seen here. Not tested: a real phone, a screen reader, an iPhone, a signed-in account.
