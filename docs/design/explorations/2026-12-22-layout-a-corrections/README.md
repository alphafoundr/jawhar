# M2: layout A, corrected

Round 1 (`../2026-12-22/`) drew three layouts per key screen. This folder holds layout A after the
Control Plane's six corrections, plus the states that were missing. Khalid has not approved a layout
yet. All numbers, plans and people are demo data.

- [`layout-a-before-after.png`](layout-a-before-after.png): the six corrections, before and after,
  in light, dark and Arabic.
- [`layout-a-new-states.png`](layout-a-new-states.png): the new states, in English and Arabic.
- [`screens/`](screens/): the 46 layout A screens as they stand now.

Figma: [screens](https://www.figma.com/design/WY6m4wGO0C0Ho3brWoOYj2?node-id=0-1) in
`Jawhar · Explorations`, components in
[Jawhar · Design system](https://www.figma.com/design/1RtgvABH48SE0smsaHi8sG).
`Jawhar · App` is still empty.

## The six corrections

| Point | What changed |
|---|---|
| Today | The button sits inside the black card, white, in light and dark |
| Verse sheet | Opens at about half height, the page moves up, a lighter scrim (`background/scrim-soft`). Dragged up, it shows long text |
| Selected verse | A 3 px bar in the text colour beside its lines, on the soft grey fill |
| Progress | "Due now" with up to three juz above the grid. No "Not yet" in empty cells. No second share button |
| Arabic | Two tabs, tafsir and occasion, and the full Al-Muyassar credit |
| Docks | The buttons clear the home indicator |

The bar stands beside the lines because a line under them crossed kasra marks and descenders of the
Quran text.

New states: Today after the session, for a new user, with nothing older to review, and for a profile
saved on this device only; audio loading; offline without audio; Progress with nothing due.

## Changes a developer needs

- New colour token `background/scrim-soft`: black at 12% in light, 32% in dark.
- The `Today card`, `Due row` and `Device only label` components, and `Loading` and `Unavailable`
  states on the audio player.
- A juz cell is 60 high. A tab item has 6 above its pill and 2 under its label.
- The Arabic word for a due juz is "مستحق" in both the status mark and the juz cell.
- Twenty button variants ignored their label property. They follow it now.
- The Arabic meanings are the `ar_moyassar_quranenc_1.0.1` text, with its spelling and line breaks.

## Changes beyond the six points

- Today's review reads "9 pages from Juz 2, 27 and 30", the three juz that Progress lists as due.
- With nothing older due, Today says the review holds only the five new verses.
- A new user sees no "Daily reading" row before there is a plan.
- The line "Juz 29 is where today's new verses are" left Progress to make room.

## Checks

- Bindings and local styles: no finding on any frame of the screens, flow and identity pages, or of
  the four library pages.
- Quran text, meanings and credits, compared character by character with their source files: no
  mismatch in either file.
- Every variable, component and text style on the screens is in
  `platform/design/figma-manifest.json`.
- Contrast of the new colour pairs, light and dark: text at least 5.9:1, controls and marks at least
  3:1.

## Review

A reviewer who did not draw the screens read all 46. Fixed: the underline through the Quran marks,
a dragged-up sheet with no long text, "nothing due" wording that contradicted the review list, review
pages that did not match the due juz, the reading row for a new user, and the tab pill touching its
divider.

Left as they are:

- The half-height sheet cuts the page wherever its top edge falls, as a sheet does.
- The tick and name of the first two session steps sit close together.
- The finish screen diamond uses the identity's four colours, green and amber among them.
