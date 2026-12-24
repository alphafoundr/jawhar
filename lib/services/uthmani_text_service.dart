import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:quran/quran.dart' as quran;

/// The Hafs text in the spelling of the printed mushaf, from the app bundle.
///
/// It is the Tanzil Project's Uthmani text, bundled byte for byte.
/// `assets/data/uthmani/SOURCE.md` names the source, the terms and the check.
/// Only the 2.0 design loads it. Screens read it through `MushafText`.
class UthmaniTextService {
  static const textAsset = 'assets/data/uthmani/quran-uthmani.txt';

  /// The Tanzil terms ask for the source and a link wherever the text is used.
  static const credit = 'Tanzil Project · Uthmani 1.1 · tanzil.net';
  static const creditUrl = 'https://tanzil.net';

  static final UthmaniTextService _instance = UthmaniTextService._internal();
  factory UthmaniTextService() => _instance;
  UthmaniTextService._internal();

  /// Verses by surah, both counted from 1.
  List<List<String>> _verses = const [];

  bool get isLoaded => _verses.isNotEmpty;

  /// Read the bundled text. Safe to call again.
  Future<void> preload() async {
    if (isLoaded) return;
    // `cache: false` because the parsed verses are what stays in memory.
    _verses = parse(await rootBundle.loadString(textAsset, cache: false));
  }

  /// Lines are `surah|ayah|text`, then the copyright notice. A file that does
  /// not hold every verse in order is refused whole.
  static List<List<String>> parse(String file) {
    final lines = const LineSplitter().convert(file);
    var row = 0;
    return [
      for (var surah = 1; surah <= quran.totalSurahCount; surah++)
        [
          for (var ayah = 1; ayah <= quran.getVerseCount(surah); ayah++)
            _textOf(lines[row++], '$surah|$ayah|'),
        ],
    ];
  }

  static String _textOf(String line, String start) =>
      line.startsWith(start) && line.length > start.length
      ? line.substring(start.length)
      : throw FormatException('Expected verse $start', line);

  String verse(int surah, int ayah) => _verses[surah - 1][ayah - 1];
}
