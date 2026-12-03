import 'package:flutter/material.dart';
import '../services/audio_player_handler.dart';
import '../theme/app_theme.dart';
import '../screens/player_screen.dart';

class MiniPlayer extends StatelessWidget {
  final AudioPlayerHandler player;

  const MiniPlayer({super.key, required this.player});

  @override
  Widget build(BuildContext context) {
    final colors = context.neonColors;

    return AnimatedBuilder(
      animation: player,
      builder: (context, _) {
        if (!player.hasTrack) return const SizedBox.shrink();
        
        final song = player.currentSong;

        return GestureDetector(
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => PlayerScreen(player: player)),
            );
          },
          child: Container(
            height: 68,
            decoration: BoxDecoration(
              color: colors.bgOverlay,
              border: Border(
                top: BorderSide(color: colors.accentCyan.withValues(alpha: 0.4), width: 1),
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.accentCyan.withValues(alpha: 0.1),
                  blurRadius: 10,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                // 1. Обложка-заглушка
                Container(
                  width: 48,
                  height: 48,
                  margin: const EdgeInsets.only(left: 12, right: 12),
                  decoration: BoxDecoration(
                    border: Border.all(color: colors.accentCyan.withValues(alpha: 0.5)),
                    color: colors.bgOverlay,
                  ),
                  child: Center(
                    child: Text(
                      colors.isBlackwall ? '壁' : '音',
                      style: AppType.pixel(size: 22, color: colors.accentCyan),
                    ),
                  ),
                ),
                
                // 2. Информация о треке
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song?.title ?? 'UNKNOWN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(size: 12, color: colors.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song?.artist.toUpperCase() ?? 'UNKNOWN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(size: 8, color: colors.textSecondary),
                      ),
                    ],
                  ),
                ),
                
                // 3. Кнопки управления
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Shuffle
                    _miniIconButton(
                      context: context,
                      icon: Icons.shuffle,
                      isActive: player.isShuffleEnabled,
                      onPressed: () => player.toggleShuffleMode(),
                    ),
                    // Previous
                    _miniIconButton(
                      context: context,
                      icon: Icons.skip_previous,
                      isActive: false,
                      onPressed: () => player.previous(),
                    ),
                    // Play/Pause (акцентная)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.6)),
                        boxShadow: [
                          BoxShadow(
                            color: colors.accentCyan.withValues(alpha: 0.2),
                            blurRadius: 8,
                          )
                        ]
                      ),
                      child: IconButton(
                        icon: Icon(
                          player.isPlaying ? Icons.pause : Icons.play_arrow,
                          color: colors.accentCyan,
                        ),
                        iconSize: 26,
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.all(4),
                        constraints: const BoxConstraints(),
                        onPressed: () => player.togglePlay(),
                      ),
                    ),
                    // Next
                    _miniIconButton(
                      context: context,
                      icon: Icons.skip_next,
                      isActive: false,
                      onPressed: () => player.next(),
                    ),
                    // Repeat
                    _miniIconButton(
                      context: context,
                      icon: player.repeatMode == AudioRepeatMode.one
                          ? Icons.repeat_one
                          : Icons.repeat,
                      isActive: player.isRepeatEnabled,
                      onPressed: () => player.cycleRepeatMode(),
                    ),
                    const SizedBox(width: 4),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _miniIconButton({
    required BuildContext context,
    required IconData icon,
    required bool isActive,
    required VoidCallback onPressed,
  }) {
    final colors = context.neonColors;
    return IconButton(
      icon: Icon(icon),
      iconSize: 22,
      color: isActive ? colors.accentCyan : colors.textSecondary.withValues(alpha: 0.6),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      onPressed: onPressed,
    );
  }
}