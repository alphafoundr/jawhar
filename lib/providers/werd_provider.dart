import 'package:material_ui/material_ui.dart';
import 'package:jawhar/models/werd_models.dart';
import 'package:jawhar/services/local_storage_service.dart';

/// Manages the daily recitation (werd) state and persistence.
/// Per-device counter only — the QF user-sync mirror was deleted in the
/// cloud-first migration Phase 7 (nobody used it; R10 resolved).
class WerdProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  WerdConfig? _config;

  /// Fires when a sync changed the stored werd.
  final Listenable? _storageChanged;

  WerdProvider(this._storage, {Listenable? storageChanged})
    : _storageChanged = storageChanged {
    _load();
    _storageChanged?.addListener(reload);
  }

  @override
  void dispose() {
    _storageChanged?.removeListener(reload);
    super.dispose();
  }

  /// Current werd configuration, or null if not set.
  WerdConfig? get config => _config;

  /// Whether the user has a werd configured.
  bool get hasWerd => _config != null && _config!.isEnabled;

  /// Reads the werd again, after a sync or an erase changed it.
  void reload() {
    _load();
    notifyListeners();
  }

  /// Load from storage and auto-reset if the day has changed.
  void _load() {
    _config = _storage.getWerdConfig();
    if (_config != null) {
      _autoResetIfNewDay();
    }
  }

  /// If the last reset was on a previous day, reset today's progress.
  void _autoResetIfNewDay() {
    if (_config == null) return;
    final now = DateTime.now();
    final last = _config!.lastResetDate;
    if (now.year != last.year ||
        now.month != last.month ||
        now.day != last.day) {
      _config = _config!.copyWith(pagesReadToday: 0, lastResetDate: now);
      _storage.saveWerdConfig(_config!);
    }
  }

  /// Save a new or updated werd configuration.
  void updateWerd(WerdConfig newConfig) {
    _config = newConfig;
    _storage.saveWerdConfig(newConfig);
    notifyListeners();
  }

  /// Increment today's pages-read counter.
  void incrementProgress([int pages = 1]) {
    if (_config == null) return;
    _config = _config!.copyWith(
      pagesReadToday: _config!.pagesReadToday + pages,
    );
    _storage.saveWerdConfig(_config!);
    notifyListeners();
  }

  /// Disable the werd without deleting it (can be re-enabled).
  void disableWerd() {
    if (_config == null) return;
    _config = _config!.copyWith(isEnabled: false);
    _storage.saveWerdConfig(_config!);
    notifyListeners();
  }

  /// Re-enable the werd.
  void enableWerd() {
    if (_config == null) return;
    _config = _config!.copyWith(isEnabled: true);
    _storage.saveWerdConfig(_config!);
    notifyListeners();
  }

  /// Remove the werd entirely.
  void resetWerd() {
    _config = null;
    _storage.clearWerdConfig();
    notifyListeners();
  }
}
