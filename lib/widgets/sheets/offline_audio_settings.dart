import 'dart:async';

import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/services/offline/offline_audio_service.dart';
import 'package:jawhar/services/offline/offline_content_coordinator.dart';
import 'package:jawhar/utils/verse_ref_formatter.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// The rows that the 2.0 reading screen adds to the audio settings: the
/// position in the recitation, mobile data, and the downloaded audio.
class OfflineAudioSettings extends StatefulWidget {
  const OfflineAudioSettings({super.key});

  @override
  State<OfflineAudioSettings> createState() => _OfflineAudioSettingsState();
}

class _OfflineAudioSettingsState extends State<OfflineAudioSettings> {
  bool _mobileData = false;
  double? _dragged;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final audio = context.read<OfflineAudioService>();
    await audio.load();
    final allowed = await audio.mobileDataAllowed;
    if (mounted) setState(() => _mobileData = allowed);
  }

  Future<void> _allowMobileData(bool allowed) async {
    setState(() => _mobileData = allowed);
    await context.read<OfflineContentCoordinator>().allowMobileData(allowed);
  }

  Future<void> _clear() async {
    final l10n = AppLocalizations.of(context)!;
    final theme = context.read<ThemeProvider>();
    final audio = context.read<OfflineAudioService>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: theme.cardColor,
        title: Text(
          l10n.audioDownloadedClearTitle,
          style: TextStyle(fontSize: 18, color: theme.primaryText),
        ),
        content: Text(
          l10n.audioDownloadedClearDesc,
          style: TextStyle(fontSize: 14, color: theme.secondaryText),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(
              MaterialLocalizations.of(dialog).cancelButtonLabel,
              style: TextStyle(color: theme.secondaryText),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(
              l10n.audioDownloadedClear,
              style: TextStyle(color: theme.accentColor),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) await audio.clear();
  }

  static String _time(Duration time) {
    String two(int n) => n.toString().padLeft(2, '0');
    final minutes = two(time.inMinutes.remainder(60));
    final seconds = two(time.inSeconds.remainder(60));
    return time.inHours > 0
        ? '${time.inHours}:$minutes:$seconds'
        : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final player = context.watch<AudioProvider>();
    final used = context.watch<OfflineAudioService>().usedBytes;
    final l10n = AppLocalizations.of(context)!;
    final locale = l10n.localeName;
    final total = player.totalDuration;
    final megabytes = used / (1024 * 1024);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (player.activeVerseKey != null && total > Duration.zero) ...[
          _box(theme, [
            Row(
              children: [
                Expanded(child: _title(theme, l10n.playerPosition)),
                Text(
                  VerseRefFormatter.designDigits(
                    '${_time(player.currentPosition)} / ${_time(total)}',
                    locale,
                  ),
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: 12, color: theme.mutedText),
                ),
              ],
            ),
            Directionality(
              textDirection: TextDirection.ltr,
              child: Slider(
                activeColor: theme.accentColor,
                inactiveColor: theme.dividerColor,
                value:
                    _dragged ??
                    (player.currentPosition.inMilliseconds /
                            total.inMilliseconds)
                        .clamp(0.0, 1.0),
                onChanged: (value) => setState(() => _dragged = value),
                onChangeEnd: (value) {
                  setState(() => _dragged = null);
                  unawaited(player.seekToFraction(value));
                },
              ),
            ),
          ]),
          const SizedBox(height: 20),
        ],
        _box(theme, [
          MergeSemantics(
            child: Row(
              children: [
                Icon(LucideIcons.signal, size: 18, color: theme.accentColor),
                const SizedBox(width: 8),
                Expanded(child: _title(theme, l10n.audioMobileData)),
                Switch(
                  value: _mobileData,
                  activeTrackColor: theme.accentColor,
                  activeThumbColor: theme.cardColor,
                  inactiveTrackColor: theme.cardColor,
                  inactiveThumbColor: theme.mutedText,
                  trackOutlineColor: WidgetStatePropertyAll(theme.mutedText),
                  onChanged: _allowMobileData,
                ),
              ],
            ),
          ),
          _description(theme, l10n.audioMobileDataDesc),
          Divider(height: 24, color: theme.dividerColor),
          Row(
            children: [
              Icon(LucideIcons.hardDrive, size: 18, color: theme.accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _title(theme, l10n.audioDownloaded),
                    const SizedBox(height: 4),
                    _description(
                      theme,
                      used == 0
                          ? l10n.audioDownloadedNone
                          : l10n.audioDownloadedSize(
                              VerseRefFormatter.designDigits(
                                megabytes < 1
                                    ? megabytes.toStringAsFixed(1)
                                    : megabytes.round(),
                                locale,
                              ),
                            ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: used == 0 ? null : _clear,
                child: Text(
                  l10n.audioDownloadedClear,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: used == 0 ? theme.mutedText : theme.accentColor,
                  ),
                ),
              ),
            ],
          ),
        ]),
      ],
    );
  }

  static Widget _title(ThemeProvider theme, String text) => Text(
    text,
    style: TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.bold,
      color: theme.accentColor,
    ),
  );

  static Widget _description(ThemeProvider theme, String text) =>
      Text(text, style: TextStyle(fontSize: 12, color: theme.mutedText));

  static Widget _box(ThemeProvider theme, List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: theme.inputFill,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: theme.accentColor.withValues(alpha: 0.05)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}
