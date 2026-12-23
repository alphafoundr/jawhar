import 'package:hifz_core/hifz_core.dart';

import 'package:jawhar/services/asbab_nuzul_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/offline/offline_audio_service.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:jawhar/services/warsh_text_service.dart';

/// The meaning of verses for the daily session, from the device only.
///
/// Keys are in Hafs numbering for both transmissions, like every key the app
/// stores. A Warsh verse can hold two Hafs verses, and then it gets the
/// meaning of both.
class OfflineVerseMeanings implements VerseMeaningSource {
  final TafsirService _texts;
  final AsbabNuzulService _occasions;

  OfflineVerseMeanings(this._texts, this._occasions);

  @override
  Future<Map<String, VerseMeaning>> meaningsFor(
    List<String> verseKeys, {
    required String languageCode,
    required Riwaya riwaya,
  }) async {
    final isArabic = languageCode.startsWith('ar');
    await _occasions.loadFromDevice();
    final result = <String, VerseMeaning>{};
    for (final key in verseKeys) {
      final covered = riwaya == Riwaya.warsh
          ? MushafText.meaningKeys(key)
          : [key];
      final texts = [
        for (final k in covered) ?await _texts.bundledMeaning(k, languageCode),
      ];
      if (texts.isEmpty) continue;
      final text = texts.join('\n\n');
      result[key] = VerseMeaning(
        verseKey: key,
        translation: text,
        // For Arabic, Al-Muyassar is itself the brief tafsir. For English, no
        // source found allows keeping a brief tafsir on the device. See
        // docs/decisions/2026-12-22-offline-content-sources.md.
        briefTafsir: isArabic ? text : null,
        occasions: {
          for (final k in covered) ...?_occasions.getOccasionsByKey(k),
        }.toList(),
        translationSource: isArabic
            ? muyassarCredit
            : 'M.A.S. Abdel Haleem, The Qur\'an, Oxford University Press',
        tafsirSource: isArabic ? muyassarCredit : null,
      );
    }
    return result;
  }

  /// QuranEnc asks for the publisher, the site and the version.
  static const muyassarCredit =
      'التفسير الميسر، مجمع الملك فهد لطباعة المصحف الشريف، QuranEnc.com، الإصدار 1.0.1';
}

/// The downloaded audio of verses for the daily session.
class OfflineVerseAudio implements VerseAudioSource {
  final OfflineAudioService _audio;

  OfflineVerseAudio(this._audio);

  @override
  Future<Map<String, VerseAudio>> audioFor(
    List<String> verseKeys, {
    required Riwaya riwaya,
  }) async {
    await _audio.load();
    final moshafId = _audio.voiceFor(riwaya);
    if (moshafId == null) return const {};
    if (riwaya == Riwaya.warsh) await WarshTextService().preload();

    final result = <String, VerseAudio>{};
    for (final key in verseKeys) {
      final parts = key.split(':').map(int.tryParse).toList();
      if (parts.length != 2 || parts.contains(null)) continue;
      final surah = parts[0]!;
      var range = (parts[1]!, parts[1]!);
      if (riwaya == Riwaya.warsh) {
        final warsh = WarshTextService().rangeOf(surah, parts[1]!);
        if (warsh == null) continue;
        range = warsh;
      }
      // The unnumbered basmala of Al-Fatihah comes before its first verse.
      final isBasmala = range.$2 == 0;
      final clip = isBasmala
          ? _audio.find(moshafId, surah, 1)
          : _audio.find(moshafId, surah, range.$1, range.$2);
      if (clip == null) continue;
      if (isBasmala) {
        final next = clip.marks.firstWhere((m) => m.ayah == 1);
        if (next.start == 0) continue;
        result[key] = VerseAudio(
          file: _audio.uriOf(clip),
          start: Duration.zero,
          end: Duration(milliseconds: next.start),
        );
        continue;
      }
      final marks = clip.marks.where(
        (m) => m.ayah >= range.$1 && m.ayah <= range.$2,
      );
      if (marks.isEmpty) continue;
      result[key] = VerseAudio(
        file: _audio.uriOf(clip),
        start: Duration(milliseconds: marks.first.start),
        end: Duration(milliseconds: marks.last.end),
      );
    }
    return result;
  }
}
