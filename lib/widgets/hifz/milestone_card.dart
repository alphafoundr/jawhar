import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/providers/social_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/services/sharing_service.dart';
import 'package:jawhar/theme/semantic_colors.dart';
import 'package:jawhar/theme/geist_typography.dart';

/// Widget for shareable milestone completion cards.
/// Displays juz completion, khatm completion, or streak milestones
/// with a beautiful design and a share button.
class MilestoneCard extends StatelessWidget {
  final MilestoneType type;
  final String profileName;
  final int? juzNumber;
  final int? streakDays;
  final int? pagesMemorized;

  const MilestoneCard({
    super.key,
    required this.type,
    required this.profileName,
    this.juzNumber,
    this.streakDays,
    this.pagesMemorized,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final social = context.read<SocialProvider>();

    final config = _getConfig(theme);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: config.gradientColors,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: config.gradientColors.first.withValues(alpha: 0.3),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          // ── Icon ──
          Icon(config.icon, size: 40, color: Colors.white),
          const SizedBox(height: 14),

          // ── Title ──
          Text(
            config.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 6),

          // ── Subtitle ──
          Text(
            config.subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: 20),

          // ── Share Button ──
          GestureDetector(
            onTap: () => _share(social),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.share2,
                    size: 14,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Share',
                    style: TextStyle(
                      fontFamily: GeistTypography.primaryFontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 12),

          // ── Branding ──
          Text(
            'Jawhar',
            style: TextStyle(
              fontFamily: GeistTypography.primaryFontFamily,
              fontSize: 10,
              fontWeight: FontWeight.w500,
              color: Colors.white.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  void _share(SocialProvider social) {
    switch (type) {
      case MilestoneType.juzComplete:
        social.shareJuzMilestone(
          profileName: profileName,
          juzNumber: juzNumber ?? 30,
        );
      case MilestoneType.khatmComplete:
        social.shareKhatmMilestone(profileName: profileName);
      case MilestoneType.streakMilestone:
        social.shareStreakMilestone(
          profileName: profileName,
          streakDays: streakDays ?? 0,
        );
    }
  }

  _MilestoneConfig _getConfig(ThemeProvider theme) {
    switch (type) {
      case MilestoneType.juzComplete:
        return _MilestoneConfig(
          icon: LucideIcons.partyPopper,
          title: 'Juz $juzNumber Complete!',
          subtitle:
              'Alhamdulillah — $profileName has completed Juz $juzNumber of the Quran.',
          gradientColors: SemanticColors.milestoneJuz,
        );
      case MilestoneType.khatmComplete:
        return _MilestoneConfig(
          icon: LucideIcons.trophy,
          title: 'Quran Complete!',
          subtitle:
              'MashaAllah — $profileName has memorized the entire Quran! May Allah accept it.',
          gradientColors: SemanticColors.milestoneKhatm,
        );
      case MilestoneType.streakMilestone:
        return _MilestoneConfig(
          icon: LucideIcons.flame,
          title: '$streakDays-Day Streak!',
          subtitle:
              '$profileName has been consistent for $streakDays days. Consistency is key!',
          gradientColors: SemanticColors.milestoneStreak,
        );
    }
  }
}

class _MilestoneConfig {
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> gradientColors;

  const _MilestoneConfig({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.gradientColors,
  });
}
