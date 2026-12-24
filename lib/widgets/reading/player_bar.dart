import 'package:jawhar/l10n/app_localizations.dart';
import 'package:jawhar/theme/jawhar_tokens.g.dart';
import 'package:jawhar/widgets/reading/reading_parts.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

enum PlayerState {
  paused,
  playing,
  loading,

  /// No network, and the verse is not on the device.
  offline,
}

/// The audio player under the page.
class PlayerBar extends StatelessWidget {
  final JawharColors colors;
  final PlayerState state;
  final String reciterName;

  /// The verse that plays, or the one that the button starts.
  final String verseLabel;

  /// How much of the recitation has played, 0 to 1.
  final double progress;
  final VoidCallback onPlayPause;

  /// Null when nothing plays, so there is no verse to go on from.
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onTitleTapped;
  final String titleHint;

  const PlayerBar({
    super.key,
    required this.colors,
    required this.state,
    required this.reciterName,
    required this.verseLabel,
    required this.progress,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onTitleTapped,
    required this.titleHint,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final offline = state == PlayerState.offline;
    final showsProgress =
        state == PlayerState.playing || state == PlayerState.paused;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.backgroundCard,
        border: Border(bottom: BorderSide(color: colors.borderRule)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Time runs from left to right in both languages.
          Container(
            height: JawharLayout.borderWidthEmphasis,
            color: colors.borderRule,
            alignment: Alignment.centerLeft,
            child: showsProgress
                ? FractionallySizedBox(
                    widthFactor: progress.clamp(0, 1),
                    heightFactor: 1,
                    child: ColoredBox(color: colors.iconPrimary),
                  )
                : null,
          ),
          Padding(
            // The offline line is the longest one and needs the room.
            padding: EdgeInsetsDirectional.fromSTEB(
              16,
              11,
              offline ? 12 : 20,
              12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Semantics(
                    button: true,
                    hint: titleHint,
                    child: InkWell(
                      onTap: onTitleTapped,
                      borderRadius: BorderRadius.circular(
                        JawharLayout.radiusXs,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minHeight: JawharLayout.sizeTouch,
                        ),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.only(start: 4),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              DesignText(
                                reciterName,
                                JawharText.uiBodyStrong,
                                colors.textPrimary,
                                maxLines: 2,
                              ),
                              DesignText(
                                switch (state) {
                                  PlayerState.loading => l10n.playerLoading,
                                  PlayerState.offline =>
                                    l10n.playerNotDownloaded,
                                  _ => verseLabel,
                                },
                                JawharText.uiMeta,
                                colors.textSecondary,
                                maxLines: 3,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                // The order stays the same in Arabic, like the progress line.
                Row(
                  textDirection: TextDirection.ltr,
                  mainAxisSize: MainAxisSize.min,
                  spacing: JawharLayout.spacingXs,
                  children: [
                    PlainIconButton(
                      colors: colors,
                      icon: LucideIcons.skipBack,
                      tooltip: l10n.versePrevious,
                      onPressed: offline ? null : onPrevious,
                    ),
                    RoundButton(
                      colors: colors,
                      filled: !offline,
                      loading: state == PlayerState.loading,
                      icon: switch (state) {
                        PlayerState.offline => LucideIcons.wifiOff,
                        PlayerState.playing => LucideIcons.pause,
                        _ => LucideIcons.play,
                      },
                      label: switch (state) {
                        PlayerState.offline => l10n.playerNotDownloaded,
                        PlayerState.loading => l10n.playerLoading,
                        PlayerState.playing => l10n.versePause,
                        PlayerState.paused => l10n.versePlay,
                      },
                      onPressed: offline || state == PlayerState.loading
                          ? null
                          : onPlayPause,
                    ),
                    PlainIconButton(
                      colors: colors,
                      icon: LucideIcons.skipForward,
                      tooltip: l10n.verseNext,
                      onPressed: offline ? null : onNext,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
