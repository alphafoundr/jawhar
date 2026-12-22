import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:jawhar/services/api_client.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/utils/app_logger.dart';

/// Data model for a translation/tafsir resource (from /resources/* endpoints).
class TafsirResource {
  final int id;
  final String name;
  final String authorName;
  final String languageName;

  const TafsirResource({
    required this.id,
    required this.name,
    required this.authorName,
    required this.languageName,
  });

  factory TafsirResource.fromJson(Map<String, dynamic> json) {
    return TafsirResource(
      id: json['id'] as int,
      name: json['name'] as String? ?? '',
      authorName: json['author_name'] as String? ?? '',
      languageName: json['language_name'] as String? ?? '',
    );
  }
}

/// Data model for a single verse's translation or tafsir text.
class VerseText {
  final String verseKey;
  final String text;
  final int resourceId;

  /// The translator's notes, "[1] ...", one to a line. [text] holds the same
  /// numbers. Null when the verse has none.
  final String? notes;

  final List<VerseText>? _joined;

  const VerseText({
    required this.verseKey,
    required this.text,
    required this.resourceId,
    this.notes,
  }) : _joined = null;

  /// The texts of several verses that the reader sees as one. Each keeps its
  /// own notes, because the numbers start again at 1 in every verse.
  VerseText.join(this.verseKey, List<VerseText> verses)
    : text = verses.map((v) => v.text).join('\n\n'),
      resourceId = verses.first.resourceId,
      notes = null,
      _joined = verses;

  /// The verses in this text, each with its own notes.
  List<VerseText> get parts => _joined ?? [this];

  /// The number of a note, in [text] and in [notes]. Other brackets, such as
  /// "[i.e., footstool]", belong to the translation.
  static final RegExp noteNumber = RegExp(r'\[\d+\]');

  int get noteCount => parts.fold(
    0,
    (sum, part) => sum + noteNumber.allMatches(part.notes ?? '').length,
  );

  /// The text followed by its notes, for a place that shows plain text.
  String get textWithNotes => [
    for (final part in parts) ...[part.text, ?part.notes],
  ].join('\n\n');
}

/// Who made a text in the app bundle, and where it is published. QuranEnc asks
/// for the publisher, the site and the version wherever the text is read.
class TextCredit {
  final String label;
  final String url;

  const TextCredit(this.label, this.url);
}

/// One text file in the app bundle.
class _BundledText {
  final Map<String, String> texts;
  final Map<String, String> notes;

  const _BundledText(this.texts, this.notes);

  VerseText? verse(String key, int resourceId) {
    final text = texts[key];
    if (text == null) return null;
    return VerseText(
      verseKey: key,
      text: text,
      resourceId: resourceId,
      notes: notes[key],
    );
  }
}

/// Service for fetching translations and tafsir from the Quran Foundation API v4.
///
/// **IMPORTANT**: The v4 API does NOT support the `/quran/translations/{id}`
/// or `/quran/tafsirs/{id}` endpoints (they return empty arrays).
///
/// Instead, translations and tafsirs are fetched via the `/verses/` endpoints
/// using query parameters:
/// - `/verses/by_key/{key}?translations={id}` — single verse translation
/// - `/verses/by_page/{page}?translations={id}` — all page translations
/// - `/verses/by_key/{key}?tafsirs={id}` — single verse tafsir
class TafsirService {
  static const String _baseUrl = 'https://apis.quran.foundation/content/api/v4';

  // Default resource IDs (verified working in v4 API)
  // Defaults are English since the default app locale is 'en'.
  // Arabic IDs are set dynamically via ContextProvider.setLocale('ar').
  //
  // The English translation of the Rowwad Translation Center, in the app
  // bundle. The number is ours, not the API's, so it is never requested online.
  static const int defaultTranslationId = -22;

  // Abdel Haleem's translation, which the app may no longer show. See
  // docs/decisions/2026-12-22-offline-content-sources.md.
  static const int _retiredTranslationId = 85;

  /// The translation to use for a chosen id. The retired one gives way to its
  /// replacement.
  static int currentTranslationId(int id) =>
      id == _retiredTranslationId ? defaultTranslationId : id;

  // 169 = Ibn Kathir Abridged (English) — used for DETAILED tab only.
  //       NOT suitable for Brief (14k chars/verse = passage-level commentary).
  static const int defaultBriefTafsirId = 169;
  // 168 = Ma'arif al-Qur'an (English, detailed) — verified working
  static const int defaultDetailedTafsirId = 168;

  // Arabic brief tafsir ID — Al-Muyassar (688 chars/verse, concise)
  static const int arabicBriefTafsirId = 16;

  // The same work as 16, listed as a translation. Arabic readers see it in
  // the translation view.
  static const int arabicTranslationId = 1014;

  // In-memory caches keyed by "resourceId:verseKey"
  final Map<String, VerseText> _translationCache = {};
  final Map<String, VerseText> _tafsirCache = {};

  /// Texts in the app bundle, by language. They need no network.
  static final Map<String, Future<_BundledText>> _bundled = {};

  static const Map<String, String> _bundledAssets = {
    'en': 'assets/data/translations/en_rwwad_quranenc_1.0.22.json',
    'ar': 'assets/data/translations/ar_moyassar_quranenc_1.0.1.json',
  };

  static const Map<String, TextCredit> _credits = {
    'en': TextCredit(
      'Rowwad Translation Center · QuranEnc.com · version 1.0.22',
      'https://quranenc.com/en/browse/english_rwwad',
    ),
    'ar': TextCredit(
      'التفسير الميسر · مجمع الملك فهد · QuranEnc.com · الإصدار 1.0.1',
      'https://quranenc.com/ar/browse/arabic_moyassar',
    ),
  };

  /// The credit of a text in the app bundle, or null for an online one.
  static TextCredit? creditFor(int resourceId) =>
      _credits[_bundledLanguage(resourceId)];

  static Future<_BundledText> _bundle(String language) {
    return _bundled[language] ??= () async {
      try {
        final data = await rootBundle.loadString(_bundledAssets[language]!);
        final content = json.decode(data) as Map<String, dynamic>;
        // tool/fetch_quranenc.py writes a plain map when there are no notes.
        final texts = content['texts'] as Map<String, dynamic>?;
        final notes = content['notes'] as Map<String, dynamic>?;
        return _BundledText(
          (texts ?? content).cast<String, String>(),
          (notes ?? const <String, dynamic>{}).cast<String, String>(),
        );
      } catch (e) {
        AppLogger.info('Tafsir', 'Bundled $language text did not load: $e');
        return const _BundledText({}, {});
      }
    }();
  }

  /// The language of the bundled text behind a resource id, or null when the
  /// resource is not in the bundle.
  static String? _bundledLanguage(int resourceId) => switch (resourceId) {
    defaultTranslationId => 'en',
    arabicBriefTafsirId || arabicTranslationId => 'ar',
    _ => null,
  };

  /// The meaning of a verse from the app bundle. Never opens a connection.
  Future<VerseText?> bundledMeaning(
    String verseKey,
    String languageCode,
  ) async => languageCode.startsWith('ar')
      ? (await _bundle('ar')).verse(verseKey, arabicTranslationId)
      : (await _bundle('en')).verse(verseKey, defaultTranslationId);

  // Cached resource lists
  List<TafsirResource>? _availableTranslations;
  List<TafsirResource>? _availableTafsirs;

  // ── Translation Methods ──

  /// Fetch the translation for a single verse via /verses/by_key.
  ///
  /// [verseKey] format: "chapter:verse" e.g. "2:255"
  /// [translationId] defaults to the English translation in the app bundle.
  Future<VerseText?> getTranslation(
    String verseKey, {
    int translationId = defaultTranslationId,
  }) async {
    translationId = currentTranslationId(translationId);

    // 1. Check bundled offline translation
    final bundledLanguage = _bundledLanguage(translationId);
    if (bundledLanguage != null) {
      final text = (await _bundle(
        bundledLanguage,
      )).verse(verseKey, translationId);
      // The English text exists in the bundle only.
      if (text != null || translationId == defaultTranslationId) return text;
    }

    final cacheKey = '$translationId:$verseKey';
    if (_translationCache.containsKey(cacheKey)) {
      return _translationCache[cacheKey];
    }

    try {
      final uri = Uri.parse(
        '$_baseUrl/verses/by_key/$verseKey'
        '?translations=$translationId',
      );

      final response = await ApiClient.get(
        uri,
        timeout: const Duration(seconds: 10),
        maxRetries: 2,
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final verse = data['verse'] as Map<String, dynamic>?;
        if (verse == null) return null;

        final translations = verse['translations'] as List<dynamic>?;
        if (translations != null && translations.isNotEmpty) {
          final text = _stripHtml(translations.first['text'] as String? ?? '');
          final result = VerseText(
            verseKey: verseKey,
            text: text,
            resourceId: translationId,
          );
          _translationCache[cacheKey] = result;
          return result;
        }
      } else {
        AppLogger.info(
          'Tafsir',
          'TafsirService: Failed to fetch translation for $verseKey: '
              '${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.info(
        'Tafsir',
        'TafsirService: Error fetching translation for $verseKey: $e',
      );
    }
    return null;
  }

  /// Fetch translations for all verses on a page in a single batch call.
  ///
  /// Uses /verses/by_page/{page}?translations={id}&per_page=50
  Future<Map<String, VerseText>> getTranslationsForPage(
    int pageNumber, {
    int translationId = defaultTranslationId,
  }) async {
    translationId = currentTranslationId(translationId);
    final results = <String, VerseText>{};

    // 1. Check bundled offline translation
    final bundledLanguage = _bundledLanguage(translationId);
    if (bundledLanguage != null) {
      final bundle = await _bundle(bundledLanguage);
      for (final vk in MushafText.keysOnPage(pageNumber)) {
        final text = bundle.verse(vk, translationId);
        if (text != null) results[vk] = text;
      }
      if (results.isNotEmpty || translationId == defaultTranslationId) {
        return results;
      }
    }

    try {
      final uri = Uri.parse(
        '$_baseUrl/verses/by_page/$pageNumber'
        '?translations=$translationId'
        '&per_page=50',
      );

      final response = await ApiClient.get(
        uri,
        timeout: const Duration(seconds: 12),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final verses = data['verses'] as List<dynamic>?;

        if (verses != null) {
          for (final v in verses) {
            final vk = v['verse_key'] as String?;
            final translations = v['translations'] as List<dynamic>?;
            if (vk != null && translations != null && translations.isNotEmpty) {
              final text = _stripHtml(
                translations.first['text'] as String? ?? '',
              );
              final vt = VerseText(
                verseKey: vk,
                text: text,
                resourceId: translationId,
              );
              results[vk] = vt;
              _translationCache['$translationId:$vk'] = vt;
            }
          }
        }
      } else {
        AppLogger.info(
          'Tafsir',
          'TafsirService: Failed to fetch page translations: '
              '${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.info(
        'Tafsir',
        'TafsirService: Error fetching page translations: $e',
      );
    }
    return results;
  }

  // ── Tafsir Methods ──

  /// The brief tafsir of a verse: Al-Muyassar for Arabic, from the app bundle.
  ///
  /// English has none. No source allows one in the app, see
  /// docs/decisions/2026-12-22-offline-content-sources.md. Screens leave the
  /// brief tab out through `ContextProvider.hasBriefTafsir`.
  Future<VerseText?> getBriefTafsir(
    String verseKey, {
    String locale = 'en',
  }) async => locale == 'ar'
      ? getTafsir(verseKey, tafsirId: arabicBriefTafsirId)
      : null;

  /// Fetch tafsir for a single verse via the Quran Foundation /verses/by_key.
  ///
  /// [verseKey] format: "chapter:verse" e.g. "2:255"
  /// [tafsirId] is the QF API resource ID.
  Future<VerseText?> getTafsir(
    String verseKey, {
    int tafsirId = defaultBriefTafsirId,
  }) async {
    // 1. Check bundled offline brief Arabic tafsir
    if (tafsirId == arabicBriefTafsirId) {
      final text = (await _bundle('ar')).verse(verseKey, tafsirId);
      if (text != null) return text;
    }

    final cacheKey = '$tafsirId:$verseKey';
    if (_tafsirCache.containsKey(cacheKey)) {
      return _tafsirCache[cacheKey];
    }

    try {
      final uri = Uri.parse(
        '$_baseUrl/verses/by_key/$verseKey'
        '?tafsirs=$tafsirId',
      );

      final response = await ApiClient.get(
        uri,
        timeout: const Duration(seconds: 10),
        maxRetries: 2,
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final verse = data['verse'] as Map<String, dynamic>?;
        if (verse == null) return null;

        final tafsirs = verse['tafsirs'] as List<dynamic>?;
        if (tafsirs != null && tafsirs.isNotEmpty) {
          final text = _formatTafsirHtml(
            tafsirs.first['text'] as String? ?? '',
          );
          final result = VerseText(
            verseKey: verseKey,
            text: text,
            resourceId: tafsirId,
          );
          _tafsirCache[cacheKey] = result;
          return result;
        }
      } else {
        AppLogger.info(
          'Tafsir',
          'TafsirService: Failed to fetch tafsir for $verseKey: '
              '${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.info(
        'Tafsir',
        'TafsirService: Error fetching tafsir for $verseKey: $e',
      );
    }
    return null;
  }

  // ── Resource Discovery ──

  /// Fetch the list of available translations from the API.
  Future<List<TafsirResource>> getAvailableTranslations() async {
    if (_availableTranslations != null) return _availableTranslations!;

    try {
      final uri = Uri.parse('$_baseUrl/resources/translations');
      final response = await ApiClient.get(
        uri,
        timeout: const Duration(seconds: 8),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final list = data['translations'] as List<dynamic>?;
        if (list != null) {
          _availableTranslations = list
              .map((j) => TafsirResource.fromJson(j))
              .where((r) => r.id != _retiredTranslationId)
              .toList();
          return _availableTranslations!;
        }
      }
    } catch (e) {
      AppLogger.info(
        'Tafsir',
        'TafsirService: Error fetching translations list: $e',
      );
    }
    return [];
  }

  /// Fetch the list of available tafsirs from the API.
  Future<List<TafsirResource>> getAvailableTafsirs() async {
    if (_availableTafsirs != null) return _availableTafsirs!;

    try {
      final uri = Uri.parse('$_baseUrl/resources/tafsirs');
      final response = await ApiClient.get(
        uri,
        timeout: const Duration(seconds: 8),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final list = data['tafsirs'] as List<dynamic>?;
        if (list != null) {
          _availableTafsirs = list
              .map((j) => TafsirResource.fromJson(j))
              .toList();
          return _availableTafsirs!;
        }
      }
    } catch (e) {
      AppLogger.info(
        'Tafsir',
        'TafsirService: Error fetching tafsirs list: $e',
      );
    }
    return [];
  }

  // ── Helpers ──

  /// Convert HTML from API response text to readable plain text.
  ///
  /// Unlike a naive `replaceAll(RegExp(r'<[^>]*>'), '')` strip, this
  /// preserves structural formatting: paragraphs become double newlines,
  /// line breaks become single newlines, and headers get visual separation.
  static String _formatTafsirHtml(String html) {
    return html
        // Convert block-level closing tags to double newlines
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'</div>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'</h[1-6]>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'</li>', caseSensitive: false), '\n')
        // Convert <br> to single newline
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        // Strip all remaining HTML tags
        .replaceAll(RegExp(r'<[^>]*>'), '')
        // Decode HTML entities
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&nbsp;', ' ')
        // Collapse excessive whitespace
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .replaceAll(RegExp(r' {2,}'), ' ')
        .trim();
  }

  /// Legacy alias — callers that used _stripHtml now get formatted output.
  String _stripHtml(String html) => _formatTafsirHtml(html);
}
