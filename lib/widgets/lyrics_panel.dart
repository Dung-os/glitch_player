import 'package:flutter/material.dart';

import '../models/lyrics_document.dart';
import '../theme/app_theme.dart';
import 'karaoke_lyrics.dart';

enum LyricsDisplayState { scanning, ready, notFound }

/// Semi-transparent lyric terminal with per-character karaoke highlight.
///
/// Plain LRC has a single timestamp per line, so the sweep across the line is
/// produced by [KaraokeLyrics] from the playback position instead of relying on
/// enriched (QRC/YRC) formats.
class LyricsPanel extends StatelessWidget {
  const LyricsPanel({
    super.key,
    required this.document,
    required this.positionStream,
    required this.initialPosition,
    required this.isPlaying,
    required this.status,
    required this.onSeek,
    this.duration,
    this.onEditLyrics,
  });

  final LyricsDocument document;
  final Stream<Duration> positionStream;
  final Duration initialPosition;
  final bool isPlaying;
  final LyricsDisplayState status;
  final ValueChanged<Duration> onSeek;
  final Duration? duration;
  final VoidCallback? onEditLyrics;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final ThemeData theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor.withValues(alpha: 0.8),
        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.16)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.45),
            blurRadius: 20,
          ),
        ],
      ),
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _LyricsTexturePainter(
                    lineColor: colors.textPrimary,
                    accentColor: colors.accentCyan,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 4,
                        height: 4,
                        color: status == LyricsDisplayState.ready
                            ? colors.accentCyan
                            : colors.accentPink.withValues(alpha: 0.55),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'LYRIC.SYS // 同期',
                        style: AppType.mono(
                          size: 7,
                          color: colors.accentCyan.withValues(alpha: 0.72),
                          letterSpacing: 1.4,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _statusLabel,
                        style: AppType.mono(
                          size: 7,
                          color: status == LyricsDisplayState.scanning
                              ? colors.accentPink.withValues(alpha: 0.8)
                              : colors.textSecondary,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(width: 7),
                      if (onEditLyrics != null)
                        GestureDetector(
                          onTap: onEditLyrics,
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: colors.accentCyan.withValues(alpha: 0.48),
                              ),
                              color: colors.accentCyan.withValues(alpha: 0.1),
                            ),
                            child: Text(
                              '[ SYNC ]',
                              style: AppType.mono(
                                size: 7,
                                color: colors.accentCyan,
                                letterSpacing: 0.9,
                              ),
                            ),
                          ),
                        )
                      else
                        Text(
                          'LRCLIB',
                          style: AppType.mono(
                            size: 7,
                            color: colors.accentPink.withValues(alpha: 0.38),
                            letterSpacing: 0.9,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Expanded(child: _buildBody(context, colors)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _statusLabel {
    return switch (status) {
      LyricsDisplayState.scanning => 'SEARCHING',
      LyricsDisplayState.ready => 'SYNC_ON',
      LyricsDisplayState.notFound => 'NO_DATA',
    };
  }

  Widget _buildBody(BuildContext context, NeonColors colors) {
    if (status != LyricsDisplayState.ready || document.isEmpty) {
      return status == LyricsDisplayState.scanning
          ? _buildScanning(colors)
          : _buildNotFound(colors);
    }

    return KaraokeLyrics(
      document: document,
      positionStream: positionStream,
      initialPosition: initialPosition,
      isPlaying: isPlaying,
      duration: duration,
      visibleLines: 5,
      onLineTap: onSeek,
      textStyle: AppType.pixel(
        size: 19,
        height: 1.1,
        letterSpacing: 0.7,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    );
  }

  Widget _buildScanning(NeonColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const _BlinkingLabel('[ SCANNING... ]'),
          const SizedBox(height: 3),
          Text(
            'SEARCHING LRCLIB // 音楽',
            style: AppType.mono(
              size: 7,
              color: colors.accentPink.withValues(alpha: 0.42),
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotFound(NeonColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '[ LYRICS NOT FOUND ]',
            style: AppType.pixel(
              size: 19,
              height: 1,
              color: colors.accentPink.withValues(alpha: 0.68),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'NO SYNC SIGNAL // ( ﾟ∀ﾟ)',
            style: AppType.mono(
              size: 7,
              color: colors.textSecondary,
              letterSpacing: 1.1,
            ),
          ),
          if (onEditLyrics != null) ...<Widget>[
            const SizedBox(height: 8),
            GestureDetector(
              onTap: onEditLyrics,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: colors.accentCyan.withValues(alpha: 0.14),
                  border: Border.all(color: colors.accentCyan),
                ),
                child: Text(
                  '[ + РАЗМЕТИТЬ ТЕКСТ ]',
                  style: AppType.mono(
                    size: 8.5,
                    color: colors.accentCyan,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BlinkingLabel extends StatefulWidget {
  const _BlinkingLabel(this.label);

  final String label;

  @override
  State<_BlinkingLabel> createState() => _BlinkingLabelState();
}

class _BlinkingLabelState extends State<_BlinkingLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (animationsDisabled) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Animation<double> opacity = Tween<double>(
      begin: 0.28,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    return FadeTransition(
      opacity: opacity,
      child: Text(
        widget.label,
        style: AppType.pixel(
          size: 19,
          height: 1,
          color: colors.accentCyan.withValues(alpha: 0.92),
          letterSpacing: 1.4,
          shadows: <Shadow>[
            Shadow(
              color: colors.accentCyan.withValues(alpha: 0.35),
              blurRadius: 10,
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricsTexturePainter extends CustomPainter {
  const _LyricsTexturePainter({
    required this.lineColor,
    required this.accentColor,
  });

  final Color lineColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..color = lineColor.withValues(alpha: 0.018)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }

    final Paint accent = Paint()
      ..color = accentColor.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      accent,
    );

    final Paint corner = Paint()
      ..color = accentColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(
      Path()
        ..moveTo(size.width - 12, 6)
        ..lineTo(size.width - 6, 6)
        ..lineTo(size.width - 6, 12),
      corner,
    );
  }

  @override
  bool shouldRepaint(covariant _LyricsTexturePainter oldDelegate) {
    return oldDelegate.lineColor != lineColor ||
        oldDelegate.accentColor != accentColor;
  }
}
