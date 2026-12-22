# Decision record: where offline content comes from

Date: 2026-12-22 (relaunch module M4, round 1). Status: accepted, except the English translation,
which waits for Khalid.

## What the app may keep on a device

| Content | Source | On the device | Why |
|---|---|---|---|
| Recitations | mp3quran.net | Downloaded for today's pages | "we allow any visitor or developer to copy any material or use any link" (https://mp3quran.net/eng/privacy) |
| Arabic meaning and brief tafsir | Al-Muyassar 1.0.1, King Fahd Complex, from QuranEnc.com | In the app | QuranEnc allows republishing under the conditions below (https://quranenc.com/en/home) |
| English translation | Abdel Haleem, `en_85.json` | In the app since before this work | No permission found, see below |
| English brief tafsir | None | No | No source found that allows it |
| Occasions of revelation | The dataset the app already used | Downloaded once, on Wi-Fi | Its MIT label does not cover the rights in the book it copies |
| Warsh text, pages and font | King Fahd Complex 2.1 | In the app | See `assets/data/warsh/SOURCE.md` |

QuranEnc asks for five things: do not modify the text, credit the publisher and QuranEnc.com, show
the version, follow new versions, and show no unsuitable advertising. `tool/fetch_arabic_tafsir.py`
copies the text unchanged and stops when QuranEnc has a newer version.

## Sources that are not used

The Quran Foundation (quran.com) terms allow a cache of one week. A longer offline copy needs their
Content Sync, and content may not be put in a build or a public repository
(https://api-docs.quran.foundation/legal/developer-terms/, updated 2026-11-20). The app therefore
stores none of their audio or text. Their reciters are matched to the same person and style on
mp3quran.net in `lib/services/offline/offline_voice.dart`. Reciters 168 and 175 have no match there,
so they have no offline audio.

quranicaudio.com allows personal use only.

## The English translation

`assets/data/translations/en_85.json` is *The Qur'an*, translated by M.A.S. Abdel Haleem, Oxford
University Press. It is under copyright with all rights reserved. The Quran Foundation terms above
do not allow it in a build or a public repository either. This repository is public and records no
permission.

The recommended replacement is `english_rwwad`, the translation of the Rowwad Translation Center,
version 1.0.22 on QuranEnc.com. QuranEnc's conditions allow it in the app. The center publishes its
work together with QuranEnc, so the permission comes from the people who made the text.

`english_saheeh` 1.1.2 (Saheeh International, issued by Noor International Center) is the second
choice. English readers know it better, but it also has other publishers, so its rights are less
clear.

The change takes these steps:

1. Khalid chooses the wording that readers see.
2. Give `tool/fetch_arabic_tafsir.py` the key and version as arguments, and fetch the text.
3. Keep the footnotes. This text has numbered notes such as "[1]", and QuranEnc asks for unmodified
   text, so the translation view must show them.
4. Replace the bundled file and the credit in `offline_verse_content.dart` and `tafsir_service.dart`,
   and remove resource 85 from the online requests.
5. Remove `en_85.json`. It stays in the git history of this public repository. Rewriting that history
   is a separate decision.

If Khalid prefers to keep Abdel Haleem, the way is a written licence from Oxford University Press.

## The English brief tafsir

The app asks QuranEnc for `english_mokhtasar`. That text now answers 404, so the English "Brief" tab
is empty online as well. The terms of its publisher, mokhtasr.com, could not be found. Until a source
is chosen, a session shows the translation and the occasions of revelation in English, without a
brief tafsir.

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
