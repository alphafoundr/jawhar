import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:jawhar/data/surah_metadata.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/services/local_storage_service.dart';

/// Change the rewaya everywhere at once: the pages, the numbers and the
/// reciter. Screens call this and never `setRewaya` alone, because the pages
/// would then show Warsh while a Hafs reciter plays.
Future<void> switchRewaya(BuildContext context, int rewaya) => applyRewaya(
  context.read<AudioProvider>(),
  context.read<QuranReadingProvider>(),
  rewaya,
  isArabic: Localizations.localeOf(context).languageCode == 'ar',
);

/// [switchRewaya] for code that runs after an await and holds no context.
///
/// [save] is false when [rewaya] comes from storage.
Future<void> applyRewaya(
  AudioProvider audio,
  QuranReadingProvider reading,
  int rewaya, {
  required bool isArabic,
  bool save = true,
}) {
  audio.useRewaya(rewaya, isArabic: isArabic);
  return reading.setRewaya(rewaya, save: save);
}

/// Shows and plays the rewaya of the account in use after every sign-in.
class StoredRewaya {
  final Listenable _changed;
  final LocalStorageService _storage;
  final AudioProvider _audio;
  final QuranReadingProvider _reading;
  final bool Function() _isArabic;

  /// [changed] fires when a sign-in changed the stored settings.
  StoredRewaya({
    required Listenable changed,
    required LocalStorageService storage,
    required AudioProvider audio,
    required QuranReadingProvider reading,
    required bool Function() isArabic,
  }) : _changed = changed,
       _storage = storage,
       _audio = audio,
       _reading = reading,
       _isArabic = isArabic {
    _changed.addListener(_apply);
    // A sign-in can finish while the app starts, before this listens.
    scheduleMicrotask(_apply);
  }

  bool _disposed = false;

  /// A missing choice shows Hafs and is not stored as Hafs, because the
  /// account's own choice may still be on its way.
  void _apply() {
    if (_disposed) return;
    unawaited(
      applyRewaya(
        _audio,
        _reading,
        _storage.savedRewaya ?? rewayaHafs,
        isArabic: _isArabic(),
        save: false,
      ),
    );
  }

  void dispose() {
    _disposed = true;
    _changed.removeListener(_apply);
  }
}
