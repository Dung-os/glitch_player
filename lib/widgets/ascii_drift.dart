import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Sparse kaomoji and terminal fragments drifting across the player.
///
/// Painting is driven by a [CustomPainter] listening to a long-running
/// animation controller, so the surrounding widget tree stays still.
class AsciiDrift extends StatefulWidget {
  const AsciiDrift({
    super.key,
    this.count = 9,
    this.color,
    this.secondaryColor,
  });

  final int count;
  final Color? color;
  final Color? secondaryColor;

  @override
  State<AsciiDrift> createState() => _AsciiDriftState();
}

class _AsciiDriftState extends State<AsciiDrift>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<_DriftingGlyph> _glyphs;
  bool _animationsDisabled = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 90),
    );
    _glyphs = _buildGlyphs(widget.count);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (_animationsDisabled) {
      _controller.stop();
      _controller.value = 0.31;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  List<_DriftingGlyph> _buildGlyphs(int count) {
    const List<String> pool = <String>[
      '( ﾟ∀ﾟ)',
      '音楽',
      '0x1A',
      '[ OK ]',
      '(ﾉ◕ヮ◕)ﾉ',
      '> _',
      '▓▒░',
      'ERR//404',
      '◕‿◕',
      'SIGNAL',
    ];

    final math.Random random = math.Random(0x51C7);
    return List<_DriftingGlyph>.generate(count, (int index) {
      final bool teal = index.isEven;
      return _DriftingGlyph(
        text: pool[index % pool.length],
        x: 0.03 + random.nextDouble() * 0.9,
        y: 0.08 + random.nextDouble() * 0.82,
        speed: 0.0025 + random.nextDouble() * 0.009,
        phase: random.nextDouble() * math.pi * 2,
        size: 10 + random.nextDouble() * 8,
        opacity: 0.08 + random.nextDouble() * 0.13,
        tilt: (random.nextDouble() - 0.5) * 0.24,
        primary: teal,
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AsciiDriftPainter(
            animation: _controller,
            glyphs: _glyphs,
            fontFamily: AppType.monoFamily,
            primaryColor: widget.color ?? colors.accentCyan,
            secondaryColor: widget.secondaryColor ?? colors.accentPink,
            staticFrame: _animationsDisabled,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _DriftingGlyph {
  const _DriftingGlyph({
    required this.text,
    required this.x,
    required this.y,
    required this.speed,
    required this.phase,
    required this.size,
    required this.opacity,
    required this.tilt,
    required this.primary,
  });

  final String text;
  final double x;
  final double y;
  final double speed;
  final double phase;
  final double size;
  final double opacity;
  final double tilt;
  final bool primary;
}

class _AsciiDriftPainter extends CustomPainter {
  _AsciiDriftPainter({
    required this.animation,
    required this.glyphs,
    required this.fontFamily,
    required this.primaryColor,
    required this.secondaryColor,
    required this.staticFrame,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final List<_DriftingGlyph> glyphs;
  final String fontFamily;
  final Color primaryColor;
  final Color secondaryColor;
  final bool staticFrame;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final double elapsed = staticFrame ? 11.0 : animation.value * 90.0;
    for (final _DriftingGlyph glyph in glyphs) {
      final double travel = (glyph.x + elapsed * glyph.speed) % 1.25;
      final double dx = (travel - 0.125) * size.width;
      final double dy =
          (glyph.y + math.sin(elapsed * 0.16 + glyph.phase) * 0.012) *
          size.height;

      final double pulse = 0.7 + 0.3 * math.sin(elapsed * 0.55 + glyph.phase);
      final TextPainter painter = TextPainter(
        text: TextSpan(
          text: glyph.text,
          style: TextStyle(
            fontFamily: fontFamily,
            fontSize: glyph.size,
            letterSpacing: 1.2,
            height: 1,
            color: (glyph.primary ? primaryColor : secondaryColor).withValues(
              alpha: (glyph.opacity * pulse).clamp(0.0, 1.0).toDouble(),
            ),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      canvas.save();
      canvas.translate(dx, dy);
      canvas.rotate(glyph.tilt);
      painter.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _AsciiDriftPainter oldDelegate) {
    return oldDelegate.staticFrame != staticFrame ||
        oldDelegate.glyphs != glyphs ||
        oldDelegate.fontFamily != fontFamily ||
        oldDelegate.primaryColor != primaryColor ||
        oldDelegate.secondaryColor != secondaryColor;
  }
}
