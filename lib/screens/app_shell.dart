import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/config/api_config.dart';
import 'package:jawhar/config/distribution_config.dart';
import 'package:jawhar/providers/navigation_provider.dart';
import 'package:jawhar/providers/notification_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/providers/update_provider.dart';
import 'package:jawhar/screens/home_screen.dart';
import 'package:jawhar/screens/new_app_shell.dart';
import 'package:jawhar/screens/practice_screen.dart';
import 'package:jawhar/screens/read_index_screen.dart';
import 'package:jawhar/screens/profile_screen.dart';
import 'package:jawhar/screens/understand_screen.dart';
import 'package:jawhar/widgets/bottom_nav_bar.dart';
import 'package:jawhar/widgets/web_app_sidebar.dart';
import 'package:jawhar/widgets/update_dialog.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  bool? _lastIsInReadingView;
  bool? _lastIsDark;

  @override
  void initState() {
    super.initState();
    // Check for updates after the first frame renders
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkForUpdate();
      _ensureNotifications();
    });
  }

  Future<void> _checkForUpdate() async {
    if (!mounted) return;
    // Store builds (Google Play / App Store) must not self-update; only
    // sideloaded builds compiled with ENABLE_SELF_UPDATE=true check GitHub.
    if (!kSelfUpdateEnabled) return;
    if (Theme.of(context).platform == TargetPlatform.iOS) return;
    final updateProvider = context.read<UpdateProvider>();
    final hasUpdate = await updateProvider.checkForUpdate();
    if (hasUpdate && mounted) {
      UpdateDialog.show(context);
    }
  }

  void _ensureNotifications() {
    if (!mounted) return;
    final plan = context.read<PlanProvider>();
    final notif = context.read<NotificationProvider>();
    notif.ensureScheduled(sessionCompletedToday: plan.isPlanCompleted);
  }

  void _syncSystemBars(NavigationProvider nav, ThemeProvider theme) {
    final shouldSync =
        !nav.isInReadingView &&
        (_lastIsInReadingView != nav.isInReadingView ||
            _lastIsDark != theme.isDark);

    _lastIsInReadingView = nav.isInReadingView;
    _lastIsDark = theme.isDark;

    if (!shouldSync) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      SystemChrome.setSystemUIOverlayStyle(theme.systemOverlayStyle);
    });
  }

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<NavigationProvider>();
    final theme = context.watch<ThemeProvider>();
    _syncSystemBars(nav, theme);
    if (kNewDesign) return const NewAppShell();

    final double screenWidth = MediaQuery.of(context).size.width;
    final bool isWide = screenWidth > 768;

    final Widget contentStack = IndexedStack(
      index: nav.currentIndex,
      children: const [
        HomeScreen(),
        ReadIndexScreen(),
        UnderstandScreen(),
        PracticeScreen(),
        ProfileScreen(),
      ],
    );

    if (isWide) {
      return Scaffold(
        backgroundColor: theme.scaffoldBackground,
        body: Row(
          children: [
            if (!nav.isInReadingView) const WebAppSidebar(),
            Expanded(child: contentStack),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackground,
      body: contentStack,
      bottomNavigationBar: nav.isInReadingView ? null : const AppBottomNavBar(),
    );
  }
}
