import 'package:hifz_core/hifz_core.dart' show DailySession, SessionStep;
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/jawhar_number.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/session_steps.dart';
import 'package:jawhar/widgets/jawhar/session_words.dart';
import 'package:jawhar/widgets/jawhar/step_mark.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A session screen: the header stays above, the actions stay below, and what
/// is between them scrolls. In a low window everything scrolls together.
class SessionFrame extends StatelessWidget {
  /// Below this height header, content and actions cannot share the screen.
  static const double _lowWindow = 560;

  final JawharColors colors;
  final Widget? header;
  final Widget body;
  final Widget footer;

  /// Another key starts the content at its top again.
  final Key? bodyKey;

  const SessionFrame({
    super.key,
    required this.colors,
    required this.body,
    required this.footer,
    this.header,
    this.bodyKey,
  });

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.paddingOf(context).bottom;
    const sides = EdgeInsets.symmetric(horizontal: JawharLayout.spacing3xl);
    Widget column(Widget child) => Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 550),
        child: Padding(padding: sides, child: child),
      ),
    );

    final content = column(
      Padding(
        padding: const EdgeInsets.only(bottom: JawharLayout.spacing3xl),
        child: body,
      ),
    );
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        JawharRule(colors: colors),
        column(footer),
        SizedBox(
          height: inset + JawharLayout.spacingXxs < JawharLayout.spacingXl
              ? JawharLayout.spacingXl
              : inset + JawharLayout.spacingXxs,
        ),
      ],
    );
    final header = this.header;
    return ColoredBox(
      color: colors.backgroundPage,
      child: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final needed = MediaQuery.textScalerOf(
              context,
            ).clamp(maxScaleFactor: 1.5).scale(_lowWindow);
            if (constraints.maxHeight < needed) {
              return SingleChildScrollView(
                key: bodyKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [?header, content, actions],
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ?header,
                Expanded(
                  child: SingleChildScrollView(key: bodyKey, child: content),
                ),
                actions,
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The verses of today, the way out, and the four steps.
class SessionHeader extends StatelessWidget {
  final JawharColors colors;
  final DailySession session;
  final VoidCallback onLeave;
  final VoidCallback onSkipStep;

  const SessionHeader({
    super.key,
    required this.colors,
    required this.session,
    required this.onLeave,
    required this.onSkipStep,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final current = session.currentStep;
    String number(int n) => jawharNumber(l10n, n);
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 550),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: JawharLayout.spacingMd,
                vertical: JawharLayout.spacingXs,
              ),
              child: Row(
                children: [
                  IconButton(
                    onPressed: onLeave,
                    tooltip: l10n.sessionLeave,
                    constraints: const BoxConstraints.tightFor(
                      width: JawharLayout.sizeTouch,
                      height: JawharLayout.sizeTouch,
                    ),
                    icon: Icon(
                      LucideIcons.x,
                      size: JawharLayout.sizeIconLg,
                      color: colors.iconPrimary,
                    ),
                  ),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: JawharLabel(
                        VerseRefFormatter.title(
                          l10n,
                          session.passage.verseKeys,
                        ),
                        JawharText.uiBodyStrong,
                        colors.textPrimary,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  _menu(l10n),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: JawharLayout.spacing3xl,
              ),
              child: SessionSteps(
                colors: colors,
                steps: [
                  for (final step in SessionStep.values)
                    (
                      name: stepName(l10n, step),
                      state: stepMarkState(
                        session.steps[step]!,
                        isCurrent: step == current,
                      ),
                      semantics: [
                        l10n.stepOf(
                          number(step.index + 1),
                          number(SessionStep.values.length),
                        ),
                        stepName(l10n, step),
                        if (step == current)
                          l10n.stepCurrent
                        else if (stepMarkState(
                              session.steps[step]!,
                              isCurrent: false,
                            ) ==
                            StepMarkState.done)
                          stepOutcome(l10n, session.steps[step]!),
                      ].join(', '),
                    ),
                ],
              ),
            ),
            const SizedBox(height: JawharLayout.spacing2xl),
          ],
        ),
      ),
    );
  }

  Widget _menu(AppLocalizations l10n) => PopupMenuButton<void>(
    tooltip: l10n.profileMore,
    color: colors.backgroundRaised,
    elevation: 0,
    shape: RoundedRectangleBorder(
      side: BorderSide(color: colors.borderControl),
      borderRadius: BorderRadius.circular(JawharLayout.radiusMd),
    ),
    constraints: const BoxConstraints(minWidth: 180),
    icon: Icon(
      LucideIcons.moreHorizontal,
      size: JawharLayout.sizeIconLg,
      color: colors.iconSecondary,
    ),
    itemBuilder: (context) => [
      PopupMenuItem<void>(
        onTap: onSkipStep,
        child: JawharLabel(
          l10n.sessionSkipStep,
          JawharText.uiBody,
          colors.textPrimary,
        ),
      ),
    ],
  );
}
