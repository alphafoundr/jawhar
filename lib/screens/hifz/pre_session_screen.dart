import 'package:jawhar/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/screens/hifz/session_screen.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/providers/session_provider.dart';
import 'package:jawhar/theme/geist_typography.dart';
import 'package:jawhar/widgets/geist_button.dart';

/// Pre-session screen — plan review, offline checkboxes, estimated time.
/// Entry point between dashboard and active session.
/// 📄 Reference: session-design.md § Pre-Session
class PreSessionScreen extends StatefulWidget {
  const PreSessionScreen({super.key});

  @override
  State<PreSessionScreen> createState() => _PreSessionScreenState();
}

class _PreSessionScreenState extends State<PreSessionScreen> {
  bool _sabaqOffline = false;
  bool _sabqiOffline = false;
  bool _manzilOffline = false;

  @override
  void initState() {
    super.initState();
    final plan = context.read<PlanProvider>().todayPlan;
    if (plan != null) {
      // Derived: empty phases start checked-off (they render as
      // _emptyPhaseCard), replacing the retired generation-time
      // *DoneOffline auto-skip.
      _sabaqOffline = plan.isSabaqDone;
      _sabqiOffline = plan.isSabqiDone;
      _manzilOffline = plan.isManzilDone;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final storage = context.read<LocalStorageService>();
      final session = context.read<SessionProvider>();
      session.setGuidedMode(storage.savedSessionGuidedMode);
    });
  }

  int get _activePhasesCount =>
      (_sabaqOffline ? 0 : 1) +
      (_sabqiOffline ? 0 : 1) +
      (_manzilOffline ? 0 : 1);

  bool get _allDone => _sabaqOffline && _sabqiOffline && _manzilOffline;

  /// Generate a motivational message based on streak and time of day.
  String _getMotivationalMessage(int streak) {
    final hour = DateTime.now().hour;
    if (streak >= 7) {
      return '$streak-day streak! You\'re building an incredible habit.';
    } else if (streak >= 3) {
      return '$streak days in a row — keep the momentum going!';
    } else if (hour < 12) {
      return 'Starting your morning with Quran — what a blessing!';
    } else if (hour < 17) {
      return 'Taking time to memorize — every ayah counts!';
    } else {
      return 'Evening session — a beautiful way to end the day.';
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final planProvider = context.watch<PlanProvider>();
    final plan = planProvider.todayPlan;
    final profileProvider = context.read<HifzProfileProvider>();

    if (plan == null) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackground,
        body: Center(
          child: Text(
            AppLocalizations.of(context)!.hifzNoPlanAvailable,
            style: TextStyle(color: theme.secondaryText),
          ),
        ),
      );
    }

    // Calculate estimated minutes for active phases only
    int estMinutes = 0;
    if (!_sabaqOffline) estMinutes += plan.sabaqTargetMinutes;
    if (!_sabqiOffline) estMinutes += plan.sabqiTargetMinutes;
    if (!_manzilOffline) estMinutes += plan.manzilTargetMinutes;

    final today = DateTime.now();
    final dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final monthNames = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final dateStr =
        '${dayNames[today.weekday - 1]}, ${monthNames[today.month - 1]} ${today.day}';

    // Get streak for motivational message
    final streak = profileProvider.streak.totalActiveDays;

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top bar
              Row(
                children: [
                  GestureDetector(
                    onTap: () => Navigator.of(context).pop(),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: theme.cardColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: theme.dividerColor),
                      ),
                      child: Icon(
                        LucideIcons.arrowLeft,
                        size: 18,
                        color: theme.primaryText,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          planProvider.todaySessionCount > 0
                              ? 'Extra Session #${planProvider.todaySessionCount + 1}'
                              : 'Today\'s Plan',
                          style: TextStyle(
                            fontFamily: GeistTypography.primaryFontFamily,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: theme.primaryText,
                          ),
                        ),
                        Text(
                          dateStr,
                          style: TextStyle(
                            fontFamily: GeistTypography.primaryFontFamily,
                            fontSize: 12,
                            color: theme.mutedText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // ── AI Reasoning / Motivational Banner ──
              if (plan.isAiGenerated &&
                  plan.aiReasoning != null &&
                  plan.aiReasoning!.isNotEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: theme.accentColor.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: theme.accentColor.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        LucideIcons.sparkles,
                        size: 16,
                        color: theme.accentColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'AI-optimized plan',
                              style: TextStyle(
                                fontFamily: GeistTypography.primaryFontFamily,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: theme.accentColor,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              plan.aiReasoning!,
                              style: TextStyle(
                                fontFamily: GeistTypography.primaryFontFamily,
                                fontSize: 12,
                                color: theme.secondaryText,
                                height: 1.4,
                              ),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              else
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Text(
                    _getMotivationalMessage(streak),
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 13,
                      color: theme.secondaryText,
                    ),
                  ),
                ),

              // ── Phase Cards ──
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Sabaq
                      _phaseCard(
                        theme,
                        icon: LucideIcons.bookOpen,
                        title: 'Sabaq · New Memorization',
                        detail: plan.sabaqStartVerse != null
                            ? 'Page ${plan.sabaqPage} · from verse ${plan.sabaqStartVerse}'
                            : 'Page ${plan.sabaqPage} · Lines ${plan.sabaqLineStart}–${plan.sabaqLineEnd}',
                        timeDetail:
                            '~${plan.sabaqTargetMinutes} min · ${plan.sabaqRepetitionTarget} reps target',
                        isDone: _sabaqOffline,
                        isEmpty: false,
                        onToggle: (val) => setState(() => _sabaqOffline = val),
                      ),
                      const SizedBox(height: 12),

                      // Sabqi
                      if (plan.sabqiPages.isNotEmpty)
                        _phaseCard(
                          theme,
                          icon: LucideIcons.repeat,
                          title: 'Sabqi · Recent Review',
                          detail:
                              '${plan.sabqiPages.length} pages (${plan.sabqiPages.join(", ")})',
                          timeDetail: '~${plan.sabqiTargetMinutes} min',
                          isDone: _sabqiOffline,
                          isEmpty: false,
                          onToggle: (val) =>
                              setState(() => _sabqiOffline = val),
                        )
                      else
                        _emptyPhaseCard(
                          theme,
                          LucideIcons.repeat,
                          'Sabqi · Recent Review',
                          'No pages to review yet',
                        ),
                      const SizedBox(height: 12),

                      // Manzil
                      if (plan.manzilPages.isNotEmpty)
                        _phaseCard(
                          theme,
                          icon: LucideIcons.library,
                          title: 'Manzil · Long-term Review',
                          detail:
                              'Juz ${plan.manzilJuz} · ${plan.manzilPages.length} pages',
                          timeDetail: '~${plan.manzilTargetMinutes} min',
                          isDone: _manzilOffline,
                          isEmpty: false,
                          onToggle: (val) =>
                              setState(() => _manzilOffline = val),
                        )
                      else
                        _emptyPhaseCard(
                          theme,
                          LucideIcons.library,
                          'Manzil · Long-term Review',
                          'Not yet started',
                        ),
                      const SizedBox(height: 20),

                      // ── Offline Section ──
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: theme.cardColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: theme.dividerColor),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Already done offline?',
                              style: TextStyle(
                                fontFamily: GeistTypography.primaryFontFamily,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: theme.secondaryText,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Mark any phases you\'ve already completed with your physical Quran today.',
                              style: TextStyle(
                                fontFamily: GeistTypography.primaryFontFamily,
                                fontSize: 12,
                                color: theme.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // ── Bottom ──
              const SizedBox(height: 12),

              // Estimated time
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: theme.cardColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: theme.dividerColor),
                  ),
                  child: Text(
                    _allDone
                        ? 'All phases done for today!'
                        : 'Estimated: ~$estMinutes min · $_activePhasesCount phase${_activePhasesCount == 1 ? '' : 's'}',
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: theme.secondaryText,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Start Session
              SizedBox(
                width: double.infinity,
                child: GeistButton(
                  onPressed: _allDone
                      ? null
                      : () async {
                          // Apply offline markings to the plan
                          final pp = context.read<PlanProvider>();
                          final nav = Navigator.of(context);
                          if (_sabaqOffline) {
                            await pp.markPhaseOffline(SessionPhase.sabaq);
                          }
                          if (_sabqiOffline) {
                            await pp.markPhaseOffline(SessionPhase.sabqi);
                          }
                          if (_manzilOffline) {
                            await pp.markPhaseOffline(SessionPhase.manzil);
                          }

                          if (mounted) {
                            final updatedPlan = pp.todayPlan;
                            if (updatedPlan != null) {
                              nav.pushReplacement(
                                MaterialPageRoute(
                                  builder: (_) =>
                                      SessionScreen(plan: updatedPlan),
                                ),
                              );
                            }
                          }
                        },
                  label: _allDone ? 'All Done for Today' : 'Start Session',
                  prefix: Icon(
                    _allDone ? LucideIcons.check : LucideIcons.play,
                    size: 18,
                    color: Colors.white,
                  ),
                  type: GeistButtonType.primary,
                  size: GeistButtonSize.large,
                  isDisabled: _allDone,
                ),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phaseCard(
    ThemeProvider theme, {
    required IconData icon,
    required String title,
    required String detail,
    required String timeDetail,
    required bool isDone,
    required bool isEmpty,
    required ValueChanged<bool> onToggle,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDone
            ? theme.cardColor.withValues(alpha: 0.5)
            : theme.cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDone
              ? theme.dividerColor.withValues(alpha: 0.5)
              : theme.dividerColor,
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 24, color: isDone ? Colors.grey : theme.accentColor),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: GeistTypography.primaryFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: isDone ? theme.mutedText : theme.primaryText,
                    decoration: isDone ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  style: TextStyle(
                    fontFamily: GeistTypography.primaryFontFamily,
                    fontSize: 12,
                    color: isDone
                        ? theme.mutedText.withValues(alpha: 0.6)
                        : theme.secondaryText,
                  ),
                ),
                Text(
                  timeDetail,
                  style: TextStyle(
                    fontFamily: GeistTypography.primaryFontFamily,
                    fontSize: 11,
                    color: theme.mutedText,
                  ),
                ),
              ],
            ),
          ),
          // Offline toggle
          GestureDetector(
            onTap: () => onToggle(!isDone),
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: isDone
                    ? theme.accentColor.withValues(alpha: 0.15)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: isDone ? theme.accentColor : theme.dividerColor,
                  width: isDone ? 2 : 1.5,
                ),
              ),
              child: isDone
                  ? Icon(LucideIcons.check, size: 16, color: theme.accentColor)
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyPhaseCard(
    ThemeProvider theme,
    IconData icon,
    String title,
    String detail,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.cardColor.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 24, color: theme.mutedText),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontFamily: GeistTypography.primaryFontFamily,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.mutedText,
                  ),
                ),
                Text(
                  detail,
                  style: TextStyle(
                    fontFamily: GeistTypography.primaryFontFamily,
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: theme.mutedText.withValues(alpha: 0.7),
                  ),
                ),
              ],
            ),
          ),
          Icon(LucideIcons.minus, size: 16, color: theme.mutedText),
        ],
      ),
    );
  }
}
