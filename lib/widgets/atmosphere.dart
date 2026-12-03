import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Layered CRT / signal-noise backdrop used by the library screen.
class AtmosphereBackground extends StatelessWidget {
  const AtmosphereBackground({super.key, this.showGrid = true});

  final bool showGrid;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Color background = Theme.of(context).scaffoldBackgroundColor;

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: background),
          Positioned(
            top: -170,
            right: -130,
            child: _Glow(color: colors.accentCyan, size: 420, opacity: 0.075),
          ),
          Positioned(
            bottom: -190,
            left: -150,
            child: _Glow(color: colors.accentPink, size: 430, opacity: 0.055),
          ),
          if (colors.isBlackwall)
            const _BlackwallWall()
          else if (showGrid)
            RepaintBoundary(
              child: CustomPaint(
                painter: _GridPainter(
                  accentCyan: colors.accentCyan,
                  accentPink: colors.accentPink,
                ),
              ),
            ),
          const ScanlineOverlay(),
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
  const ScanlineOverlay({super.key});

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
            ),
          ),
        ),
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({required this.accentCyan, required this.accentPink});

  final Color accentCyan;
  final Color accentPink;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint grid = Paint()
      ..color = accentCyan.withValues(alpha: 0.032)
      ..strokeWidth = 0.7;
    const double step = 44;

    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final Paint axis = Paint()
      ..color = accentPink.withValues(alpha: 0.05)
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
        oldDelegate.accentPink != accentPink;
  }
}

class _ScanlinePainter extends CustomPainter {
  const _ScanlinePainter({required this.textPrimary, required this.accentCyan});

  final Color textPrimary;
  final Color accentCyan;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..color = textPrimary.withValues(alpha: 0.023)
      ..strokeWidth = 1;

    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }

    final Paint sweep = Paint()
      ..color = accentCyan.withValues(alpha: 0.035)
      ..strokeWidth = 1.5;
    final double sweepY = size.height * 0.37;
    canvas.drawLine(Offset(0, sweepY), Offset(size.width, sweepY), sweep);
  }

  @override
  bool shouldRepaint(covariant _ScanlinePainter oldDelegate) {
    return oldDelegate.textPrimary != textPrimary ||
        oldDelegate.accentCyan != accentCyan;
  }
}

/// Blackwall "digital barrier": thin red vertical bars, faint red glyphs and
/// a slow flicker, animated so the wall feels alive.
class _BlackwallWall extends StatefulWidget {
  const _BlackwallWall();

  @override
  State<_BlackwallWall> createState() => _BlackwallWallState();
}

class _BlackwallWallState extends State<_BlackwallWall>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return CustomPaint(
      painter: _BlackwallWallPainter(colors: colors, repaint: _controller),
    );
  }
}

class _BlackwallWallPainter extends CustomPainter {
  _BlackwallWallPainter({required this.colors, required Listenable repaint})
      : super(repaint: repaint);

  final NeonColors colors;

  static const List<String> _glyphs = <String>[
    '黒', '壁', '紅', '電', '網', '界', '禁', '断', '破', '孤', '血', '染', '零', '影',
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random random = math.Random();

    // Thin red vertical bars — a digital barrier.
    double x = 0;
    while (x < size.width) {
      final double w = 1 + random.nextDouble() * 2;
      final Paint paint = Paint()
        ..color = colors.accentCyan.withValues(
          alpha: 0.03 + random.nextDouble() * 0.05,
        )
        ..strokeWidth = w;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      x += 14 + random.nextDouble() * 12;
    }

    // Faint red glyphs — traces of AI-skins.
    const int count = 12;
    for (int i = 0; i < count; i++) {
      final double gx = random.nextDouble() * size.width;
      final double gy = random.nextDouble() * size.height;
      final String glyph = _glyphs[random.nextInt(_glyphs.length)];
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: glyph,
          style: AppType.mono(
            size: 14 + random.nextDouble() * 22,
            color: colors.accentPink.withValues(
              alpha: 0.05 + random.nextDouble() * 0.08,
            ),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(gx, gy));
    }

    // Occasional flicker sweep.
    if (random.nextBool()) {
      final double y = random.nextDouble() * size.height;
      canvas.drawRect(
        Rect.fromLTWH(0, y, size.width, 1 + random.nextDouble() * 2),
        Paint()..color = colors.accentCyan.withValues(alpha: 0.1),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
