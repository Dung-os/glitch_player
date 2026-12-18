import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/painting.dart'
    show Alignment, Color, LinearGradient, Offset, Paint, PaintingStyle, Path, RadialGradient, Rect;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/song_model.dart';
import '../theme/app_theme.dart';
import 'app_settings.dart';
import 'artwork_service.dart';

/// Resolves and caches 512×512 cover artwork URIs for Android MediaSession /
/// HyperOS notification shade.
///
/// Tracks with embedded album art get their full-res artwork cached on disk so
/// Android SystemUI extracts rich ambient gradients from it. Tracks without
/// embedded art receive a stylized Cyberdeck cover rendered with the active
/// app theme palette so the shade always looks vivid and personalized.
abstract final class NotificationArtService {
  static final Map<String, Uri> _memoryCache = <String, Uri>{};
  static final Set<int> _tracksWithEmbeddedArt = <int>{};

  static bool get _isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static bool hasEmbeddedArt(int songId) => _tracksWithEmbeddedArt.contains(songId);

  /// Clears cached fallback art references when cache is purged.
  static void clearCache() {
    _memoryCache.clear();
    _tracksWithEmbeddedArt.clear();
  }

  /// Returns an already-cached art URI synchronously to avoid blank frames
  /// while switching tracks.
  static Uri? cachedArtUriSync(
    Song song, {
    required AppThemeVariant variant,
    required ThemeIntensity intensity,
  }) {
    if (!_isSupported) return null;
    final Uri? songUri = _memoryCache[_songKey(song.id)];
    if (songUri != null) return songUri;
    return _memoryCache[_themeKey(variant, intensity)];
  }

  /// Loads embedded artwork or generates a themed Cyberdeck fallback cover PNG
  /// and returns its `file://` URI for `MediaItem.artUri`.
  static Future<Uri?> resolveArtUri(
    Song song, {
    required AppThemeVariant variant,
    required ThemeIntensity intensity,
  }) async {
    if (!_isSupported) return null;

    final String songKey = _songKey(song.id);
    final Uri? cachedSong = _memoryCache[songKey];
    if (cachedSong != null) {
      return cachedSong;
    }

    try {
      final Directory dir = await getTemporaryDirectory();
      final Uint8List? embedded = await ArtworkService.artworkForTrack(
        songId: song.id,
        title: song.title,
        artist: song.artist,
        coverUrl: song.coverUrl,
      );
      if (embedded != null && embedded.isNotEmpty) {
        final File file = File(p.join(dir.path, 'media_art_${song.id}.jpg'));
        if (!await file.exists() || await file.length() != embedded.length) {
          await file.writeAsBytes(embedded, flush: true);
        }
        final Uri uri = Uri.file(file.path);
        _memoryCache[songKey] = uri;
        _tracksWithEmbeddedArt.add(song.id);
        return uri;
      }

      return await _resolveThemeFallback(
        dir,
        variant: variant,
        intensity: intensity,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Uri?> _resolveThemeFallback(
    Directory dir, {
    required AppThemeVariant variant,
    required ThemeIntensity intensity,
  }) async {
    final String key = _themeKey(variant, intensity);
    final Uri? cached = _memoryCache[key];
    if (cached != null) return cached;

    final File file = File(
      p.join(dir.path, 'media_art_theme_${variant.name}_${intensity.name}_v2.png'),
    );
    if (!await file.exists()) {
      final Uint8List? pngBytes = await _renderThemedCoverPng(
        variant: variant,
        intensity: intensity,
      );
      if (pngBytes == null) return null;
      await file.writeAsBytes(pngBytes, flush: true);
    }
    final Uri uri = Uri.file(file.path);
    _memoryCache[key] = uri;
    return uri;
  }

  static Future<Uint8List?> _renderThemedCoverPng({
    required AppThemeVariant variant,
    required ThemeIntensity intensity,
  }) async {
    const int sizePx = 512;
    const double s = 512.0;
    final NeonColors palette = AppTheme.colorsFor(variant, intensity: intensity);

    final ui.PictureRecorder recorder = ui.PictureRecorder();
    final ui.Canvas canvas = ui.Canvas(recorder, const Rect.fromLTWH(0, 0, s, s));

    // 1. Rich Cyberdeck dark gradient so Android SystemUI extracts vivid colors.
    final Color baseDark = variant == AppThemeVariant.daycore
        ? const Color(0xFF1A1E28)
        : palette.bgOverlay;
    final Paint bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color.lerp(baseDark, palette.accentCyan, 0.28)!,
          baseDark,
          Color.lerp(baseDark, palette.accentPink, 0.30)!,
        ],
        stops: const <double>[0.0, 0.52, 1.0],
      ).createShader(const Rect.fromLTWH(0, 0, s, s));
    canvas.drawRect(const Rect.fromLTWH(0, 0, s, s), bgPaint);

    // 2. Soft radial ambient bloom behind the emblem.
    final Paint bloomPaint = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.65,
        colors: <Color>[
          palette.accentCyan.withValues(alpha: 0.34),
          palette.accentPink.withValues(alpha: 0.16),
          const Color(0x00000000),
        ],
        stops: const <double>[0.0, 0.45, 1.0],
      ).createShader(const Rect.fromLTWH(0, 0, s, s));
    canvas.drawRect(const Rect.fromLTWH(0, 0, s, s), bloomPaint);

    // 3. Fine cyberdeck micro-grid.
    final Paint gridPaint = Paint()
      ..color = palette.accentCyan.withValues(alpha: 0.08)
      ..strokeWidth = 1.2;
    const double step = 32.0;
    for (double x = step; x < s; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, s), gridPaint);
      canvas.drawLine(Offset(0, x), Offset(s, x), gridPaint);
    }

    // 4. Subtle HUD corner brackets.
    final Paint bracketPaint = Paint()
      ..color = palette.accentCyan.withValues(alpha: 0.45)
      ..strokeWidth = 4.0
      ..style = PaintingStyle.stroke;
    const double m = 34.0;
    const double b = 36.0;
    canvas.drawPath(
      Path()
        ..moveTo(m, m + b)
        ..lineTo(m, m)
        ..lineTo(m + b, m)
        ..moveTo(s - m - b, m)
        ..lineTo(s - m, m)
        ..lineTo(s - m, m + b)
        ..moveTo(m, s - m - b)
        ..lineTo(m, s - m)
        ..lineTo(m + b, s - m)
        ..moveTo(s - m - b, s - m)
        ..lineTo(s - m, s - m)
        ..lineTo(s - m, s - m - b),
      bracketPaint,
    );

    // 5. Iconic 4-slice geometric Play emblem with cyan/pink chromatic offset.
    void drawSlicedPlay(double dx, double dy, Color color, {double blur = 0}) {
      final Paint paint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      if (blur > 0) {
        paint.maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, blur);
      }

      const double left = 152.0;
      const double right = 382.0;
      const double top = 128.0;
      const double bottom = 384.0;
      const double midY = (top + bottom) / 2.0;

      double topY(double x) {
        final double t = ((x - left) / (right - left)).clamp(0.0, 1.0);
        return top + (midY - top) * t;
      }

      double botY(double x) {
        final double t = ((x - left) / (right - left)).clamp(0.0, 1.0);
        return bottom - (bottom - midY) * t;
      }

      const List<(double, double)> slices = <(double, double)>[
        (152, 200),
        (214, 250),
        (264, 296),
        (310, 382),
      ];

      for (int i = 0; i < slices.length; i++) {
        final double x1 = slices[i].$1 + dx;
        final double x2 = slices[i].$2 + dx;
        final double yOffset = (i == 1 ? -4.0 : i == 2 ? 4.0 : 0.0) + dy;
        final Path path = Path();
        if (i == slices.length - 1) {
          path
            ..moveTo(x1, topY(slices[i].$1) + yOffset)
            ..lineTo(x2, midY + yOffset)
            ..lineTo(x1, botY(slices[i].$1) + yOffset)
            ..close();
        } else {
          path
            ..moveTo(x1, topY(slices[i].$1) + yOffset)
            ..lineTo(x2, topY(slices[i].$2) + yOffset)
            ..lineTo(x2, botY(slices[i].$2) + yOffset)
            ..lineTo(x1, botY(slices[i].$1) + yOffset)
            ..close();
        }
        canvas.drawPath(path, paint);
      }
    }

    drawSlicedPlay(-10, 0, palette.accentCyan.withValues(alpha: 0.72), blur: 14);
    drawSlicedPlay(10, 0, palette.accentPink.withValues(alpha: 0.72), blur: 14);
    drawSlicedPlay(-8, 0, palette.accentCyan);
    drawSlicedPlay(8, 0, palette.accentPink);
    drawSlicedPlay(0, 0, const Color(0xFFF4F7FB));

    // 6. Subtle bottom audio spectrum accent bars.
    final Paint barPaint = Paint()..style = PaintingStyle.fill;
    const int barCount = 16;
    const double barW = 10.0;
    const double gap = 12.0;
    const double totalW = barCount * barW + (barCount - 1) * gap;
    const double startX = (s - totalW) / 2.0;
    for (int i = 0; i < barCount; i++) {
      final double norm = math.sin((i + 1) * 0.65).abs();
      final double barH = 8.0 + norm * 24.0;
      barPaint.color = Color.lerp(
        palette.accentCyan,
        palette.accentPink,
        i / (barCount - 1),
      )!
          .withValues(alpha: 0.58);
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
          Rect.fromLTWH(startX + i * (barW + gap), s - 64.0 - barH, barW, barH),
          const ui.Radius.circular(2),
        ),
        barPaint,
      );
    }

    final ui.Picture picture = recorder.endRecording();
    final ui.Image image = await picture.toImage(sizePx, sizePx);
    final ByteData? byteData =
        await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return byteData?.buffer.asUint8List();
  }

  static String _songKey(int songId) => 'song:$songId';

  static String _themeKey(AppThemeVariant variant, ThemeIntensity intensity) =>
      'theme:${variant.name}:${intensity.name}';
}
