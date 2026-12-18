import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../models/dsp_profile.dart';
import '../services/dsp_filter_builder.dart';
import '../theme/app_theme.dart';

/// 60fps cyberdeck segmented-LED spectrum visualizer with gravity peak-hold
/// caps and subtle RGB chromatic slice jitter on strong peaks.
class GlitchSpectrumVisualizer extends StatefulWidget {
  const GlitchSpectrumVisualizer({
    super.key,
    required this.isPlaying,
    required this.bands,
    this.playbackSpeed = 1.0,
    this.height = 84,
    this.barCount = 28,
    this.enabled = true,
  });

  final bool isPlaying;
  final List<double> bands;
  final double playbackSpeed;
  final double height;
  final int barCount;
  final bool enabled;

  @override
  State<GlitchSpectrumVisualizer> createState() =>
      _GlitchSpectrumVisualizerState();
}

class _GlitchSpectrumVisualizerState extends State<GlitchSpectrumVisualizer>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final ValueNotifier<int> _frameNotifier = ValueNotifier<int>(0);

  Duration _lastElapsed = Duration.zero;
  double _phase = 0.0;
  double _glitchIntensity = 0.0;

  late List<double> _levels;
  late List<double> _peaks;
  late List<double> _peakVel;
  late List<double> _peakHold;
  late List<double> _barSeed;

  int get _effectiveBarCount => widget.barCount.clamp(6, 64);

  @override
  void initState() {
    super.initState();
    _initBuffers(_effectiveBarCount);
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant GlitchSpectrumVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.barCount != widget.barCount) {
      _initBuffers(_effectiveBarCount);
    }
  }

  void _initBuffers(int count) {
    _levels = List<double>.filled(count, 0.12);
    _peaks = List<double>.filled(count, 0.14);
    _peakVel = List<double>.filled(count, 0.0);
    _peakHold = List<double>.filled(count, 0.0);
    _barSeed = List<double>.generate(
      count,
      (int i) => (i * 1.61803398875) % 1.0,
    );
  }

  void _onTick(Duration elapsed) {
    final Duration delta = _lastElapsed == Duration.zero
        ? const Duration(milliseconds: 16)
        : elapsed - _lastElapsed;
    _lastElapsed = elapsed;

    final double dt = (delta.inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    final double speed = DspFilterBuilder.effectiveSpeed(widget.playbackSpeed);
    final int count = _levels.length;
    final List<double> normalizedBands = normalizeDspBands(widget.bands);

    _phase += dt * (widget.isPlaying ? speed : 0.45);

    double maxPeak = 0.0;
    final double beatPulse = math.pow(
      0.5 + 0.5 * math.sin(_phase * 5.2),
      3.0,
    ).toDouble();
    final double subGroove = 0.5 + 0.5 * math.sin(_phase * 2.6 + 0.8);

    for (int i = 0; i < count; i++) {
      final double u = count <= 1 ? 0.0 : i / (count - 1);
      final double bandPos = u * (kDspBandCount - 1);
      final int lowIdx = bandPos.floor().clamp(0, kDspBandCount - 1);
      final int highIdx = bandPos.ceil().clamp(0, kDspBandCount - 1);
      final double frac = bandPos - lowIdx;
      final double rawDb =
          normalizedBands[lowIdx] * (1.0 - frac) +
          normalizedBands[highIdx] * frac;
      final double effectiveDb = widget.enabled ? rawDb : rawDb * 0.25;
      final double eqWeight = (1.0 + (effectiveDb / 12.0) * 0.48).clamp(
        0.30,
        1.56,
      );

      final double seed = _barSeed[i];
      final double target;
      if (widget.isPlaying) {
        final double bassZone = (1.0 - (u / 0.36)).clamp(0.0, 1.0);
        final double midZone = math.exp(-math.pow((u - 0.48) / 0.24, 2.0));
        final double highZone = ((u - 0.60) / 0.40).clamp(0.0, 1.0);

        final double w1 =
            0.5 + 0.5 * math.sin(_phase * (4.1 + seed * 3.8) + i * 0.65);
        final double w2 =
            0.5 + 0.5 * math.cos(_phase * (7.3 + seed * 5.1) - i * 1.15);
        final double shimmer =
            0.5 + 0.5 * math.sin(_phase * (13.0 + seed * 6.0) + i * 2.3);

        final double baseEnergy =
            0.22 +
            bassZone * (0.36 * beatPulse + 0.16 * subGroove) +
            midZone * (0.28 * w1 + 0.16 * w2) +
            highZone * (0.22 * w2 + 0.16 * shimmer) +
            0.10 * w1;

        target = (baseEnergy * eqWeight).clamp(0.06, 0.98);
      } else {
        final double breathe =
            0.10 + 0.045 * math.sin(_phase * 1.5 + u * 4.4 + seed * 2.0);
        final double curveHint = 0.78 + (eqWeight - 1.0) * 0.35;
        target = (breathe * curveHint).clamp(0.05, 0.28);
      }

      final double current = _levels[i];
      final double rate = widget.isPlaying
          ? (target > current ? 22.0 : 9.5)
          : 5.0;
      final double blend = 1.0 - math.exp(-rate * dt);
      final double nextLevel = current + (target - current) * blend;
      _levels[i] = nextLevel;

      if (nextLevel >= _peaks[i]) {
        _peaks[i] = nextLevel;
        _peakVel[i] = 0.0;
        _peakHold[i] = widget.isPlaying ? 0.16 : 0.08;
      } else {
        if (_peakHold[i] > 0.0) {
          _peakHold[i] = math.max(0.0, _peakHold[i] - dt);
        } else {
          _peakVel[i] += 1.45 * dt;
          _peaks[i] = math.max(nextLevel, _peaks[i] - _peakVel[i] * dt);
        }
      }

      if (_peaks[i] > maxPeak) {
        maxPeak = _peaks[i];
      }
    }

    if (widget.isPlaying && maxPeak > 0.74) {
      final double rawIntensity = ((maxPeak - 0.74) / 0.24).clamp(0.0, 1.0);
      _glitchIntensity = _glitchIntensity * 0.45 + rawIntensity * 0.55;
    } else {
      _glitchIntensity = math.max(0.0, _glitchIntensity - dt * 5.0);
    }

    _frameNotifier.value = _frameNotifier.value + 1;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frameNotifier.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgOverlay,
            border: Border.all(
              color: colors.accentCyan.withValues(
                alpha: widget.enabled ? (contrast ? 0.65 : 0.34) : 0.16,
              ),
              width: 1,
            ),
            boxShadow: contrast && widget.isPlaying && widget.enabled
                ? <BoxShadow>[
                    BoxShadow(
                      color: colors.accentCyan.withValues(alpha: 0.16),
                      blurRadius: 16,
                      spreadRadius: 0,
                    ),
                  ]
                : null,
          ),
          child: ClipRect(
            child: CustomPaint(
              painter: _GlitchSpectrumPainter(
                repaint: _frameNotifier,
                levels: _levels,
                peaks: _peaks,
                colors: colors,
                isPlaying: widget.isPlaying,
                enabled: widget.enabled,
                phaseGetter: () => _phase,
                glitchIntensityGetter: () => _glitchIntensity,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlitchSpectrumPainter extends CustomPainter {
  _GlitchSpectrumPainter({
    required Listenable repaint,
    required this.levels,
    required this.peaks,
    required this.colors,
    required this.isPlaying,
    required this.enabled,
    required this.phaseGetter,
    required this.glitchIntensityGetter,
  }) : super(repaint: repaint);

  final List<double> levels;
  final List<double> peaks;
  final NeonColors colors;
  final bool isPlaying;
  final bool enabled;
  final double Function() phaseGetter;
  final double Function() glitchIntensityGetter;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || levels.isEmpty) return;

    final double phase = phaseGetter();
    final double glitch = glitchIntensityGetter();
    final bool contrast = colors.isContrast;
    final double activeOpacity = enabled ? 1.0 : 0.42;

    // 1. Subtle recessed CRT background & horizontal reference grid.
    final Paint gridPaint = Paint()
      ..color = colors.textPrimary.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height * 0.5),
      Offset(size.width, size.height * 0.5),
      gridPaint,
    );

    final Paint scanlinePaint = Paint()
      ..color = colors.textPrimary.withValues(alpha: contrast ? 0.05 : 0.03);
    for (double y = 2; y < size.height; y += 4) {
      canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), scanlinePaint);
    }

    // 2. Segmented block LED bars.
    const double padX = 6.0;
    const double padY = 6.0;
    final double innerW = math.max(1.0, size.width - padX * 2);
    final double innerH = math.max(1.0, size.height - padY * 2);
    final int barCount = levels.length;

    final double barGap = innerW / barCount > 7 ? 2.0 : 1.0;
    final double barWidth = math.max(
      1.5,
      (innerW - barGap * (barCount - 1)) / barCount,
    );

    final int segments = (innerH / 5.5).floor().clamp(8, 16);
    const double segGap = 1.6;
    final double segHeight = math.max(
      1.5,
      (innerH - segGap * (segments - 1)) / segments,
    );

    final Paint ghostPaint = Paint()
      ..color = colors.textPrimary.withValues(alpha: 0.045);
    final Paint segPaint = Paint();
    final Paint peakPaint = Paint();
    final Paint chromaLeftPaint = Paint();
    final Paint chromaRightPaint = Paint();

    for (int i = 0; i < barCount; i++) {
      final double x = padX + i * (barWidth + barGap);
      final double level = levels[i].clamp(0.0, 1.0);
      final double peak = peaks[i].clamp(0.0, 1.0);
      final int litSegments = (level * segments).round().clamp(0, segments);
      final int peakIndex = (peak * segments).floor().clamp(0, segments - 1);

      final bool barHot = isPlaying && glitch > 0.18 && peak > 0.72;
      final double jitterX = barHot
          ? math.sin(phase * 47.0 + i * 3.1) * 1.6 * glitch
          : 0.0;

      for (int s = 0; s < segments; s++) {
        final double y =
            padY + innerH - (s + 1) * segHeight - s * segGap;
        final Rect cell = Rect.fromLTWH(x, y, barWidth, segHeight);

        if (s < litSegments) {
          final double ratio = segments <= 1 ? 0.0 : s / (segments - 1);
          final Color baseColor;
          if (ratio < 0.58) {
            baseColor = colors.accentCyan;
          } else if (ratio < 0.84) {
            final double t = (ratio - 0.58) / 0.26;
            baseColor = Color.lerp(colors.accentCyan, colors.accentPink, t)!;
          } else {
            baseColor = colors.accentPink;
          }

          final double cellAlpha = (0.72 + ratio * 0.28) * activeOpacity;
          final Rect litRect =
              barHot && s >= litSegments - 2 ? cell.shift(Offset(jitterX, 0)) : cell;

          if (barHot && s == litSegments - 1) {
            final double shift = 2.0 * glitch;
            chromaLeftPaint.color = (colors.isBlackwall
                    ? colors.textPrimary
                    : colors.accentCyan)
                .withValues(alpha: 0.34 * activeOpacity);
            chromaRightPaint.color = colors.accentPink.withValues(
              alpha: 0.38 * activeOpacity,
            );
            canvas.drawRect(litRect.shift(Offset(-shift, 0)), chromaLeftPaint);
            canvas.drawRect(litRect.shift(Offset(shift, 0)), chromaRightPaint);
          }

          segPaint.color = baseColor.withValues(alpha: cellAlpha);
          canvas.drawRect(litRect, segPaint);
        } else {
          canvas.drawRect(cell, ghostPaint);
        }
      }

      // Gravity peak-hold neon cap.
      if (peak > 0.03) {
        final double peakY =
            padY + innerH - (peakIndex + 1) * segHeight - peakIndex * segGap;
        final Rect peakRect = Rect.fromLTWH(
          x + jitterX * 0.7,
          peakY,
          barWidth,
          math.min(segHeight, 2.6),
        );
        peakPaint.color = (peak > 0.78 ? colors.textPrimary : colors.accentPink)
            .withValues(alpha: (isPlaying ? 0.95 : 0.55) * activeOpacity);
        canvas.drawRect(peakRect, peakPaint);
      }
    }

    // 3. Subtle RGB chromatic horizontal glitch slices on strong peaks.
    if (isPlaying && enabled && glitch > 0.22) {
      final int sliceCount = glitch > 0.65 ? 2 : 1;
      for (int k = 0; k < sliceCount; k++) {
        final double hash =
            0.5 + 0.5 * math.sin(phase * (29.0 + k * 17.0) + k * 4.3);
        final double sliceY = padY + hash * (innerH - 4.0);
        final double sliceH = 1.5 + (k == 0 ? 1.5 : 1.0) * glitch;
        final double offset =
            (k.isEven ? 1.0 : -1.0) * (2.5 + 4.0 * glitch);

        final Color primarySlice = colors.isBlackwall
            ? colors.accentCyan
            : colors.accentPink;
        final Color secondarySlice = colors.isBlackwall
            ? colors.textPrimary
            : colors.accentCyan;

        canvas.drawRect(
          Rect.fromLTWH(
            math.max(0.0, offset),
            sliceY,
            size.width * 0.72,
            sliceH,
          ),
          Paint()..color = primarySlice.withValues(alpha: 0.24 * glitch),
        );
        canvas.drawRect(
          Rect.fromLTWH(
            math.max(0.0, size.width * 0.18 - offset),
            sliceY + 1.0,
            size.width * 0.65,
            1.2,
          ),
          Paint()..color = secondarySlice.withValues(alpha: 0.22 * glitch),
        );
      }
    }

    // 4. Crisp cyberdeck corner ticks matching GlitchCover.
    const double tickLen = 8.0;
    const double tickThick = 1.5;
    final Paint tickPaint = Paint()
      ..color = colors.accentCyan.withValues(alpha: 0.75 * activeOpacity);

    canvas.drawRect(const Rect.fromLTWH(0, 0, tickLen, tickThick), tickPaint);
    canvas.drawRect(const Rect.fromLTWH(0, 0, tickThick, tickLen), tickPaint);
    canvas.drawRect(
      Rect.fromLTWH(size.width - tickLen, 0, tickLen, tickThick),
      tickPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(size.width - tickThick, 0, tickThick, tickLen),
      tickPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - tickThick, tickLen, tickThick),
      tickPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height - tickLen, tickThick, tickLen),
      tickPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width - tickLen,
        size.height - tickThick,
        tickLen,
        tickThick,
      ),
      tickPaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(
        size.width - tickThick,
        size.height - tickLen,
        tickThick,
        tickLen,
      ),
      tickPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GlitchSpectrumPainter oldDelegate) {
    return oldDelegate.colors != colors ||
        oldDelegate.isPlaying != isPlaying ||
        oldDelegate.enabled != enabled ||
        oldDelegate.levels.length != levels.length;
  }
}
