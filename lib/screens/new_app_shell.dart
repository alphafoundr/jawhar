import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/providers/navigation_provider.dart';
import 'package:jawhar/screens/hifz/juz_progress_screen.dart';
import 'package:jawhar/screens/read_index_screen.dart';
import 'package:jawhar/screens/today_screen.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/jawhar_tab_bar.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The three tabs of the 2.0 design. `AppShell` shows it behind `kNewDesign`.
class NewAppShell extends StatelessWidget {
  const NewAppShell({super.key});

  static const int _progress = 2;

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<NavigationProvider>();
    final l10n = AppLocalizations.of(context)!;
    final colors = jawharColors(context);
    final isWide = MediaQuery.sizeOf(context).width > 768;
    final selected = nav.currentIndex.clamp(0, _progress);

    final bar = JawharTabBar(
      colors: colors,
      vertical: isWide,
      selected: selected,
      onSelected: nav.setTab,
      tabs: [
        (icon: LucideIcons.sun, label: l10n.tabToday),
        (icon: LucideIcons.bookOpen, label: l10n.tabMushaf),
        (icon: LucideIcons.barChart3, label: l10n.tabProgress),
      ],
    );
    final content = IndexedStack(
      index: selected,
      children: [
        const TodayScreen(),
        const ReadIndexScreen(),
        JuzProgressScreen(isTab: true, isVisible: selected == _progress),
      ],
    );
    return Scaffold(
      backgroundColor: colors.backgroundPage,
      body: isWide
          ? Row(
              children: [
                if (!nav.isInReadingView) bar,
                Expanded(child: content),
              ],
            )
          : content,
      bottomNavigationBar: isWide || nav.isInReadingView ? null : bar,
    );
  }
}
