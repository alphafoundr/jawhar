# M2 round 1: design system and key screens

Round 1 of the relaunch screens, drawn on the "Black and four" identity
(`../../directions/2026-12-22-black-and-four/`). Nothing here is approved yet. All numbers, plans
and people are demo data.

Start with [`overview.png`](overview.png). It shows the three layouts of each key screen side by
side, then the recommended layout in dark mode and in Arabic.

## Figma

| File | What it holds |
|---|---|
| [Jawhar · Design system](https://www.figma.com/design/1RtgvABH48SE0smsaHi8sG) | Variables (light and dark), 16 text styles, 85 components and component sets, Lucide icons. Published. |
| [Jawhar · Explorations](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2) | [Screens](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2?node-id=0-1), [flow](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2?node-id=2-2), [identity](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2?node-id=2-3) |
| [Jawhar · App](https://www.figma.com/design/TpjkbwQH3b4DMi5AgE8G2h) | Empty. It gets the screens Khalid approves. |

`platform/design/figma-manifest.json` lists the published keys and the 39 screens, all
`in_exploration`.

## The options

A is the recommendation for all four screens.

| Screen | Layout | Best at | Costs |
|---|---|---|---|
| Today | A, portion list (recommended) | Shows the day at a glance: what is new and what the review holds | The densest, and the button sits mid-screen |
| Today | B, page first | Puts the Quran first, with today's lines marked on the page | The plan is squeezed into three small columns |
| Today | C, step path | Shows how the session goes | The portions are harder to find |
| Session | A, one verse (recommended) | Concentration on one verse | The chain to the next verse is out of sight |
| Session | B, passage scroll | Linking verses together | A busier screen |
| Session | C, on the page | Remembering where a line sits on the page | Small text |
| Mushaf | A, bottom sheet (recommended) | Keeps the page in view beside the meaning | The sheet covers most of the page |
| Mushaf | B, verse list | Study, every verse with its meaning | The page layout is gone |
| Mushaf | C, verse bar | Reading without a break | The meaning needs another screen, and the bar covers two lines |
| Progress | A, juz grid (recommended) | All 30 juz at once | No next step per juz |
| Progress | B, needs attention first | Acting on what is due or slipping | Juz not started are hidden |
| Progress | C, page by page | Detail, page by page | A long screen with small marks |

Layout A also has: the four session steps and the finish, review before and after the answer,
memorise with the text hidden, recite with the text shown, translation notes closed and open, dark
mode, and Arabic (mirrored).

Two more choices are on the identity page. The diamond is drawn in black, in four colours and as an
app icon. The dark mode main button is shown in white (the working choice) and in graphite.

## Structural references

Mobbin screens, used for structure only. Nothing of their styling or content is copied.

| Row | Mobbin IDs |
|---|---|
| Today | `87ff598a-2e7a-41d3-873c-ef86aa6f1233`, `2a0e04e5-eca9-40de-9d32-619539174579`, `34af0ba8-01b1-498f-a675-a6947f19724b` |
| Session | `7ccfb1ff-2d36-44f5-bb5a-5132de925072`, `db53ade2-7e69-4ef1-959f-a04a3e17dfd6`, `8d2371cc-23da-4299-82e5-1fa837538eb3` |
| Mushaf | `a0044f30-b900-4a9c-ad29-7beaefa408c3`, `7d16bea4-c2d4-4911-a977-694d1da6c2a8`, `84381974-6246-46db-a0bd-818427eaf607` |
| Progress | `32da2a59-dfc5-4531-8399-cca202fc29b3`, `2a0e04e5-eca9-40de-9d32-619539174579`, `81ec75c8-b268-47ff-af3c-13294ff1fd5f`, `197e6c7c-e5c3-4000-b5ee-71b5d7bb1851` |

## Quran text, translation and fonts

- Arabic Quran text comes from `../../directions/2026-12-10/quran-page-562.json`. Every Quran text
  layer in both Figma files was compared with it character by character: 1,984 layers in the design
  system and 1,495 in Explorations, no mismatch.
- English meaning is the Rowwad Translation Center text
  (`assets/data/translations/en_rwwad_quranenc_1.0.22.json`, branch `m4/english-rowwad`), note
  numbers included, with the credit "Rowwad Translation Center · QuranEnc.com · version 1.0.22".
- English has no brief tafsir. The English "Tafsir" tab is the detailed one (Ma'arif al-Qur'an),
  drawn as loading, because its text is not in the app bundle.
- Figma has no IBM Plex Sans Arabic. Arabic in these frames renders in Noto Sans Arabic. The app
  must ship IBM Plex Sans Arabic, so Arabic line lengths will differ a little.
- Serif check (the Paper Margin risk). Markazi Text has an x-height of 0.37 em against 0.53 em for
  Readex Pro. At 360 px wide and pixel ratio 1, its 13.5 px caps looked thin and its 13.5 px Arabic
  was hard to read. The test ran in desktop Chromium, not on an Android phone. The identity has since
  moved to IBM Plex Sans, so no interface serif is used here.

## Checks

- Bindings and local styles: no finding on any frame of the screens, flow and identity pages.
- Contrast: the text and control colour pairs in the library reach 4.5:1 and 3:1 in light and dark
  (170 pairs computed). The faint fills under "Still open" are not in that set.
- One value changed for contrast. The unfilled segments on today's card went from white at 40% to
  white at 45% (2.86:1 to 3.21:1 at the lightest end of the card). No value from `tokens.json`
  changed.
- Added beside `tokens.json`: eight grey facet colours for the diamond, which are decoration.

## What the review changed

An independent reviewer read the 32 first screens. These are fixed:

- the Arabic finish screen called 25 minutes "new verses";
- Today's review list showed all four colours at once, which rule 9 keeps for brand moments, so its
  icons are now neutral and colour appears on the card itself;
- demo numbers that disagreed (the review's source pages, Juz 1 and Juz 30 page counts, a missing
  "Learning" juz in layout B);
- a middle dot beside Arabic digits, which reads as a zero, replaced by an Arabic comma;
- the Arabic bookmark used the same word as the Memorise step;
- the Arabic player mirrored previous and next;
- missing session states, and dark versions of three steps.

## Still open

| Item | Why it is open |
|---|---|
| The selected verse on the mushaf is a faint grey (about 1.2:1) | A stronger mark changes the look of the page, so it is a design choice |
| Unfilled repetition and step marks are faint (1.2:1 to 1.6:1) | The count and the step names are also written as text |
| Today's card and the main button share the black fill | Rule 7 gives today's card that fill |
| Docks in the session and the verse sheet do not leave the iPhone home indicator area | Set as safe area in code, or add it in round 2 |
| Layouts B and C let docks cover lower page lines | Part of the cost of those layouts |
| Not drawn: Today after the session, a new user, nothing due, audio loading and offline | Components exist for empty, banner and download states. Screens come with round 2 |
| First open | A note on the flow page. Onboarding is round 2 |
| `VerseRefFormatter` compact format writes "يوسف · ٨٧" | The dot reads like an Arabic zero there too. Worth changing in code |
