import 'dart:async';

import 'package:flutter/material.dart';

import '../screens/player_screen.dart';
import '../services/app_settings.dart';
import '../services/audio_player_handler.dart';
import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import 'artwork_thumb.dart';
import 'terminal_button.dart';

class MiniPlayer extends StatelessWidget {
  final AudioPlayerHandler player;
  final VoidCallback? onPlayerClosed;

  const MiniPlayer({
    super.key,
    required this.player,
    this.onPlayerClosed,
  });

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double opacity = AppSettings.instance.uiOpacity;

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        player,
        CyberWorkshopService.instance,
      ]),
      builder: (BuildContext context, Widget? _) {
        if (!player.hasTrack) return const SizedBox.shrink();

        final song = player.currentSong;
        final bool isCompact =
            CyberWorkshopService.instance.miniPlayerStyle ==
                MiniPlayerStyle.compact;

        return GestureDetector(
          onTap: () {
            Navigator.of(context)
                .push(
                  MaterialPageRoute(
                    builder: (_) => PlayerScreen(player: player),
                  ),
                )
                .then((_) => onPlayerClosed?.call());
          },
          child: Container(
            height: isCompact ? 56 : 68,
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: opacity),
              border: Border(
                top: BorderSide(
                  color: colors.accentCyan.withValues(alpha: 0.28),
                  width: 1,
                ),
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colors.accentCyan.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(left: 12, right: 12),
                  child: song != null
                      ? ArtworkThumb(
                          songId: song.id,
                          size: isCompact ? 38 : 46,
                          active: player.isPlaying,
                        )
                      : Container(
                          width: isCompact ? 38 : 46,
                          height: isCompact ? 38 : 46,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: colors.accentCyan.withValues(alpha: 0.38),
                            ),
                            color: colors.bgOverlay.withValues(alpha: 0.7 * opacity),
                          ),
                          child: Center(
                            child: Text(
                              colors.isBlackwall ? '壁' : '音',
                              style: AppType.pixel(
                                size: isCompact ? 18 : 22,
                                color: colors.accentCyan,
                              ),
                            ),
                          ),
                        ),
                ),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        song?.title ?? 'UNKNOWN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(
                          size: 13,
                          height: 1.25,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song?.artist.toUpperCase() ?? 'UNKNOWN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(
                          size: 9.5,
                          height: 1.25,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (!isCompact) ...<Widget>[
                      TerminalIconButton(
                        icon: Icons.shuffle,
                        tooltip: 'Shuffle',
                        size: 28,
                        iconSize: 16,
                        active: player.isShuffleEnabled,
                        inactiveColor: colors.textSecondary,
                        onPressed: player.toggleShuffleMode,
                      ),
                      const SizedBox(width: 4),
                      TerminalIconButton(
                        icon: Icons.skip_previous,
                        tooltip: 'Previous',
                        size: 28,
                        iconSize: 17,
                        inactiveColor: colors.textSecondary,
                        onPressed: () => unawaited(player.previous()),
                      ),
                      const SizedBox(width: 4),
                    ],
                    TerminalIconButton(
                      icon: player.isPlaying ? Icons.pause : Icons.play_arrow,
                      tooltip: player.isPlaying ? 'Pause' : 'Play',
                      size: isCompact ? 34 : 36,
                      iconSize: isCompact ? 20 : 21,
                      prominent: true,
                      active: player.isPlaying,
                      onPressed: () => unawaited(player.togglePlay()),
                    ),
                    const SizedBox(width: 4),
                    TerminalIconButton(
                      icon: Icons.skip_next,
                      tooltip: 'Next',
                      size: 28,
                      iconSize: 17,
                      inactiveColor: colors.textSecondary,
                      onPressed: () => unawaited(player.next()),
                    ),
                    if (!isCompact) ...<Widget>[
                      const SizedBox(width: 4),
                      TerminalIconButton(
                        icon: player.repeatMode == AudioRepeatMode.one
                            ? Icons.repeat_one
                            : Icons.repeat,
                        tooltip: 'Repeat',
                        size: 28,
                        iconSize: 16,
                        active: player.isRepeatEnabled,
                        inactiveColor: colors.textSecondary,
                        onPressed: player.cycleRepeatMode,
                      ),
                    ],
                    const SizedBox(width: 10),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
