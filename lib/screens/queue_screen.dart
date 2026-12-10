import 'dart:async';

import 'package:flutter/material.dart';

import '../models/song_model.dart';
import '../services/app_settings.dart';
import '../services/audio_player_handler.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/terminal_button.dart';

/// Smart "Up Next" queue editor with drag-to-reorder, jump-to-track and removal.
class QueueScreen extends StatelessWidget {
  const QueueScreen({super.key, required this.player});

  final AudioPlayerHandler player;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const AtmosphereBackground(showGrid: false, subtle: true),
          SafeArea(
            child: AnimatedBuilder(
              animation: player,
              builder: (BuildContext context, Widget? _) {
                final List<Song> queue = player.queue;
                final int currentIndex = player.currentIndex;

                return Column(
                  children: <Widget>[
                    _buildHeader(context, colors, queue.length),
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      color: colors.hairline,
                    ),
                    Expanded(
                      child: queue.isEmpty
                          ? _buildEmptyState(colors)
                          : _buildQueueList(
                              context,
                              colors,
                              queue,
                              currentIndex,
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context, NeonColors colors, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Row(
        children: <Widget>[
          TerminalIconButton(
            icon: Icons.arrow_back,
            tooltip: 'Back',
            size: 36,
            iconSize: 18,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '[ UP NEXT ]',
                  style: AppType.pixel(
                    size: 30,
                    height: 0.92,
                    color: colors.textPrimary,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'QUEUE // $count TRACKS',
                  style: AppType.mono(
                    size: 9,
                    color: colors.accentPink.withValues(alpha: 0.8),
                    letterSpacing: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(NeonColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          '[ QUEUE EMPTY ]',
          textAlign: TextAlign.center,
          style: AppType.mono(
            size: 13,
            color: colors.textSecondary,
            letterSpacing: 1.5,
          ),
        ),
      ),
    );
  }

  Widget _buildQueueList(
    BuildContext context,
    NeonColors colors,
    List<Song> queue,
    int currentIndex,
  ) {
    final double opacity = AppSettings.instance.uiOpacity;
    final List<String> itemKeys = _buildStableKeys(queue);

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
      buildDefaultDragHandles: false,
      itemCount: queue.length,
      onReorderItem: (int oldIndex, int newIndex) {
        // `onReorderItem` passes the post-removal target index, whereas
        // `AudioPlayerHandler.moveQueueItem` expects legacy `onReorder`
        // pre-removal semantics.
        final int rawNewIndex = oldIndex < newIndex ? newIndex + 1 : newIndex;
        unawaited(player.moveQueueItem(oldIndex, rawNewIndex));
      },
      proxyDecorator: (Widget child, int index, Animation<double> animation) {
        return Material(
          color: Colors.transparent,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.94),
              border: Border.all(color: colors.accentCyan, width: 1.2),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colors.accentCyan.withValues(alpha: 0.18),
                  blurRadius: 12,
                ),
              ],
            ),
            child: child,
          ),
        );
      },
      itemBuilder: (BuildContext context, int index) {
        final Song song = queue[index];
        final bool isCurrent = index == currentIndex;

        return Container(
          key: ValueKey<String>(itemKeys[index]),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(
              alpha: (isCurrent ? 0.68 : 0.36) * opacity,
            ),
            border: Border.all(
              color: isCurrent
                  ? colors.accentCyan.withValues(alpha: 0.7)
                  : colors.hairline,
            ),
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => unawaited(player.playAt(index)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  children: <Widget>[
                    ReorderableDragStartListener(
                      index: index,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Icon(
                          Icons.drag_handle,
                          size: 20,
                          color: isCurrent
                              ? colors.accentCyan
                              : colors.textSecondary.withValues(alpha: 0.75),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 24,
                      child: Text(
                        (index + 1).toString().padLeft(2, '0'),
                        style: AppType.mono(
                          size: 10.5,
                          color: isCurrent
                              ? colors.accentCyan
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: Text(
                                  song.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.mono(
                                    size: 14,
                                    height: 1.35,
                                    color: isCurrent
                                        ? colors.accentCyan
                                        : colors.textPrimary,
                                  ),
                                ),
                              ),
                              if (isCurrent) ...<Widget>[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.accentCyan.withValues(
                                      alpha: 0.14,
                                    ),
                                    border: Border.all(
                                      color: colors.accentCyan.withValues(
                                        alpha: 0.6,
                                      ),
                                    ),
                                  ),
                                  child: Text(
                                    'PLAYING',
                                    style: AppType.mono(
                                      size: 8.5,
                                      color: colors.accentCyan,
                                      letterSpacing: 0.9,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist.toUpperCase(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.mono(
                              size: 10,
                              height: 1.35,
                              color: isCurrent
                                  ? colors.accentPink
                                  : colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TerminalIconButton(
                      icon: Icons.close,
                      tooltip: 'Remove from queue',
                      size: 32,
                      iconSize: 16,
                      inactiveColor: colors.textSecondary,
                      onPressed: () => unawaited(player.removeQueueItem(index)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Generates unique keys for every queue slot without embedding list index,
  /// preserving smooth reorder animations even if duplicate tracks appear.
  static List<String> _buildStableKeys(List<Song> queue) {
    final Map<String, int> seen = <String, int>{};
    return queue.map((Song song) {
      final String base = '${song.id}|${song.path}';
      final int occurrence = seen[base] ?? 0;
      seen[base] = occurrence + 1;
      return '$base#$occurrence';
    }).toList(growable: false);
  }
}
