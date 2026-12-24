import 'package:hifz_core/hifz_core.dart'
    show SessionStep, StepStatus, Today, TodayStatus;
import 'package:intl/intl.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/today_path.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/jawhar_number.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/directional_icon.dart';
import 'package:jawhar/widgets/jawhar/jawhar_diamond.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/path_step.dart';
import 'package:jawhar/widgets/jawhar/session_words.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Where "Continue reading" leads.
typedef ReadingPlace = ({int page, int surah});

/// Today in the 2.0 design, without its data source.
class TodayView extends StatelessWidget {
  final JawharColors colors;
  final DateTime date;

  /// Null while the day loads.
  final Today? today;
  final TodayPath? path;
  final TomorrowPortion? tomorrow;
  final bool failed;

  /// Shows that this profile never leaves the device.
  final bool isDeviceOnly;

  /// Null for a person who has not read yet.
  final ReadingPlace? reading;

  final VoidCallback onProfile;
  final VoidCallback onBegin;
  final VoidCallback onSetUp;
  final VoidCallback onStartOnRestDay;
  final VoidCallback onRead;
  final VoidCallback onRetry;

  const TodayView({
    super.key,
    required this.colors,
    required this.date,
    required this.today,
    required this.path,
    required this.onProfile,
    required this.onBegin,
    required this.onSetUp,
    required this.onStartOnRestDay,
    required this.onRead,
    required this.onRetry,
    this.tomorrow,
    this.failed = false,
    this.isDeviceOnly = false,
    this.reading,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ColoredBox(
      color: colors.backgroundPage,
      child: SafeArea(
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 550),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _topBar(l10n),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(
                      left: JawharLayout.spacing3xl,
                      right: JawharLayout.spacing3xl,
                      bottom: JawharLayout.spacing3xl,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [..._heading(l10n), ..._body(context, l10n)],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _topBar(AppLocalizations l10n) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 56),
    child: Padding(
      padding: const EdgeInsetsDirectional.only(
        start: JawharLayout.spacing3xl,
        end: JawharLayout.spacingMd,
      ),
      child: Row(
        children: [
          SizedBox(
            width: JawharLayout.sizeIconLg,
            height: 22,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: JawharDiamond(colors: colors, width: 22),
            ),
          ),
          const SizedBox(width: JawharLayout.spacingMd),
          Expanded(
            child: JawharLabel(
              l10n.appWordmark,
              JawharText.uiHeading,
              colors.textPrimary,
            ),
          ),
          IconButton(
            onPressed: onProfile,
            tooltip: l10n.navProfile,
            constraints: const BoxConstraints.tightFor(
              width: JawharLayout.sizeTouch,
              height: JawharLayout.sizeTouch,
            ),
            icon: Icon(
              LucideIcons.user,
              size: JawharLayout.sizeIconLg,
              color: colors.iconPrimary,
            ),
          ),
        ],
      ),
    ),
  );

  List<Widget> _heading(AppLocalizations l10n) {
    final isArabic = l10n.localeName.startsWith('ar');
    final day = l10n.todayDate(
      DateFormat.EEEE(l10n.localeName).format(date),
      '${jawharNumber(l10n, date.day)} '
      '${DateFormat.MMMM(l10n.localeName).format(date)}',
    );
    final subtitle = _subtitle(l10n);
    return [
      isArabic
          ? JawharLabel(day, JawharText.uiMeta, colors.textSecondary)
          : Semantics(
              label: day,
              excludeSemantics: true,
              child: JawharLabel(
                day.toUpperCase(),
                JawharText.uiLabelCaps,
                colors.textSecondary,
              ),
            ),
      const SizedBox(height: JawharLayout.spacingXs),
      Semantics(
        header: true,
        child: JawharLabel(
          l10n.todayTitle,
          JawharText.uiDisplay,
          colors.textPrimary,
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: JawharLayout.spacingXs),
        JawharLabel(subtitle, JawharText.uiSecondary, colors.textSecondary),
      ],
      if (isDeviceOnly) ...[
        const SizedBox(height: JawharLayout.spacingXs),
        Row(
          children: [
            Icon(
              LucideIcons.smartphone,
              size: JawharLayout.sizeIconSm,
              color: colors.iconPrimary,
            ),
            const SizedBox(width: JawharLayout.spacingSm),
            Expanded(
              child: JawharLabel(
                l10n.profileDeviceOnly,
                JawharText.uiMeta,
                colors.textSecondary,
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: JawharLayout.spacingLg),
    ];
  }

  String? _subtitle(AppLocalizations l10n) {
    final path = this.path;
    if (path == null || failed) return null;
    if (path.current == null) {
      final verses = path.verseKeys.length;
      final cards = path.cardCount;
      final parts = [
        if (verses > 0) l10n.newVersesCount(verses, jawharNumber(l10n, verses)),
        if (cards > 0) l10n.reviewCardsCount(cards, jawharNumber(l10n, cards)),
      ];
      return switch (parts) {
        [] => l10n.todayDone,
        [final only] => l10n.todayJoin(l10n.todayDone, only),
        [final a, final b, ...] => l10n.todayJoin(
          l10n.todayDone,
          l10n.andJoin(a, b),
        ),
      };
    }
    final passage = VerseRefFormatter.passage(l10n, path.verseKeys);
    if (path.minutesLeft == 0) return passage;
    final minutes = l10n.todayMinutesLong(
      path.minutesLeft,
      jawharNumber(l10n, path.minutesLeft),
    );
    return l10n.todayJoin(
      passage,
      path.isStarted ? l10n.todayLeft(minutes) : l10n.todayAbout(minutes),
    );
  }

  List<Widget> _body(BuildContext context, AppLocalizations l10n) {
    if (failed) {
      return [
        ActionCard(
          colors: colors,
          title: l10n.todayTitle,
          body: l10n.todayLoadFailed,
          actionLabel: l10n.retry,
          onAction: onRetry,
        ),
        const SizedBox(height: JawharLayout.spacingLg),
        _readingRow(context, l10n),
      ];
    }
    final today = this.today;
    if (today == null) {
      return [
        const SizedBox(height: JawharLayout.spacing7xl),
        Center(
          child: CircularProgressIndicator(
            color: colors.iconPrimary,
            semanticsLabel: l10n.loading,
          ),
        ),
      ];
    }
    final path = this.path;
    if (path != null) {
      return [
        for (final step in SessionStep.values) _step(l10n, path, step),
        if (path.current == null) ..._tomorrow(l10n),
        SizedBox(
          height: path.current == null
              ? JawharLayout.spacingLg
              : JawharLayout.spacingXl,
        ),
        _readingRow(context, l10n),
      ];
    }
    final isRestDay = today.status == TodayStatus.restDay;
    return [
      ActionCard(
        colors: colors,
        padding: JawharLayout.spacing2xl,
        eyebrow: isRestDay ? null : l10n.startHere,
        title: isRestDay ? l10n.homeRestDayTitle : l10n.chooseWhatToMemorise,
        body: isRestDay ? l10n.homeRestDaySubtitle : l10n.setupBuildsPortion,
        actionLabel: isRestDay ? l10n.homeRestDayStartAnyway : l10n.setUpPlan,
        onAction: isRestDay ? onStartOnRestDay : onSetUp,
      ),
      const SizedBox(height: JawharLayout.spacingLg),
      _readingRow(context, l10n),
    ];
  }

  Widget _step(AppLocalizations l10n, TodayPath path, SessionStep step) {
    final status = path.steps[step]!;
    final isCurrent = path.current == step;
    final isOpen = status == StepStatus.open;
    final isLast = step == SessionStep.values.last;
    final finished = path.current == null;
    return PathStep(
      colors: colors,
      state: stepMarkState(status, isCurrent: isCurrent),
      title: stepName(l10n, step),
      subtitle: isOpen ? _plan(l10n, path, step) : stepOutcome(l10n, status),
      position: l10n.stepOf(
        jawharNumber(l10n, step.index + 1),
        jawharNumber(l10n, SessionStep.values.length),
      ),
      actionLabel: path.isStarted ? l10n.continueSession : l10n.beginSession,
      onAction: onBegin,
      details:
          step == SessionStep.review && isOpen && !path.reviewsOnlyNewVerses
          ? _kinds(l10n, path)
          : null,
      isLast: isLast,
      // Tomorrow follows a finished path at the distance of a step.
      endGap: isLast && !finished ? 0 : JawharLayout.spacing2xl,
    );
  }

  /// What an open step holds, and how long it takes.
  String _plan(AppLocalizations l10n, TodayPath path, SessionStep step) {
    final what = switch (step) {
      SessionStep.understand => _understand(l10n, path.verseKeys),
      SessionStep.memorise => l10n.memoriseLines(
        path.lines,
        jawharNumber(l10n, path.lines),
        jawharNumber(l10n, path.page),
      ),
      SessionStep.recite => l10n.reciteHint,
      SessionStep.review =>
        path.reviewsOnlyNewVerses
            ? l10n.reviewOnlyNew(
                'n${path.cardCount}',
                jawharNumber(l10n, path.cardCount),
              )
            : l10n.cardsCount(
                path.cardCount,
                jawharNumber(l10n, path.cardCount),
              ),
    };
    final minutes = path.minutes[step] ?? 0;
    return minutes == 0
        ? what
        : l10n.todayJoin(
            what,
            l10n.todayMinutesShort(minutes, jawharNumber(l10n, minutes)),
          );
  }

  String _understand(AppLocalizations l10n, List<String> keys) {
    final numbers = VerseRefFormatter.passageNumbers(l10n, keys);
    return switch (numbers) {
      null => l10n.understandToday,
      (final first, final last) when first == last => l10n.understandVerse(
        first,
      ),
      (final first, final last) => l10n.understandVerses(first, last),
    };
  }

  Widget _kinds(AppLocalizations l10n, TodayPath path) => Padding(
    padding: const EdgeInsets.only(top: JawharLayout.spacingMd),
    child: Column(
      children: [
        for (final (i, kind) in [
          for (final kind in ReviewKind.values)
            if (path.cards.containsKey(kind)) kind,
        ].indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : JawharLayout.spacingXs),
            child: MergeSemantics(
              child: Row(
                children: [
                  Expanded(
                    child: JawharLabel(
                      kindName(l10n, kind),
                      JawharText.uiSecondary,
                      colors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: JawharLayout.spacingMd),
                  JawharLabel(
                    l10n.cardsCount(
                      path.cards[kind]!,
                      jawharNumber(l10n, path.cards[kind]!),
                    ),
                    JawharText.uiMeta,
                    colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  List<Widget> _tomorrow(AppLocalizations l10n) {
    final next = tomorrow;
    if (next == null) return const [];
    final String text;
    if (next.isRestDay) {
      text = l10n.tomorrowRest;
    } else {
      final passage = VerseRefFormatter.passage(l10n, next.verseKeys);
      text = next.hasReview ? l10n.tomorrowThenReview(passage) : passage;
    }
    return [
      JawharLabel(
        l10n.tomorrowTitle,
        JawharText.uiBodyStrong,
        colors.textPrimary,
      ),
      JawharLabel(text, JawharText.uiSecondary, colors.textSecondary),
    ];
  }

  Widget _readingRow(BuildContext context, AppLocalizations l10n) {
    final place = reading;
    final page = l10n.pageNumber(jawharNumber(l10n, place?.page ?? 1));
    final title = JawharLabel(
      place == null ? l10n.openMushaf : l10n.continueReading,
      JawharText.uiBody,
      colors.textPrimary,
    );
    final where = JawharLabel(
      place == null
          ? page
          : l10n.todayJoin(
              VerseRefFormatter.shortSurahName(l10n, place.surah),
              page,
            ),
      JawharText.uiMeta,
      colors.textSecondary,
    );
    // Side by side, large text would break the words. It gets two lines.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onRead,
          focusColor: colors.backgroundHighlight,
          child: Container(
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(
              vertical: JawharLayout.spacingMd,
            ),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: colors.borderRule)),
            ),
            child: Row(
              children: [
                Icon(
                  LucideIcons.bookOpen,
                  size: JawharLayout.sizeIconMd,
                  color: colors.iconSecondary,
                ),
                const SizedBox(width: JawharLayout.spacingMd),
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [title, where],
                        )
                      : Row(
                          children: [
                            Expanded(child: title),
                            const SizedBox(width: JawharLayout.spacingMd),
                            where,
                          ],
                        ),
                ),
                const SizedBox(width: JawharLayout.spacingXs),
                DirectionalIcon(
                  icon: LucideIcons.chevronRight,
                  size: JawharLayout.sizeIconSm,
                  color: colors.iconPrimary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
