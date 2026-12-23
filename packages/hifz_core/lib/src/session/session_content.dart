/// What the daily session asks the device for: the meaning of today's verses
/// and their audio. The mushaf module implements both sources.
///
/// Both answer from the device only. An implementation never opens a network
/// connection, never throws for missing data, and leaves out of the result
/// every verse it does not hold. The session then says so and continues.
library;

/// The two transmissions the app offers.
enum Riwaya { hafs, warsh }

/// The meaning of one verse, as stored on the device.
final class VerseMeaning {
  /// `surah:ayah`. A lookup key. Format it before showing it to a person.
  final String verseKey;
  final String translation;

  /// The translator's numbered notes, "[1] ...", one to a line. The numbers
  /// stand in [translation]. Null when the verse has none. They start again at
  /// 1 for each verse of a key that covers two.
  final String? notes;
  final String? briefTafsir;

  /// The occasions of revelation, empty when none is recorded.
  final List<String> occasions;

  /// Who the translation and the tafsir are by, for the credit line.
  final String? translationSource;
  final String? tafsirSource;

  const VerseMeaning({
    required this.verseKey,
    required this.translation,
    this.notes,
    this.briefTafsir,
    this.occasions = const [],
    this.translationSource,
    this.tafsirSource,
  });
}

/// Reads the meaning of verses from the device.
abstract interface class VerseMeaningSource {
  /// The meanings held on the device, by verse key. Verses that are not on
  /// the device are absent from the map.
  Future<Map<String, VerseMeaning>> meaningsFor(
    List<String> verseKeys, {
    required String languageCode,
    required Riwaya riwaya,
  });
}

/// Finds the audio of verses on the device.
abstract interface class VerseAudioSource {
  /// Playable local locations, by verse key. Verses that are not downloaded
  /// are absent from the map.
  Future<Map<String, VerseAudio>> audioFor(
    List<String> verseKeys, {
    required Riwaya riwaya,
  });
}

/// A verse's recitation on the device: a whole file, or a part of one when the
/// reciter's audio comes as one file for each surah.
final class VerseAudio {
  final Uri file;
  final Duration? start;
  final Duration? end;

  const VerseAudio({required this.file, this.start, this.end});
}

/// Holds nothing. Used until a real source is connected.
final class NoVerseMeanings implements VerseMeaningSource {
  const NoVerseMeanings();

  @override
  Future<Map<String, VerseMeaning>> meaningsFor(
    List<String> verseKeys, {
    required String languageCode,
    required Riwaya riwaya,
  }) async => const {};
}

/// Holds nothing. Used until a real source is connected.
final class NoVerseAudio implements VerseAudioSource {
  const NoVerseAudio();

  @override
  Future<Map<String, VerseAudio>> audioFor(
    List<String> verseKeys, {
    required Riwaya riwaya,
  }) async => const {};
}
