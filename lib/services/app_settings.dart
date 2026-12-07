import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Transport buttons the Android media notification may show. Play/pause is
/// always present; these four are optional.
enum NotificationButton { previous, next, shuffle, repeat }

/// Persistent user preferences shared by the settings screen, the media session
/// and the library scanner.
///
/// One instance ([instance]) is loaded before `runApp` so widgets can read the
/// values synchronously. Every mutation is applied in memory, announced to
/// listeners and written to `SharedPreferences`; a failed write only costs
/// persistence, never the in-session value.
class AppSettings extends ChangeNotifier {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const int crossfadeMinSeconds = 1;
  static const int crossfadeMaxSeconds = 12;

  static const Set<NotificationButton> defaultNotificationButtons =
      <NotificationButton>{
    NotificationButton.previous,
    NotificationButton.next,
    NotificationButton.shuffle,
    NotificationButton.repeat,
  };

  static const String _kThemeIndex = 'settings.theme_index';
  static const String _kCrossfadeEnabled = 'settings.crossfade_enabled';
  static const String _kCrossfadeSeconds = 'settings.crossfade_seconds';
  static const String _kGaplessEnabled = 'settings.gapless_enabled';
  static const String _kDownloadDirectory = 'settings.download_directory';
  static const String _kLibraryDirectory = 'settings.library_directory';
  static const String _kNotificationButtons = 'settings.notification_buttons';
  static const String _kOverlayAutoShow = 'settings.overlay_auto_show';

  SharedPreferences? _prefs;
  Future<void>? _loading;

  int _themeIndex = 0;
  bool _crossfadeEnabled = true;
  int _crossfadeSeconds = 4;
  bool _gaplessEnabled = true;
  String? _downloadDirectory;
  String? _libraryDirectory;
  Set<NotificationButton> _notificationButtons =
      Set<NotificationButton>.of(defaultNotificationButtons);
  bool _overlayAutoShow = true;

  bool get isLoaded => _prefs != null;

  /// Reads every value once. Safe to call repeatedly and from several places.
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _themeIndex = prefs.getInt(_kThemeIndex) ?? _themeIndex;
      _crossfadeEnabled = prefs.getBool(_kCrossfadeEnabled) ?? _crossfadeEnabled;
      _crossfadeSeconds =
          _clampCrossfade(prefs.getInt(_kCrossfadeSeconds) ?? _crossfadeSeconds);
      _gaplessEnabled = prefs.getBool(_kGaplessEnabled) ?? _gaplessEnabled;
      _downloadDirectory = _orNull(prefs.getString(_kDownloadDirectory));
      _libraryDirectory = _orNull(prefs.getString(_kLibraryDirectory));
      _overlayAutoShow = prefs.getBool(_kOverlayAutoShow) ?? _overlayAutoShow;

      final String? encoded = prefs.getString(_kNotificationButtons);
      if (encoded != null) {
        _notificationButtons = _decodeButtons(encoded);
      }

      _prefs = prefs;
      notifyListeners();
    } catch (error) {
      // Desktop test hosts and first launches may have no preference store yet;
      // the defaults above keep the app working.
      debugPrint('[SETTINGS] load failed: $error');
    }
  }

  // --- ВНЕШНИЙ ВИД ---

  int get themeIndex => _themeIndex;

  Future<void> setThemeIndex(int index) async {
    final int clamped = index < 0 ? 0 : index;
    if (_themeIndex == clamped) return;
    _themeIndex = clamped;
    notifyListeners();
    await _prefs?.setInt(_kThemeIndex, clamped);
  }

  // --- АУДИО ---

  bool get crossfadeEnabled => _crossfadeEnabled;

  int get crossfadeSeconds => _crossfadeSeconds;

  bool get gaplessEnabled => _gaplessEnabled;

  Future<void> setCrossfadeEnabled(bool value) async {
    if (_crossfadeEnabled == value) return;
    _crossfadeEnabled = value;
    notifyListeners();
    await _prefs?.setBool(_kCrossfadeEnabled, value);
  }

  Future<void> setCrossfadeSeconds(int seconds) async {
    final int clamped = _clampCrossfade(seconds);
    if (_crossfadeSeconds == clamped) return;
    _crossfadeSeconds = clamped;
    notifyListeners();
    await _prefs?.setInt(_kCrossfadeSeconds, clamped);
  }

  Future<void> setGaplessEnabled(bool value) async {
    if (_gaplessEnabled == value) return;
    _gaplessEnabled = value;
    notifyListeners();
    await _prefs?.setBool(_kGaplessEnabled, value);
  }

  // --- БИБЛИОТЕКА ---

  String? get downloadDirectory => _downloadDirectory;

  String? get libraryDirectory => _libraryDirectory;

  Future<void> setDownloadDirectory(String? path) async {
    final String? normalised = _orNull(path);
    if (_downloadDirectory == normalised) return;
    _downloadDirectory = normalised;
    notifyListeners();
    await _writeNullable(_kDownloadDirectory, normalised);
  }

  Future<void> setLibraryDirectory(String? path) async {
    final String? normalised = _orNull(path);
    if (_libraryDirectory == normalised) return;
    _libraryDirectory = normalised;
    notifyListeners();
    await _writeNullable(_kLibraryDirectory, normalised);
  }

  // --- ШТОРКА ---

  Set<NotificationButton> get notificationButtons =>
      Set<NotificationButton>.unmodifiable(_notificationButtons);

  bool notificationButtonEnabled(NotificationButton button) =>
      _notificationButtons.contains(button);

  bool get overlayAutoShow => _overlayAutoShow;

  Future<void> setNotificationButton(NotificationButton button, bool enabled) async {
    final Set<NotificationButton> next =
        Set<NotificationButton>.of(_notificationButtons);
    if (enabled) {
      next.add(button);
    } else {
      next.remove(button);
    }
    if (setEquals(next, _notificationButtons)) return;
    _notificationButtons = next;
    notifyListeners();
    await _prefs?.setString(_kNotificationButtons, _encodeButtons(next));
  }

  Future<void> setOverlayAutoShow(bool value) async {
    if (_overlayAutoShow == value) return;
    _overlayAutoShow = value;
    notifyListeners();
    await _prefs?.setBool(_kOverlayAutoShow, value);
  }

  /// Restores every setting to its factory value (the reset button in settings).
  Future<void> resetToDefaults() async {
    _themeIndex = 0;
    _crossfadeEnabled = true;
    _crossfadeSeconds = 4;
    _gaplessEnabled = true;
    _downloadDirectory = null;
    _libraryDirectory = null;
    _notificationButtons = Set<NotificationButton>.of(defaultNotificationButtons);
    _overlayAutoShow = true;
    notifyListeners();

    final SharedPreferences? prefs = _prefs;
    if (prefs == null) return;
    for (final String key in <String>[
      _kThemeIndex,
      _kCrossfadeEnabled,
      _kCrossfadeSeconds,
      _kGaplessEnabled,
      _kDownloadDirectory,
      _kLibraryDirectory,
      _kNotificationButtons,
      _kOverlayAutoShow,
    ]) {
      await prefs.remove(key);
    }
  }

  int _clampCrossfade(int seconds) {
    if (seconds < crossfadeMinSeconds) return crossfadeMinSeconds;
    if (seconds > crossfadeMaxSeconds) return crossfadeMaxSeconds;
    return seconds;
  }

  Future<void> _writeNullable(String key, String? value) async {
    final SharedPreferences? prefs = _prefs;
    if (prefs == null) return;
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }

  static String? _orNull(String? value) {
    final String? trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  static String _encodeButtons(Set<NotificationButton> buttons) {
    final List<String> names = buttons.map((NotificationButton b) => b.name).toList()
      ..sort();
    return names.join(',');
  }

  static Set<NotificationButton> _decodeButtons(String encoded) {
    final Set<NotificationButton> result = <NotificationButton>{};
    for (final String part in encoded.split(',')) {
      final String name = part.trim();
      if (name.isEmpty) continue;
      for (final NotificationButton button in NotificationButton.values) {
        if (button.name == name) result.add(button);
      }
    }
    return result;
  }
}
