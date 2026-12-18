import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import 'atmosphere.dart';

/// Global screen backdrop that reacts to [CyberWorkshopService.appBackdropPath].
///
/// When a custom app wallpaper is assigned and exists on disk, renders it with
/// configurable Gaussian blur, theme-tinted dimming veil, and subtle scanlines.
/// Otherwise falls back cleanly to [AtmosphereBackground].
class GlobalBackdrop extends StatelessWidget {
  const GlobalBackdrop({
    super.key,
    this.showGrid = false,
    this.subtle = true,
    this.service,
  });

  final bool showGrid;
  final bool subtle;
  final CyberWorkshopService? service;

  @override
  Widget build(BuildContext context) {
    final CyberWorkshopService workshop =
        service ?? CyberWorkshopService.instance;

    return ListenableBuilder(
      listenable: workshop,
      builder: (BuildContext context, Widget? _) {
        final String? path = workshop.appBackdropPath;
        final bool hasWallpaper =
            path != null && path.isNotEmpty && File(path).existsSync();

        if (!hasWallpaper) {
          return AtmosphereBackground(showGrid: showGrid, subtle: subtle);
        }

        final NeonColors colors = context.neonColors;
        final Color background = Theme.of(context).scaffoldBackgroundColor;
        final double blurPx = workshop.backdropBlurPx.clamp(0.0, 30.0);
        final double dim = workshop.backdropDim.clamp(0.0, 0.85);
        final Color dimTint = Color.lerp(background, colors.bgOverlay, 0.35)!;

        final Widget rawImage = Image.file(
          File(path),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => ColoredBox(color: background),
        );

        return IgnorePointer(
          child: RepaintBoundary(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: background),
                if (blurPx > 0.25)
                  ClipRect(
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: blurPx,
                        sigmaY: blurPx,
                      ),
                      child: Transform.scale(scale: 1.08, child: rawImage),
                    ),
                  )
                else
                  rawImage,
                ColoredBox(color: dimTint.withValues(alpha: dim)),
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        background.withValues(alpha: 0.34),
                        Colors.transparent,
                        background.withValues(alpha: 0.56),
                      ],
                      stops: const <double>[0.0, 0.45, 1.0],
                    ),
                  ),
                ),
                const ScanlineOverlay(subtle: true),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Cyberdeck translucent glass panel driven by [CyberWorkshopService.glassOpacity]
/// and [CyberWorkshopService.glassBlur].
class CyberGlassContainer extends StatelessWidget {
  const CyberGlassContainer({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius = BorderRadius.zero,
    this.border,
    this.tintColor,
    this.enableBlur = true,
    this.opacityOverride,
    this.blurOverride,
    this.service,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius borderRadius;
  final BoxBorder? border;
  final Color? tintColor;
  final bool enableBlur;
  final double? opacityOverride;
  final double? blurOverride;
  final CyberWorkshopService? service;

  @override
  Widget build(BuildContext context) {
    final CyberWorkshopService workshop =
        service ?? CyberWorkshopService.instance;

    return ListenableBuilder(
      listenable: workshop,
      builder: (BuildContext context, Widget? _) {
        final NeonColors colors = context.neonColors;
        final double opacity =
            (opacityOverride ?? workshop.glassOpacity).clamp(0.15, 1.0);
        final double blur =
            (blurOverride ?? workshop.glassBlur).clamp(0.0, 24.0);
        final Color fill = (tintColor ?? colors.bgOverlay).withValues(
          alpha: opacity,
        );

        Widget surface = Container(
          padding: padding,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: borderRadius,
            border: border ?? Border.all(color: colors.hairline),
          ),
          child: child,
        );

        if (enableBlur && blur > 0.25) {
          surface = ClipRRect(
            borderRadius: borderRadius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
              child: surface,
            ),
          );
        } else if (borderRadius != BorderRadius.zero) {
          surface = ClipRRect(
            borderRadius: borderRadius,
            child: surface,
          );
        }

        if (margin != null) {
          surface = Padding(padding: margin!, child: surface);
        }
        return surface;
      },
    );
  }
}
