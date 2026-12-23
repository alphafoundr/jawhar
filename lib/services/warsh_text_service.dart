import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// One Warsh verse, as numbered and laid out in the King Fahd Complex mushaf.
class WarshVerse {
  /// 1 to 6214, in mushaf order.
  final int id;
  final int surah;

  /// 0 for the basmala of Al-Fatihah, which has no number in Warsh.
  final int ayah;
  final int juz;
  final int firstPage;
  final int lastPage;

  /// The publisher's text without the verse number glyph at its end. The app
  /// draws its own marker. No other character is touched.
  final String text;

  const WarshVerse({
    required this.id,
    required this.surah,
    required this.ayah,
    required this.juz,
    required this.firstPage,
    required this.lastPage,
    required this.text,
  });

  String get key => '$surah:$ayah';
}

/// The Warsh mushaf, read from the app bundle. It never needs the network.
///
/// Text, verse numbers and pages are the King Fahd Complex data, version 2.1,
/// bundled byte for byte. `assets/data/warsh/SOURCE.md` names the source and
/// the check.
///
/// Everything the app stores (progress, cards, bookmarks, tafsir) is keyed by
/// the Hafs verse. This class converts between the two numberings, and nothing
/// stored changes when the reader switches.
class WarshTextService {
  static const textAsset = 'assets/data/warsh/warshData_v2-1.txt';
  static const mapAsset = 'assets/data/warsh/hafs_to_warsh.json';

  static final WarshTextService _instance = WarshTextService._internal();
  factory WarshTextService() => _instance;
  WarshTextService._internal();

  final Map<int, List<WarshVerse>> _bySurah = {};
  final Map<int, List<WarshVerse>> _byPage = {};
  List<List<(int, int)>> _ranges = const [];
  WarshVerse? _basmala;
  Future<void>? _loading;

  bool get isLoaded => _ranges.isNotEmpty;

  /// Read the bundled mushaf. Safe to call many times.
  Future<void> preload() {
    if (isLoaded) return Future.value();
    return _loading ??= _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    // `cache: false` because the parsed verses are what stays in memory.
    final text = await rootBundle.loadString(textAsset, cache: false);
    final map = await rootBundle.loadString(mapAsset, cache: false);
    parse(text, map);
  }

  /// Build the mushaf from the content of the two bundled files.
  void parse(String table, String map) {
    _bySurah.clear();
    _byPage.clear();
    var id = 0;
    for (final line in const LineSplitter().convert(table).skip(1)) {
      if (line.isEmpty) continue;
      final cells = line.split('\t');
      final pages = RegExp(
        r'\d+',
      ).allMatches(cells[2]).map((m) => int.parse(m[0]!)).toList();
      _add(
        WarshVerse(
          id: ++id,
          juz: int.parse(cells[1]),
          firstPage: pages.first,
          lastPage: pages.last,
          surah: int.parse(cells[3]),
          ayah: int.parse(cells[8]),
          text: _withoutNumberGlyph(cells[9]),
        ),
      );
    }

    // The mushaf prints the basmala above Al-Fatihah without a number, so the
    // publisher's table has no row for it. An-Naml 30 (Hafs numbering) holds
    // the same words in the same script, at its end.
    final naml = _bySurah[27]!.firstWhere(
      (v) => v.text.contains(_basmalaStart),
    );
    _basmala = WarshVerse(
      id: 0,
      surah: 1,
      ayah: 0,
      juz: 1,
      firstPage: 1,
      lastPage: 1,
      text: naml.text.substring(naml.text.indexOf(_basmalaStart)),
    );
    _byPage[1]!.insert(0, _basmala!);

    _ranges = [
      for (final surah in json.decode(map) as List)
        [for (final r in surah as List) (r[0] as int, r[1] as int)],
    ];
  }

  static const _basmalaStart = 'بِسْمِ';

  void _add(WarshVerse verse) {
    (_bySurah[verse.surah] ??= []).add(verse);
    // A verse printed across two pages is listed on both, so that neither
    // page misses words.
    for (var p = verse.firstPage; p <= verse.lastPage; p++) {
      (_byPage[p] ??= []).add(verse);
    }
  }

  static String _withoutNumberGlyph(String text) {
    final last = text.codeUnitAt(text.length - 1);
    if (last < 0xFC00 || last > 0xFDFF) return text.trim();
    return text.substring(0, text.length - 1).trim();
  }

  List<WarshVerse> page(int page) => _byPage[page] ?? const [];

  int verseCount(int surah) => _bySurah[surah]?.length ?? 0;

  WarshVerse? verse(int surah, int ayah) {
    if (surah == 1 && ayah == 0) return _basmala;
    final verses = _bySurah[surah];
    if (verses == null || ayah < 1 || ayah > verses.length) return null;
    return verses[ayah - 1];
  }

  /// The first and last Warsh verse that hold the words of a Hafs verse, or
  /// null when the mushaf is not loaded or the verse does not exist.
  (int, int)? rangeOf(int surah, int hafsAyah) {
    if (surah < 1 || surah > _ranges.length) return null;
    final verses = _ranges[surah - 1];
    if (hafsAyah < 1 || hafsAyah > verses.length) return null;
    return verses[hafsAyah - 1];
  }

  /// The Hafs verses whose words a Warsh verse holds, in order.
  List<int> hafsAyahsOf(int surah, int warshAyah) {
    if (surah < 1 || surah > _ranges.length) return const [];
    final verses = _ranges[surah - 1];
    return [
      for (var i = 0; i < verses.length; i++)
        if (verses[i].$1 <= warshAyah && warshAyah <= verses[i].$2) i + 1,
    ];
  }
}
