# The Uthmani text in the 2.0 look (2026-12-24)

With `NEW_DESIGN` on, Hafs has the spelling of the printed mushaf, from the Tanzil Uthmani text 1.1.
Source, terms and SHA-256 are in `assets/data/uthmani/SOURCE.md`. With it off, the file is in the app
package (1.4 MB) but the app does not read it, and Hafs keeps today's text.

`page-562-build-and-drawing.png` shows the build on the left and the drawing on the right.

## Why lines still break at other words

The words are the same now. In the build the first three lines are those of the drawing, and the
fourth ends one word earlier. The drawing takes the last word of each printed line from line data of
the Quran Foundation, and squeezes or stretches each line to fit. The app has no line data. It fills a
line until the next word does not fit, so the letter width of Amiri Quran decides. Pages with exactly
the 15 printed lines need that line data, and preferably the font of the printed mushaf.

## What depends on the spelling

| Where | What happens |
|---|---|
| Search: `nav_menu_sheet.dart:373`, `read_index_screen.dart:312`, `search_sheet.dart:126`, `understand_screen.dart:58` | Looks only at surah names and numbers. Nothing to do. The app has no search in verse text. |
| Basmala: `mushaf_text.dart:52` | Cut off by comparing words without joining marks, because surahs 95 and 97 write it with a doubled first letter. |
| Similar verses: `mutashabihat_practice_screen.dart:88` and `:95` | The data set is in modern spelling. Text and differing words now come from the two Uthmani verses. Marks that depend on the neighbouring word do not count as a difference. |
| Stored cards: `card_generation_service.dart:212`, `flashcard_review_screen.dart:690`, `daily_session_provider.dart:252` | A card is shown with the present text, found by its verse number. Nothing stored is rewritten. |
| "Complete the verse": `card_generation_service.dart:456` and `:490` | "يا أيها" is one word in Uthmani, so 363 verses have fewer words. Five verses drop under the limit of five words for a new card (20:11, 20:17, 20:49, 20:95, 89:24). Cards that exist still hide an ending. |
| Session planning: `session_builder.dart:23` and `:211`, `review_planner.dart:219` in `hifz_core` | Not changed. Letters weigh verses against each other on a page. On 9 to 14 of 604 pages, a first passage of 3, 5 or 8 lines ends one verse earlier or later. Progress is stored as a count of verses, so it stays right. |
| Audio: `audio_provider.dart:860` | Highlighting is by verse, with times from the recitation. Words are not matched. Nothing to do. |

## Fixed on the way

The source has a plain space before each pause mark, so a line could break between a word and its
mark. The page and the verse sheet now draw a space there that does not break (`mushaf_text.dart:76`).
Share keeps the original. The grey fill of a chosen verse now reaches the edge on each line that the
verse fills.
