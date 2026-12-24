import 'package:hifz_core/hifz_core.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/memorise_progress.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/jawhar_number.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/jawhar/jawhar_button.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/notes_sheet.dart';
import 'package:jawhar/widgets/jawhar/quran_text.dart';
import 'package:jawhar/widgets/jawhar/rating_bar.dart';
import 'package:jawhar/widgets/jawhar/review_card.dart';
import 'package:jawhar/widgets/jawhar/session_frame.dart';
import 'package:jawhar/widgets/jawhar/verse_card.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The four steps of a running session, without their data source. Where the
/// person is comes from [session], so leaving and coming back shows the same
/// place. Only hiding a text and showing an answer live here.
class SessionView extends StatefulWidget {
  final JawharColors colors;
  final DailySession session;
  final Map<String, VerseMeaning> meanings;

  /// What the current review card asks, null outside the review step.
  final ReviewQuestion? question;

  /// The verse that plays now, or null.
  final String? playing;

  final VoidCallback onLeave;
  final ValueChanged<SessionStep> onSkipStep;
  final VoidCallback onUnderstood;
  final ValueChanged<String> onListen;
  final VoidCallback onCountRepetition;

  /// Moves from memory to the first verse, and then from verse to verse.
  final VoidCallback onNextCheck;
  final ValueChanged<JawharRating> onRateRecitation;
  final ValueChanged<JawharRating> onRateReview;

  const SessionView({
    super.key,
    required this.colors,
    required this.session,
    required this.meanings,
    required this.onLeave,
    required this.onSkipStep,
    required this.onUnderstood,
    required this.onListen,
    required this.onCountRepetition,
    required this.onNextCheck,
    required this.onRateRecitation,
    required this.onRateReview,
    this.question,
    this.playing,
  });

  @override
  State<SessionView> createState() => _SessionViewState();
}

/// One screenful of the session. Another place starts with its text shown and
/// its answer hidden.
typedef _Place = ({SessionStep? step, int index});

class _SessionViewState extends State<SessionView> {
  bool _isTextHidden = false;
  bool _isAnswerShown = false;

  JawharColors get _colors => widget.colors;
  DailySession get _session => widget.session;
  List<String> get _keys => _session.passage.verseKeys;

  static _Place _placeOf(DailySession s) => (
    step: s.currentStep,
    index: switch (s.currentStep) {
      SessionStep.memorise => MemoriseProgress.of(s).verse,
      SessionStep.recite => s.recitationCount,
      SessionStep.review => s.reviewIndex,
      _ => 0,
    },
  );

  @override
  void didUpdateWidget(SessionView old) {
    super.didUpdateWidget(old);
    if (_placeOf(old.session) == _placeOf(_session)) return;
    _isTextHidden = false;
    _isAnswerShown = false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final step = _session.currentStep;
    if (step == null) return ColoredBox(color: _colors.backgroundPage);
    final (body, footer) = switch (step) {
      SessionStep.understand => _understand(l10n),
      SessionStep.memorise => _memorise(context, l10n),
      SessionStep.recite => _recite(l10n),
      SessionStep.review => _review(l10n),
    };
    return SessionFrame(
      colors: _colors,
      bodyKey: ValueKey(_placeOf(_session)),
      header: SessionHeader(
        colors: _colors,
        session: _session,
        onLeave: widget.onLeave,
        onSkipStep: () => widget.onSkipStep(step),
      ),
      body: body,
      footer: footer,
    );
  }

  String _number(AppLocalizations l10n, int n) => jawharNumber(l10n, n);

  /// The key of a sentence that spells a number of verses.
  String get _word => 'n${_keys.length}';

  Widget _caps(String text, {TextAlign? align = TextAlign.center}) =>
      JawharCaps(text, _colors.textSecondary, textAlign: align);

  Widget _action(String label, VoidCallback onPressed) => Padding(
    padding: const EdgeInsets.only(top: JawharLayout.spacingLg),
    child: JawharButton(colors: _colors, label: label, onPressed: onPressed),
  );

  Widget _hint(String text) => Padding(
    padding: const EdgeInsets.only(top: JawharLayout.spacingXl),
    child: JawharLabel(
      text,
      JawharText.uiBody,
      _colors.textSecondary,
      textAlign: TextAlign.center,
    ),
  );

  // ── Understand ──

  (Widget, Widget) _understand(AppLocalizations l10n) {
    final isArabic = l10n.localeName.startsWith('ar');
    final credit = [
      for (final key in _keys) ?widget.meanings[key]?.translationSource,
    ].firstOrNull;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: JawharLabel(
            l10n.understandTitle,
            JawharText.uiTitle,
            _colors.textPrimary,
          ),
        ),
        const SizedBox(height: JawharLayout.spacingXs),
        JawharLabel(
          l10n.understandHint(_word, _number(l10n, _keys.length)),
          JawharText.uiSecondary,
          _colors.textSecondary,
        ),
        const SizedBox(height: JawharLayout.spacing3xl),
        for (final (i, key) in _keys.indexed) ...[
          if (i > 0) ...[
            const SizedBox(height: JawharLayout.spacingXl),
            JawharRule(colors: _colors),
            const SizedBox(height: JawharLayout.spacingLg),
          ],
          _caps(_verseLabel(l10n, key), align: null),
          const SizedBox(height: JawharLayout.spacingMd),
          QuranText(
            QuranText.ofVerse(key),
            color: _colors.textPrimary,
            compact: true,
            textAlign: TextAlign.right,
          ),
          if (widget.meanings[key] case final meaning?) ...[
            JawharLabel(
              meaning.translation,
              isArabic ? JawharText.uiBody : JawharText.uiBodyLarge,
              _colors.textPrimary,
            ),
            if (VerseNotes.of(meaning) case final notes?)
              NotesButton(colors: _colors, notes: notes),
          ] else if (_session.meaning != MeaningStatus.unknown)
            JawharLabel(
              l10n.meaningMissing,
              JawharText.uiSecondary,
              _colors.textSecondary,
            ),
        ],
      ],
    );
    final footer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _action(l10n.beginMemorising, widget.onUnderstood),
        if (credit != null) ...[
          const SizedBox(height: JawharLayout.spacingLg),
          JawharLabel(
            credit,
            JawharText.uiMeta,
            _colors.textSecondary,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
    return (body, footer);
  }

  /// The number in the mushaf. The header names the surah, except when today
  /// runs over two of them.
  String _verseLabel(AppLocalizations l10n, String key) {
    final (surah, _) = VerseRefFormatter.parse(_keys.first);
    final (lastSurah, _) = VerseRefFormatter.parse(_keys.last);
    return surah == lastSurah
        ? VerseRefFormatter.numbersLabel(l10n, [key]) ??
              VerseRefFormatter.reference(l10n, key)
        : VerseRefFormatter.reference(l10n, key);
  }

  // ── Memorise ──

  (Widget, Widget) _memorise(BuildContext context, AppLocalizations l10n) {
    final progress = MemoriseProgress.of(_session);
    final key = _keys[progress.verse];
    final isPlaying = widget.playing == key;
    final repetition = JawharLabel(
      l10n.repetitionOf(
        _number(l10n, progress.repetition),
        _number(l10n, progress.perVerse),
      ),
      JawharText.uiBodyStrong,
      _colors.textPrimary,
    );
    final listen = _quietAction(
      isPlaying ? LucideIcons.square : LucideIcons.volume2,
      isPlaying ? l10n.listenStop : l10n.listenOnce,
      () => widget.onListen(key),
    );
    final hide = _quietAction(
      _isTextHidden ? LucideIcons.eye : LucideIcons.eyeOff,
      _isTextHidden ? l10n.showText : l10n.hideText,
      () => setState(() => _isTextHidden = !_isTextHidden),
    );
    // Large text needs a line for each part.
    final stacked = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    final bars = _RepetitionBars(
      colors: _colors,
      current: progress.repetition,
      total: progress.perVerse,
    );
    return (
      _verse(
        l10n.verseOf(
          _number(l10n, progress.verse + 1),
          _number(l10n, _keys.length),
        ),
        key,
        isHidden: _isTextHidden,
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: stacked
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: JawharLayout.spacingMd,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        repetition,
                        const SizedBox(height: JawharLayout.spacingMd),
                        bars,
                      ],
                    ),
                  )
                : Row(
                    children: [
                      Expanded(child: repetition),
                      const SizedBox(width: JawharLayout.spacingXl),
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: bars,
                        ),
                      ),
                    ],
                  ),
          ),
          JawharRule(colors: _colors),
          if (stacked) ...[
            listen,
            hide,
          ] else
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(child: listen),
                Flexible(child: hide),
              ],
            ),
          const SizedBox(height: JawharLayout.spacingMd),
          JawharButton(
            colors: _colors,
            label: l10n.countRepetition,
            onPressed: widget.onCountRepetition,
          ),
        ],
      ),
    );
  }

  /// An action beside the main one: an icon and a word without a frame.
  Widget _quietAction(IconData icon, String label, VoidCallback onTap) =>
      Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          focusColor: _colors.backgroundHighlight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: JawharLayout.sizeIconMd,
                  color: _colors.iconPrimary,
                ),
                const SizedBox(width: JawharLayout.spacingSm),
                Flexible(
                  child: JawharLabel(
                    label,
                    JawharText.uiBody,
                    _colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  /// One verse in its frame, under a small label.
  Widget _verse(
    String label,
    String key, {
    bool isHidden = false,
    String? hint,
  }) {
    final meaning = widget.meanings[key];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _caps(label),
        const SizedBox(height: JawharLayout.spacingXl),
        VerseCard(
          colors: _colors,
          verseKey: key,
          isHidden: isHidden,
          translation: meaning?.translation,
          notes: VerseNotes.of(meaning),
        ),
        if (hint != null) _hint(hint),
      ],
    );
  }

  // ── Recite ──

  (Widget, Widget) _recite(AppLocalizations l10n) {
    final count = _number(l10n, _keys.length);
    // 0 is from memory. After that it is the verse being checked.
    final checking = _session.recitationCount.clamp(0, _keys.length);
    if (checking == 0) {
      final numbers = VerseRefFormatter.numbersLabel(l10n, _keys);
      return (
        _verse(
          numbers == null
              ? l10n.fromMemory
              : l10n.todayJoin(l10n.fromMemory, numbers),
          _keys.first,
          isHidden: true,
          hint: l10n.reciteAll(_word, count),
        ),
        _action(l10n.showText, widget.onNextCheck),
      );
    }
    final isLast = checking == _keys.length;
    return (
      _verse(
        l10n.todayJoin(
          l10n.checkLabel,
          l10n.verseOf(_number(l10n, checking), count),
        ),
        _keys[checking - 1],
        hint: isLast ? null : l10n.checkAgainstText,
      ),
      isLast
          ? _rating(l10n.rateAll(_word, count), widget.onRateRecitation)
          : _action(l10n.nextVerseAction, widget.onNextCheck),
    );
  }

  Widget _rating(String question, ValueChanged<JawharRating> onRate) => Padding(
    padding: const EdgeInsets.only(top: JawharLayout.spacingLg),
    child: RatingBar(colors: _colors, question: question, onRate: onRate),
  );

  // ── Review ──

  (Widget, Widget) _review(AppLocalizations l10n) {
    final question = widget.question;
    if (question == null) {
      return (const SizedBox.shrink(), const SizedBox.shrink());
    }
    return (
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _caps(
            l10n.todayJoin(
              l10n.cardOf(
                _number(l10n, _session.reviewIndex + 1),
                _number(l10n, _session.review.length),
              ),
              l10n.todaysReview,
            ),
          ),
          const SizedBox(height: JawharLayout.spacingXl),
          ReviewCard(
            colors: _colors,
            question: question,
            isAnswered: _isAnswerShown,
          ),
        ],
      ),
      _isAnswerShown
          ? _rating(l10n.rateOne, widget.onRateReview)
          : _action(
              l10n.showAnswer,
              () => setState(() => _isAnswerShown = true),
            ),
    );
  }
}

/// One bar for each repetition. The current one is taller, and the ones ahead
/// are light.
class _RepetitionBars extends StatelessWidget {
  final JawharColors colors;
  final int current;
  final int total;

  const _RepetitionBars({
    required this.colors,
    required this.current,
    required this.total,
  });

  static const double _width = 4;
  static const double _pitch = 16;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Many repetitions stand closer together.
        final fits = (constraints.maxWidth - _width) / (total - 1);
        final pitch = fits < _pitch ? fits : _pitch;
        final width = pitch < 2 * _width ? pitch / 2 : _width;
        return SizedBox(
          width: pitch * (total - 1) + width,
          height: 40,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              for (var i = 1; i <= total; i++)
                Container(
                  width: width,
                  height: i == current ? 40 : 32,
                  color: i <= current
                      ? colors.iconPrimary
                      : colors.backgroundDisabled,
                ),
            ],
          ),
        );
      },
    ),
  );
}
