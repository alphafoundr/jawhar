# Paper Margin: type

## Interface family: Markazi Text

One family for the whole interface, Latin and Arabic in the same file
(`fonts/MarkaziText-wght.ttf`, variable, weights 400 to 700, 297 KB). The licence is the SIL Open
Font License 1.1, copied in `fonts/OFL.txt`. It permits bundling the font in an app.

Why this family:

- It is a text face for continuous reading, drawn in Arabic first and matched in Latin. The app's
  two interface languages get the same weight and colour on the page.
- Its Arabic is a modern typographic naskh. It is plainly different from the Quran hand, so an
  interface label is never mistaken for Quran text.
- A serif interface is the fastest way to stop the app reading as a developer tool, the audit's
  finding G1.

How it is set: body 18px, secondary 16px, labels 13.5px uppercase with 0.12em tracking at weight
500, titles 34 to 42px at weight 500, buttons 21px at weight 500. Lining numerals everywhere.

## Quran text

The mock-ups set Quran text in Amiri Quran (`assets/fonts/AmiriQuran-Regular.ttf`), because that is
the Quran font committed in this repository and it is built for the tanzil.net Uthmani text used
here. The app renders the mushaf in the KFGQPC Hafs font, and the brief keeps that font and the
Warsh font. In the app the mushaf page uses those fonts and Amiri Quran stays for verses quoted
outside the page.

Amiri Quran is wider than the hand the Madani line breaks were written for. On the mushaf screen
two of the thirteen text lines (lines 6 and 13) are set 5 to 10 percent smaller so the page keeps
its real line breaks. The KFGQPC font will not need this.
