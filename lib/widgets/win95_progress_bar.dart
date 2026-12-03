import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/formatters.dart';

/// A deliberately retro, beveled seek bar built from `█` and `░` glyphs.
class Win95ProgressBar extends StatelessWidget {
  const Win95ProgressBar({
    super.key,
    required this.position,
    required this.duration,
    required this.onSeek,
    this.enabled = true,
  });

  final Duration position;
  final Duration duration;
  final ValueChanged<double> onSeek;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double progress = duration.inMilliseconds <= 0
        ? 0.0
        : (position.inMilliseconds / duration.inMilliseconds)
              .clamp(0.0, 1.0)
              .toDouble();

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 5,
              height: 5,
              color: enabled
                  ? colors.accentCyan
                  : colors.accentCyan.withValues(alpha: 0.25),
            ),
            const SizedBox(width: 7),
            Text(
              'PLAYBACK.SYS',
              style: AppType.mono(
                size: 8,
                color: colors.accentCyan.withValues(alpha: 0.85),
                letterSpacing: 1.5,
              ),
            ),
            const Spacer(),
            Text(
              '${(progress * 100).toStringAsFixed(0).padLeft(3, '0')}%',
              style: AppType.mono(
                size: 9,
                color: colors.accentPink.withValues(alpha: 0.9),
                letterSpacing: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final int cells = (constraints.maxWidth / 10)
                .floor()
                .clamp(16, 36)
                .toInt();
            final int filled = (progress * cells)
                .round()
                .clamp(0, cells)
                .toInt();

            void seekAt(double localX) {
              if (!enabled || constraints.maxWidth <= 0) return;
              final double fraction = (localX / constraints.maxWidth)
                  .clamp(0.0, 1.0)
                  .toDouble();
              onSeek(fraction);
            }

            return Semantics(
              label: 'Playback position',
              value:
                  '${formatDuration(position)} of ${formatDuration(duration)}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails details) =>
                    seekAt(details.localPosition.dx),
                onHorizontalDragUpdate: (DragUpdateDetails details) =>
                    seekAt(details.localPosition.dx),
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  decoration: BoxDecoration(
                    color: colors.bgOverlay,
                    border: Border.all(
                      color: colors.textPrimary.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Row(
                    children: List<Widget>.generate(cells, (int index) {
                      final bool isFilled = index < filled;
                      final bool isHead = isFilled && index == filled - 1;
                      return Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                            right: index == cells - 1 ? 0 : 1,
                          ),
                          child: FittedBox(
                            fit: BoxFit.fitWidth,
                            child: Text(
                              isFilled ? '█' : '░',
                              style: AppType.mono(
                                size: 11,
                                height: 1,
                                color: isFilled
                                    ? (isHead
                                          ? colors.textPrimary
                                          : colors.accentCyan)
                                    : colors.textPrimary.withValues(
                                        alpha: 0.14,
                                      ),
                                shadows: isFilled
                                    ? <Shadow>[
                                        Shadow(
                                          color: colors.accentCyan.withValues(
                                            alpha: 0.75,
                                          ),
                                          blurRadius: 7,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Row(
          children: <Widget>[
            Text(
              formatDuration(position),
              style: AppType.mono(
                size: 9,
                color: colors.accentCyan.withValues(alpha: 0.9),
                letterSpacing: 0.8,
              ),
            ),
            Text(
              ' / ',
              style: AppType.mono(
                size: 9,
                color: colors.textSecondary.withValues(alpha: 0.55),
              ),
            ),
            Text(
              formatDuration(duration),
              style: AppType.mono(
                size: 9,
                color: colors.accentPink.withValues(alpha: 0.65),
                letterSpacing: 0.8,
              ),
            ),
            const Spacer(),
            Text(
              enabled ? 'MEDIASTORE // 100%' : 'NO SIGNAL',
              style: AppType.mono(
                size: 8,
                color: colors.textSecondary,
                letterSpacing: 0.8,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
