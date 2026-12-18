import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/song_model.dart';
import '../screens/player_screen.dart';
import '../services/app_settings.dart';
import '../services/audio_player_handler.dart';
import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import 'artwork_thumb.dart';
import 'terminal_button.dart';

/// Adaptive cyberdeck MiniPlayer supporting all Dotify-inspired styles:
/// `capsule`, `standard` (`full`), `minimal`, `deck`, and `compact` —
/// plus cover shapes, live background-fill / bottom-line progress, and swipe-to-skip.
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

    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        player,
        AppSettings.instance,
        CyberWorkshopService.instance,
      ]),
      builder: (BuildContext context, Widget? _) {
        if (!player.hasTrack) return const SizedBox.shrink();

        final Song? song = player.currentSong;
        final CyberWorkshopService workshop = CyberWorkshopService.instance;
        final MiniPlayerStyle style = workshop.miniPlayerStyle;
        final double opacity = workshop.glassOpacity.clamp(0.25, 0.96);

        final bool isCapsule = style == MiniPlayerStyle.capsule;
        final bool isMinimal = style == MiniPlayerStyle.minimal;
        final bool isDeck = style == MiniPlayerStyle.deck;
        final bool isCompact = style == MiniPlayerStyle.compact;

        final double height = switch (style) {
          MiniPlayerStyle.capsule => 62,
          MiniPlayerStyle.compact => 56,
          MiniPlayerStyle.minimal => 58,
          MiniPlayerStyle.deck => 58,
          MiniPlayerStyle.full => 68,
        };

        final BorderRadius outerRadius = isCapsule
            ? BorderRadius.circular(999)
            : isMinimal
                ? BorderRadius.circular(6)
                : BorderRadius.zero;

        final double thumbSize = isCapsule || isCompact || isMinimal ? 40 : 46;
        final BorderRadius thumbRadius =
            workshop.miniCoverShape.borderRadiusFor(thumbSize);

        return Padding(
          padding: isCapsule
              ? const EdgeInsets.fromLTRB(12, 4, 12, 6)
              : EdgeInsets.zero,
          child: GestureDetector(
            onTap: () {
              Navigator.of(context)
                  .push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlayerScreen(player: player),
                    ),
                  )
                  .then((_) => onPlayerClosed?.call());
            },
            onHorizontalDragEnd: workshop.miniPlayerSwipeSkip
                ? (DragEndDetails details) {
                    final double v = details.primaryVelocity ?? 0;
                    if (v < -180) {
                      unawaited(player.next());
                    } else if (v > 180) {
                      unawaited(player.previous());
                    }
                  }
                : null,
            child: ClipRRect(
              borderRadius: outerRadius,
              child: _maybeBlur(
                sigma: workshop.glassBlur,
                child: StreamBuilder<Duration>(
                  stream: player.positionStream,
                  initialData: player.position,
                  builder: (
                    BuildContext context,
                    AsyncSnapshot<Duration> snap,
                  ) {
                    final int totalMs = player.duration.inMilliseconds;
                    final int posMs = (snap.data ?? Duration.zero).inMilliseconds;
                    final double progress = totalMs > 0
                        ? (posMs / totalMs).clamp(0.0, 1.0)
                        : 0.0;

                    final bool showBgFill =
                        workshop.miniProgressStyle ==
                            MiniProgressStyle.backgroundFill;
                    final bool showBottomLine =
                        workshop.miniProgressStyle ==
                            MiniProgressStyle.bottomLine;

                    final Color baseBg = isMinimal
                        ? colors.bgOverlay.withValues(alpha: opacity * 0.42)
                        : colors.bgOverlay.withValues(alpha: opacity);

                    return Container(
                      height: height,
                      decoration: BoxDecoration(
                        color: baseBg,
                        borderRadius: outerRadius,
                        border: isCapsule
                            ? Border.all(
                                color: colors.accentCyan.withValues(alpha: 0.42),
                              )
                            : isMinimal
                                ? Border(
                                    top: BorderSide(
                                      color: colors.hairline.withValues(alpha: 0.6),
                                    ),
                                  )
                                : Border(
                                    top: BorderSide(
                                      color: colors.accentCyan.withValues(alpha: 0.3),
                                    ),
                                  ),
                        boxShadow: isMinimal
                            ? null
                            : <BoxShadow>[
                                BoxShadow(
                                  color: colors.accentCyan.withValues(alpha: 0.08),
                                  blurRadius: 10,
                                  offset: const Offset(0, -2),
                                ),
                              ],
                      ),
                      child: Stack(
                        children: <Widget>[
                          if (showBgFill && progress > 0)
                            Positioned.fill(
                              child: FractionallySizedBox(
                                alignment: Alignment.centerLeft,
                                widthFactor: progress,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: <Color>[
                                        colors.accentCyan.withValues(alpha: 0.2),
                                        colors.accentPink.withValues(alpha: 0.08),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          Positioned.fill(
                            child: Row(
                              children: <Widget>[
                                if (!isDeck) ...<Widget>[
                                  Padding(
                                    padding: EdgeInsets.only(
                                      left: isCapsule ? 10 : 12,
                                      right: 11,
                                    ),
                                    child: song != null
                                        ? ArtworkThumb(
                                            songId: song.id,
                                            title: song.title,
                                            artist: song.artist,
                                            coverUrl: song.coverUrl,
                                            size: thumbSize,
                                            active: player.isPlaying,
                                            borderRadius: thumbRadius,
                                          )
                                        : SizedBox(
                                            width: thumbSize,
                                            height: thumbSize,
                                          ),
                                  ),
                                ] else
                                  const SizedBox(width: 14),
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
                                          size: isDeck ? 13.5 : 12.5,
                                          height: 1.2,
                                          weight: FontWeight.w600,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: <Widget>[
                                          if (workshop.showPlatformBadges &&
                                              song != null &&
                                              song.isOnlineStream) ...<Widget>[
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 4,
                                                vertical: 1,
                                              ),
                                              margin: const EdgeInsets.only(
                                                right: 5,
                                              ),
                                              decoration: BoxDecoration(
                                                border: Border.all(
                                                  color: colors.accentCyan
                                                      .withValues(alpha: 0.6),
                                                ),
                                                color: colors.accentCyan
                                                    .withValues(alpha: 0.14),
                                              ),
                                              child: Text(
                                                song.sourceTag == 'YOUTUBE'
                                                    ? 'YT'
                                                    : song.sourceTag == 'SOUNDCLOUD'
                                                        ? 'SC'
                                                        : 'DZ',
                                                style: AppType.mono(
                                                  size: 7.5,
                                                  color: colors.accentCyan,
                                                ),
                                              ),
                                            ),
                                          ],
                                          Expanded(
                                            child: Text(
                                              song?.artist.toUpperCase() ??
                                                  'UNKNOWN',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppType.mono(
                                                size: 9.5,
                                                height: 1.2,
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _buildControls(
                                  colors: colors,
                                  style: style,
                                ),
                              ],
                            ),
                          ),
                          if (showBottomLine)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 2,
                              child: Stack(
                                children: <Widget>[
                                  Container(
                                    color: colors.hairline.withValues(alpha: 0.4),
                                  ),
                                  FractionallySizedBox(
                                    widthFactor: progress,
                                    child: Container(color: colors.accentCyan),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _maybeBlur({required double sigma, required Widget child}) {
    if (sigma <= 0.5) return child;
    return BackdropFilter(
      filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
      child: child,
    );
  }

  Widget _buildControls({
    required NeonColors colors,
    required MiniPlayerStyle style,
  }) {
    final bool isFull = style == MiniPlayerStyle.full;
    final bool isCapsule = style == MiniPlayerStyle.capsule;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (isFull) ...<Widget>[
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
          size: isCapsule ? 36 : 34,
          iconSize: 20,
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
        if (isFull) ...<Widget>[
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
        SizedBox(width: isCapsule ? 10 : 10),
      ],
    );
  }
}
