import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onComplete;

  const SplashScreen({super.key, required this.onComplete});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..forward();

    _timer = Timer(const Duration(milliseconds: 1800), () {
      if (mounted) widget.onComplete();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: colors == AppTheme.darkColors
          ? const Color(0xFF0A0A0A)
          : Theme.of(context).scaffoldBackgroundColor,
      body: Center(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) {
            final progress = _controller.value;
            // Небольшое дрожание для эффекта глитча
            final dx = progress < 0.8
                ? (math.sin(progress * 50) * 2)
                : 0.0;
            final dy = progress < 0.8
                ? (math.cos(progress * 50) * 1)
                : 0.0;

            return Transform.translate(
              offset: Offset(dx, dy),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'GLITCH//PLAYER',
                    style: AppType.pixel(
                      size: 48,
                      color: colors.accentCyan,
                      letterSpacing: 2,
                      shadows: [
                        Shadow(
                          color: colors.accentCyan.withValues(alpha: 0.5),
                          blurRadius: 20,
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'LOCAL AUDIO INTERFACE',
                    style: AppType.mono(
                      size: 10,
                      color: colors.accentPink.withValues(alpha: 0.7),
                      letterSpacing: 4,
                    ),
                  ),
                  const SizedBox(height: 40),
                  // Индикатор загрузки в стиле терминала
                  SizedBox(
                    width: 200,
                    child: LinearProgressIndicator(
                      value: progress,
                      backgroundColor: colors.hairline,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        colors.accentCyan,
                      ),
                      minHeight: 2,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    '[ INITIALIZING... ]',
                    style: AppType.mono(
                      size: 8,
                      color: colors.textSecondary,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}