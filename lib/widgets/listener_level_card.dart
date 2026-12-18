import 'package:flutter/material.dart';

import '../models/smart_mix.dart';
import '../services/app_settings.dart';
import '../theme/app_theme.dart';

/// Cyberdeck listener rank card inspired by a tactical HUD level shield.
///
/// Renders a hexagonal/chamfered `LVL X` badge, cyber-rank title, listened
/// track count (`N ТРЕКОВ`), total listening time summary, and an animated
/// Win95-style segmented progress bar toward the next level.
class ListenerLevelCard extends StatelessWidget {
  const ListenerLevelCard({
    super.key,
    required this.stats,
    this.onTap,
  });

  final ListenerLevelStats stats;
  final VoidCallback? onTap;

  static String formatListeningTime(int ms) {
    if (ms <= 0) return '0М';
    final Duration duration = Duration(milliseconds: ms);
    final int hours = duration.inHours;
    final int minutes = duration.inMinutes.remainder(60);
    if (hours > 0) return '$hoursЧ $minutesМ';
    if (minutes > 0) return '$minutesМ';
    return '<1М';
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double opacity = AppSettings.instance.uiOpacity;
    final bool contrast = colors.isContrast;

    final Widget card = ClipPath(
      clipper: const _ChamferCardClipper(cut: 14),
      child: CustomPaint(
        foregroundPainter: _ChamferBorderPainter(
          cut: 14,
          primary: colors.accentCyan.withValues(alpha: contrast ? 0.72 : 0.45),
          secondary: colors.accentPink.withValues(alpha: contrast ? 0.55 : 0.3),
        ),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: opacity),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[
                colors.bgOverlay.withValues(alpha: opacity),
                Color.lerp(colors.bgOverlay, colors.accentCyan, 0.06)!
                    .withValues(alpha: opacity),
              ],
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  RepaintBoundary(
                    child: _HexLevelShield(
                      level: stats.level,
                      colors: colors,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          '// УРОВЕНЬ СЛУШАТЕЛЯ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.mono(
                            size: 9.5,
                            color: colors.accentPink,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          stats.rankTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.pixel(
                            size: 26,
                            height: 1.0,
                            color: colors.textPrimary,
                            letterSpacing: 1.1,
                            shadows: contrast
                                ? <Shadow>[
                                    Shadow(
                                      color: colors.accentCyan
                                          .withValues(alpha: 0.45),
                                      blurRadius: 10,
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: <Widget>[
                            _HudStatChip(
                              icon: Icons.graphic_eq_sharp,
                              label: '${stats.totalPlays} ТРЕКОВ',
                              accent: colors.accentCyan,
                              colors: colors,
                            ),
                            _HudStatChip(
                              icon: Icons.schedule_sharp,
                              label: formatListeningTime(stats.totalListenedMs),
                              accent: colors.accentPink,
                              colors: colors,
                            ),
                            if (stats.completedPlays > 0)
                              _HudStatChip(
                                icon: Icons.verified_sharp,
                                label: '${stats.completedPlays} ДО КОНЦА',
                                accent: colors.textSecondary,
                                colors: colors,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(height: 1, color: colors.hairline),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'ДО LVL ${stats.level + 1}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 9.5,
                        color: colors.textSecondary,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${stats.currentXp} / ${stats.nextLevelXp} XP',
                    style: AppType.mono(
                      size: 10,
                      color: colors.accentCyan,
                      letterSpacing: 0.8,
                    ).copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _SegmentedXpBar(
                progress: stats.progress,
                colors: colors,
              ),
              const SizedBox(height: 5),
              Row(
                children: <Widget>[
                  Text(
                    '${(stats.progress * 100).round()}% ЗАГРУЗКИ РАНГА',
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.textSecondary.withValues(alpha: 0.85),
                      letterSpacing: 0.8,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'ВСЕГО ${stats.totalXp} XP',
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.textSecondary.withValues(alpha: 0.85),
                      letterSpacing: 0.8,
                    ).copyWith(
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (onTap == null) return card;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: card,
      ),
    );
  }
}

class _HexLevelShield extends StatelessWidget {
  const _HexLevelShield({
    required this.level,
    required this.colors,
  });

  final int level;
  final NeonColors colors;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 64,
      height: 72,
      child: CustomPaint(
        painter: _HexShieldPainter(
          accentCyan: colors.accentCyan,
          accentPink: colors.accentPink,
          fill: colors.bgOverlay,
          isContrast: colors.isContrast,
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'LVL',
                style: AppType.mono(
                  size: 8.5,
                  color: colors.accentPink,
                  letterSpacing: 1.4,
                  weight: FontWeight.w700,
                ),
              ),
              Text(
                '$level',
                style: AppType.pixel(
                  size: 30,
                  height: 0.9,
                  color: colors.accentCyan,
                  shadows: <Shadow>[
                    Shadow(
                      color: colors.accentCyan.withValues(alpha: 0.55),
                      blurRadius: 10,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HudStatChip extends StatelessWidget {
  const _HudStatChip({
    required this.icon,
    required this.label,
    required this.accent,
    required this.colors,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final NeonColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 11, color: accent),
          const SizedBox(width: 4),
          Text(
            label,
            style: AppType.mono(
              size: 9,
              color: colors.textPrimary,
              letterSpacing: 0.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Animated Win95 / cyberdeck segmented progress bar.
class _SegmentedXpBar extends StatelessWidget {
  const _SegmentedXpBar({
    required this.progress,
    required this.colors,
  });

  final double progress;
  final NeonColors colors;

  static const int _segmentCount = 18;

  @override
  Widget build(BuildContext context) {
    final double target = progress.clamp(0.0, 1.0);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: target),
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
      builder: (BuildContext context, double animatedValue, Widget? _) {
        final int filledCount = (animatedValue * _segmentCount).round();
        return Container(
          height: 14,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: colors.textPrimary.withValues(alpha: 0.04),
            border: Border.all(
              color: colors.accentCyan.withValues(alpha: 0.4),
            ),
          ),
          child: Row(
            children: List<Widget>.generate(_segmentCount, (int index) {
              final bool isFilled = index < filledCount;
              final bool isLeadingEdge =
                  isFilled && index == filledCount - 1 && filledCount < _segmentCount;
              final Color blockColor = !isFilled
                  ? colors.textPrimary.withValues(alpha: 0.07)
                  : isLeadingEdge
                      ? colors.accentPink
                      : colors.accentCyan;

              return Expanded(
                child: Container(
                  margin: EdgeInsets.only(
                    right: index == _segmentCount - 1 ? 0 : 2,
                  ),
                  decoration: BoxDecoration(
                    color: blockColor,
                    boxShadow: isFilled && colors.isContrast
                        ? <BoxShadow>[
                            BoxShadow(
                              color: blockColor.withValues(alpha: 0.55),
                              blurRadius: 6,
                            ),
                          ]
                        : null,
                  ),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

class _HexShieldPainter extends CustomPainter {
  const _HexShieldPainter({
    required this.accentCyan,
    required this.accentPink,
    required this.fill,
    required this.isContrast,
  });

  final Color accentCyan;
  final Color accentPink;
  final Color fill;
  final bool isContrast;

  Path _shieldPath(Size size, double inset) {
    final double w = size.width;
    final double h = size.height;
    return Path()
      ..moveTo(w * 0.5, inset)
      ..lineTo(w - inset, h * 0.24)
      ..lineTo(w - inset, h * 0.72)
      ..lineTo(w * 0.5, h - inset)
      ..lineTo(inset, h * 0.72)
      ..lineTo(inset, h * 0.24)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Path outer = _shieldPath(size, 1.5);
    final Path inner = _shieldPath(size, 5.5);

    canvas.drawPath(
      outer,
      Paint()
        ..color = Color.lerp(fill, accentCyan, 0.12)!
        ..style = PaintingStyle.fill,
    );

    // Subtle horizontal scanlines clipped inside the shield.
    canvas.save();
    canvas.clipPath(outer);
    final Paint scan = Paint()
      ..color = accentCyan.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (double y = 4; y < size.height; y += 5) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scan);
    }
    canvas.restore();

    if (isContrast) {
      canvas.drawPath(
        outer,
        Paint()
          ..color = accentCyan.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }

    canvas.drawPath(
      outer,
      Paint()
        ..color = accentCyan
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    canvas.drawPath(
      inner,
      Paint()
        ..color = accentPink.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
  }

  @override
  bool shouldRepaint(covariant _HexShieldPainter oldDelegate) =>
      oldDelegate.accentCyan != accentCyan ||
      oldDelegate.accentPink != accentPink ||
      oldDelegate.fill != fill ||
      oldDelegate.isContrast != isContrast;
}

class _ChamferCardClipper extends CustomClipper<Path> {
  const _ChamferCardClipper({required this.cut});

  final double cut;

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width - cut, 0)
      ..lineTo(size.width, cut)
      ..lineTo(size.width, size.height)
      ..lineTo(cut, size.height)
      ..lineTo(0, size.height - cut)
      ..close();
  }

  @override
  bool shouldReclip(covariant _ChamferCardClipper oldClipper) =>
      oldClipper.cut != cut;
}

class _ChamferBorderPainter extends CustomPainter {
  const _ChamferBorderPainter({
    required this.cut,
    required this.primary,
    required this.secondary,
  });

  final double cut;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final Path outline = Path()
      ..moveTo(0.5, 0.5)
      ..lineTo(size.width - cut, 0.5)
      ..lineTo(size.width - 0.5, cut)
      ..lineTo(size.width - 0.5, size.height - 0.5)
      ..lineTo(cut, size.height - 0.5)
      ..lineTo(0.5, size.height - cut)
      ..close();

    canvas.drawPath(
      outline,
      Paint()
        ..color = primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    // Top-left tactical accent bracket.
    final Paint bracket = Paint()
      ..color = secondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawLine(const Offset(1, 1), const Offset(16, 1), bracket);
    canvas.drawLine(const Offset(1, 1), const Offset(1, 16), bracket);
  }

  @override
  bool shouldRepaint(covariant _ChamferBorderPainter oldDelegate) =>
      oldDelegate.cut != cut ||
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary;
}
