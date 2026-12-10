import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Layered CRT / signal-noise backdrop used by library and tool screens.
class AtmosphereBackground extends StatelessWidget {
  const AtmosphereBackground({
    super.key,
    this.showGrid = true,
    this.subtle = false,
  });

  final bool showGrid;
  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Color background = Theme.of(context).scaffoldBackgroundColor;
    final bool contrast = colors.isContrast;

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: background),
          Positioned(
            top: -170,
            right: -130,
            child: _Glow(
              color: colors.accentCyan,
              size: contrast ? 460 : 420,
              opacity: contrast ? 0.11 : (subtle ? 0.03 : 0.05),
            ),
          ),
          Positioned(
            bottom: -190,
            left: -150,
            child: _Glow(
              color: colors.accentPink,
              size: contrast ? 460 : 430,
              opacity: contrast ? 0.08 : (subtle ? 0.02 : 0.035),
            ),
          ),
          if (colors.isBlackwall)
            _BlackwallWall(subtle: subtle)
          else if (showGrid)
            RepaintBoundary(
              child: CustomPaint(
                painter: _GridPainter(
                  accentCyan: colors.accentCyan,
                  accentPink: colors.accentPink,
                  isContrast: contrast,
                ),
              ),
            ),
          ScanlineOverlay(subtle: subtle),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color, required this.size, required this.opacity});

  final Color color;
  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: <Color>[
              color.withValues(alpha: opacity),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }
}

/// A barely-there horizontal scanline layer.
class ScanlineOverlay extends StatelessWidget {
  const ScanlineOverlay({super.key, this.subtle = false});

  final bool subtle;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return IgnorePointer(
      child: SizedBox.expand(
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _ScanlinePainter(
              textPrimary: colors.textPrimary,
              accentCyan: colors.accentCyan,
              subtle: subtle,
              isContrast: colors.isContrast,
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({
    required this.accentCyan,
    required this.accentPink,
    this.isContrast = false,
  });

  final Color accentCyan;
  final Color accentPink;
  final bool isContrast;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint grid = Paint()
      ..color = accentCyan.withValues(alpha: isContrast ? 0.045 : 0.02)
      ..strokeWidth = 0.7;
    const double step = 44;

    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final Paint axis = Paint()
      ..color = accentPink.withValues(alpha: isContrast ? 0.07 : 0.03)
      ..strokeWidth = 0.8;
    final Offset focus = Offset(size.width * 0.82, size.height * 0.2);
    canvas.drawLine(
      Offset(focus.dx, focus.dy - 22),
      Offset(focus.dx, focus.dy + 22),
      axis,
    );
    canvas.drawLine(
      Offset(focus.dx - 22, focus.dy),
      Offset(focus.dx + 22, focus.dy),
      axis,
    );
    canvas.drawCircle(focus, 5, axis);
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) {
    return oldDelegate.accentCyan != accentCyan ||
        oldDelegate.accentPink != accentPink ||
        oldDelegate.isContrast != isContrast;
  }
}

class _ScanlinePainter extends CustomPainter {
  const _ScanlinePainter({
    required this.textPrimary,
    required this.accentCyan,
    required this.subtle,
    this.isContrast = false,
  });

  final Color textPrimary;
  final Color accentCyan;
  final bool subtle;
  final bool isContrast;

  @override
  void paint(Canvas canvas, Size size) {
    final double step = isContrast ? (subtle ? 5 : 4) : (subtle ? 8 : 6);
    final double lineAlpha = isContrast
        ? (subtle ? 0.032 : 0.045)
        : (subtle ? 0.01 : 0.015);
    final Paint line = Paint()
      ..color = textPrimary.withValues(alpha: lineAlpha)
      ..strokeWidth = 1;

    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }

    if (isContrast || !subtle) {
      final double sweepY = size.height * 0.37;
      if (isContrast) {
        final Rect glareRect = Rect.fromLTWH(0, sweepY - 22, size.width, 44);
        final Paint glareBand = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              accentCyan.withValues(alpha: 0),
              accentCyan.withValues(alpha: subtle ? 0.045 : 0.07),
              accentCyan.withValues(alpha: 0),
            ],
          ).createShader(glareRect);
        canvas.drawRect(glareRect, glareBand);
      }
      final Paint sweep = Paint()
        ..color = accentCyan.withValues(
          alpha: isContrast ? (subtle ? 0.08 : 0.12) : 0.025,
        )
        ..strokeWidth = isContrast ? 1.4 : 1.2;
      canvas.drawLine(Offset(0, sweepY), Offset(size.width, sweepY), sweep);
    }
  }

  @override
  bool shouldRepaint(covariant _ScanlinePainter oldDelegate) {
    return oldDelegate.textPrimary != textPrimary ||
        oldDelegate.accentCyan != accentCyan ||
        oldDelegate.subtle != subtle ||
        oldDelegate.isContrast != isContrast;
  }
}

/// Calm Blackwall "digital barrier": deterministic vertical threads and 6
/// breathing glyphs with zero per-frame flicker.
class _BlackwallWall extends StatefulWidget {
  const _BlackwallWall({this.subtle = false});

  final bool subtle;

  @override
  State<_BlackwallWall> createState() => _BlackwallWallState();
}

class _BlackwallWallState extends State<_BlackwallWall>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _BlackwallWallPainter(
          colors: colors,
          animation: _controller,
          subtle: widget.subtle,
        ),
      ),
    );
  }
}

class _BlackwallWallPainter extends CustomPainter {
  _BlackwallWallPainter({
    required this.colors,
    required this.animation,
    required this.subtle,
  }) : super(repaint: animation);

  final NeonColors colors;
  final Animation<double> animation;
  final bool subtle;

  static const List<String> _glyphs = <String>[
    '黒', '壁', '紅', '電', '網', '界', '禁', '断', '破', '孤', '血', '染', '零', '影',
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random random = math.Random(42);
    final double t = animation.value;
    final double phase = t * 2 * math.pi;
    final bool contrast = colors.isContrast;

    // Breathing crimson aura along the edges in Contrast Blackwall mode.
    if (contrast) {
      final double globalBreath = 0.5 + 0.5 * math.sin(phase);
      final Rect fullRect = Offset.zero & size;
      final Paint aura = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            colors.accentCyan.withValues(alpha: 0.08 + globalBreath * 0.08),
            Colors.transparent,
            colors.accentPink.withValues(alpha: 0.06 + globalBreath * 0.07),
          ],
          stops: const <double>[0.0, 0.48, 1.0],
        ).createShader(fullRect);
      canvas.drawRect(fullRect, aura);
    }

    // Deterministic vertical digital-barrier threads with breathing pulse.
    double x = 8;
    int barIndex = 0;
    while (x < size.width) {
      final double width =
          (contrast ? 1.0 : 0.8) + random.nextDouble() * (contrast ? 1.7 : 1.1);
      final double offsetPhase = random.nextDouble() * 2 * math.pi;
      final double breath =
          0.5 + 0.5 * math.sin(phase + offsetPhase + barIndex * 0.45);
      final double alpha = contrast
          ? (subtle ? 0.07 + breath * 0.08 : 0.09 + breath * 0.11)
          : (subtle ? 0.02 + breath * 0.018 : 0.02 + breath * 0.025);
      if (contrast && barIndex.isEven) {
        final Paint glare = Paint()
          ..color = colors.accentCyan.withValues(alpha: alpha * 0.4)
          ..strokeWidth = width * 4.5;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), glare);
      }
      final Paint paint = Paint()
        ..color = colors.accentCyan.withValues(alpha: alpha)
        ..strokeWidth = width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      x += (contrast ? 16 : 22) + random.nextDouble() * 18;
      barIndex++;
    }

    if (contrast) {
      // Live Blackwall cascade: falling crimson glyphs with vertical trails
      // and breathing glow.
      const int streamCount = 16;
      final double span = size.height + 80;
      for (int i = 0; i < streamCount; i++) {
        final double gx =
            0.04 * size.width + random.nextDouble() * size.width * 0.90;
        final double startY = random.nextDouble() * span;
        final double speed = 1 + (i % 3); // integer loops stay seamless on repeat
        final double gy = (startY + t * speed * span) % span - 40;
        final int baseGlyphIndex = random.nextInt(_glyphs.length);
        final int glyphShift = (t * 6).floor();
        final String glyph =
            _glyphs[(baseGlyphIndex + glyphShift) % _glyphs.length];
        final double fontSize = 13 + random.nextDouble() * 13;
        final double breath = 0.5 + 0.5 * math.sin(phase * 2 + i * 0.9);
        final double headAlpha = (subtle ? 0.14 : 0.22) + breath * 0.14;

        // Vertical falling red light trail behind the glyph.
        final double trailLen = 36 + (i % 4) * 16;
        final Rect trailRect = Rect.fromLTWH(
          gx + fontSize * 0.35,
          gy - trailLen,
          2.0,
          trailLen,
        );
        final Paint trailPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              colors.accentCyan.withValues(alpha: 0),
              colors.accentCyan.withValues(alpha: headAlpha * 0.65),
            ],
          ).createShader(trailRect);
        canvas.drawRect(trailRect, trailPaint);

        // Glowing falling kanji head.
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: glyph,
            style: AppType.mono(
              size: fontSize,
              color: colors.accentCyan.withValues(alpha: headAlpha),
              shadows: <Shadow>[
                Shadow(
                  color: colors.accentCyan.withValues(alpha: headAlpha * 0.9),
                  blurRadius: 12,
                ),
              ],
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(gx, gy));
      }

      // Traveling crimson energy sweep across the Blackwall barrier.
      final double sweepY = (t * size.height) % size.height;
      final Rect sweepBand = Rect.fromLTWH(0, sweepY - 26, size.width, 52);
      final Paint sweepGlow = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            colors.accentCyan.withValues(alpha: 0),
            colors.accentCyan.withValues(alpha: subtle ? 0.08 : 0.13),
            colors.accentCyan.withValues(alpha: 0),
          ],
        ).createShader(sweepBand);
      canvas.drawRect(sweepBand, sweepGlow);
      canvas.drawLine(
        Offset(0, sweepY),
        Offset(size.width, sweepY),
        Paint()
          ..color = colors.accentCyan.withValues(alpha: subtle ? 0.16 : 0.24)
          ..strokeWidth = 1.4,
      );
    } else {
      // Soft Blackwall: 6 deterministic, calmly breathing glyphs.
      const int count = 6;
      for (int i = 0; i < count; i++) {
        final double gx =
            0.08 * size.width + random.nextDouble() * size.width * 0.82;
        final double gy =
            0.08 * size.height + random.nextDouble() * size.height * 0.82;
        final String glyph = _glyphs[random.nextInt(_glyphs.length)];
        final double fontSize = 15 + random.nextDouble() * 14;
        final double glyphPhase = random.nextDouble() * 2 * math.pi;
        final double breath = 0.5 + 0.5 * math.sin(phase + glyphPhase);
        final double alpha = 0.02 + breath * 0.025;

        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: glyph,
            style: AppType.mono(
              size: fontSize,
              color: colors.accentPink.withValues(alpha: alpha),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(gx, gy));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BlackwallWallPainter oldDelegate) {
    return oldDelegate.colors != colors || oldDelegate.subtle != subtle;
  }
}
