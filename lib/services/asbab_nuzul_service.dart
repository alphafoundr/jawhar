import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:jawhar/utils/app_logger.dart';

/// A single asbab al-nuzul entry: the occasion(s) of revelation for specific
/// ayahs within a surah.
class AsbabNuzulEntry {
  final int surah;
  final List<int> ayahs;
  final List<String> occasions;

  const AsbabNuzulEntry({
    required this.surah,
    required this.ayahs,
    required this.occasions,
  });

  factory AsbabNuzulEntry.fromJson(Map<String, dynamic> json) {
    return AsbabNuzulEntry(
      surah: json['surah'] as int,
      ayahs: (json['ayahs'] as List<dynamic>).cast<int>(),
      occasions: (json['occasions'] as List<dynamic>).cast<String>(),
    );
  }
}

/// Service for importing and serving the asbab al-nuzul dataset.
///
/// Data source: mostafaahmed97/asbab-al-nuzul-dataset on GitHub.
/// Uses file-based caching (downloads JSON once, stores locally) plus
/// in-memory lookup for fast access.
class AsbabNuzulService {
  // Pinned to a commit, so that every device holds the same reviewed text.
  static const String _datasetUrl =
      'https://raw.githubusercontent.com/mostafaahmed97/asbab-al-nuzul-dataset/8657704d68fcd9043c8fbf1b7206962e925fd15b/data/structured/json/all.json';

  static const String _cacheFileName = 'asbab_al_nuzul.json';

  /// In-memory dataset: keyed by "surah:ayah" for fast lookup.
  /// Multiple ayahs may point to the same entry.
  final Map<String, AsbabNuzulEntry> _lookup = {};

  /// All entries for iteration/stats.
  final List<AsbabNuzulEntry> _entries = [];

  bool _isLoaded = false;

  bool get isLoaded => _isLoaded;
  int get entryCount => _entries.length;

  Future<void>? _importing;

  /// Read the dataset from the device, and download it when it is not there.
  ///
  /// A failed download changes nothing. The next call tries again, so callers
  /// may call this whenever the network comes back.
  Future<void> importIfNeeded() {
    if (_isLoaded) return Future.value();
    return _importing ??= _import().whenComplete(() => _importing = null);
  }

  Future<void> _import() async {
    if (await loadFromDevice()) return;
    final json = await _downloadDataset();
    if (json == null) return;
    try {
      _parseDataset(json);
      _isLoaded = true;
      if (kIsWeb) return;
      // Written under another name first, so a cut-off write is never read.
      final file = await _getCacheFile();
      final temporary = File('${file.path}.part');
      await temporary.writeAsString(json, flush: true);
      await temporary.rename(file.path);
    } catch (e) {
      AppLogger.info('AsbabNuzul', 'Could not store the dataset: $e');
    }
  }

  /// Read the dataset from the device only. False when it is not there.
  Future<bool> loadFromDevice() async {
    if (_isLoaded) return true;
    if (kIsWeb) return false;
    try {
      final file = await _getCacheFile();
      if (!await file.exists()) return false;
      _parseDataset(await file.readAsString());
      return _isLoaded = true;
    } catch (e) {
      // A damaged copy is replaced by the next download.
      AppLogger.info('AsbabNuzul', 'Could not read the stored dataset: $e');
      return false;
    }
  }

  /// Get the asbab al-nuzul occasions for a specific verse.
  ///
  /// Returns null if the verse has no recorded asbab al-nuzul.
  /// [surah] and [ayah] are 1-indexed.
  List<String>? getOccasions(int surah, int ayah) {
    final entry = _lookup['$surah:$ayah'];
    return entry?.occasions;
  }

  /// Get the full entry (including which ayahs are covered) for a verse.
  AsbabNuzulEntry? getEntry(int surah, int ayah) {
    return _lookup['$surah:$ayah'];
  }

  AsbabNuzulEntry? getEntryByKey(String verseKey) => _lookup[verseKey];

  /// Check if a verse has asbab al-nuzul data.
  bool hasOccasion(int surah, int ayah) {
    return _lookup.containsKey('$surah:$ayah');
  }

  /// Check if a verse key (e.g. "2:255") has asbab al-nuzul data.
  bool hasOccasionByKey(String verseKey) {
    return _lookup.containsKey(verseKey);
  }

  /// Get occasions by verse key (e.g. "2:255").
  List<String>? getOccasionsByKey(String verseKey) {
    return _lookup[verseKey]?.occasions;
  }

  /// Get all entries for a specific surah.
  List<AsbabNuzulEntry> getEntriesForSurah(int surah) {
    return _entries.where((e) => e.surah == surah).toList();
  }

  // ── Private Helpers ──

  Future<File> _getCacheFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File(p.join(dir.path, _cacheFileName));
  }

  Future<String?> _downloadDataset() async {
    try {
      final response = await http
          .get(Uri.parse(_datasetUrl))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        return response.body;
      } else {
        AppLogger.info(
          'AsbabNuzul',
          'AsbabNuzulService: Download failed: ${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.info('AsbabNuzul', 'AsbabNuzulService: Download error: $e');
    }
    return null;
  }

  void _parseDataset(String jsonString) {
    final List<dynamic> rawList = json.decode(jsonString);
    _entries.clear();
    _lookup.clear();

    for (final raw in rawList) {
      final entry = AsbabNuzulEntry.fromJson(raw as Map<String, dynamic>);
      _entries.add(entry);

      // Index each ayah in this entry for O(1) lookup
      for (final ayah in entry.ayahs) {
        _lookup['${entry.surah}:$ayah'] = entry;
      }
    }
  }
}
