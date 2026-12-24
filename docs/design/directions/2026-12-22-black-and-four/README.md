# Black and four

The working identity since 2026-12-22. Khalid set the direction from two references: Cadence for
black, white and grey with four colours, and HealsFit for the button. It replaces Paper Margin and
Cut Stone, which stay in `../2026-12-10/` as history.

`build.py` holds every value. It writes `tokens.json`, `contrast.md` (94 pairs, 0 failing) and
`board.html`; `render.mjs` draws `board.png`. The final look stays open until Khalid approves screens.

## Rules

1. Black, white and grey carry text, pages, navigation and main elements. Dark mode swaps them: a
   black page, white text.
2. The four colours are Jawhar's own jewels: sapphire, emerald, topaz, ruby. Each is a vertical
   two-tone gradient with black text on it. They are not Cadence's lime, orange, violet and pink.
3. A colour does one of two jobs, and one screen uses it for one job only.
   - Card type, as a full gradient card with an icon and a name. Sapphire: next verse, previous
     verse, connect the sequence. Emerald: which surah. Ruby: similar verses. Topaz: complete the
     verse.
   - Status, as a small shape with a word. Emerald circle: solid. Sapphire ring: learning. Topaz
     triangle: due. Ruby diamond: slipping. Never colour alone.
4. Rating buttons are neutral, because they sit under a coloured card. They appear only after the
   answer is shown.
5. The main button copies HealsFit's construction: a vertical gradient from the lighter to the darker
   shade, and a 1 px inside border in the same shade as the top. The border disappears at the top and
   reads as a light edge at the bottom. There is no shadow. Radius 16 at height 52, 12 at medium, 10
   at small.
6. In light mode the button is black (`button-primary.light`). In dark mode it is white with black
   text (`button-primary.dark`), because a black button on a black page loses its edges.
7. The black gradient (`brand-fill-onyx`) also fills brand elements in both modes: today's card, the
   active tab, the app icon. The round play button follows the main button instead, so it is white in
   dark mode (Khalid, 2026-12-24). One main button per screen.
8. Quran letters are always solid black or white, never a gradient. On a review card they are black on
   the card colour. The mushaf page is neutral, with no colour except a verse the user selects.
9. The diamond is always black and white: black in light mode, white in dark mode, white on black
   in the app icon. There is no coloured version (Khalid, 2026-12-24). The colours keep the two jobs
   in rule 3.
10. One UI family, IBM Plex Sans with IBM Plex Sans Arabic, so both languages share one drawing. Geist
    goes, because it is Vercel's.

The diamond on the board is a first idea, drawn on the existing cut-gem outline.
