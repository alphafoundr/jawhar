# Source of the Warsh mushaf

`warshData_v2-1.txt` and `assets/fonts/uthmanic_warsh_v21.ttf` come from the King Fahd Complex for
the Printing of the Holy Quran (KFGQPC), developer files, version 2.1
(`UthmanicWarsh_v2-1.zip`, https://qurancomplex.gov.sa/techquran/dev/). Both are copied byte for
byte. The Quran text is never edited, normalised or regenerated.

The Complex's own download address answered 404 in December 2026. The zip was therefore taken from
the copy in https://github.com/quran-ws/quran-text (`sources/kfgqpc/`). Its MD5,
`4701e8bbf053098220cf2cf4cda206a1`, is the one recorded there as published by the Complex.

| File | SHA-256 |
|---|---|
| `UthmanicWarsh_v2-1.zip` | `d847a7e7002dfbed5d28db6684fd1d9c3d50b8bb63ad64cb38a46b9dad788b47` |
| `warshData_v2-1.txt` | `d1a6724b17d7db63ce724400f6343de5d2fee8afa89ba52f61e3e46877bd3176` |
| `uthmanic_warsh_v21.ttf` | `b436fb89e1d26f827cd6a3c4d632fb68a49cc954c4ac90699a9502da25555230` |

The Complex offers the text and the font free of charge for use in software. The font may not be
sold or modified.

`hafs_to_warsh.json` says which Warsh verses hold the words of each Hafs verse. It is taken from
`data/ayah-map.json` of https://github.com/quran-ws/quran-text at commit
`c5b9936a1cb76d7d206d5a6b6e5c091c58205b6b`, licence CC BY 4.0. `[0, 0]` is the basmala of
Al-Fatihah, which has no number in Warsh.

## Checks

`tool/build_warsh_data.py` compares the map with its own alignment of the letters of the Hafs and
the Warsh text, and stops when they disagree. The last run compared 6236 Hafs and 6214 Warsh verses
with no difference.

`test/warsh_mushaf_test.dart` compares the text with the SHA-256 above, and checks that every Hafs
verse has Warsh text on the page the app opens for it. The two printed mushafs break some pages at
another verse: 60 Hafs verses start one page earlier or later in Warsh than in the Hafs page table of
the `quran` package. `MushafText.pageOf` gives the page of the mushaf the reader chose.

## Rebuild

    python3 -I tool/build_warsh_data.py <zip> <ayah-map.json> <hafs.json>
