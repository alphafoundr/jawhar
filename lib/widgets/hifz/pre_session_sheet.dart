import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/screens/hifz/session_screen.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/semantic_colors.dart';
import 'package:jawhar/theme/geist_typography.dart';

/// Lightweight bottom sheet that replaces the old full-page pre-session screen.
/// Shows active phases with offline-skip toggles and a prominent Start button.
class PreSessionSheet extends StatefulWidget {
  const PreSessionSheet({super.key});

  /// Show as a modal bottom sheet and return true if session was started.
  static Future<bool?> show(BuildContext context) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => const PreSessionSheet(),
    );
  }

  @override
  State<PreSessionSheet> createState() => _PreSessionSheetState();
}

class _PreSessionSheetState extends State<PreSessionSheet> {
  bool _sabaqOffline = false;
  bool _sabqiOffline = false;
  bool _manzilOffline = false;

  @override
  void initState() {
    super.initState();
    final plan = context.read<PlanProvider>().todayPlan;
    if (plan != null) {
      // Derived: empty phases start checked-off (their rows aren't shown),
      // replacing the retired generation-time *DoneOffline auto-skip.
      _sabaqOffline = plan.isSabaqDone;
      _sabqiOffline = plan.isSabqiDone;
      _manzilOffline = plan.isManzilDone;
    }
  }

  bool get _allDone => _sabaqOffline && _sabqiOffline && _manzilOffline;

  int _activeMinutes(DailyPlan plan) {
    int total = 0;
    if (!_sabaqOffline) total += plan.sabaqTargetMinutes;
    if (!_sabqiOffline) total += plan.sabqiTargetMinutes;
    if (!_manzilOffline) total += plan.manzilTargetMinutes;
    return total;
  }

  Future<void> _startSession() async {
    final pp = context.read<PlanProvider>();
    final nav = Navigator.of(context);

    // Apply offline markings
    if (_sabaqOffline) await pp.markPhaseOffline(SessionPhase.sabaq);
    if (_sabqiOffline) await pp.markPhaseOffline(SessionPhase.sabqi);
    if (_manzilOffline) await pp.markPhaseOffline(SessionPhase.manzil);

    if (!mounted) return;

    final updatedPlan = pp.todayPlan;
    if (updatedPlan != null) {
      // Close the sheet first, then navigate
      nav.pop(true);
      nav.push(
        MaterialPageRoute(builder: (_) => SessionScreen(plan: updatedPlan)),
      );
    }
  }

  /// Mark all phases as done offline and complete the session.
  Future<void> _markAllDone() async {
    final pp = context.read<PlanProvider>();
    final nav = Navigator.of(context);

    // Mark every phase as offline-completed
    await pp.markPhaseOffline(SessionPhase.sabaq);
    await pp.markPhaseOffline(SessionPhase.sabqi);
    await pp.markPhaseOffline(SessionPhase.manzil);

    // Complete the plan
    await pp.completePlan();

    if (!mounted) return;
    nav.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final planProvider = context.watch<PlanProvider>();
    final plan = planProvider.todayPlan;

    if (plan == null) {
      return const SizedBox.shrink();
    }

    final hasSabqi = plan.sabqiPages.isNotEmpty;
    final hasManzil = plan.manzilPages.isNotEmpty;
    final estMinutes = _activeMinutes(plan);

    return Container(
      decoration: BoxDecoration(
        color: theme.scaffoldBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // ── Drag Handle ──
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: theme.dividerColor,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 16),

            // ── Header ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppLocalizations.of(context)!.preSessionDoneOffline,
                          style: TextStyle(
                            fontFamily: GeistTypography.primaryFontFamily,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: theme.primaryText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppLocalizations.of(context)!.preSessionCheckPhases,
                          style: TextStyle(
                            fontFamily: GeistTypography.primaryFontFamily,
                            fontSize: 12,
                            color: theme.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  // Estimated time badge
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: theme.accentColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      '~${AppLocalizations.of(context)!.planMinDuration(estMinutes)}',
                      style: TextStyle(
                        fontFamily: GeistTypography.primaryFontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: theme.accentColor,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // ── Phase Rows ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Column(
                children: [
                  // Sabaq (always present)
                  _phaseRow(
                    theme,
                    icon: LucideIcons.bookOpen,
                    iconColor: SemanticColors.phaseSabaq.fg(theme.isDark),
                    title: AppLocalizations.of(context)!.planSabaqNew,
                    detail: AppLocalizations.of(context)!.planPageLines(
                      plan.sabaqPage,
                      plan.sabaqLineStart,
                      plan.sabaqLineEnd,
                    ),
                    minutes: plan.sabaqTargetMinutes,
                    isDone: _sabaqOffline,
                    onToggle: (val) => setState(() => _sabaqOffline = val),
                  ),

                  // Sabqi
                  if (hasSabqi) ...[
                    const SizedBox(height: 8),
                    _phaseRow(
                      theme,
                      icon: LucideIcons.repeat,
                      iconColor: SemanticColors.phaseSabqi.fg(theme.isDark),
                      title: AppLocalizations.of(context)!.planSabqiReview,
                      detail: AppLocalizations.of(
                        context,
                      )!.planPagesCount(plan.sabqiPages.length),
                      minutes: plan.sabqiTargetMinutes,
                      isDone: _sabqiOffline,
                      onToggle: (val) => setState(() => _sabqiOffline = val),
                    ),
                  ],

                  // Manzil
                  if (hasManzil) ...[
                    const SizedBox(height: 8),
                    _phaseRow(
                      theme,
                      icon: LucideIcons.library,
                      iconColor: SemanticColors.phaseManzil.fg(theme.isDark),
                      title: AppLocalizations.of(context)!.planManzilRevision,
                      detail: AppLocalizations.of(
                        context,
                      )!.planJuzPages(plan.manzilJuz, plan.manzilPages.length),
                      minutes: plan.manzilTargetMinutes,
                      isDone: _manzilOffline,
                      onToggle: (val) => setState(() => _manzilOffline = val),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 20),

            // ── Start Button ──
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: GestureDetector(
                onTap: _allDone ? _markAllDone : _startSession,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  decoration: BoxDecoration(
                    color: _allDone
                        ? theme.accentColor.withValues(alpha: 0.7)
                        : theme.accentColor,
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: theme.accentColor.withValues(alpha: 0.3),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _allDone ? LucideIcons.checkCircle : LucideIcons.play,
                        size: 18,
                        color: theme.scaffoldBackground,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _allDone
                            ? AppLocalizations.of(context)!.preSessionMarkDone
                            : AppLocalizations.of(context)!.planStartSession,
                        style: TextStyle(
                          fontFamily: GeistTypography.primaryFontFamily,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: theme.scaffoldBackground,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _phaseRow(
    ThemeProvider theme, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String detail,
    required int minutes,
    required bool isDone,
    required ValueChanged<bool> onToggle,
  }) {
    return GestureDetector(
      onTap: () => onToggle(!isDone),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isDone
              ? theme.scaffoldBackground.withValues(alpha: 0.5)
              : theme.scaffoldBackground,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDone
                ? theme.dividerColor.withValues(alpha: 0.4)
                : theme.dividerColor,
          ),
        ),
        child: Row(
          children: [
            // Phase icon
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: (isDone ? Colors.grey : iconColor).withValues(
                  alpha: 0.12,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(
                icon,
                size: 16,
                color: isDone ? Colors.grey : iconColor,
              ),
            ),
            const SizedBox(width: 12),

            // Text
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: isDone ? theme.mutedText : theme.primaryText,
                      decoration: isDone ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    '$detail · ~${AppLocalizations.of(context)!.planMinDuration(minutes)}',
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 11,
                      color: isDone
                          ? theme.mutedText.withValues(alpha: 0.6)
                          : theme.secondaryText,
                    ),
                  ),
                ],
              ),
            ),

            // Checkbox
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: isDone
                    ? theme.accentColor.withValues(alpha: 0.15)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: isDone ? theme.accentColor : theme.dividerColor,
                  width: isDone ? 2 : 1.5,
                ),
              ),
              child: isDone
                  ? Icon(LucideIcons.check, size: 14, color: theme.accentColor)
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
