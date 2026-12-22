import 'dart:io';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hifz_core/hifz_core.dart' show Riwaya;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:jawhar/models/quran_models.dart';
import 'package:jawhar/services/mp3quran_service.dart';
import 'package:jawhar/services/offline/offline_audio_service.dart';
import 'package:jawhar/services/offline/offline_verse_content.dart';
import 'package:jawhar/services/offline/offline_voice.dart';
import 'package:jawhar/services/tafsir_service.dart';
import 'package:path/path.dart' as p;
import 'package:quran/quran.dart' as quran;
import 'package:shared_preferences/shared_preferences.dart';

/// A 21 second recording at 128 kbit/s: 800 frames of 417 bytes.
final Uint8List _recording = () {
  const frameBytes = 417;
  final bytes = Uint8List(800 * frameBytes);
  for (var at = 0; at < bytes.length; at += frameBytes) {
    bytes.setAll(at, [0xFF, 0xFB, 0x90, 0x00]);
  }
  return bytes;
}();

/// Every verse lasts three seconds, after a two second basmala.
class _Timings extends Mp3QuranService {
  @override
  Future<List<dynamic>> getAyatTiming(int readId, int surah) async => [
    for (var a = 1; a <= quran.getVerseCount(surah); a++)
      {
        'ayah': a,
        'start_time': 2000 + (a - 1) * 3000,
        'end_time': 2000 + a * 3000,
      },
  ];
}

void main() {
  final voice = OfflineVoice.forReciter(
    reciterId: 7,
    source: ApiSource.quranDotCom,
  )!;

  late Directory folder;
  late List<ConnectivityResult> network;
  late DateTime now;
  late int requests;

  /// The surah whose audio breaks off half way.
  int? brokenSurah;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    folder = await Directory.systemTemp.createTemp('offline_audio_test');
    network = [ConnectivityResult.wifi];
    now = DateTime(2026, 1, 1);
    requests = 0;
    brokenSurah = null;
  });

  tearDown(() => folder.delete(recursive: true));

  OfflineAudioService service({int limit = OfflineAudioService.limitBytes}) =>
      OfflineAudioService(
        client: MockClient((request) async {
          requests++;
          final surah = int.parse(
            p.basenameWithoutExtension(request.url.path),
          );
          final range = RegExp(
            r'bytes=(\d+)-(\d+)',
          ).firstMatch(request.headers['Range']!)!;
          final from = int.parse(range[1]!);
          final to = int.parse(range[2]!) + 1;
          var body = _recording.sublist(from, to);
          final isAudio = from > 0;
          if (isAudio && surah == brokenSurah) {
            body = body.sublist(0, body.length ~/ 2);
          }
          return http.Response.bytes(
            body,
            206,
            headers: {
              'content-range': 'bytes $from-${to - 1}/${_recording.length}',
            },
          );
        }),
        timings: _Timings(),
        directory: () async => folder,
        connectivity: () async => network,
        limit: limit,
        now: () => now,
      );

  // Page 604 holds surahs 112, 113 and 114, page 603 holds 109, 110 and 111.

  test("today's page plays from the device after a restart, offline", () async {
    expect(
      await service().prepare(voice: voice, pages: [604]),
      OfflineAudioResult.complete,
    );

    network = [ConnectivityResult.none];
    requests = 0;
    final audio = await OfflineVerseAudio(
      service(),
    ).audioFor(['112:2', '114:6', '2:255'], riwaya: Riwaya.hafs);

    expect(audio.keys, ['112:2', '114:6']);
    final verse = audio['112:2']!;
    expect(File.fromUri(verse.file).existsSync(), isTrue);
    expect((verse.end! - verse.start!).inMilliseconds, closeTo(3000, 2));
    // The clip starts just before verse 1, so verse 2 is 3 to 3.2 s into it.
    expect(verse.start!.inMilliseconds, inInclusiveRange(3000, 3200));
    expect(requests, 0);
  });

  test('mobile data is used only when the user allows it', () async {
    network = [ConnectivityResult.mobile];
    final audio = service();
    expect(
      await audio.prepare(voice: voice, pages: [604]),
      OfflineAudioResult.waitingForWifi,
    );
    expect(requests, 0);

    await audio.allowMobileData(true);
    expect(
      await audio.prepare(voice: voice, pages: [604]),
      OfflineAudioResult.complete,
    );
  });

  test('the limit removes old pages and never those of today', () async {
    // One page is about 700 kB.
    const limit = 800 * 1000;
    final audio = service(limit: limit);
    await audio.prepare(voice: voice, pages: [604]);

    now = now.add(const Duration(days: 1));
    expect(
      await audio.prepare(voice: voice, pages: [603]),
      OfflineAudioResult.complete,
    );
    expect(audio.usedBytes, lessThanOrEqualTo(limit));
    expect(audio.find(voice.moshafId, 112, 1, 4), isNull);

    expect(
      await audio.prepare(voice: voice, pages: [603, 604]),
      OfflineAudioResult.limitReached,
    );
    expect(audio.usedBytes, lessThanOrEqualTo(limit));
    for (final surah in [109, 110, 111]) {
      expect(audio.find(voice.moshafId, surah, 1), isNotNull);
    }

    await audio.clear();
    expect(audio.usedBytes, 0);
    expect(folder.listSync().map((f) => p.basename(f.path)), ['index.json']);
  });

  test('a broken download is left out and fetched by the next run', () async {
    brokenSurah = 113;
    final audio = service();
    expect(
      await audio.prepare(voice: voice, pages: [604]),
      OfflineAudioResult.incomplete,
    );
    expect(audio.find(voice.moshafId, 113, 1), isNull);
    expect(audio.find(voice.moshafId, 114, 1), isNotNull);

    brokenSurah = null;
    expect(
      await audio.prepare(voice: voice, pages: [604]),
      OfflineAudioResult.complete,
    );
  });

  test('every verse has a bundled meaning in English and Arabic', () async {
    final texts = TafsirService();
    for (final language in ['en', 'ar']) {
      final missing = <String>[];
      for (var surah = 1; surah <= quran.totalSurahCount; surah++) {
        for (var ayah = 1; ayah <= quran.getVerseCount(surah); ayah++) {
          final text = await texts.bundledMeaning('$surah:$ayah', language);
          if (text == null || text.text.isEmpty) missing.add('$surah:$ayah');
        }
      }
      expect(missing, isEmpty, reason: language);
    }
  });

  test('every note number in the translation has its note', () async {
    final texts = TafsirService();
    Iterable<String?> numbers(String? text) =>
        VerseText.noteNumber.allMatches(text ?? '').map((m) => m[0]);
    final wrong = <String>[];
    var withNotes = 0;
    for (var page = 1; page <= 604; page++) {
      final verses = await texts.getTranslationsForPage(page);
      for (final verse in verses.values) {
        if (verse.notes != null) withNotes++;
        if (numbers(verse.text).join() != numbers(verse.notes).join()) {
          wrong.add(verse.verseKey);
        }
      }
    }
    expect(wrong, isEmpty);
    expect(withNotes, 2217);
  });

  test('a reader who chose the retired translation gets the new one', () async {
    final retired = await TafsirService().getTranslation(
      '2:255',
      translationId: 85,
    );
    expect(retired!.resourceId, TafsirService.defaultTranslationId);
    expect(retired.text, startsWith('Allah: none has the right'));
    expect(retired.noteCount, 8);
  });
}
