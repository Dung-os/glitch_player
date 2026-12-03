import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';

/// A 250 ms full-screen glitch flash that masks the instant ThemeData swap.
class ThemeGlitchOverlay extends StatefulWidget {
  const ThemeGlitchOverlay({super.key, required this.controller});

  final ThemeController controller;

  @override
  State<ThemeGlitchOverlay> createState() => _ThemeGlitchOverlayState();
}

class _ThemeGlitchOverlayState extends State<ThemeGlitchOverlay>
    with SingleTickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 250);

  late final AnimationController _animation;
  late int _lastTransitionId;

  @override
  void initState() {
    super.initState();
    _lastTransitionId = widget.controller.transitionId;
    _animation = AnimationController(vsync: this, duration: _duration);
    widget.controller.addListener(_handleThemeChange);
  }

  @override
  void didUpdateWidget(covariant ThemeGlitchOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_handleThemeChange);
      _lastTransitionId = widget.controller.transitionId;
      widget.controller.addListener(_handleThemeChange);
    }
  }

  void _handleThemeChange() {
    final int transitionId = widget.controller.transitionId;
    if (transitionId == _lastTransitionId) return;
    _lastTransitionId = transitionId;
    _animation.forward(from: 0);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_handleThemeChange);
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (BuildContext context, Widget? _) {
        final double progress = _animation.value;
        if (progress <= 0 || progress >= 1) {
          return const SizedBox.shrink();
        }

        final ThemeData theme = Theme.of(context);
        final NeonColors colors = theme.extension<NeonColors>()!;

        return IgnorePointer(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _ThemeGlitchPainter(
                  progress: progress,
                  accentCyan: colors.accentCyan,
                  accentPink: colors.accentPink,
                  foreground: colors.textPrimary,
                  background: theme.scaffoldBackgroundColor,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ThemeGlitchPainter extends CustomPainter {
  const _ThemeGlitchPainter({
    required this.progress,
    required this.accentCyan,
    required this.accentPink,
    required this.foreground,
    required this.background,
  });

  final double progress;
  final Color accentCyan;
  final Color accentPink;
  final Color foreground;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    final math.Random random = math.Random((progress * 10000).round() + 0x51C7);
    final double envelope = math.sin(progress * math.pi).abs();

    final List<Color> glitchColors = <Color>[
      accentCyan,
      accentPink,
      foreground,
      background,
    ];

    // Inverted horizontal slices mimicking a torn signal.
    for (int index = 0; index < 18; index++) {
      final double top = random.nextDouble() * size.height;
      final double height = 1 + random.nextDouble() * 22;
      final Color color = glitchColors[random.nextInt(glitchColors.length)];
      final Paint paint = Paint()
        ..color = color.withValues(
          alpha: (0.08 + random.nextDouble() * 0.3) * envelope,
        )
        ..blendMode = index.isEven ? BlendMode.srcOver : BlendMode.difference;
      canvas.drawRect(
        Rect.fromLTWH(-random.nextDouble() * 30, top, size.width + 60, height),
        paint,
      );
    }

    // Hard white-noise flecks.
    final Paint noise = Paint();
    for (int index = 0; index < 220; index++) {
      noise.color = glitchColors[random.nextInt(glitchColors.length)]
          .withValues(alpha: random.nextDouble() * 0.55 * envelope);
      final double x = random.nextDouble() * size.width;
      final double y = random.nextDouble() * size.height;
      final double side = 1 + random.nextDouble() * 3;
      canvas.drawRect(Rect.fromLTWH(x, y, side, side), noise);
    }

    // Short initial flash.
    if (progress < 0.45) {
      final double flash = (1 - progress / 0.45) * 0.16;
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = foreground.withValues(alpha: flash),
      );
    }

    // Fine CRT scanlines keep the flash in the app's visual language.
    final Paint scanline = Paint()
      ..color = background.withValues(alpha: 0.12 * envelope)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scanline);
    }

    // A few offset bars drifting sideways.
    for (int index = 0; index < 4; index++) {
      final double y =
          (0.15 + 0.2 * index + random.nextDouble() * 0.08) * size.height;
      final double height = 2 + random.nextDouble() * 5;
      final Paint paint = Paint()
        ..color = (index.isEven ? accentCyan : accentPink).withValues(
          alpha: 0.22 * envelope,
        );
      canvas.drawRect(
        Rect.fromLTWH((random.nextDouble() - 0.5) * 50, y, size.width, height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ThemeGlitchPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.accentCyan != accentCyan ||
        oldDelegate.accentPink != accentPink ||
        oldDelegate.foreground != foreground ||
        oldDelegate.background != background;
  }
}
