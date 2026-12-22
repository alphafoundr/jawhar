/// Fakes for tests of the daily session. Never import this from app code.
library;

import 'src/session/session_content.dart';

/// Answers from a fixed map.
final class FakeVerseMeanings implements VerseMeaningSource {
  final Map<String, VerseMeaning> onDevice;

  const FakeVerseMeanings(this.onDevice);

  @override
  Future<Map<String, VerseMeaning>> meaningsFor(
    List<String> verseKeys, {
    required String languageCode,
    required Riwaya riwaya,
  }) async => {
    for (final key in verseKeys) key: ?onDevice[key],
  };
}

/// Answers from a fixed map.
final class FakeVerseAudio implements VerseAudioSource {
  final Map<String, VerseAudio> onDevice;

  const FakeVerseAudio(this.onDevice);

  @override
  Future<Map<String, VerseAudio>> audioFor(
    List<String> verseKeys, {
    required Riwaya riwaya,
  }) async => {
    for (final key in verseKeys) key: ?onDevice[key],
  };
}
