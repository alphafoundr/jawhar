import 'dart:async';

import 'package:hifz_core/hifz_core.dart'
    show
        Flashcard,
        JuzProgress,
        JuzStrengthDerivation,
        PastReview,
        PlanIdentity;
import 'package:jawhar/models/hifz_models.dart';
import 'package:jawhar/providers/hifz_profile_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/screens/hifz/session_screen.dart';
import 'package:jawhar/screens/hifz/share_progress_screen.dart';
import 'package:jawhar/services/hifz_database_service.dart';
import 'package:jawhar/services/mushaf_text.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/utils/app_logger.dart';
import 'package:jawhar/widgets/hifz/juz_progress_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Progress in the 2.0 design: what is due now, and the 30 juz in a grid.
/// Everything comes from the database on the device.
class JuzProgressScreen extends StatefulWidget {
  /// A tab has no back arrow.
  final bool isTab;

  /// Whether the tab is on screen. It loads again each time it opens, because
  /// a session may have changed the pages.
  final bool isVisible;

  const JuzProgressScreen({
    super.key,
    this.isTab = false,
    this.isVisible = true,
  });

  @override
  State<JuzProgressScreen> createState() => _JuzProgressScreenState();
}

class _JuzProgressScreenState extends State<JuzProgressScreen> {
  List<JuzProgress>? _juz;
  String? _profileId;
  bool _failed = false;
  bool _requested = false;
  int _load = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profiles = context.watch<HifzProfileProvider>();
    final id = profiles.activeProfile?.id;
    if (id == null && profiles.isLoading) return;
    if (_requested && id == _profileId) return;
    _requested = true;
    _profileId = id;
    _juz = null;
    unawaited(_loadProgress());
  }

  @override
  void didUpdateWidget(JuzProgressScreen old) {
    super.didUpdateWidget(old);
    if (widget.isVisible && !old.isVisible && _requested) {
      unawaited(_loadProgress());
    }
  }

  Future<void> _loadProgress() async {
    final load = ++_load;
    final db = context.read<HifzDatabaseService>();
    final profileId = _profileId;
    List<JuzProgress>? juz;
    try {
      final (progress, sessions, cards) = profileId == null
          ? (<int, PageProgress>{}, <SessionRecord>[], <Flashcard>[])
          : await (
              db.getAllPageProgress(profileId),
              // -1 is SQLite's "no limit". A page may have had its last review
              // hundreds of sessions ago.
              db.getSessionHistory(profileId, limit: -1),
              db.getAllFlashcards(profileId),
            ).wait;
      final now = DateTime.now();
      juz = JuzStrengthDerivation.derive(
        progress: progress,
        reviews: [
          for (final session in sessions) ...PastReview.fromSession(session),
          for (final card in cards)
            ?PastReview.fromFailedCard(card, pageOfVerse: MushafText.pageOfKey),
        ],
        nowUtc: now.toUtc(),
        tzOffsetMinutes: now.timeZoneOffset.inMinutes,
      );
    } catch (e) {
      AppLogger.warn('Progress', 'Loading the juz grid failed: $e');
    }
    if (!mounted || load != _load) return;
    setState(() {
      _failed = juz == null;
      _juz = juz ?? _juz;
    });
  }

  void _retry() {
    setState(() => _failed = false);
    unawaited(_loadProgress());
  }

  Future<void> _review(JuzProgress juz) async {
    final profileId = _profileId;
    if (profileId == null) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final pages = [...juz.slippingPages, ...juz.duePages]..sort();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SessionScreen(
          reviewOnly: true,
          plan: DailyPlan(
            id: PlanIdentity.idFor(
              profileId,
              today.toIso8601String().substring(0, 10),
            ),
            profileId: profileId,
            date: today,
            // Required by the type. A review-only session never records it.
            sabaqPage: pages.first,
            sabaqTargetMinutes: 0,
            sabqiTargetMinutes: 0,
            sabaqDoneOffline: true,
            manzilJuz: juz.juz,
            manzilPages: pages,
            manzilTargetMinutes: (pages.length * 2).clamp(5, 60),
          ),
        ),
      ),
    );
    if (mounted) await _loadProgress();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.watch<ThemeProvider>().isDark
        ? JawharColors.dark
        : JawharColors.light;
    return JuzProgressView(
      colors: colors,
      juz: _juz,
      failed: _failed && _juz == null,
      onBack: widget.isTab ? null : () => Navigator.of(context).maybePop(),
      onRetry: _retry,
      onReview: _review,
      onShare: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const ShareProgressScreen()),
      ),
    );
  }
}
