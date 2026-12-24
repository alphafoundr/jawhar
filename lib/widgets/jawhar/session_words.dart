import 'package:hifz_core/hifz_core.dart' show SessionStep, StepStatus;
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/models/today_path.dart';
import 'package:jawhar/widgets/jawhar/step_mark.dart';

/// The words that Today and the session share.
String stepName(AppLocalizations l10n, SessionStep step) => switch (step) {
  SessionStep.understand => l10n.stepUnderstand,
  SessionStep.memorise => l10n.stepMemorise,
  SessionStep.recite => l10n.stepRecite,
  SessionStep.review => l10n.stepReview,
};

/// What became of a step that is over.
String stepOutcome(AppLocalizations l10n, StepStatus status) =>
    switch (status) {
      StepStatus.done || StepStatus.open => l10n.stepDone,
      StepStatus.skipped => l10n.stepSkipped,
      StepStatus.empty => l10n.stepEmpty,
      StepStatus.doneElsewhere => l10n.stepDoneElsewhere,
    };

StepMarkState stepMarkState(StepStatus status, {required bool isCurrent}) =>
    switch (status) {
      StepStatus.done || StepStatus.doneElsewhere => StepMarkState.done,
      _ when isCurrent => StepMarkState.current,
      _ => StepMarkState.open,
    };

String kindName(AppLocalizations l10n, ReviewKind kind) => switch (kind) {
  ReviewKind.nextVerse => l10n.kindNextVerse,
  ReviewKind.whichSurah => l10n.kindWhichSurah,
  ReviewKind.similarVerses => l10n.kindSimilarVerses,
  ReviewKind.completeVerse => l10n.kindCompleteVerse,
  ReviewKind.wholePage => l10n.kindWholePage,
  ReviewKind.partOfPage => l10n.kindPartOfPage,
};
