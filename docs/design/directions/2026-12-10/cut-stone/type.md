# Cut Stone: type

## Interface family: Readex Pro

One family for the whole interface, Latin and Arabic in the same file
(`fonts/ReadexPro-HEXP-wght.ttf`, variable, weights 160 to 700, 279 KB). The licence is the SIL
Open Font License 1.1, copied in `fonts/OFL.txt`. It permits bundling the font in an app.

Why this family:

- It extends Lexend, a Latin design made for reading ease, to Arabic. The letters are wide and
  open, so 12 to 14px labels stay clear on a phone held in one hand.
- Its light weights (200 to 300) make large numerals and titles that look cut, not printed, which
  suits the direction. The repetition count and the day name use them.
- Its Arabic is a plain, low-contrast sans. It stays far from the Quran hand, so the Quran text is
  the only calligraphic thing on the screen.

How it is set: body 15px at weight 350, secondary 13 to 14px, labels 10.5px uppercase with 0.16em
tracking at weight 500, titles 30 to 36px at weight 250, buttons 16px at weight 500. Tabular
numerals everywhere.

## Quran text

The mock-ups set Quran text in Amiri Quran (`assets/fonts/AmiriQuran-Regular.ttf`), because that is
the Quran font committed in this repository and it is built for the tanzil.net Uthmani text used
here. The app renders the mushaf in the KFGQPC Hafs font, and the brief keeps that font and the
Warsh font. In the app the mushaf page uses those fonts and Amiri Quran stays for verses quoted
outside the page.

Amiri Quran is wider than the hand the Madani line breaks were written for. On the mushaf screen
two of the thirteen text lines (lines 6 and 13) are set 5 to 10 percent smaller so the page keeps
its real line breaks. The KFGQPC font will not need this.
