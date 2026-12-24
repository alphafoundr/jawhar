import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/config/api_config.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/providers/analytics_provider.dart';
import 'package:jawhar/providers/flashcard_provider.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/services/break_recovery_service.dart';
import 'package:jawhar/theme/icon_resolver.dart';
import 'package:jawhar/theme/geist_typography.dart';
import 'package:jawhar/widgets/geist_button.dart';
import 'package:jawhar/widgets/dashboard/no_profile_dashboard.dart';
import 'package:jawhar/widgets/dashboard/profile_dashboard.dart';
import 'package:jawhar/widgets/dashboard/ayah_of_the_day_card.dart';
import 'package:jawhar/screens/hifz/assessment_screen.dart';
import 'package:jawhar/widgets/hifz/pre_session_sheet.dart';
import 'package:jawhar/screens/hifz/juz_progress_screen.dart';
import 'package:jawhar/screens/hifz/progress_detail_screen.dart';
import 'package:jawhar/widgets/sheets/profile_switcher_sheet.dart';
import 'package:jawhar/services/mushaf_text.dart';

/// Dashboard screen — the primary home of the app.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String? _ayahText;
  String? _ayahRef;
  bool _ayahLoading = true;
  String? _lastLoadedProfileId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAyahOfDay();
      _checkMissedDays();
    });
  }

  void _loadPlanIfNeeded() {
    final profile = context.read<HifzProfileProvider>();
    if (profile.hasActiveProfile) {
      context.read<PlanProvider>().loadOrGeneratePlan(profile.activeProfile!);
      context.read<AnalyticsProvider>().loadAnalytics(profile.activeProfile!);
      context.read<FlashcardProvider>().loadDueCards(profile.activeProfile!.id);
    }
  }

  Future<void> _checkMissedDays() async {
    final profile = context.read<HifzProfileProvider>();
    if (!profile.hasActiveProfile) return;

    final recoveryService = context.read<BreakRecoveryService>();
    final missedDays = await recoveryService.detectBreak(
      profile.activeProfile!,
    );

    if (missedDays > 0 && mounted) {
      final theme = context.read<ThemeProvider>();
      final recoveryMsg = recoveryService.getRecoveryMessage(missedDays);
      if (mounted) {
        showModalBottomSheet(
          context: context,
          constraints: const BoxConstraints(maxWidth: 680),
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _MissedDaySheet(
            missedDays: missedDays,
            theme: theme,
            recoveryMessage: recoveryMsg,
          ),
        );
      }
    }
  }

  void _loadAyahOfDay() {
    final reading = context.read<QuranReadingProvider>();
    final dayOfYear = DateTime.now()
        .difference(DateTime(DateTime.now().year, 1, 1))
        .inDays;
    final pageNum = (dayOfYear % 604) + 1;
    final verses = reading.getPageVerses(pageNum);

    if (verses.isNotEmpty) {
      final middleIndex = verses.length ~/ 2;
      final verse = verses[middleIndex];
      setState(() {
        _ayahText = MushafText.verseByKey(verse.verseKey);
        _ayahRef = verse.verseKey;
        _ayahLoading = false;
      });
    } else {
      setState(() => _ayahLoading = false);
    }
  }

  void _showProfileSwitcher() {
    ProfileSwitcherSheet.show(context);
  }

  void _navigateToAssessment() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const AssessmentScreen()),
    ).then((_) {
      if (context.mounted) _loadPlanIfNeeded();
    });
  }

  void _navigateToSession() {
    final planProvider = context.read<PlanProvider>();
    if (planProvider.todayPlan != null) {
      PreSessionSheet.show(context);
    } else if (planProvider.isRestDay) {
      // Force-generate a plan on rest day ("Start Anyway")
      final profile = context.read<HifzProfileProvider>().activeProfile;
      if (profile != null) {
        planProvider.loadOrGeneratePlan(profile, forceRegenerate: true).then((
          _,
        ) {
          if (mounted && planProvider.todayPlan != null) {
            PreSessionSheet.show(context);
          }
        });
      }
    }
  }

  void _navigateToProgressDetail() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => kNewDesign
            ? const JuzProgressScreen()
            : const ProgressDetailScreen(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: Consumer<HifzProfileProvider>(
            builder: (context, profileProvider, _) {
              if (profileProvider.isLoading) {
                // Also when another account took over: its plan is not loaded.
                _lastLoadedProfileId = null;
                return Container(color: theme.scaffoldBackground);
              }

              if (!profileProvider.hasActiveProfile) {
                _lastLoadedProfileId = null;
                return NoProfileDashboard(
                  onAvatarTap: _showProfileSwitcher,
                  onStartJourney: _navigateToAssessment,
                  ayahCard: _buildAyahCard(theme),
                );
              }

              final activeId = profileProvider.activeProfile!.id;
              if (_lastLoadedProfileId != activeId) {
                _lastLoadedProfileId = activeId;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) _loadPlanIfNeeded();
                });
              }

              return ProfileDashboard(
                onAvatarTap: _showProfileSwitcher,
                onStartSession: _navigateToSession,
                onProgressStripTap: _navigateToProgressDetail,
                profile: profileProvider.activeProfile!,
                ayahCard: _buildAyahCard(theme),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAyahCard(ThemeProvider theme) {
    if (_ayahLoading) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: theme.cardColor,
          borderRadius: BorderRadius.circular(theme.radiusLg),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Center(
          child: Text(
            AppLocalizations.of(context)!.homeLoading,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 13,
              color: theme.mutedText,
            ),
          ),
        ),
      );
    }

    if (_ayahText != null && _ayahRef != null) {
      return AyahOfDayCard(verseKey: _ayahRef!, arabicText: _ayahText!);
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.cardColor,
        borderRadius: BorderRadius.circular(theme.radiusLg),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Text(
        AppLocalizations.of(context)!.homeAyahSubtitle,
        style: TextStyle(
          fontFamily: GeistTypography.primaryFontFamily,
          fontSize: 13,
          color: theme.mutedText,
        ),
      ),
    );
  }
}

/// Missed-day bottom sheet with recovery message support.
class _MissedDaySheet extends StatelessWidget {
  final int missedDays;
  final ThemeProvider theme;
  final RecoveryMessage? recoveryMessage;

  const _MissedDaySheet({
    required this.missedDays,
    required this.theme,
    this.recoveryMessage,
  });

  @override
  Widget build(BuildContext context) {
    final msg = recoveryMessage;
    final iconKey = msg?.emoji ?? 'sunrise';
    final title = msg?.title ?? AppLocalizations.of(context)!.homeWelcomeBack;
    final message =
        msg?.message ??
        (missedDays <= 3
            ? 'It\'s been $missedDays days. Let\'s ease back in!'
            : 'It\'s been $missedDays days. Every return is a fresh start!');
    final encouragement = msg?.encouragement;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: theme.scaffoldBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: theme.dividerColor,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 24),
          Icon(
            IconResolver.resolve(iconKey),
            size: 48,
            color: theme.accentColor,
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: theme.primaryText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 14,
              color: theme.secondaryText,
            ),
          ),
          if (encouragement != null) ...[
            const SizedBox(height: 8),
            Text(
              encouragement,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: GeistTypography.primaryFontFamily,
                fontSize: 12,
                fontStyle: FontStyle.italic,
                color: theme.secondaryText.withValues(alpha: 0.7),
              ),
            ),
          ],
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: GeistButton(
              onPressed: () => Navigator.of(context).pop(),
              label: AppLocalizations.of(context)!.homeLetsGo,
              type: GeistButtonType.primary,
              size: GeistButtonSize.large,
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
