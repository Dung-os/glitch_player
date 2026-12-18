import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import 'win95_progress_bar.dart';

/// Multi-style cyberdeck seekbar supporting Win95 blocks, animated neon
/// waveform, and glowing laser line styles.
class CyberSeekbar extends StatelessWidget {
  const CyberSeekbar({
    super.key,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
    this.isPlaying = false,
    this.styleOverride,
    this.service,
  });

  final Duration position;
  final Duration duration;
  final bool enabled;
  final ValueChanged<double> onSeek;
  final bool isPlaying;
  final SeekbarStyle? styleOverride;
  final CyberWorkshopService? service;

  @override
  Widget build(BuildContext context) {
    if (styleOverride != null) {
      return _buildStyle(styleOverride!);
    }
    final CyberWorkshopService workshop =
        service ?? CyberWorkshopService.instance;
    return ListenableBuilder(
      listenable: workshop,
      builder: (BuildContext context, Widget? _) =>
          _buildStyle(workshop.seekbarStyle),
    );
  }

  Widget _buildStyle(SeekbarStyle style) {
    return switch (style) {
      SeekbarStyle.win95Blocks => Win95ProgressBar(
        position: position,
        duration: duration,
        enabled: enabled,
        onSeek: onSeek,
      ),
      SeekbarStyle.waveform => _WaveformSeekbar(
        position: position,
        duration: duration,
        enabled: enabled,
        isPlaying: isPlaying,
        onSeek: onSeek,
      ),
      SeekbarStyle.neonLine => _NeonLineSeekbar(
        position: position,
        duration: duration,
        enabled: enabled,
        onSeek: onSeek,
      ),
    };
  }
}

double _progressFor(Duration position, Duration duration) {
  if (duration.inMilliseconds <= 0) return 0.0;
  return (position.inMilliseconds / duration.inMilliseconds)
      .clamp(0.0, 1.0)
      .toDouble();
}

class _WaveformSeekbar extends StatefulWidget {
  const _WaveformSeekbar({
    required this.position,
    required this.duration,
    required this.enabled,
    required this.isPlaying,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;
  final bool enabled;
  final bool isPlaying;
  final ValueChanged<double> onSeek;

  @override
  State<_WaveformSeekbar> createState() => _WaveformSeekbarState();
}

class _WaveformSeekbarState extends State<_WaveformSeekbar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _phaseController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _WaveformSeekbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying ||
        oldWidget.enabled != widget.enabled) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    if (widget.isPlaying && widget.enabled) {
      if (!_phaseController.isAnimating) {
        _phaseController.repeat();
      }
    } else if (_phaseController.isAnimating) {
      _phaseController.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _phaseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double progress = _progressFor(widget.position, widget.duration);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _SeekHeaderRow(
          colors: colors,
          tag: 'WAVEFORM.SYS',
          enabled: widget.enabled,
          progress: progress,
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;

            void seekAt(double localX) {
              if (!widget.enabled || width <= 0) return;
              final double fraction = (localX / width).clamp(0.0, 1.0);
              widget.onSeek(fraction);
            }

            return Semantics(
              label: 'Playback waveform position',
              value:
                  '${formatDuration(widget.position)} of ${formatDuration(widget.duration)}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails d) => seekAt(d.localPosition.dx),
                onHorizontalDragStart: (DragStartDetails d) =>
                    seekAt(d.localPosition.dx),
                onHorizontalDragUpdate: (DragUpdateDetails d) =>
                    seekAt(d.localPosition.dx),
                child: SizedBox(
                  height: 30,
                  width: double.infinity,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _WaveformPainter(
                        progress: progress,
                        enabled: widget.enabled,
                        isPlaying: widget.isPlaying,
                        phase: _phaseController,
                        activeColor: colors.accentCyan,
                        headColor: colors.accentPink,
                        inactiveColor: colors.hairline,
                        bgColor: colors.bgOverlay,
                        textPrimary: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        _SeekFooterRow(
          colors: colors,
          position: widget.position,
          duration: widget.duration,
          enabled: widget.enabled,
          statusLabel: widget.isPlaying ? 'SIGNAL // LIVE' : 'SIGNAL // HOLD',
        ),
      ],
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter({
    required this.progress,
    required this.enabled,
    required this.isPlaying,
    required this.phase,
    required this.activeColor,
    required this.headColor,
    required this.inactiveColor,
    required this.bgColor,
    required this.textPrimary,
  }) : super(repaint: phase);

  final double progress;
  final bool enabled;
  final bool isPlaying;
  final Animation<double> phase;
  final Color activeColor;
  final Color headColor;
  final Color inactiveColor;
  final Color bgColor;
  final Color textPrimary;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final Rect frame = Offset.zero & size;
    canvas.drawRect(
      frame,
      Paint()..color = bgColor.withValues(alpha: 0.7),
    );
    canvas.drawRect(
      frame.deflate(0.5),
      Paint()
        ..color = inactiveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    final double midY = size.height / 2;
    final double usableWidth = math.max(1.0, size.width - 12);
    final int barCount = (usableWidth / 5.5).floor().clamp(24, 68);
    final double step = usableWidth / barCount;
    final double playheadX = 6 + usableWidth * progress;
    final double t = phase.value * 2 * math.pi;

    // Subtle center baseline.
    canvas.drawLine(
      Offset(6, midY),
      Offset(size.width - 6, midY),
      Paint()
        ..color = inactiveColor
        ..strokeWidth = 0.8,
    );

    final Paint activePaint = Paint()
      ..color = enabled ? activeColor : activeColor.withValues(alpha: 0.3)
      ..strokeCap = StrokeCap.square
      ..strokeWidth = math.max(2.0, step * 0.52);

    final Paint inactivePaint = Paint()
      ..color = textPrimary.withValues(alpha: 0.2)
      ..strokeCap = StrokeCap.square
      ..strokeWidth = math.max(2.0, step * 0.46);

    final Path wavePath = Path();

    for (int i = 0; i < barCount; i++) {
      final double norm = barCount <= 1 ? 0.0 : i / (barCount - 1);
      final double x = 6 + norm * usableWidth;
      final bool isPlayed = x <= playheadX;

      // Deterministic harmonic profile + live ripple on played bars.
      final double baseEnvelope =
          0.32 +
          0.32 * math.sin(norm * math.pi * 6.5 + 0.6).abs() +
          0.26 * math.cos(norm * math.pi * 15.0 + 1.4).abs();
      final double liveRipple = isPlaying && isPlayed
          ? 0.16 * math.sin(t * 2 + i * 0.55)
          : 0.0;
      final double amp = (baseEnvelope + liveRipple).clamp(0.16, 0.94);
      final double halfH = amp * (size.height * 0.40);

      canvas.drawLine(
        Offset(x, midY - halfH),
        Offset(x, midY + halfH),
        isPlayed ? activePaint : inactivePaint,
      );

      final double sineY =
          midY + math.sin(norm * math.pi * 8 + (isPlaying ? t : 0)) *
              (size.height * 0.24 * baseEnvelope);
      if (i == 0) {
        wavePath.moveTo(x, sineY);
      } else {
        wavePath.lineTo(x, sineY);
      }
    }

    // Soft neon sine trace across the waveform.
    canvas.drawPath(
      wavePath,
      Paint()
        ..color = activeColor.withValues(alpha: enabled ? 0.35 : 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Glowing playhead cursor.
    if (enabled) {
      canvas.drawLine(
        Offset(playheadX, 3),
        Offset(playheadX, size.height - 3),
        Paint()
          ..color = headColor.withValues(alpha: 0.92)
          ..strokeWidth = 1.8,
      );
      canvas.drawCircle(
        Offset(playheadX, midY),
        3.2,
        Paint()..color = textPrimary,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.enabled != enabled ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.headColor != headColor ||
        oldDelegate.inactiveColor != inactiveColor ||
        oldDelegate.bgColor != bgColor;
  }
}

class _NeonLineSeekbar extends StatelessWidget {
  const _NeonLineSeekbar({
    required this.position,
    required this.duration,
    required this.enabled,
    required this.onSeek,
  });

  final Duration position;
  final Duration duration;
  final bool enabled;
  final ValueChanged<double> onSeek;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double progress = _progressFor(position, duration);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _SeekHeaderRow(
          colors: colors,
          tag: 'LASER.TRACK',
          enabled: enabled,
          progress: progress,
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final double width = constraints.maxWidth;

            void seekAt(double localX) {
              if (!enabled || width <= 0) return;
              final double fraction = (localX / width).clamp(0.0, 1.0);
              onSeek(fraction);
            }

            return Semantics(
              label: 'Playback laser position',
              value: '${formatDuration(position)} of ${formatDuration(duration)}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (TapDownDetails d) => seekAt(d.localPosition.dx),
                onHorizontalDragStart: (DragStartDetails d) =>
                    seekAt(d.localPosition.dx),
                onHorizontalDragUpdate: (DragUpdateDetails d) =>
                    seekAt(d.localPosition.dx),
                child: SizedBox(
                  height: 26,
                  width: double.infinity,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _NeonLinePainter(
                        progress: progress,
                        enabled: enabled,
                        accentCyan: colors.accentCyan,
                        accentPink: colors.accentPink,
                        trackColor: colors.hairline,
                        textPrimary: colors.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        _SeekFooterRow(
          colors: colors,
          position: position,
          duration: duration,
          enabled: enabled,
          statusLabel: enabled ? 'BEAM // LOCKED' : 'NO SIGNAL',
        ),
      ],
    );
  }
}

class _NeonLinePainter extends CustomPainter {
  const _NeonLinePainter({
    required this.progress,
    required this.enabled,
    required this.accentCyan,
    required this.accentPink,
    required this.trackColor,
    required this.textPrimary,
  });

  final double progress;
  final bool enabled;
  final Color accentCyan;
  final Color accentPink;
  final Color trackColor;
  final Color textPrimary;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    const double pad = 7.0;
    final double midY = size.height / 2;
    final double usable = math.max(1.0, size.width - pad * 2);
    final double thumbX = pad + usable * progress;

    // Inactive laser rail.
    canvas.drawLine(
      Offset(pad, midY),
      Offset(size.width - pad, midY),
      Paint()
        ..color = textPrimary.withValues(alpha: 0.16)
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    // Subtle tick notches along track.
    final Paint tickPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 1.0;
    for (int i = 0; i <= 8; i++) {
      final double tx = pad + usable * (i / 8);
      canvas.drawLine(
        Offset(tx, midY + 5),
        Offset(tx, midY + (i % 4 == 0 ? 9 : 7)),
        tickPaint,
      );
    }

    // Glowing active laser beam.
    if (progress > 0) {
      canvas.drawLine(
        Offset(pad, midY),
        Offset(thumbX, midY),
        Paint()
          ..color = accentCyan.withValues(alpha: enabled ? 0.38 : 0.12)
          ..strokeWidth = 7.5
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
      canvas.drawLine(
        Offset(pad, midY),
        Offset(thumbX, midY),
        Paint()
          ..color = enabled ? accentCyan : accentCyan.withValues(alpha: 0.35)
          ..strokeWidth = 2.6
          ..strokeCap = StrokeCap.round,
      );
    }

    // Rotated neon diamond thumb.
    const double r = 6.0;
    final Path diamond = Path()
      ..moveTo(thumbX, midY - r)
      ..lineTo(thumbX + r, midY)
      ..lineTo(thumbX, midY + r)
      ..lineTo(thumbX - r, midY)
      ..close();

    if (enabled) {
      canvas.drawPath(
        diamond,
        Paint()
          ..color = accentPink.withValues(alpha: 0.5)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
      );
    }
    canvas.drawPath(
      diamond,
      Paint()..color = enabled ? textPrimary : textPrimary.withValues(alpha: 0.4),
    );
    canvas.drawPath(
      diamond,
      Paint()
        ..color = enabled ? accentCyan : trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _NeonLinePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.enabled != enabled ||
        oldDelegate.accentCyan != accentCyan ||
        oldDelegate.accentPink != accentPink ||
        oldDelegate.trackColor != trackColor;
  }
}

class _SeekHeaderRow extends StatelessWidget {
  const _SeekHeaderRow({
    required this.colors,
    required this.tag,
    required this.enabled,
    required this.progress,
  });

  final NeonColors colors;
  final String tag;
  final bool enabled;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Row(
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
          tag,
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
    );
  }
}

class _SeekFooterRow extends StatelessWidget {
  const _SeekFooterRow({
    required this.colors,
    required this.position,
    required this.duration,
    required this.enabled,
    required this.statusLabel,
  });

  final NeonColors colors;
  final Duration position;
  final Duration duration;
  final bool enabled;
  final String statusLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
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
          enabled ? statusLabel : 'NO SIGNAL',
          style: AppType.mono(
            size: 8,
            color: colors.textSecondary,
            letterSpacing: 0.8,
          ),
        ),
      ],
    );
  }
}
