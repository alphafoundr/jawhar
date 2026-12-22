# Decision record: where offline content comes from

Date: 2026-12-22 (relaunch module M4, round 1). Status: accepted. The English translation and
the English brief tafsir were decided by recommendation on 2026-12-22.

## What the app may keep on a device

| Content | Source | On the device | Why |
|---|---|---|---|
| Recitations | mp3quran.net | Downloaded for today's pages | "we allow any visitor or developer to copy any material or use any link" (https://mp3quran.net/eng/privacy) |
| Arabic meaning and brief tafsir | Al-Muyassar 1.0.1, King Fahd Complex, from QuranEnc.com | In the app | QuranEnc allows republishing under the conditions below (https://quranenc.com/en/home) |
| English translation | `english_rwwad` 1.0.22, Rowwad Translation Center, from QuranEnc.com | In the app, with its notes | The same QuranEnc conditions |
| English brief tafsir | None, the tab is hidden | No | No source found that allows it |
| Occasions of revelation | The dataset the app already used | Downloaded once, on Wi-Fi | Its MIT label does not cover the rights in the book it copies |
| Warsh text, pages and font | King Fahd Complex 2.1 | In the app | See `assets/data/warsh/SOURCE.md` |

QuranEnc asks for five things: do not modify the text, credit the publisher and QuranEnc.com, show
the version, follow new versions, and show no unsuitable advertising. `tool/fetch_quranenc.py` copies
a text unchanged, compares the file with a second download verse by verse, and stops when QuranEnc
has a newer version. Its key and version are arguments. The credit with the version and a link to the
text stands wherever a translation is read (`TafsirService.creditFor`, `TranslationCredit`).

## Sources that are not used

The Quran Foundation (quran.com) terms allow a cache of one week. A longer offline copy needs their
Content Sync, and content may not be put in a build or a public repository
(https://api-docs.quran.foundation/legal/developer-terms/, updated 2026-11-20). The app therefore
stores none of their audio or text. Their reciters are matched to the same person and style on
mp3quran.net in `lib/services/offline/offline_voice.dart`. Reciters 168 and 175 have no match there,
so they have no offline audio.

quranicaudio.com allows personal use only.

## The English translation

The app shows `english_rwwad`, the translation of the Rowwad Translation Center, version 1.0.22 on
QuranEnc.com. The center publishes its work together with QuranEnc, so the permission comes from the
people who made the text.

It replaces *The Qur'an*, translated by M.A.S. Abdel Haleem, Oxford University Press (`en_85.json`,
resource 85 of the Quran Foundation). That text is under copyright with all rights reserved, this
public repository records no permission, and the Quran Foundation terms above do not allow it in a
build. The file is removed and the app no longer requests resource 85. An id of 85 that reaches
`TafsirService` or `ContextProvider` selects the new text. The app never stored a chosen translation,
and it kept translations in memory only, so no copy is left on a device. The old file stays in the
git history.

2217 verses have numbered notes, such as "[1]". QuranEnc asks for unmodified text, so they stay.
`TranslationText` opens the notes from each number and from the count below the text. A Warsh verse
that joins two Hafs verses keeps the notes of each apart, because the numbers start again at 1 in
every verse. The daily session gets one plain text from `VerseMeaning`, so there the notes follow the
translation.

QuranEnc numbers the Hafs way. Its Arabic text was aligned with the Warsh text, letter by letter, and
gives the same verse map as `assets/data/warsh/hafs_to_warsh.json` for every verse.

`english_saheeh` 1.1.2 (Saheeh International, issued by Noor International Center) was the second
choice. English readers know it better, but it also has other publishers, so its rights are less
clear.

## The English brief tafsir

QuranEnc's `english_mokhtasar` answers 404, and the terms of its publisher, mokhtasr.com, could not
be found. The "Brief" tab is hidden in English until a source exists
(`ContextProvider.hasBriefTafsir`), and the tafsir sheet opens on "Detailed". That text, Ma'arif
al-Qur'an, comes from the Quran Foundation and needs a connection. A session shows the translation
and the occasions of revelation in English.

## How audio is stored

- The limit is 200 MB. A day of 28 pages is about 70 MB. The clips used longest ago are deleted
  first, and those of today's pages stay.
- Downloads run on Wi-Fi or a cable. Mobile data needs the user's permission
  (`OfflineContentCoordinator.allowMobileData`), and `OfflineAudioService.clear` deletes everything.
  The screens for both come in round 2.
- A recitation is one file for each surah. Where the bitrate is constant, only the bytes of the
  page are downloaded. Where it varies, the surah is kept whole up to 20 MB, and longer surahs have
  no offline audio. That concerns the Warsh recitations 27 and 307.
- Recitation 21204 has no verse timings and has no offline audio. Recitations 26, 264, 305 and 307
  lack some surahs at the source.
- The index is a JSON file beside the clips, so the database did not change.
