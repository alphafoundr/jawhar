import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import 'package:jawhar/providers/audio_provider.dart';
import 'package:jawhar/providers/theme_provider.dart';
import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/config/api_config.dart' show kNewDesign;
import 'package:jawhar/widgets/sheets/offline_audio_settings.dart';

// ─── Audio Settings Sheet (Functional) ───

class AudioSettingsSheet extends StatefulWidget {
  final VoidCallback onClose;

  /// The rows of the 2.0 design. Off for today's users.
  final bool showOfflineSettings;

  const AudioSettingsSheet({
    super.key,
    required this.onClose,
    this.showOfflineSettings = kNewDesign,
  });

  @override
  State<AudioSettingsSheet> createState() => _AudioSettingsSheetState();
}

class _AudioSettingsSheetState extends State<AudioSettingsSheet> {
  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final audioProvider = context.watch<AudioProvider>();
    final l = AppLocalizations.of(context);

    final sheet = Container(
      decoration: BoxDecoration(
        color: theme.sheetBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 6,
              margin: const EdgeInsets.only(bottom: 24),
              decoration: BoxDecoration(
                color: theme.sheetDragHandle,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  l!.audioSettingsTitle,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: theme.accentColor,
                  ),
                ),
                GestureDetector(
                  onTap: widget.onClose,
                  child: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Icon(
                      LucideIcons.x,
                      size: 18,
                      color: theme.mutedText,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            // Speed
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  l.audioPlaybackSpeed,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: theme.secondaryText,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [0.75, 1.0, 1.25, 1.5].map((speed) {
                    final label = speed == 1.0 ? '1x' : '${speed}x';
                    final isSelected = audioProvider.playbackSpeed == speed;
                    return GestureDetector(
                      onTap: () => audioProvider.setPlaybackSpeed(speed),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? theme.chipSelected
                              : theme.chipUnselected,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: isSelected
                                ? theme.chipSelectedText
                                : theme.chipUnselectedText,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
            const SizedBox(height: 24),
            // Repeat mode
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.inputFill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.accentColor.withValues(alpha: 0.05),
                ),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Icon(
                        LucideIcons.repeat,
                        size: 18,
                        color: theme.accentColor,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        l.audioRepeatMode,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: theme.accentColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      _buildRepeatChip(
                        l.audioRepeatOff,
                        AudioRepeatMode.none,
                        audioProvider,
                        theme,
                      ),
                      const SizedBox(width: 8),
                      _buildRepeatChip(
                        l.audioRepeatVerse,
                        AudioRepeatMode.repeatVerse,
                        audioProvider,
                        theme,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: theme.cardColor,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: theme.dividerColor),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          l.audioRepeatTimes,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: theme.secondaryText,
                          ),
                        ),
                        Row(
                          children: [3, 5, 10, 0].map((times) {
                            final isInfinite = times == 0;
                            final isSelected =
                                audioProvider.repeatCount == times;
                            return GestureDetector(
                              onTap: () => audioProvider.setRepeatCount(times),
                              child: Container(
                                width: 32,
                                height: 32,
                                margin: const EdgeInsets.only(left: 6),
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: isSelected
                                      ? theme.chipSelected
                                      : theme.chipUnselected,
                                ),
                                child: isInfinite
                                    ? Icon(
                                        LucideIcons.infinity,
                                        size: 16,
                                        color: isSelected
                                            ? theme.chipSelectedText
                                            : theme.chipUnselectedText,
                                      )
                                    : Text(
                                        '$times',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.bold,
                                          color: isSelected
                                              ? theme.chipSelectedText
                                              : theme.chipUnselectedText,
                                        ),
                                      ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            // Sync Calibration
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: theme.inputFill,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: theme.accentColor.withValues(alpha: 0.05),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            LucideIcons.sliders,
                            size: 18,
                            color: theme.accentColor,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            l.audioSyncCompensation,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                              color: theme.accentColor,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        audioProvider.audioOffsetMs == 0
                            ? '0 ms'
                            : '${audioProvider.audioOffsetMs > 0 ? '+' : ''}${audioProvider.audioOffsetMs} ms',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: theme.primaryText,
                          fontFamily: 'JetBrains Mono',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l.audioSyncCompensationDesc,
                    style: TextStyle(fontSize: 12, color: theme.mutedText),
                  ),
                  const SizedBox(height: 12),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: theme.accentColor,
                      inactiveTrackColor: theme.dividerColor,
                      thumbColor: theme.accentColor,
                      overlayColor: theme.accentColor.withValues(alpha: 0.12),
                    ),
                    child: Slider(
                      value: audioProvider.audioOffsetMs.toDouble(),
                      min: -2000.0,
                      max: 2000.0,
                      divisions: 40,
                      label:
                          '${audioProvider.audioOffsetMs > 0 ? '+' : ''}${audioProvider.audioOffsetMs} ms',
                      onChanged: (val) {
                        audioProvider.setAudioOffset(val.round());
                      },
                    ),
                  ),
                  // Helper labels
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l.audioSyncAdvance,
                        style: TextStyle(
                          fontSize: 10,
                          color: theme.secondaryText,
                        ),
                      ),
                      Text(
                        l.audioSyncDelay,
                        style: TextStyle(
                          fontSize: 10,
                          color: theme.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.showOfflineSettings) ...[
              const SizedBox(height: 20),
              const OfflineAudioSettings(),
            ],
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
    // With the extra rows the sheet is taller than a small phone.
    return widget.showOfflineSettings
        ? SingleChildScrollView(child: sheet)
        : sheet;
  }

  Widget _buildRepeatChip(
    String label,
    AudioRepeatMode mode,
    AudioProvider audioProvider,
    ThemeProvider theme,
  ) {
    final isSelected = audioProvider.repeatMode == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () => audioProvider.setRepeatMode(mode),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: isSelected ? theme.chipSelected : theme.cardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? theme.chipSelected : theme.dividerColor,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: isSelected
                  ? theme.chipSelectedText
                  : theme.chipUnselectedText,
            ),
          ),
        ),
      ),
    );
  }
}
