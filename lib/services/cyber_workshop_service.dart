import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show Color, HSLColor;
import 'package:shared_preferences/shared_preferences.dart';

/// Visual density preset for the bottom mini-player bar.
enum MiniPlayerStyle { full, compact }

extension MiniPlayerStyleX on MiniPlayerStyle {
  String get label => switch (this) {
    MiniPlayerStyle.full => 'ПОЛНЫЙ',
    MiniPlayerStyle.compact => 'КОМПАКТНЫЙ',
  };
}

/// Backdrop Gaussian blur intensity for cover art / custom wallpaper.
enum BackgroundBlurLevel { off, medium, heavy }

extension BackgroundBlurLevelX on BackgroundBlurLevel {
  String get label => switch (this) {
    BackgroundBlurLevel.off => 'ВЫКЛ',
    BackgroundBlurLevel.medium => 'СРЕДНЕЕ',
    BackgroundBlurLevel.heavy => 'СИЛЬНОЕ',
  };

  double get sigma => switch (this) {
    BackgroundBlurLevel.off => 0.0,
    BackgroundBlurLevel.medium => 14.0,
    BackgroundBlurLevel.heavy => 28.0,
  };
}

/// Persistent visual customization & gesture settings ("Кибер-мастерская").
///
/// Follows the same fail-soft singleton pattern as `AppSettings`: mutations
/// update in-memory state and notify listeners immediately, while persistence
/// errors degrade gracefully without crashing the UI.
class CyberWorkshopService extends ChangeNotifier {
  CyberWorkshopService._();

  static final CyberWorkshopService instance = CyberWorkshopService._();

  @visibleForTesting
  factory CyberWorkshopService.forTest() => CyberWorkshopService._();

  static const String presetSchema = 'glitch_player.workshop.v1';

  static const String _kAdaptiveCoverAccent = 'workshop.adaptive_cover_accent';
  static const String _kCustomBackdropPath = 'workshop.custom_backdrop_path';
  static const String _kBackdropBlur = 'workshop.backdrop_blur';
  static const String _kMiniPlayerStyle = 'workshop.mini_player_style';
  static const String _kSwipeGesturesEnabled = 'workshop.swipe_gestures_enabled';
  static const String _kCollapsibleBottomBar = 'workshop.collapsible_bottom_bar';

  static const Set<String> _knownPresetKeys = <String>{
    'adaptiveCoverAccent',
    'customBackdropPath',
    'backdropBlur',
    'miniPlayerStyle',
    'swipeGesturesEnabled',
    'collapsibleBottomBar',
  };

  SharedPreferences? _prefs;
  Future<void>? _loading;

  bool _adaptiveCoverAccent = false;
  String? _customBackdropPath;
  BackgroundBlurLevel _backdropBlur = BackgroundBlurLevel.medium;
  MiniPlayerStyle _miniPlayerStyle = MiniPlayerStyle.full;
  bool _swipeGesturesEnabled = true;
  bool _collapsibleBottomBar = true;

  bool get isLoaded => _prefs != null;

  /// Subtly tints player accents toward the dominant color of track artwork.
  bool get adaptiveCoverAccent => _adaptiveCoverAccent;

  /// Optional absolute path to a custom background wallpaper image.
  String? get customBackdropPath => _customBackdropPath;

  /// Blur strength applied behind player & library overlays.
  BackgroundBlurLevel get backdropBlur => _backdropBlur;

  /// Gaussian blur sigma matching [backdropBlur].
  double get backdropBlurSigma => _backdropBlur.sigma;

  /// Visual layout preset for the bottom mini-player.
  MiniPlayerStyle get miniPlayerStyle => _miniPlayerStyle;

  /// Enables swipe left/right on artwork for next/prev and swipe down to close.
  bool get swipeGesturesEnabled => _swipeGesturesEnabled;

  /// Automatically collapses bottom navigation bar while scrolling long lists.
  bool get collapsibleBottomBar => _collapsibleBottomBar;

  /// Loads persisted preferences once. Safe to call repeatedly.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _adaptiveCoverAccent =
          prefs.getBool(_kAdaptiveCoverAccent) ?? _adaptiveCoverAccent;
      _customBackdropPath = _orNull(prefs.getString(_kCustomBackdropPath));
      _backdropBlur = _decodeEnum<BackgroundBlurLevel>(
        prefs.getString(_kBackdropBlur),
        BackgroundBlurLevel.values,
        _backdropBlur,
      );
      _miniPlayerStyle = _decodeEnum<MiniPlayerStyle>(
        prefs.getString(_kMiniPlayerStyle),
        MiniPlayerStyle.values,
        _miniPlayerStyle,
      );
      _swipeGesturesEnabled =
          prefs.getBool(_kSwipeGesturesEnabled) ?? _swipeGesturesEnabled;
      _collapsibleBottomBar =
          prefs.getBool(_kCollapsibleBottomBar) ?? _collapsibleBottomBar;

      _prefs = prefs;
      notifyListeners();
    } catch (error) {
      debugPrint('[WORKSHOP] load failed: $error');
    }
  }

  Future<void> setAdaptiveCoverAccent(bool value) async {
    if (_adaptiveCoverAccent == value) return;
    _adaptiveCoverAccent = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kAdaptiveCoverAccent, value);
  }

  Future<void> setCustomBackdropPath(String? path) async {
    final String? normalized = _orNull(path);
    if (_customBackdropPath == normalized) return;
    _customBackdropPath = normalized;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    if (normalized == null) {
      await prefs.remove(_kCustomBackdropPath);
    } else {
      await prefs.setString(_kCustomBackdropPath, normalized);
    }
  }

  Future<void> setBackdropBlur(BackgroundBlurLevel value) async {
    if (_backdropBlur == value) return;
    _backdropBlur = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kBackdropBlur, value.name);
  }

  Future<void> setMiniPlayerStyle(MiniPlayerStyle value) async {
    if (_miniPlayerStyle == value) return;
    _miniPlayerStyle = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kMiniPlayerStyle, value.name);
  }

  Future<void> setSwipeGesturesEnabled(bool value) async {
    if (_swipeGesturesEnabled == value) return;
    _swipeGesturesEnabled = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kSwipeGesturesEnabled, value);
  }

  Future<void> setCollapsibleBottomBar(bool value) async {
    if (_collapsibleBottomBar == value) return;
    _collapsibleBottomBar = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kCollapsibleBottomBar, value);
  }

  /// Restores every workshop setting to its default value.
  Future<void> resetToDefaults() async {
    _adaptiveCoverAccent = false;
    _customBackdropPath = null;
    _backdropBlur = BackgroundBlurLevel.medium;
    _miniPlayerStyle = MiniPlayerStyle.full;
    _swipeGesturesEnabled = true;
    _collapsibleBottomBar = true;
    notifyListeners();

    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    for (final String key in const <String>[
      _kAdaptiveCoverAccent,
      _kCustomBackdropPath,
      _kBackdropBlur,
      _kMiniPlayerStyle,
      _kSwipeGesturesEnabled,
      _kCollapsibleBottomBar,
    ]) {
      await prefs.remove(key);
    }
  }

  /// Exports the current workshop configuration as formatted JSON suitable for
  /// clipboard sharing or backup.
  String exportPresetJson() {
    final Map<String, Object?> payload = <String, Object?>{
      'schema': presetSchema,
      'adaptiveCoverAccent': _adaptiveCoverAccent,
      'customBackdropPath': _customBackdropPath,
      'backdropBlur': _backdropBlur.name,
      'miniPlayerStyle': _miniPlayerStyle.name,
      'swipeGesturesEnabled': _swipeGesturesEnabled,
      'collapsibleBottomBar': _collapsibleBottomBar,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Validates and applies a JSON preset exported by [exportPresetJson].
  ///
  /// Returns `true` when the payload is valid and applied, or `false` without
  /// modifying current state when the JSON is malformed or has invalid types.
  Future<bool> importPresetJson(String rawJson) async {
    final String trimmed = rawJson.trim();
    if (trimmed.isEmpty) return false;

    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } on FormatException {
      return false;
    }

    if (decoded is! Map<String, dynamic>) return false;

    final Object? schema = decoded['schema'];
    if (schema != null &&
        (schema is! String || !schema.startsWith('glitch_player.workshop'))) {
      return false;
    }

    bool hasAnyKnownKey = false;
    for (final String key in _knownPresetKeys) {
      if (decoded.containsKey(key)) {
        hasAnyKnownKey = true;
        break;
      }
    }
    if (!hasAnyKnownKey) return false;

    bool nextAdaptive = _adaptiveCoverAccent;
    String? nextBackdrop = _customBackdropPath;
    BackgroundBlurLevel nextBlur = _backdropBlur;
    MiniPlayerStyle nextMiniStyle = _miniPlayerStyle;
    bool nextSwipe = _swipeGesturesEnabled;
    bool nextCollapsible = _collapsibleBottomBar;

    if (decoded.containsKey('adaptiveCoverAccent')) {
      final Object? val = decoded['adaptiveCoverAccent'];
      if (val is! bool) return false;
      nextAdaptive = val;
    }
    if (decoded.containsKey('customBackdropPath')) {
      final Object? val = decoded['customBackdropPath'];
      if (val != null && val is! String) return false;
      nextBackdrop = _orNull(val as String?);
    }
    if (decoded.containsKey('backdropBlur')) {
      final Object? val = decoded['backdropBlur'];
      if (val is! String) return false;
      final BackgroundBlurLevel? parsed = _tryDecodeEnum<BackgroundBlurLevel>(
        val,
        BackgroundBlurLevel.values,
      );
      if (parsed == null) return false;
      nextBlur = parsed;
    }
    if (decoded.containsKey('miniPlayerStyle')) {
      final Object? val = decoded['miniPlayerStyle'];
      if (val is! String) return false;
      final MiniPlayerStyle? parsed = _tryDecodeEnum<MiniPlayerStyle>(
        val,
        MiniPlayerStyle.values,
      );
      if (parsed == null) return false;
      nextMiniStyle = parsed;
    }
    if (decoded.containsKey('swipeGesturesEnabled')) {
      final Object? val = decoded['swipeGesturesEnabled'];
      if (val is! bool) return false;
      nextSwipe = val;
    }
    if (decoded.containsKey('collapsibleBottomBar')) {
      final Object? val = decoded['collapsibleBottomBar'];
      if (val is! bool) return false;
      nextCollapsible = val;
    }

    _adaptiveCoverAccent = nextAdaptive;
    _customBackdropPath = nextBackdrop;
    _backdropBlur = nextBlur;
    _miniPlayerStyle = nextMiniStyle;
    _swipeGesturesEnabled = nextSwipe;
    _collapsibleBottomBar = nextCollapsible;
    notifyListeners();

    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs != null) {
      await prefs.setBool(_kAdaptiveCoverAccent, _adaptiveCoverAccent);
      if (_customBackdropPath == null) {
        await prefs.remove(_kCustomBackdropPath);
      } else {
        await prefs.setString(_kCustomBackdropPath, _customBackdropPath!);
      }
      await prefs.setString(_kBackdropBlur, _backdropBlur.name);
      await prefs.setString(_kMiniPlayerStyle, _miniPlayerStyle.name);
      await prefs.setBool(_kSwipeGesturesEnabled, _swipeGesturesEnabled);
      await prefs.setBool(_kCollapsibleBottomBar, _collapsibleBottomBar);
    }

    return true;
  }

  /// Extracts a vibrant accent [Color] from a raw RGBA pixel buffer using fast
  /// stride sampling while ignoring transparent, near-black, near-white, and
  /// desaturated muddy pixels.
  ///
  /// Returns `null` when the buffer is invalid or contains no vibrant pixels.
  static Color? extractAccentFromPixels(
    Uint8List rgbaBytes,
    int width,
    int height,
  ) {
    if (width <= 0 || height <= 0) return null;
    final int pixelCount = width * height;
    if (rgbaBytes.length < pixelCount * 4) return null;

    // Sample at most ~2048 pixels evenly across the buffer.
    final int stride = math.max(1, pixelCount ~/ 2048);

    const int bucketCount = 18; // 20 degrees per hue bucket
    final List<double> weightSum = List<double>.filled(bucketCount, 0.0);
    final List<double> redSum = List<double>.filled(bucketCount, 0.0);
    final List<double> greenSum = List<double>.filled(bucketCount, 0.0);
    final List<double> blueSum = List<double>.filled(bucketCount, 0.0);

    for (int pixel = 0; pixel < pixelCount; pixel += stride) {
      final int offset = pixel * 4;
      final int r = rgbaBytes[offset];
      final int g = rgbaBytes[offset + 1];
      final int b = rgbaBytes[offset + 2];
      final int a = rgbaBytes[offset + 3];
      if (a < 128) continue;

      final HSLColor hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
      // Ignore near-black, near-white, and greyscale/muddy pixels.
      if (hsl.lightness < 0.14 || hsl.lightness > 0.88) continue;
      if (hsl.saturation < 0.22) continue;

      final int bucket = (hsl.hue / (360.0 / bucketCount)).floor() % bucketCount;
      final double midLightnessBonus = 1.0 - (hsl.lightness - 0.5).abs() * 1.1;
      final double weight =
          hsl.saturation * (midLightnessBonus < 0.2 ? 0.2 : midLightnessBonus);

      weightSum[bucket] += weight;
      redSum[bucket] += r * weight;
      greenSum[bucket] += g * weight;
      blueSum[bucket] += b * weight;
    }

    int bestBucket = -1;
    double bestWeight = 0.0;
    for (int i = 0; i < bucketCount; i++) {
      if (weightSum[i] > bestWeight) {
        bestWeight = weightSum[i];
        bestBucket = i;
      }
    }

    if (bestBucket < 0 || bestWeight <= 0.0) return null;

    final int avgR = (redSum[bestBucket] / bestWeight).round().clamp(0, 255);
    final int avgG = (greenSum[bestBucket] / bestWeight).round().clamp(0, 255);
    final int avgB = (blueSum[bestBucket] / bestWeight).round().clamp(0, 255);

    final HSLColor avgHsl =
        HSLColor.fromColor(Color.fromARGB(255, avgR, avgG, avgB));
    final HSLColor refined = avgHsl
        .withSaturation(avgHsl.saturation.clamp(0.48, 0.92))
        .withLightness(avgHsl.lightness.clamp(0.46, 0.68));
    return refined.toColor();
  }

  /// Decodes an encoded image (JPEG/PNG/WebP) at low resolution and extracts
  /// its dominant accent color. Fails soft and returns `null` on error.
  static Future<Color?> extractAccentFromEncodedImage(Uint8List bytes) async {
    if (bytes.isEmpty) return null;
    ui.Codec? codec;
    ui.Image? image;
    try {
      codec = await ui.instantiateImageCodec(bytes, targetWidth: 64);
      final ui.FrameInfo frame = await codec.getNextFrame();
      image = frame.image;
      final ByteData? rgba = await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (rgba == null) return null;
      return extractAccentFromPixels(
        rgba.buffer.asUint8List(),
        image.width,
        image.height,
      );
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      codec?.dispose();
    }
  }

  Future<SharedPreferences?> _ensurePrefs() async {
    if (_prefs != null) return _prefs;
    try {
      _prefs = await SharedPreferences.getInstance();
      return _prefs;
    } catch (_) {
      return null;
    }
  }

  static String? _orNull(String? value) {
    final String? trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  static T _decodeEnum<T extends Enum>(
    String? raw,
    List<T> values,
    T fallback,
  ) {
    return _tryDecodeEnum<T>(raw, values) ?? fallback;
  }

  static T? _tryDecodeEnum<T extends Enum>(String? raw, List<T> values) {
    if (raw == null || raw.isEmpty) return null;
    for (final T value in values) {
      if (value.name == raw) return value;
    }
    return null;
  }
}
