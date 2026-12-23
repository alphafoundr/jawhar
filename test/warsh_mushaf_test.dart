import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jawhar/data/surah_metadata.dart';
import 'package:jawhar/providers/context_provider.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:jawhar/services/warsh_text_service.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:quran/quran.dart' as quran;

void main() {
  final warsh = WarshTextService();

  setUpAll(warsh.preload);
  tearDown(() => MushafText.select(rewayaHafs));

  test('the Warsh text is the publisher\'s file, byte for byte', () {
    // SHA-256 of warshData_v2-1.txt inside the King Fahd Complex download
    // (assets/data/warsh/SOURCE.md). A mismatch means the Quran text changed.
    final bytes = File(WarshTextService.textAsset).readAsBytesSync();
    expect(
      sha256.convert(bytes).toString(),
      'd1a6724b17d7db63ce724400f6343de5d2fee8afa89ba52f61e3e46877bd3176',
    );
  });

  test('every Hafs verse has Warsh text on the page the app opens for it', () {
    MushafText.select(rewayaWarsh);
    var verses = 0;
    var otherPage = 0;
    final missing = <String>[];
    for (var surah = 1; surah <= quran.totalSurahCount; surah++) {
      expect(warsh.verseCount(surah), warshVerseCounts[surah]);
      verses += warsh.verseCount(surah);

      final reached = <int>{};
      for (var ayah = 1; ayah <= quran.getVerseCount(surah); ayah++) {
        final (first, last) = MushafText.numbers(surah, ayah);
        reached.addAll([for (var n = first; n <= last; n++) n]);
        final page = MushafText.pageOf(surah, ayah);
        if (page != quran.getPageNumber(surah, ayah)) otherPage++;
        if (MushafText.verse(surah, ayah).isEmpty ||
            !MushafText.keysOnPage(page).contains('$surah:$ayah')) {
          missing.add('$surah:$ayah');
        }
      }
      // And no Warsh verse is out of reach of a stored key.
      expect(
        reached.where((n) => n > 0).length,
        warsh.verseCount(surah),
        reason: 'surah $surah',
      );
    }
    expect(verses, 6214);
    // The printed mushafs differ here. The page follows the reader's own.
    expect(otherPage, 60);
    expect(missing, isEmpty);
  });

  test(
    'a stored key shows Warsh numbers and the meaning of the whole verse',
    () {
      String label(String key) => VerseRefFormatter.format(
        key,
        locale: 'en',
        tier: VerseRefFormat.compact,
      );
      expect(label('1:7'), 'Al-Fatihah (The Opening) · 7');

      MushafText.select(rewayaWarsh);
      // Hafs 7 is verses 6 and 7 in Warsh, and the basmala has no number.
      expect(label('1:7'), 'Al-Fatihah (The Opening) · 6-7');
      expect(label('1:1'), 'Al-Fatihah (The Opening)');
      // "Alif Lam Mim" is not a verse of its own in Warsh.
      expect(MushafText.meaningKeys('2:2'), ['2:1', '2:2']);
      expect(MushafText.verse(2, 1), MushafText.verse(2, 2));
    },
  );

  test(
    'a Warsh verse gets the translation and notes of all it covers',
    () async {
      MushafText.select(rewayaWarsh);
      final both = await ContextProvider.loadAll(
        '2:2',
        TafsirService().getTranslation,
      );
      // Both Hafs verses have a note [1], and each stays with its own verse.
      expect(both!.parts.map((p) => p.verseKey), ['2:1', '2:2']);
      expect(both.parts.first.text, startsWith('Alif Lām Mīm[1]'));
      expect(both.parts.last.text, startsWith('This is the Book'));
      expect(both.parts.map((p) => p.notes), everyElement(startsWith('[1] ')));
      expect(both.noteCount, 2);
    },
  );
}
