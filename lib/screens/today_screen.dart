import 'dart:async';

import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/models/werd_models.dart';
import 'package:jawhar/providers/daily_session_provider.dart';
import 'package:jawhar/providers/flashcard_provider.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/navigation_provider.dart';
import 'package:jawhar/providers/plan_provider.dart';
import 'package:jawhar/providers/quran_reading_provider.dart';
import 'package:jawhar/providers/werd_provider.dart';
import 'package:jawhar/screens/daily_session_screen.dart';
import 'package:jawhar/screens/hifz/assessment_screen.dart';
import 'package:jawhar/screens/profile_screen.dart';
import 'package:jawhar/screens/reading_screen.dart';
import 'package:jawhar/services/local_storage_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:jawhar/widgets/jawhar/jawhar_label.dart';
import 'package:jawhar/widgets/jawhar/pushed_tab.dart';
import 'package:jawhar/widgets/jawhar/today_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The first tab of the 2.0 design: the day's portion as a path of four steps.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key});

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

/// Everything the day is built from. A change to any of it builds it again.
typedef _Source = ({
  MemoryProfile? profile,
  DailyPlan? plan,
  bool isRestDay,
  WerdConfig? werd,
  int? lastReadPage,
  bool isWarsh,
});

class _TodayScreenState extends State<TodayScreen> with WidgetsBindingObserver {
  String? _plannedFor;
  _Source? _loaded;
  bool _failed = false;
  bool _isPlanning = false;
  int _load = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The day may have changed while the app was away.
    if (state == AppLifecycleState.resumed) unawaited(_loadDay());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profiles = context.watch<HifzProfileProvider>();
    final plans = context.watch<PlanProvider>();
    // Both change what the day shows, and _source reads them.
    context
      ..watch<WerdProvider>()
      ..watch<QuranReadingProvider>();
    if (profiles.isLoading) {
      // Also when another account took over: its plan is not loaded.
      _plannedFor = null;
      _loaded = null;
      return;
    }
    final profile = profiles.activeProfile;
    if (profile != null && _plannedFor != profile.id) {
      _plannedFor = profile.id;
      _loaded = null;
      _after(() => _loadPlan(profile));
      return;
    }
    if (_isPlanning || plans.isLoading || _source() == _loaded) return;
    _after(_loadDay);
  }

  /// Providers may not change while the tree builds.
  void _after(Future<void> Function() work) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(work());
      });

  _Source _source() {
    final profile = context.read<HifzProfileProvider>().activeProfile;
    final plans = context.read<PlanProvider>();
    // For a moment after a switch the plan is still the previous person's.
    final plan = plans.todayPlan?.profileId == profile?.id
        ? plans.todayPlan
        : null;
    return (
      profile: profile,
      plan: plan,
      isRestDay: profile != null && plan == null && plans.isRestDay,
      werd: context.read<WerdProvider>().config,
      lastReadPage: context.read<LocalStorageService>().getLastRead()?.page,
      isWarsh: MushafText.isWarsh,
    );
  }

  Future<void> _loadPlan(MemoryProfile profile) async {
    final plans = context.read<PlanProvider>();
    final cards = context.read<FlashcardProvider>();
    _isPlanning = true;
    try {
      await plans.loadOrGeneratePlan(profile);
      // Fills the card store, which the review step takes its cards from.
      if (mounted) await cards.loadDueCards(profile.id);
    } finally {
      _isPlanning = false;
    }
    if (mounted) await _loadDay();
  }

  Future<void> _loadDay() async {
    final profiles = context.read<HifzProfileProvider>();
    if (profiles.isLoading || context.read<PlanProvider>().isLoading) return;
    final load = ++_load;
    final day = context.read<DailySessionProvider>();
    final source = _source();
    _loaded = source;
    var failed = false;
    try {
      await day.load(
        TodayInputs(
          profileId: source.profile?.id,
          profile: source.profile,
          plan: source.plan,
          isRestDay: source.isRestDay,
          werd: source.werd,
          lastReadPage: source.lastReadPage,
        ),
      );
    } catch (e) {
      AppLogger.warn('Today', 'Loading the day failed: $e');
      failed = true;
    }
    if (!mounted || load != _load) return;
    setState(() => _failed = failed);
    // The plan is from yesterday. Its profile gets today's.
    final profile = source.profile;
    if (!failed && day.needsNewPlan && profile != null) {
      await _loadPlan(profile);
    }
  }

  void _retry() {
    setState(() => _failed = false);
    final profile = context.read<HifzProfileProvider>().activeProfile;
    unawaited(profile == null ? _loadDay() : _loadPlan(profile));
  }

  Future<void> _setUp() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const AssessmentScreen()));
    if (!mounted) return;
    final profile = context.read<HifzProfileProvider>().activeProfile;
    if (profile != null) await _loadPlan(profile);
  }

  Future<void> _begin() async {
    final page = await DailySessionScreen.open(context);
    if (!mounted) return;
    page == null ? await _loadDay() : await _read(page);
  }

  Future<void> _startOnRestDay() async {
    final profile = context.read<HifzProfileProvider>().activeProfile;
    if (profile == null) return;
    final plans = context.read<PlanProvider>();
    await plans.loadOrGeneratePlan(profile, forceRegenerate: true);
    if (!mounted) return;
    await _loadDay();
    if (mounted && plans.todayPlan != null) await _begin();
  }

  Future<void> _read(int page) async {
    final nav = context.read<NavigationProvider>()..enterReadingView();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ReadingScreen(initialPage: page)),
    );
    nav.exitReadingView();
    if (mounted) await _loadDay();
  }

  @override
  Widget build(BuildContext context) {
    final day = context.watch<DailySessionProvider>();
    final profiles = context.watch<HifzProfileProvider>();
    final plans = context.watch<PlanProvider>();
    final hasProfile = profiles.hasActiveProfile;
    // The day is unknown until its plan is.
    final isLoading =
        profiles.isLoading ||
        (hasProfile && plans.todayPlan == null && plans.isLoading) ||
        (hasProfile && day.path == null && !plans.isRestDay && !plans.hasError);
    final page = _readingPage(day);
    return TodayView(
      colors: jawharColors(context),
      date: DateTime.now(),
      today: isLoading ? null : day.today,
      path: day.path,
      tomorrow: day.tomorrow,
      failed: _failed || (hasProfile && plans.hasError && day.path == null),
      isDeviceOnly: profiles.activeProfileIsDeviceOnly,
      reading: page == null
          ? null
          : (
              page: page,
              surah: VerseRefFormatter.parse(
                MushafText.keysOnPage(page).first,
              ).$1,
            ),
      onProfile: () => PushedTab.open(context, const ProfileScreen()),
      onBegin: _begin,
      onSetUp: _setUp,
      onStartOnRestDay: _startOnRestDay,
      onRead: () => _read(page ?? 1),
      onRetry: _retry,
    );
  }

  /// A daily portion the person set goes on where it stopped. Without one,
  /// reading goes on at the page that was open last.
  int? _readingPage(DailySessionProvider day) {
    final werd = day.today?.werd;
    return werd != null && !werd.isSuggestion
        ? werd.nextPage
        : context.read<LocalStorageService>().getLastRead()?.page;
  }
}
