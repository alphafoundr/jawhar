import 'dart:async';

import 'package:hifz_core/hifz_core.dart' show Flashcard, FlashcardReview;
import 'package:jawhar/services/cloud_sync_service.dart';
import 'package:jawhar/services/daily_session_store.dart';
import 'package:jawhar/services/write_path_store.dart';

/// Copies finished work to Firestore for people still on the `legacy` write
/// path, as the older session screen does. Never waited for. Goes away with
/// the legacy path.
class LegacySessionMirror {
  final CloudSyncService _sync;
  final WritePathStore _writePath;

  LegacySessionMirror(this._sync, this._writePath);

  void session(String? uid, RecordedSession done) {
    if (uid == null || _writePath.isFactsUser(uid)) return;
    unawaited(_sync.syncSession(uid, done.record));
    unawaited(_sync.syncStreak(uid, done.record.profileId, done.streak));
    for (final page in done.pages) {
      unawaited(_sync.syncProgress(uid, page));
    }
  }

  void review(String? uid, Flashcard card, FlashcardReview review) {
    if (uid == null || _writePath.isFactsUser(uid)) return;
    unawaited(_sync.syncFlashcard(uid, card));
    unawaited(_sync.syncFlashcardReview(uid, card.profileId, review));
  }
}
