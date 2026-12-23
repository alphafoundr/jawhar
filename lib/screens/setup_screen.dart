import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/locale_provider.dart';
import 'package:jawhar/providers/navigation_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/screens/app_shell.dart';
import 'package:jawhar/services/auth_service.dart';
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/first_open_flow.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/theme/geist_tokens.dart';
import 'package:jawhar/theme/geist_typography.dart';
import 'package:jawhar/widgets/geist_button.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/utils/rewaya_switch.dart';

/// Unified setup screen — Language + Rewaya + Theme in one screen.
///
/// Replaces the old multi-step onboarding PageView.
/// Theme defaults to system brightness, with light as fallback.
/// All changes preview in real-time.
class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen>
    with SingleTickerProviderStateMixin {
  // Selections
  late String _selectedLang;
  int _selectedRewaya = 1; // 1 = Hafs, 2 = Warsh
  bool _riwayaTouched = false;
  late AppTheme _selectedTheme;

  late final FirstOpenFlow _flow;

  // Sign-in state
  bool _isSigningIn = false;
  String? _signInError;

  // Entrance animation
  late final AnimationController _entranceController;
  late final Animation<double> _entranceOpacity;
  late final Animation<Offset> _entranceSlide;

  @override
  void initState() {
    super.initState();

    // Detect system language
    final systemLang = ui.PlatformDispatcher.instance.locale.languageCode;
    _selectedLang = systemLang == 'ar' ? 'ar' : 'en';

    _flow = _buildFlow(_selectedLang);

    // Detect system theme — fallback to light
    try {
      final brightness = ui.PlatformDispatcher.instance.platformBrightness;
      _selectedTheme = brightness == Brightness.dark
          ? AppTheme.dark
          : AppTheme.light;
    } catch (_) {
      _selectedTheme = AppTheme.light;
    }

    // Entrance animation
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _entranceOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _entranceController, curve: Curves.easeOut),
    );
    _entranceSlide =
        Tween<Offset>(begin: const Offset(0.0, 0.04), end: Offset.zero).animate(
          CurvedAnimation(parent: _entranceController, curve: Curves.easeOut),
        );
    _entranceController.forward();
  }

  @override
  void dispose() {
    _entranceController.dispose();
    _flow.dispose();
    super.dispose();
  }

  void _chooseRiwaya(int riwaya) => setState(() {
    _selectedRewaya = riwaya;
    _riwayaTouched = true;
  });

  void _setTheme(AppTheme theme) {
    HapticFeedback.lightImpact();
    setState(() => _selectedTheme = theme);
    // Live preview — update the actual theme
    context.read<ThemeProvider>().setTheme(theme);
  }

  FirstOpenFlow _buildFlow(String deviceLanguage) {
    final locale = context.read<LocaleProvider>();
    final reading = context.read<QuranReadingProvider>();
    final audio = context.read<AudioProvider>();
    // The pages and the reciter change together.
    void showRiwaya(int riwaya) => unawaited(
      applyRewaya(audio, reading, riwaya, isArabic: locale.isArabic),
    );
    final storage = context.read<LocalStorageService>();
    final db = context.read<HifzDatabaseService>();
    final profiles = context.read<HifzProfileProvider>();
    final auth = context.read<AuthService>();
    final sync = context.read<CloudSyncService>();

    return FirstOpenFlow(
      deviceLanguage: deviceLanguage,
      applyLanguage: (code) => locale.setLocale(Locale(code)),
      applyRiwaya: (riwaya) {
        showRiwaya(riwaya);
        // The provider does not store a value that equals its default.
        storage.saveRewaya(riwaya);
      },
      hasProfile: () async => (await db.getAllProfiles()).isNotEmpty,
      createProfile: (profile) async {
        await profiles.createProfile(profile);
        if (_flow.plan == null) {
          await storage.saveGeneratedStarter(starterFingerprint(profile));
        }
        final uid = auth.uid;
        if (uid != null) unawaited(sync.syncProfile(uid, profile));
      },
      waitForCloud: () async {
        final uid = auth.uid;
        if (uid == null) return false;
        await sync.performInitialSync(uid);
        // Also when the flow stopped waiting: Today then shows the profile.
        await profiles.refresh();
        final riwaya = storage.savedRewaya;
        if (riwaya != null) showRiwaya(riwaya);
        return sync.status == SyncStatus.synced;
      },
      markComplete: storage.setOnboardingComplete,
      starterName: (code) =>
          lookupAppLocalizations(Locale(code)).starterProfileName,
    );
  }

  Future<void> _completeSetup({bool signedIn = false}) async {
    if (_flow.isFinishing || _flow.step == FirstOpenStep.done) return;

    // Apply theme (may already be set from live preview)
    context.read<ThemeProvider>().setTheme(_selectedTheme);
    _flow.chooseLanguage(_selectedLang);
    if (_riwayaTouched) _flow.chooseRiwaya(_selectedRewaya);
    await _flow.finish(
      signedIn: signedIn,
      accountName: signedIn ? context.read<AuthService>().displayName : null,
    );
    if (!mounted) return;

    context.read<NavigationProvider>().setTab(0);
    unawaited(
      Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute(builder: (_) => const AppShell())),
    );
  }

  Future<void> _signIn({bool apple = false}) async {
    setState(() {
      _isSigningIn = true;
      _signInError = null;
    });

    try {
      // Google/Apple sign-in via Firebase Auth — the account that actually
      // backs cloud sync. (The former QF OAuth sign-in was deleted with the
      // QF user mirror — cloud-first migration Phase 7.)
      final auth = context.read<AuthService>();
      final success = apple
          ? await auth.signInWithApple()
          : await auth.signInWithGoogle();
      if (mounted) {
        if (success) {
          await _completeSetup(signedIn: true);
        } else {
          final l10n = AppLocalizations.of(context)!;
          setState(() {
            _isSigningIn = false;
            _signInError = auth.appleNotFinished
                ? l10n.appleSignInNotFinished
                : auth.error != null
                ? l10n.onboardingSignInError
                : l10n.onboardingSignInCancelled;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isSigningIn = false;
          _signInError = AppLocalizations.of(context)!.onboardingSignInError;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final bottomPadding = MediaQuery.of(context).padding.bottom;
    final l10n = AppLocalizations.of(context)!;

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      body: SafeArea(
        child: FadeTransition(
          opacity: _entranceOpacity,
          child: SlideTransition(
            position: _entranceSlide,
            child: Column(
              children: [
                // ── Scrollable content ──
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 40),

                        // ── Header ──
                        Center(
                          child: Image.asset(
                            'assets/images/diamond_logo.png',
                            width: 48,
                            height: 48,
                            filterQuality: FilterQuality.high,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Center(
                          child: Text(
                            l10n.appName,
                            style: TextStyle(
                              fontFamily: GeistTypography.primaryFontFamily,
                              fontSize: 28,
                              fontWeight: FontWeight.w700,
                              color: theme.primaryText,
                              letterSpacing: -1.2,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Center(
                          child: Text(
                            l10n.setupSubtitle,
                            style: TextStyle(
                              fontFamily: GeistTypography.primaryFontFamily,
                              fontSize: 15,
                              color: theme.secondaryText,
                            ),
                          ),
                        ),

                        const SizedBox(height: 36),

                        // ═══ Section: Language ═══
                        _SectionHeader(
                          icon: LucideIcons.globe,
                          label: l10n.profileLanguage,
                          theme: theme,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _ChoiceChip(
                                label: 'English',
                                isSelected: _selectedLang == 'en',
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  setState(() => _selectedLang = 'en');
                                },
                                theme: theme,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _ChoiceChip(
                                label: 'العربية',
                                isSelected: _selectedLang == 'ar',
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  setState(() => _selectedLang = 'ar');
                                },
                                theme: theme,
                              ),
                            ),
                          ],
                        ),

                        const SizedBox(height: 28),

                        // ═══ Section: Recitation ═══
                        _SectionHeader(
                          icon: LucideIcons.bookOpen,
                          label: l10n.reciterRecitation,
                          theme: theme,
                        ),
                        const SizedBox(height: 12),
                        _OptionCard(
                          label: l10n.reciterHafs,
                          subtitle: l10n.onboardingHafsSub,
                          isSelected: _selectedRewaya == 1,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _chooseRiwaya(1);
                          },
                          theme: theme,
                        ),
                        const SizedBox(height: 8),
                        _OptionCard(
                          label: l10n.reciterWarsh,
                          subtitle: l10n.onboardingWarshSub,
                          isSelected: _selectedRewaya == 2,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _chooseRiwaya(2);
                          },
                          theme: theme,
                        ),

                        const SizedBox(height: 28),

                        // ═══ Section: Appearance ═══
                        _SectionHeader(
                          icon: LucideIcons.palette,
                          label: l10n.profileAppearance,
                          theme: theme,
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: _ThemeCard(
                                icon: LucideIcons.sun,
                                label: l10n.profileThemeLight,
                                isSelected: _selectedTheme == AppTheme.light,
                                onTap: () => _setTheme(AppTheme.light),
                                theme: theme,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: _ThemeCard(
                                icon: LucideIcons.moon,
                                label: l10n.profileThemeDark,
                                isSelected: _selectedTheme == AppTheme.dark,
                                onTap: () => _setTheme(AppTheme.dark),
                                theme: theme,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Center(
                          child: Text(
                            l10n.setupMatchedSystem,
                            style: TextStyle(
                              fontFamily: GeistTypography.primaryFontFamily,
                              fontSize: 12,
                              color: theme.mutedText,
                            ),
                          ),
                        ),

                        const SizedBox(height: 32),
                      ],
                    ),
                  ),
                ),

                // ── Bottom actions (pinned) ──
                Container(
                  padding: EdgeInsets.fromLTRB(28, 12, 28, 16 + bottomPadding),
                  decoration: BoxDecoration(
                    color: theme.scaffoldBackground,
                    border: Border(
                      top: BorderSide(color: theme.dividerColor, width: 0.5),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Continue button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: GeistButton(
                          label: l10n.actionContinue,
                          type: GeistButtonType.primary,
                          size: GeistButtonSize.large,
                          onPressed: _completeSetup,
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Sign-in link
                      if (_isSigningIn)
                        SizedBox(
                          height: 32,
                          child: Center(
                            child: SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: theme.primaryText,
                              ),
                            ),
                          ),
                        )
                      else ...[
                        GestureDetector(
                          onTap: _signIn,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  LucideIcons.cloud,
                                  size: 14,
                                  color: theme.mutedText,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  l10n.onboardingSignIn,
                                  style: TextStyle(
                                    fontFamily:
                                        GeistTypography.primaryFontFamily,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: theme.mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (AuthService.supportsAppleSignIn)
                          GestureDetector(
                            onTap: () => _signIn(apple: true),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    Icons.apple,
                                    size: 15,
                                    color: theme.mutedText,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    l10n.signInWithApple,
                                    style: TextStyle(
                                      fontFamily:
                                          GeistTypography.primaryFontFamily,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: theme.mutedText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],

                      // Error
                      if (_signInError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            _signInError!,
                            style: TextStyle(
                              fontFamily: GeistTypography.primaryFontFamily,
                              fontSize: 12,
                              color: const Color(0xFFFF6369),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════
// Section Header
// ══════════════════════════════════════════════

class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final ThemeProvider theme;

  const _SectionHeader({
    required this.icon,
    required this.label,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: theme.mutedText),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontFamily: GeistTypography.primaryFontFamily,
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: theme.mutedText,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}

// ══════════════════════════════════════════════
// Choice Chip (Language)
// ══════════════════════════════════════════════

class _ChoiceChip extends StatelessWidget {
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final ThemeProvider theme;

  const _ChoiceChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 52,
        decoration: BoxDecoration(
          color: isSelected
              ? theme.primaryText.withValues(alpha: 0.08)
              : theme.surfaceColor,
          borderRadius: BorderRadius.circular(GeistTokens.radiusXl),
          border: Border.all(
            color: isSelected ? theme.primaryText : theme.dividerColor,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 16,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
              color: isSelected ? theme.primaryText : theme.secondaryText,
            ),
          ),
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════
// Option Card (Rewaya)
// ══════════════════════════════════════════════

class _OptionCard extends StatelessWidget {
  final String label;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;
  final ThemeProvider theme;

  const _OptionCard({
    required this.label,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isSelected
              ? theme.primaryText.withValues(alpha: 0.06)
              : theme.surfaceColor,
          borderRadius: BorderRadius.circular(GeistTokens.radiusXl),
          border: Border.all(
            color: isSelected ? theme.primaryText : theme.dividerColor,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: isSelected
                          ? theme.primaryText
                          : theme.secondaryText,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 12,
                      color: theme.mutedText,
                    ),
                  ),
                ],
              ),
            ),
            // Radio indicator
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? theme.primaryText : theme.dividerColor,
                  width: isSelected ? 6 : 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════
// Theme Card (Appearance)
// ══════════════════════════════════════════════

class _ThemeCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;
  final ThemeProvider theme;

  const _ThemeCard({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        height: 72,
        decoration: BoxDecoration(
          color: isSelected
              ? theme.primaryText.withValues(alpha: 0.08)
              : theme.surfaceColor,
          borderRadius: BorderRadius.circular(GeistTokens.radiusXl),
          border: Border.all(
            color: isSelected ? theme.primaryText : theme.dividerColor,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 22,
              color: isSelected ? theme.primaryText : theme.mutedText,
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontFamily: GeistTypography.primaryFontFamily,
                fontSize: 13,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                color: isSelected ? theme.primaryText : theme.secondaryText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
