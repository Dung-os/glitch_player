import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart' show BorderRadius, Color, HSLColor;
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Visual density / layout preset for the bottom mini-player bar.
enum MiniPlayerStyle { full, compact, capsule, minimal, deck }

extension MiniPlayerStyleX on MiniPlayerStyle {
  String get label => switch (this) {
    MiniPlayerStyle.full => 'ПОЛНЫЙ',
    MiniPlayerStyle.compact => 'КОМПАКТНЫЙ',
    MiniPlayerStyle.capsule => 'КАПСУЛА',
    MiniPlayerStyle.minimal => 'МИНИМАЛИЗМ',
    MiniPlayerStyle.deck => 'КОЛОДА',
  };

  String get studioTitle => switch (this) {
    MiniPlayerStyle.full => 'Стандартный',
    MiniPlayerStyle.compact => 'Компактный',
    MiniPlayerStyle.capsule => 'Капсула',
    MiniPlayerStyle.minimal => 'Минимализм',
    MiniPlayerStyle.deck => 'Колода',
  };
}

/// Backdrop Gaussian blur intensity preset for cover art / custom wallpaper.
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

/// Target visual slot for an imported image from the user's visual library.
enum VisualSlot { appBackdrop, playerBackdrop, defaultCover }

extension VisualSlotX on VisualSlot {
  String get label => switch (this) {
    VisualSlot.appBackdrop => 'Фон приложения',
    VisualSlot.playerBackdrop => 'Фон плеера',
    VisualSlot.defaultCover => 'Обложка по умолчанию',
  };

  String get badge => switch (this) {
    VisualSlot.appBackdrop => 'APP',
    VisualSlot.playerBackdrop => 'PLR',
    VisualSlot.defaultCover => 'ART',
  };
}

/// Visual presentation style for the full-screen player artwork & layout.
enum PlayerVisualStyle { standard, vinyl, largeCover }

extension PlayerVisualStyleX on PlayerVisualStyle {
  String get label => switch (this) {
    PlayerVisualStyle.standard => 'Стандартный',
    PlayerVisualStyle.vinyl => 'Пластинка',
    PlayerVisualStyle.largeCover => 'Большой',
  };
}

/// Backdrop rendering strategy for the full-screen player.
enum PlayerBackdropMode { none, tint, blended, artwork, custom }

extension PlayerBackdropModeX on PlayerBackdropMode {
  String get label => switch (this) {
    PlayerBackdropMode.none => 'Нет',
    PlayerBackdropMode.tint => 'Оттенок',
    PlayerBackdropMode.blended => 'Объединённый',
    PlayerBackdropMode.artwork => 'Обложка',
    PlayerBackdropMode.custom => 'Свой фон',
  };
}

/// Seekbar visual style in the player screen.
enum SeekbarStyle { win95Blocks, waveform, neonLine }

extension SeekbarStyleX on SeekbarStyle {
  String get label => switch (this) {
    SeekbarStyle.win95Blocks => 'Win95 Блоки',
    SeekbarStyle.waveform => 'Волна',
    SeekbarStyle.neonLine => 'Неон-линия',
  };

  String get shortLabel => switch (this) {
    SeekbarStyle.win95Blocks => 'WIN95',
    SeekbarStyle.waveform => 'ВОЛНА',
    SeekbarStyle.neonLine => 'НЕОН',
  };
}

/// Corner geometry for artwork thumbnails in the mini-player.
enum CoverShape { square, rounded, circle }

extension CoverShapeX on CoverShape {
  String get label => switch (this) {
    CoverShape.square => 'Квадрат',
    CoverShape.rounded => 'Скруглённая',
    CoverShape.circle => 'Круг',
  };

  BorderRadius borderRadiusFor(double size) => switch (this) {
    CoverShape.square => BorderRadius.zero,
    CoverShape.rounded => BorderRadius.circular(math.min(10.0, size * 0.22)),
    CoverShape.circle => BorderRadius.circular(size / 2),
  };
}

/// Progress indicator style rendered inside the mini-player.
enum MiniProgressStyle { backgroundFill, bottomLine, none }

extension MiniProgressStyleX on MiniProgressStyle {
  String get label => switch (this) {
    MiniProgressStyle.backgroundFill => 'Заливка фона',
    MiniProgressStyle.bottomLine => 'Линия снизу',
    MiniProgressStyle.none => 'Выкл',
  };
}

/// Swipe action triggered on track rows in library/search lists.
enum TrackSwipeAction { none, addToQueue, toggleFavorite }

extension TrackSwipeActionX on TrackSwipeAction {
  String get label => switch (this) {
    TrackSwipeAction.none => 'Выкл',
    TrackSwipeAction.addToQueue => '+ В очередь',
    TrackSwipeAction.toggleFavorite => '♥ Лайк',
  };
}

/// Saved named visual preset containing a validated workshop configuration map.
@immutable
class WorkshopPreset {
  const WorkshopPreset({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.config,
  });

  final String id;
  final String name;
  final DateTime createdAt;
  final Map<String, dynamic> config;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'createdAt': createdAt.toIso8601String(),
    'config': config,
  };

  static WorkshopPreset? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Object? id = raw['id'];
    final Object? name = raw['name'];
    final Object? createdRaw = raw['createdAt'];
    final Object? configRaw = raw['config'];
    if (id is! String || id.trim().isEmpty) return null;
    if (name is! String || name.trim().isEmpty) return null;
    if (configRaw is! Map) return null;

    DateTime parsedDate = DateTime.fromMillisecondsSinceEpoch(0);
    if (createdRaw is String) {
      parsedDate = DateTime.tryParse(createdRaw) ?? parsedDate;
    }

    final Map<String, dynamic> config = <String, dynamic>{};
    configRaw.forEach((Object? k, Object? v) {
      if (k is String) config[k] = v;
    });

    return WorkshopPreset(
      id: id.trim(),
      name: name.trim(),
      createdAt: parsedDate,
      config: config,
    );
  }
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

  /// Optional directory override for tests importing files into `visual_library`.
  @visibleForTesting
  static Directory? testStorageDirOverride;

  /// Optional per-instance directory override for isolated unit tests.
  @visibleForTesting
  Directory? testLibraryDirOverride;

  static const String presetSchema = 'glitch_player.workshop.v2';

  static const String _kAdaptiveCoverAccent = 'workshop.adaptive_cover_accent';
  static const String _kCustomBackdropPath = 'workshop.custom_backdrop_path';
  static const String _kBackdropBlur = 'workshop.backdrop_blur';
  static const String _kMiniPlayerStyle = 'workshop.mini_player_style';
  static const String _kSwipeGesturesEnabled = 'workshop.swipe_gestures_enabled';
  static const String _kCollapsibleBottomBar = 'workshop.collapsible_bottom_bar';

  static const String _kAppBackdropPath = 'workshop.app_backdrop_path';
  static const String _kDefaultCoverPath = 'workshop.default_cover_path';
  static const String _kVisualLibraryPaths = 'workshop.visual_library_paths';
  static const String _kGlassOpacity = 'workshop.glass_opacity';
  static const String _kGlassBlur = 'workshop.glass_blur';
  static const String _kBackdropBlurPx = 'workshop.backdrop_blur_px';
  static const String _kBackdropDim = 'workshop.backdrop_dim';
  static const String _kShowPlatformBadges = 'workshop.show_platform_badges';
  static const String _kAutoFetchOnlineCovers =
      'workshop.auto_fetch_online_covers';
  static const String _kPlayerStyle = 'workshop.player_style';
  static const String _kPlayerBackdropMode = 'workshop.player_backdrop_mode';
  static const String _kSeekbarStyle = 'workshop.seekbar_style';
  static const String _kMiniCoverShape = 'workshop.mini_cover_shape';
  static const String _kMiniProgressStyle = 'workshop.mini_progress_style';
  static const String _kMiniPlayerArtTint = 'workshop.mini_player_art_tint';
  static const String _kLibrarySwipeLeft = 'workshop.library_swipe_left';
  static const String _kLibrarySwipeRight = 'workshop.library_swipe_right';
  static const String _kMiniPlayerSwipeSkip = 'workshop.mini_player_swipe_skip';
  static const String _kSavedPresets = 'workshop.saved_presets';

  static const Set<String> _knownPresetKeys = <String>{
    'adaptiveCoverAccent',
    'customBackdropPath',
    'backdropBlur',
    'miniPlayerStyle',
    'swipeGesturesEnabled',
    'collapsibleBottomBar',
    'appBackdropPath',
    'defaultCoverPath',
    'glassOpacity',
    'glassBlur',
    'backdropBlurPx',
    'backdropDim',
    'showPlatformBadges',
    'autoFetchOnlineCovers',
    'playerStyle',
    'playerBackdropMode',
    'seekbarStyle',
    'miniCoverShape',
    'miniProgressStyle',
    'miniPlayerArtTint',
    'librarySwipeLeft',
    'librarySwipeRight',
    'miniPlayerSwipeSkip',
  };

  static const Set<String> _allowedImageExtensions = <String>{
    '.jpg',
    '.jpeg',
    '.png',
    '.webp',
    '.gif',
  };

  static int _importCounter = 0;

  SharedPreferences? _prefs;
  Future<void>? _loading;

  bool _adaptiveCoverAccent = false;
  String? _customBackdropPath;
  BackgroundBlurLevel _backdropBlur = BackgroundBlurLevel.medium;
  MiniPlayerStyle _miniPlayerStyle = MiniPlayerStyle.full;
  bool _swipeGesturesEnabled = true;
  bool _collapsibleBottomBar = true;

  String? _appBackdropPath;
  String? _defaultCoverPath;
  final List<String> _visualLibraryPaths = <String>[];
  double _glassOpacity = 0.78;
  double _glassBlur = 8.0;
  double _backdropBlurPx = 6.0;
  double _backdropDim = 0.48;
  bool _showPlatformBadges = true;
  bool _autoFetchOnlineCovers = true;
  PlayerVisualStyle _playerStyle = PlayerVisualStyle.standard;
  PlayerBackdropMode _playerBackdropMode = PlayerBackdropMode.artwork;
  SeekbarStyle _seekbarStyle = SeekbarStyle.win95Blocks;
  CoverShape _miniCoverShape = CoverShape.rounded;
  MiniProgressStyle _miniProgressStyle = MiniProgressStyle.backgroundFill;
  bool _miniPlayerArtTint = true;
  TrackSwipeAction _librarySwipeLeft = TrackSwipeAction.addToQueue;
  TrackSwipeAction _librarySwipeRight = TrackSwipeAction.toggleFavorite;
  bool _miniPlayerSwipeSkip = true;
  final List<WorkshopPreset> _savedPresets = <WorkshopPreset>[];

  bool get isLoaded => _prefs != null;

  /// Subtly tints player accents toward the dominant color of track artwork.
  bool get adaptiveCoverAccent => _adaptiveCoverAccent;

  /// Optional absolute path to a custom background wallpaper image for the player.
  String? get customBackdropPath => _customBackdropPath;

  /// Blur strength preset applied behind player & library overlays.
  BackgroundBlurLevel get backdropBlur => _backdropBlur;

  /// Gaussian blur sigma matching [backdropBlur].
  double get backdropBlurSigma => _backdropBlur.sigma;

  /// Visual layout preset for the bottom mini-player.
  MiniPlayerStyle get miniPlayerStyle => _miniPlayerStyle;

  /// Enables swipe left/right on artwork for next/prev and swipe down to close.
  bool get swipeGesturesEnabled => _swipeGesturesEnabled;

  /// Automatically collapses bottom navigation bar while scrolling long lists.
  bool get collapsibleBottomBar => _collapsibleBottomBar;

  /// Global custom wallpaper path rendered across all screens.
  String? get appBackdropPath => _appBackdropPath;

  /// Global custom fallback cover path when a track has no artwork.
  String? get defaultCoverPath => _defaultCoverPath;

  /// Imported wallpapers & covers managed under `<appSupport>/visual_library/`.
  List<String> get visualLibraryPaths =>
      List<String>.unmodifiable(_visualLibraryPaths);

  /// Translucent panel fill opacity (`0.15..1.0`).
  double get glassOpacity => _glassOpacity;

  /// Backdrop glass blur radius in pixels (`0.0..24.0`).
  double get glassBlur => _glassBlur;

  /// Fine-grained wallpaper Gaussian blur radius in pixels (`0.0..30.0`).
  double get backdropBlurPx => _backdropBlurPx;

  /// Wallpaper dimming veil opacity (`0.0..0.85`).
  double get backdropDim => _backdropDim;

  /// Displays platform origin badges (YT / SC / DZ) on online tracks.
  bool get showPlatformBadges => _showPlatformBadges;

  /// Automatically fetches HD covers from Deezer / iTunes when art is missing.
  bool get autoFetchOnlineCovers => _autoFetchOnlineCovers;

  /// Visual presentation layout for the full-screen player.
  PlayerVisualStyle get playerStyle => _playerStyle;

  /// Backdrop rendering mode for the full-screen player.
  PlayerBackdropMode get playerBackdropMode => _playerBackdropMode;

  /// Seekbar rendering style in the full-screen player.
  SeekbarStyle get seekbarStyle => _seekbarStyle;

  /// Cover shape inside the mini-player bar.
  CoverShape get miniCoverShape => _miniCoverShape;

  /// Progress bar visualization mode inside the mini-player bar.
  MiniProgressStyle get miniProgressStyle => _miniProgressStyle;

  /// Tints mini-player surface using active cover accent when enabled.
  bool get miniPlayerArtTint => _miniPlayerArtTint;

  /// Action invoked on left-swiping a track row.
  TrackSwipeAction get librarySwipeLeft => _librarySwipeLeft;

  /// Action invoked on right-swiping a track row.
  TrackSwipeAction get librarySwipeRight => _librarySwipeRight;

  /// Allows horizontal swipe across the mini-player to skip tracks.
  bool get miniPlayerSwipeSkip => _miniPlayerSwipeSkip;

  /// User-saved named presets stored locally.
  List<WorkshopPreset> get savedPresets =>
      List<WorkshopPreset>.unmodifiable(_savedPresets);

  /// Returns the currently assigned image path for [slot].
  String? pathForSlot(VisualSlot slot) => switch (slot) {
    VisualSlot.appBackdrop => _appBackdropPath,
    VisualSlot.playerBackdrop => _customBackdropPath,
    VisualSlot.defaultCover => _defaultCoverPath,
  };

  /// Lists every [VisualSlot] currently pointing at [path].
  List<VisualSlot> slotsForPath(String path) {
    final List<VisualSlot> assigned = <VisualSlot>[];
    if (_appBackdropPath == path) assigned.add(VisualSlot.appBackdrop);
    if (_customBackdropPath == path) assigned.add(VisualSlot.playerBackdrop);
    if (_defaultCoverPath == path) assigned.add(VisualSlot.defaultCover);
    return assigned;
  }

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

      _appBackdropPath = _orNull(prefs.getString(_kAppBackdropPath));
      _defaultCoverPath = _orNull(prefs.getString(_kDefaultCoverPath));

      _visualLibraryPaths
        ..clear()
        ..addAll(
          (prefs.getStringList(_kVisualLibraryPaths) ?? const <String>[])
              .map((String e) => e.trim())
              .where((String e) => e.isNotEmpty),
        );

      _glassOpacity =
          (prefs.getDouble(_kGlassOpacity) ?? _glassOpacity).clamp(0.15, 1.0);
      _glassBlur = (prefs.getDouble(_kGlassBlur) ?? _glassBlur).clamp(0.0, 24.0);
      _backdropBlurPx =
          (prefs.getDouble(_kBackdropBlurPx) ?? _backdropBlurPx).clamp(0.0, 30.0);
      _backdropDim =
          (prefs.getDouble(_kBackdropDim) ?? _backdropDim).clamp(0.0, 0.85);
      _showPlatformBadges =
          prefs.getBool(_kShowPlatformBadges) ?? _showPlatformBadges;
      _autoFetchOnlineCovers =
          prefs.getBool(_kAutoFetchOnlineCovers) ?? _autoFetchOnlineCovers;
      _playerStyle = _decodeEnum<PlayerVisualStyle>(
        prefs.getString(_kPlayerStyle),
        PlayerVisualStyle.values,
        _playerStyle,
      );
      _playerBackdropMode = _decodeEnum<PlayerBackdropMode>(
        prefs.getString(_kPlayerBackdropMode),
        PlayerBackdropMode.values,
        _playerBackdropMode,
      );
      _seekbarStyle = _decodeEnum<SeekbarStyle>(
        prefs.getString(_kSeekbarStyle),
        SeekbarStyle.values,
        _seekbarStyle,
      );
      _miniCoverShape = _decodeEnum<CoverShape>(
        prefs.getString(_kMiniCoverShape),
        CoverShape.values,
        _miniCoverShape,
      );
      _miniProgressStyle = _decodeEnum<MiniProgressStyle>(
        prefs.getString(_kMiniProgressStyle),
        MiniProgressStyle.values,
        _miniProgressStyle,
      );
      _miniPlayerArtTint =
          prefs.getBool(_kMiniPlayerArtTint) ?? _miniPlayerArtTint;
      _librarySwipeLeft = _decodeEnum<TrackSwipeAction>(
        prefs.getString(_kLibrarySwipeLeft),
        TrackSwipeAction.values,
        _librarySwipeLeft,
      );
      _librarySwipeRight = _decodeEnum<TrackSwipeAction>(
        prefs.getString(_kLibrarySwipeRight),
        TrackSwipeAction.values,
        _librarySwipeRight,
      );
      _miniPlayerSwipeSkip =
          prefs.getBool(_kMiniPlayerSwipeSkip) ?? _miniPlayerSwipeSkip;

      _savedPresets.clear();
      final String? rawPresets = prefs.getString(_kSavedPresets);
      if (rawPresets != null && rawPresets.trim().isNotEmpty) {
        try {
          final Object? decoded = jsonDecode(rawPresets);
          if (decoded is List) {
            for (final Object? item in decoded) {
              final WorkshopPreset? preset = WorkshopPreset.fromJson(item);
              if (preset != null) _savedPresets.add(preset);
            }
          }
        } catch (_) {
          // Ignore malformed persisted preset cache.
        }
      }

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

  Future<void> setAppBackdropPath(String? path) async {
    final String? normalized = _orNull(path);
    if (_appBackdropPath == normalized) return;
    _appBackdropPath = normalized;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    if (normalized == null) {
      await prefs.remove(_kAppBackdropPath);
    } else {
      await prefs.setString(_kAppBackdropPath, normalized);
    }
  }

  Future<void> setDefaultCoverPath(String? path) async {
    final String? normalized = _orNull(path);
    if (_defaultCoverPath == normalized) return;
    _defaultCoverPath = normalized;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    if (normalized == null) {
      await prefs.remove(_kDefaultCoverPath);
    } else {
      await prefs.setString(_kDefaultCoverPath, normalized);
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

  Future<void> setGlassOpacity(double value) async {
    final double clamped = value.clamp(0.15, 1.0).toDouble();
    if ((_glassOpacity - clamped).abs() < 0.0005) return;
    _glassOpacity = clamped;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setDouble(_kGlassOpacity, clamped);
  }

  Future<void> setGlassBlur(double value) async {
    final double clamped = value.clamp(0.0, 24.0).toDouble();
    if ((_glassBlur - clamped).abs() < 0.0005) return;
    _glassBlur = clamped;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setDouble(_kGlassBlur, clamped);
  }

  Future<void> setBackdropBlurPx(double value) async {
    final double clamped = value.clamp(0.0, 30.0).toDouble();
    if ((_backdropBlurPx - clamped).abs() < 0.0005) return;
    _backdropBlurPx = clamped;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setDouble(_kBackdropBlurPx, clamped);
  }

  Future<void> setBackdropDim(double value) async {
    final double clamped = value.clamp(0.0, 0.85).toDouble();
    if ((_backdropDim - clamped).abs() < 0.0005) return;
    _backdropDim = clamped;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setDouble(_kBackdropDim, clamped);
  }

  Future<void> setShowPlatformBadges(bool value) async {
    if (_showPlatformBadges == value) return;
    _showPlatformBadges = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kShowPlatformBadges, value);
  }

  Future<void> setAutoFetchOnlineCovers(bool value) async {
    if (_autoFetchOnlineCovers == value) return;
    _autoFetchOnlineCovers = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kAutoFetchOnlineCovers, value);
  }

  Future<void> setPlayerStyle(PlayerVisualStyle value) async {
    if (_playerStyle == value) return;
    _playerStyle = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kPlayerStyle, value.name);
  }

  Future<void> setPlayerBackdropMode(PlayerBackdropMode value) async {
    if (_playerBackdropMode == value) return;
    _playerBackdropMode = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kPlayerBackdropMode, value.name);
  }

  Future<void> setSeekbarStyle(SeekbarStyle value) async {
    if (_seekbarStyle == value) return;
    _seekbarStyle = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kSeekbarStyle, value.name);
  }

  Future<void> setMiniCoverShape(CoverShape value) async {
    if (_miniCoverShape == value) return;
    _miniCoverShape = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kMiniCoverShape, value.name);
  }

  Future<void> setMiniProgressStyle(MiniProgressStyle value) async {
    if (_miniProgressStyle == value) return;
    _miniProgressStyle = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kMiniProgressStyle, value.name);
  }

  Future<void> setMiniPlayerArtTint(bool value) async {
    if (_miniPlayerArtTint == value) return;
    _miniPlayerArtTint = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kMiniPlayerArtTint, value);
  }

  Future<void> setLibrarySwipeLeft(TrackSwipeAction value) async {
    if (_librarySwipeLeft == value) return;
    _librarySwipeLeft = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kLibrarySwipeLeft, value.name);
  }

  Future<void> setLibrarySwipeRight(TrackSwipeAction value) async {
    if (_librarySwipeRight == value) return;
    _librarySwipeRight = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setString(_kLibrarySwipeRight, value.name);
  }

  Future<void> setMiniPlayerSwipeSkip(bool value) async {
    if (_miniPlayerSwipeSkip == value) return;
    _miniPlayerSwipeSkip = value;
    notifyListeners();
    final SharedPreferences? prefs = await _ensurePrefs();
    await prefs?.setBool(_kMiniPlayerSwipeSkip, value);
  }

  /// Opens the platform gallery / file picker, copies the selected image into
  /// `<appSupport>/visual_library/`, adds it to [visualLibraryPaths], and
  /// returns the persisted file path.
  Future<String?> pickAndImportImage() async {
    try {
      String? pickedPath;
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        final XFile? image = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1920,
          imageQuality: 90,
        );
        pickedPath = image?.path;
      } else {
        const fs.XTypeGroup imageGroup = fs.XTypeGroup(
          label: 'Изображения',
          extensions: <String>['png', 'jpg', 'jpeg', 'webp'],
        );
        final fs.XFile? file = await fs.openFile(
          acceptedTypeGroups: const <fs.XTypeGroup>[imageGroup],
        );
        pickedPath = file?.path;
      }

      if (pickedPath == null || pickedPath.trim().isEmpty) return null;
      return await importFileToLibrary(pickedPath);
    } catch (error) {
      debugPrint('[WORKSHOP] pickAndImportImage failed: $error');
      return null;
    }
  }

  /// Copies [sourcePath] into the app-managed `visual_library` directory so
  /// temporary gallery URIs never vanish, appends it to [visualLibraryPaths],
  /// and returns the stable copied path.
  Future<String?> importFileToLibrary(String sourcePath) async {
    final String trimmed = sourcePath.trim();
    if (trimmed.isEmpty) return null;

    try {
      final File source = File(trimmed);
      if (!await source.exists()) return null;

      final Directory libraryDir = await _resolveVisualLibraryDirectory();
      if (!await libraryDir.exists()) {
        await libraryDir.create(recursive: true);
      }

      final String rawExt = p.extension(trimmed).toLowerCase();
      final String ext =
          _allowedImageExtensions.contains(rawExt) ? rawExt : '.jpg';
      final int millis = DateTime.now().millisecondsSinceEpoch;
      final int seq = _importCounter++;
      final String fileName = 'img_${millis}_$seq$ext';
      final File dest = File(p.join(libraryDir.path, fileName));

      await source.copy(dest.path);

      if (!_visualLibraryPaths.contains(dest.path)) {
        _visualLibraryPaths.insert(0, dest.path);
      }
      notifyListeners();

      final SharedPreferences? prefs = await _ensurePrefs();
      await prefs?.setStringList(_kVisualLibraryPaths, _visualLibraryPaths);
      return dest.path;
    } catch (error) {
      debugPrint('[WORKSHOP] importFileToLibrary failed: $error');
      return null;
    }
  }

  /// Assigns [path] (or `null` to clear) to [slot], keeping
  /// [customBackdropPath] synced with [VisualSlot.playerBackdrop].
  Future<void> assignSlot(VisualSlot slot, String? path) async {
    final String? normalized = _orNull(path);
    switch (slot) {
      case VisualSlot.appBackdrop:
        await setAppBackdropPath(normalized);
      case VisualSlot.playerBackdrop:
        await setCustomBackdropPath(normalized);
        if (normalized != null) {
          await setPlayerBackdropMode(PlayerBackdropMode.custom);
        } else if (_playerBackdropMode == PlayerBackdropMode.custom) {
          await setPlayerBackdropMode(PlayerBackdropMode.artwork);
        }
      case VisualSlot.defaultCover:
        await setDefaultCoverPath(normalized);
    }
  }

  /// Removes [path] from [visualLibraryPaths], clears any slot referencing it,
  /// and safely deletes the file from disk if present.
  Future<void> removeImageFromLibrary(String path) async {
    final bool removed = _visualLibraryPaths.remove(path);
    bool slotsChanged = false;

    if (_appBackdropPath == path) {
      _appBackdropPath = null;
      slotsChanged = true;
    }
    if (_customBackdropPath == path) {
      _customBackdropPath = null;
      if (_playerBackdropMode == PlayerBackdropMode.custom) {
        _playerBackdropMode = PlayerBackdropMode.artwork;
      }
      slotsChanged = true;
    }
    if (_defaultCoverPath == path) {
      _defaultCoverPath = null;
      slotsChanged = true;
    }

    if (removed || slotsChanged) {
      notifyListeners();
    }

    try {
      final File file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore filesystem deletion failures so UI never crashes.
    }

    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    await prefs.setStringList(_kVisualLibraryPaths, _visualLibraryPaths);
    if (_appBackdropPath == null) {
      await prefs.remove(_kAppBackdropPath);
    }
    if (_customBackdropPath == null) {
      await prefs.remove(_kCustomBackdropPath);
      await prefs.setString(_kPlayerBackdropMode, _playerBackdropMode.name);
    }
    if (_defaultCoverPath == null) {
      await prefs.remove(_kDefaultCoverPath);
    }
  }

  /// Saves the current configuration as a named preset and persists it.
  Future<WorkshopPreset> saveNamedPreset(String name) async {
    final String trimmed = name.trim();
    final String safeName = trimmed.isEmpty
        ? 'Пресет ${_savedPresets.length + 1}'
        : trimmed;
    final DateTime now = DateTime.now();
    final WorkshopPreset preset = WorkshopPreset(
      id: 'preset_${now.microsecondsSinceEpoch}_${_importCounter++}',
      name: safeName,
      createdAt: now,
      config: _buildConfigMap(),
    );

    _savedPresets.insert(0, preset);
    notifyListeners();
    await _persistSavedPresets();
    return preset;
  }

  /// Applies a previously saved preset by [id]. Returns `false` if not found.
  Future<bool> applyNamedPreset(String id) async {
    WorkshopPreset? target;
    for (final WorkshopPreset preset in _savedPresets) {
      if (preset.id == id) {
        target = preset;
        break;
      }
    }
    if (target == null) return false;
    return _applyValidatedConfigMap(target.config);
  }

  /// Deletes a saved preset by [id].
  Future<void> deleteNamedPreset(String id) async {
    final int before = _savedPresets.length;
    _savedPresets.removeWhere((WorkshopPreset p) => p.id == id);
    if (_savedPresets.length == before) return;
    notifyListeners();
    await _persistSavedPresets();
  }

  /// Restores every workshop setting to its default value.
  Future<void> resetToDefaults() async {
    _adaptiveCoverAccent = false;
    _customBackdropPath = null;
    _backdropBlur = BackgroundBlurLevel.medium;
    _miniPlayerStyle = MiniPlayerStyle.full;
    _swipeGesturesEnabled = true;
    _collapsibleBottomBar = true;

    _appBackdropPath = null;
    _defaultCoverPath = null;
    _visualLibraryPaths.clear();
    _glassOpacity = 0.78;
    _glassBlur = 8.0;
    _backdropBlurPx = 6.0;
    _backdropDim = 0.48;
    _showPlatformBadges = true;
    _autoFetchOnlineCovers = true;
    _playerStyle = PlayerVisualStyle.standard;
    _playerBackdropMode = PlayerBackdropMode.artwork;
    _seekbarStyle = SeekbarStyle.win95Blocks;
    _miniCoverShape = CoverShape.rounded;
    _miniProgressStyle = MiniProgressStyle.backgroundFill;
    _miniPlayerArtTint = true;
    _librarySwipeLeft = TrackSwipeAction.addToQueue;
    _librarySwipeRight = TrackSwipeAction.toggleFavorite;
    _miniPlayerSwipeSkip = true;
    _savedPresets.clear();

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
      _kAppBackdropPath,
      _kDefaultCoverPath,
      _kVisualLibraryPaths,
      _kGlassOpacity,
      _kGlassBlur,
      _kBackdropBlurPx,
      _kBackdropDim,
      _kShowPlatformBadges,
      _kAutoFetchOnlineCovers,
      _kPlayerStyle,
      _kPlayerBackdropMode,
      _kSeekbarStyle,
      _kMiniCoverShape,
      _kMiniProgressStyle,
      _kMiniPlayerArtTint,
      _kLibrarySwipeLeft,
      _kLibrarySwipeRight,
      _kMiniPlayerSwipeSkip,
      _kSavedPresets,
    ]) {
      await prefs.remove(key);
    }
  }

  /// Exports the current workshop configuration as formatted JSON suitable for
  /// clipboard sharing or backup.
  String exportPresetJson() {
    return const JsonEncoder.withIndent('  ').convert(_buildConfigMap());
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
    return _applyValidatedConfigMap(decoded);
  }

  Map<String, dynamic> _buildConfigMap() {
    return <String, dynamic>{
      'schema': presetSchema,
      'adaptiveCoverAccent': _adaptiveCoverAccent,
      'customBackdropPath': _customBackdropPath,
      'backdropBlur': _backdropBlur.name,
      'miniPlayerStyle': _miniPlayerStyle.name,
      'swipeGesturesEnabled': _swipeGesturesEnabled,
      'collapsibleBottomBar': _collapsibleBottomBar,
      'appBackdropPath': _appBackdropPath,
      'defaultCoverPath': _defaultCoverPath,
      'glassOpacity': _glassOpacity,
      'glassBlur': _glassBlur,
      'backdropBlurPx': _backdropBlurPx,
      'backdropDim': _backdropDim,
      'showPlatformBadges': _showPlatformBadges,
      'autoFetchOnlineCovers': _autoFetchOnlineCovers,
      'playerStyle': _playerStyle.name,
      'playerBackdropMode': _playerBackdropMode.name,
      'seekbarStyle': _seekbarStyle.name,
      'miniCoverShape': _miniCoverShape.name,
      'miniProgressStyle': _miniProgressStyle.name,
      'miniPlayerArtTint': _miniPlayerArtTint,
      'librarySwipeLeft': _librarySwipeLeft.name,
      'librarySwipeRight': _librarySwipeRight.name,
      'miniPlayerSwipeSkip': _miniPlayerSwipeSkip,
    };
  }

  Future<bool> _applyValidatedConfigMap(Map<String, dynamic> decoded) async {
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

    String? nextAppBackdrop = _appBackdropPath;
    String? nextDefaultCover = _defaultCoverPath;
    double nextGlassOpacity = _glassOpacity;
    double nextGlassBlur = _glassBlur;
    double nextBackdropBlurPx = _backdropBlurPx;
    double nextBackdropDim = _backdropDim;
    bool nextShowPlatformBadges = _showPlatformBadges;
    bool nextAutoFetchCovers = _autoFetchOnlineCovers;
    PlayerVisualStyle nextPlayerStyle = _playerStyle;
    PlayerBackdropMode nextPlayerBackdropMode = _playerBackdropMode;
    SeekbarStyle nextSeekbarStyle = _seekbarStyle;
    CoverShape nextMiniCoverShape = _miniCoverShape;
    MiniProgressStyle nextMiniProgressStyle = _miniProgressStyle;
    bool nextMiniPlayerArtTint = _miniPlayerArtTint;
    TrackSwipeAction nextLibrarySwipeLeft = _librarySwipeLeft;
    TrackSwipeAction nextLibrarySwipeRight = _librarySwipeRight;
    bool nextMiniPlayerSwipeSkip = _miniPlayerSwipeSkip;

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
    if (decoded.containsKey('appBackdropPath')) {
      final Object? val = decoded['appBackdropPath'];
      if (val != null && val is! String) return false;
      nextAppBackdrop = _orNull(val as String?);
    }
    if (decoded.containsKey('defaultCoverPath')) {
      final Object? val = decoded['defaultCoverPath'];
      if (val != null && val is! String) return false;
      nextDefaultCover = _orNull(val as String?);
    }
    if (decoded.containsKey('glassOpacity')) {
      final Object? val = decoded['glassOpacity'];
      if (val is! num || !val.isFinite) return false;
      nextGlassOpacity = val.toDouble().clamp(0.15, 1.0);
    }
    if (decoded.containsKey('glassBlur')) {
      final Object? val = decoded['glassBlur'];
      if (val is! num || !val.isFinite) return false;
      nextGlassBlur = val.toDouble().clamp(0.0, 24.0);
    }
    if (decoded.containsKey('backdropBlurPx')) {
      final Object? val = decoded['backdropBlurPx'];
      if (val is! num || !val.isFinite) return false;
      nextBackdropBlurPx = val.toDouble().clamp(0.0, 30.0);
    }
    if (decoded.containsKey('backdropDim')) {
      final Object? val = decoded['backdropDim'];
      if (val is! num || !val.isFinite) return false;
      nextBackdropDim = val.toDouble().clamp(0.0, 0.85);
    }
    if (decoded.containsKey('showPlatformBadges')) {
      final Object? val = decoded['showPlatformBadges'];
      if (val is! bool) return false;
      nextShowPlatformBadges = val;
    }
    if (decoded.containsKey('autoFetchOnlineCovers')) {
      final Object? val = decoded['autoFetchOnlineCovers'];
      if (val is! bool) return false;
      nextAutoFetchCovers = val;
    }
    if (decoded.containsKey('playerStyle')) {
      final Object? val = decoded['playerStyle'];
      if (val is! String) return false;
      final PlayerVisualStyle? parsed = _tryDecodeEnum<PlayerVisualStyle>(
        val,
        PlayerVisualStyle.values,
      );
      if (parsed == null) return false;
      nextPlayerStyle = parsed;
    }
    if (decoded.containsKey('playerBackdropMode')) {
      final Object? val = decoded['playerBackdropMode'];
      if (val is! String) return false;
      final PlayerBackdropMode? parsed = _tryDecodeEnum<PlayerBackdropMode>(
        val,
        PlayerBackdropMode.values,
      );
      if (parsed == null) return false;
      nextPlayerBackdropMode = parsed;
    }
    if (decoded.containsKey('seekbarStyle')) {
      final Object? val = decoded['seekbarStyle'];
      if (val is! String) return false;
      final SeekbarStyle? parsed = _tryDecodeEnum<SeekbarStyle>(
        val,
        SeekbarStyle.values,
      );
      if (parsed == null) return false;
      nextSeekbarStyle = parsed;
    }
    if (decoded.containsKey('miniCoverShape')) {
      final Object? val = decoded['miniCoverShape'];
      if (val is! String) return false;
      final CoverShape? parsed = _tryDecodeEnum<CoverShape>(
        val,
        CoverShape.values,
      );
      if (parsed == null) return false;
      nextMiniCoverShape = parsed;
    }
    if (decoded.containsKey('miniProgressStyle')) {
      final Object? val = decoded['miniProgressStyle'];
      if (val is! String) return false;
      final MiniProgressStyle? parsed = _tryDecodeEnum<MiniProgressStyle>(
        val,
        MiniProgressStyle.values,
      );
      if (parsed == null) return false;
      nextMiniProgressStyle = parsed;
    }
    if (decoded.containsKey('miniPlayerArtTint')) {
      final Object? val = decoded['miniPlayerArtTint'];
      if (val is! bool) return false;
      nextMiniPlayerArtTint = val;
    }
    if (decoded.containsKey('librarySwipeLeft')) {
      final Object? val = decoded['librarySwipeLeft'];
      if (val is! String) return false;
      final TrackSwipeAction? parsed = _tryDecodeEnum<TrackSwipeAction>(
        val,
        TrackSwipeAction.values,
      );
      if (parsed == null) return false;
      nextLibrarySwipeLeft = parsed;
    }
    if (decoded.containsKey('librarySwipeRight')) {
      final Object? val = decoded['librarySwipeRight'];
      if (val is! String) return false;
      final TrackSwipeAction? parsed = _tryDecodeEnum<TrackSwipeAction>(
        val,
        TrackSwipeAction.values,
      );
      if (parsed == null) return false;
      nextLibrarySwipeRight = parsed;
    }
    if (decoded.containsKey('miniPlayerSwipeSkip')) {
      final Object? val = decoded['miniPlayerSwipeSkip'];
      if (val is! bool) return false;
      nextMiniPlayerSwipeSkip = val;
    }

    _adaptiveCoverAccent = nextAdaptive;
    _customBackdropPath = nextBackdrop;
    _backdropBlur = nextBlur;
    _miniPlayerStyle = nextMiniStyle;
    _swipeGesturesEnabled = nextSwipe;
    _collapsibleBottomBar = nextCollapsible;

    _appBackdropPath = nextAppBackdrop;
    _defaultCoverPath = nextDefaultCover;
    _glassOpacity = nextGlassOpacity;
    _glassBlur = nextGlassBlur;
    _backdropBlurPx = nextBackdropBlurPx;
    _backdropDim = nextBackdropDim;
    _showPlatformBadges = nextShowPlatformBadges;
    _autoFetchOnlineCovers = nextAutoFetchCovers;
    _playerStyle = nextPlayerStyle;
    _playerBackdropMode = nextPlayerBackdropMode;
    _seekbarStyle = nextSeekbarStyle;
    _miniCoverShape = nextMiniCoverShape;
    _miniProgressStyle = nextMiniProgressStyle;
    _miniPlayerArtTint = nextMiniPlayerArtTint;
    _librarySwipeLeft = nextLibrarySwipeLeft;
    _librarySwipeRight = nextLibrarySwipeRight;
    _miniPlayerSwipeSkip = nextMiniPlayerSwipeSkip;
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

      if (_appBackdropPath == null) {
        await prefs.remove(_kAppBackdropPath);
      } else {
        await prefs.setString(_kAppBackdropPath, _appBackdropPath!);
      }
      if (_defaultCoverPath == null) {
        await prefs.remove(_kDefaultCoverPath);
      } else {
        await prefs.setString(_kDefaultCoverPath, _defaultCoverPath!);
      }
      await prefs.setDouble(_kGlassOpacity, _glassOpacity);
      await prefs.setDouble(_kGlassBlur, _glassBlur);
      await prefs.setDouble(_kBackdropBlurPx, _backdropBlurPx);
      await prefs.setDouble(_kBackdropDim, _backdropDim);
      await prefs.setBool(_kShowPlatformBadges, _showPlatformBadges);
      await prefs.setBool(_kAutoFetchOnlineCovers, _autoFetchOnlineCovers);
      await prefs.setString(_kPlayerStyle, _playerStyle.name);
      await prefs.setString(_kPlayerBackdropMode, _playerBackdropMode.name);
      await prefs.setString(_kSeekbarStyle, _seekbarStyle.name);
      await prefs.setString(_kMiniCoverShape, _miniCoverShape.name);
      await prefs.setString(_kMiniProgressStyle, _miniProgressStyle.name);
      await prefs.setBool(_kMiniPlayerArtTint, _miniPlayerArtTint);
      await prefs.setString(_kLibrarySwipeLeft, _librarySwipeLeft.name);
      await prefs.setString(_kLibrarySwipeRight, _librarySwipeRight.name);
      await prefs.setBool(_kMiniPlayerSwipeSkip, _miniPlayerSwipeSkip);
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

  Future<Directory> _resolveVisualLibraryDirectory() async {
    final Directory? baseOverride =
        testLibraryDirOverride ?? testStorageDirOverride;
    if (baseOverride != null) {
      return Directory(p.join(baseOverride.path, 'visual_library'));
    }
    final Directory support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'visual_library'));
  }

  Future<void> _persistSavedPresets() async {
    final SharedPreferences? prefs = await _ensurePrefs();
    if (prefs == null) return;
    final String encoded = jsonEncode(
      _savedPresets.map((WorkshopPreset e) => e.toJson()).toList(),
    );
    await prefs.setString(_kSavedPresets, encoded);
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
