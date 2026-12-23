import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';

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
Future<void> applyRewaya(
  AudioProvider audio,
  QuranReadingProvider reading,
  int rewaya, {
  required bool isArabic,
}) {
  audio.useRewaya(rewaya, isArabic: isArabic);
  return reading.setRewaya(rewaya);
}
