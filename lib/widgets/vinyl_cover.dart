import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'arasaka_placeholder.dart';

/// Rotating cyber-vinyl record cover with dark micro-grooves, subtle neon sheen,
/// circular artwork center label, and metallic spindle dot.
class VinylCover extends StatefulWidget {
  const VinylCover({
    super.key,
    required this.artwork,
    required this.trigger,
    required this.isPlaying,
    this.loading = false,
  });

  final Uint8List? artwork;
  final int trigger;
  final bool isPlaying;
  final bool loading;

  @override
  State<VinylCover> createState() => _VinylCoverState();
}

class _VinylCoverState extends State<VinylCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spinController = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  @override
  void initState() {
    super.initState();
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant VinylCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isPlaying != widget.isPlaying) {
      _syncRotation();
    }
  }

  void _syncRotation() {
    if (widget.isPlaying) {
      if (!_spinController.isAnimating) {
        _spinController.repeat();
      }
    } else if (_spinController.isAnimating) {
      _spinController.stop(canceled: false);
    }
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double maxW =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 260.0;
        final double maxH =
            constraints.maxHeight.isFinite ? constraints.maxHeight : 260.0;
        final double diameter = math.min(maxW, maxH).clamp(72.0, 420.0);
        final double labelDiameter = diameter * 0.56;
        final double spindleOuter = math.max(16.0, diameter * 0.085);
        final double spindleInner = math.max(6.0, diameter * 0.032);

        return Center(
          child: SizedBox(
            width: diameter,
            height: diameter,
            child: RepaintBoundary(
              child: Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  // Subtle outer neon halo behind the record.
                  Container(
                    width: diameter,
                    height: diameter,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: colors.accentCyan.withValues(
                            alpha: contrast ? 0.28 : 0.16,
                          ),
                          blurRadius: contrast ? 28 : 20,
                          spreadRadius: 1,
                        ),
                        BoxShadow(
                          color: colors.accentPink.withValues(
                            alpha: contrast ? 0.16 : 0.08,
                          ),
                          blurRadius: 24,
                          offset: const Offset(3, 4),
                        ),
                      ],
                    ),
                  ),

                  // Rotating vinyl platter + center artwork label.
                  AnimatedBuilder(
                    animation: _spinController,
                    builder: (BuildContext context, Widget? child) {
                      return Transform.rotate(
                        angle: _spinController.value * 2 * math.pi,
                        child: child,
                      );
                    },
                    child: SizedBox(
                      width: diameter,
                      height: diameter,
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          CustomPaint(
                            size: Size.square(diameter),
                            painter: _VinylDiscPainter(
                              accentCyan: colors.accentCyan,
                              accentPink: colors.accentPink,
                              isContrast: contrast,
                            ),
                          ),
                          Container(
                            width: labelDiameter,
                            height: labelDiameter,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.accentCyan.withValues(alpha: 0.65),
                                width: 1.6,
                              ),
                            ),
                            child: ClipOval(
                              child: widget.artwork != null &&
                                      widget.artwork!.isNotEmpty
                                  ? Image.memory(
                                      widget.artwork!,
                                      fit: BoxFit.cover,
                                      gaplessPlayback: true,
                                      filterQuality: FilterQuality.low,
                                    )
                                  : const ArasakaPlaceholder(),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Stationary metallic spindle hub.
                  Container(
                    width: spindleOuter,
                    height: spindleOuter,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        center: Alignment(-0.35, -0.35),
                        colors: <Color>[
                          Color(0xFFD8E0EA),
                          Color(0xFF6B7482),
                          Color(0xFF1F242C),
                        ],
                      ),
                      border: Border.all(
                        color: colors.accentCyan.withValues(alpha: 0.7),
                        width: 1.1,
                      ),
                    ),
                    child: Center(
                      child: Container(
                        width: spindleInner,
                        height: spindleInner,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: Color(0xFF0A0C10),
                        ),
                      ),
                    ),
                  ),

                  if (widget.loading)
                    ClipOval(
                      child: Container(
                        width: labelDiameter,
                        height: labelDiameter,
                        color: colors.bgOverlay.withValues(alpha: 0.72),
                        alignment: Alignment.center,
                        child: Text(
                          '[ SYNC ]',
                          style: AppType.mono(
                            size: 10.5,
                            color: colors.accentCyan,
                            letterSpacing: 1.8,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VinylDiscPainter extends CustomPainter {
  const _VinylDiscPainter({
    required this.accentCyan,
    required this.accentPink,
    required this.isContrast,
  });

  final Color accentCyan;
  final Color accentPink;
  final bool isContrast;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.width / 2;
    final Rect bounds = Rect.fromCircle(center: center, radius: radius);

    // Matte dark vinyl base.
    final Paint basePaint = Paint()
      ..shader = const RadialGradient(
        colors: <Color>[
          Color(0xFF1A1E26),
          Color(0xFF0E1015),
          Color(0xFF07080B),
          Color(0xFF12151C),
        ],
        stops: <double>[0.0, 0.58, 0.88, 1.0],
      ).createShader(bounds);
    canvas.drawCircle(center, radius, basePaint);

    // Subtle neon specular sheen across the grooved surface.
    final Paint sheenPaint = Paint()
      ..shader = SweepGradient(
        colors: <Color>[
          Colors.transparent,
          accentCyan.withValues(alpha: isContrast ? 0.16 : 0.09),
          Colors.transparent,
          accentPink.withValues(alpha: isContrast ? 0.14 : 0.07),
          Colors.transparent,
          accentCyan.withValues(alpha: isContrast ? 0.12 : 0.06),
          Colors.transparent,
        ],
        stops: const <double>[0.0, 0.14, 0.28, 0.50, 0.66, 0.84, 1.0],
      ).createShader(bounds);
    canvas.drawCircle(center, radius - 1.5, sheenPaint);

    // Concentric micro-grooves between outer rim and inner artwork collar.
    final double innerR = radius * 0.60;
    final double outerR = radius * 0.96;
    const int grooveCount = 16;
    for (int i = 0; i < grooveCount; i++) {
      final double f = i / (grooveCount - 1);
      final double r = innerR + (outerR - innerR) * f;
      final bool accentGroove = i == 0 || i == grooveCount - 1 || i % 5 == 0;
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..color = accentGroove
              ? accentCyan.withValues(alpha: isContrast ? 0.22 : 0.11)
              : Colors.white.withValues(alpha: 0.055)
          ..style = PaintingStyle.stroke
          ..strokeWidth = accentGroove ? 1.0 : 0.65,
      );
    }

    // Outer neon border rim.
    canvas.drawCircle(
      center,
      radius - 1.0,
      Paint()
        ..color = accentCyan.withValues(alpha: isContrast ? 0.65 : 0.36)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
  }

  @override
  bool shouldRepaint(covariant _VinylDiscPainter oldDelegate) {
    return oldDelegate.accentCyan != accentCyan ||
        oldDelegate.accentPink != accentPink ||
        oldDelegate.isContrast != isContrast;
  }
}
