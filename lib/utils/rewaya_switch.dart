import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';

/// Change the rewaya everywhere at once: the pages, the numbers and the
/// reciter. Screens call this and never `setRewaya` alone, because the pages
/// would then show Warsh while a Hafs reciter plays.
Future<void> switchRewaya(BuildContext context, int rewaya) {
  context.read<AudioProvider>().useRewaya(
    rewaya,
    isArabic: Localizations.localeOf(context).languageCode == 'ar',
  );
  return context.read<QuranReadingProvider>().setRewaya(rewaya);
}
