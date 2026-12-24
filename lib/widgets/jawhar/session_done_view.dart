import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/today_path.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/jawhar_number.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/jawhar/jawhar_button.dart';
import 'package:jawhar/widgets/jawhar/jawhar_diamond.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/session_frame.dart';
import 'package:material_ui/material_ui.dart';

/// What a finished session held, and what comes tomorrow.
class SessionDoneView extends StatelessWidget {
  final JawharColors colors;
  final DailySession session;
  final TomorrowPortion? tomorrow;
  final VoidCallback onBack;
  final VoidCallback onRead;

  const SessionDoneView({
    super.key,
    required this.colors,
    required this.session,
    required this.tomorrow,
    required this.onBack,
    required this.onRead,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final path = TodayPath.finished((records: const [], sessions: [session]));
    final verses = path.verseKeys;
    final minutes = (session.activeSeconds / 60).ceil();
    final summary = _summary(l10n, verses);
    final tomorrow = _tomorrow(l10n, verses);
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    return SessionFrame(
      colors: colors,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: JawharLayout.spacing8xl),
          Container(
            decoration: BoxDecoration(
              color: colors.backgroundCard,
              borderRadius: BorderRadius.circular(JawharLayout.radiusLg),
            ),
            padding: const EdgeInsets.fromLTRB(
              JawharLayout.spacing3xl,
              53,
              JawharLayout.spacing3xl,
              JawharLayout.spacing4xl,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(child: JawharDiamond(colors: colors, width: 66)),
                const SizedBox(height: 22),
                Semantics(
                  header: true,
                  child: JawharLabel(
                    l10n.sessionDoneTitle,
                    JawharText.uiTitle,
                    colors.textPrimary,
                    textAlign: TextAlign.center,
                  ),
                ),
                if (summary != null) ...[
                  const SizedBox(height: JawharLayout.spacingXl),
                  JawharLabel(
                    summary,
                    JawharText.uiBody,
                    colors.textSecondary,
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: JawharLayout.spacingXl),
                JawharRule(colors: colors),
                const SizedBox(height: JawharLayout.spacingXl),
                // Side by side, large text would break the words.
                Flex(
                  direction: stacked ? Axis.vertical : Axis.horizontal,
                  crossAxisAlignment: stacked
                      ? CrossAxisAlignment.center
                      : CrossAxisAlignment.start,
                  children: [
                    for (final figure in [
                      _figure(l10n, verses.length, l10n.doneVersesLabel),
                      _figure(l10n, path.cardCount, l10n.doneCardsLabel),
                      _figure(l10n, minutes, l10n.doneMinutesLabel),
                    ])
                      stacked ? figure : Expanded(child: figure),
                  ],
                ),
              ],
            ),
          ),
          if (tomorrow != null) ...[
            const SizedBox(height: JawharLayout.spacing2xl),
            JawharLabel(
              tomorrow,
              JawharText.uiSecondary,
              colors.textSecondary,
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: JawharLayout.spacingLg),
          JawharButton(
            colors: colors,
            label: l10n.backToToday,
            onPressed: onBack,
          ),
          const SizedBox(height: JawharLayout.spacingLg),
          Semantics(
            button: true,
            child: InkWell(
              onTap: onRead,
              focusColor: colors.backgroundHighlight,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: JawharLayout.sizeButton,
                ),
                child: Center(
                  heightFactor: 1,
                  child: JawharLabel(
                    l10n.readPageInMushaf,
                    JawharText.uiButton,
                    colors.textPrimary,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _figure(AppLocalizations l10n, int n, String Function(int) label) =>
      MergeSemantics(
        child: Column(
          children: [
            JawharLabel(
              jawharNumber(l10n, n),
              JawharText.uiDisplay,
              colors.textPrimary,
              textAlign: TextAlign.center,
            ),
            JawharLabel(
              label(n),
              JawharText.uiMeta,
              colors.textSecondary,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );

  /// "Five new verses of Al-Mulk, and review from Juz 2, 27 and 30."
  String? _summary(AppLocalizations l10n, List<String> verses) {
    final juz = <int>{
      for (final item in session.review)
        if (switch (item) {
              // Cards about today's verses are no review of older pages.
              CardReview(:final page, :final phase, rating: != null)
                  when phase != SessionPhase.sabaq =>
                page,
              PageReview(:final page, rating: != null) => page,
              _ => null,
            }
            case final page?)
          QuranMeta.pageToJuz(page),
    }.toList()..sort();
    final list = juz.isEmpty
        ? null
        : _list(l10n, [for (final j in juz) jawharNumber(l10n, j)]);
    if (verses.isEmpty) {
      return list == null ? null : l10n.doneReviewOnly(juz.length, list);
    }
    final surahs = {for (final key in verses) VerseRefFormatter.parse(key).$1};
    final learned = l10n.doneNewVerses(
      'n${verses.length}',
      jawharNumber(l10n, verses.length),
      _list(l10n, [
        for (final surah in surahs)
          VerseRefFormatter.shortSurahName(l10n, surah),
      ]),
    );
    return list == null
        ? l10n.doneOnly(learned)
        : l10n.doneBoth(learned, l10n.doneReviewOf(juz.length, list));
  }

  static String _list(AppLocalizations l10n, List<String> items) {
    if (items.length == 1) return items.single;
    final start = items
        .sublist(0, items.length - 1)
        .reduce((a, b) => l10n.listJoin(a, b));
    return l10n.andJoin(start, items.last);
  }

  String? _tomorrow(AppLocalizations l10n, List<String> verses) {
    final next = tomorrow;
    if (next == null) return null;
    if (next.isRestDay) return l10n.doneTomorrow(l10n.tomorrowRest);
    final passage = VerseRefFormatter.short(l10n, next.verseKeys);
    if (next.reviewsToday && verses.isNotEmpty) {
      return l10n.doneTomorrowBack(
        'n${verses.length}',
        jawharNumber(l10n, verses.length),
        passage,
      );
    }
    return l10n.doneTomorrow(
      next.hasReview ? l10n.tomorrowThenReview(passage) : passage,
    );
  }
}
