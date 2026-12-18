import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleState, VoidCallback;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:system_alert_window/system_alert_window.dart';

import '../models/song_model.dart';
import '../theme/app_theme.dart';
import 'app_settings.dart';
import 'artwork_service.dart';
import 'audio_player_handler.dart';
import 'db_helper.dart';

/// Debug tracer for the overlay pipeline.
///
/// The floating window has several independent failure points: platform check,
/// `canDrawOverlays`, Xiaomi/HyperOS policy, and Android's foreground-service
/// start restriction. From the UI they all look identical — "nothing on screen".
/// Each step prints under the same `[OVERLAY]` tag, so `flutter logs` (or
/// `adb logcat | grep OVERLAY`) answers "where exactly did it stop" without a
/// debugger attached.
void overlayLog(String message) {
  debugPrint('[OVERLAY] $message');
}

/// Commands the overlay sends back to the app isolate.
enum OverlayAction {
  play('play'),
  pause('pause'),
  toggle('toggle'),
  next('next'),
  previous('previous'),
  expand('expand'),
  collapse('collapse'),
  favorite('favorite'),
  openPlayer('openPlayer'),
  close('close');

  const OverlayAction(this.wire);

  /// Value sent over the isolate port.
  final String wire;

  static OverlayAction? fromWire(String value) {
    for (final OverlayAction action in OverlayAction.values) {
      if (action.wire == value) return action;
    }
    return null;
  }
}

/// Everything the floating window needs to draw one transport state.
@immutable
class OverlaySnapshot {
  const OverlaySnapshot({
    this.title = 'GL1TCH PLAYER',
    this.artist = '',
    this.playing = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.artworkPath,
    this.expanded = false,
    this.isFavorite = false,
    this.accentCyan = 0xFF56B8B0,
    this.accentPink = 0xFFD698A8,
    this.bgOverlay = 0xFF14171C,
    this.textPrimary = 0xFFE6EAF0,
    this.textSecondary = 0xFF8E96A4,
    this.isBlackwall = false,
    this.isContrast = false,
  });

  final String title;
  final String artist;
  final bool playing;
  final Duration position;
  final Duration duration;
  final String? artworkPath;
  final bool expanded;
  final bool isFavorite;
  final int accentCyan;
  final int accentPink;
  final int bgOverlay;
  final int textPrimary;
  final int textSecondary;
  final bool isBlackwall;
  final bool isContrast;

  OverlaySnapshot copyWith({
    String? title,
    String? artist,
    bool? playing,
    Duration? position,
    Duration? duration,
    String? artworkPath,
    bool? expanded,
    bool? isFavorite,
    int? accentCyan,
    int? accentPink,
    int? bgOverlay,
    int? textPrimary,
    int? textSecondary,
    bool? isBlackwall,
    bool? isContrast,
  }) {
    return OverlaySnapshot(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      artworkPath: artworkPath ?? this.artworkPath,
      expanded: expanded ?? this.expanded,
      isFavorite: isFavorite ?? this.isFavorite,
      accentCyan: accentCyan ?? this.accentCyan,
      accentPink: accentPink ?? this.accentPink,
      bgOverlay: bgOverlay ?? this.bgOverlay,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      isBlackwall: isBlackwall ?? this.isBlackwall,
      isContrast: isContrast ?? this.isContrast,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'title': title,
      'artist': artist,
      'playing': playing,
      'positionMs': position.inMilliseconds,
      'durationMs': duration.inMilliseconds,
      'artworkPath': artworkPath,
      'expanded': expanded,
      'isFavorite': isFavorite,
      'accentCyan': accentCyan,
      'accentPink': accentPink,
      'bgOverlay': bgOverlay,
      'textPrimary': textPrimary,
      'textSecondary': textSecondary,
      'isBlackwall': isBlackwall,
      'isContrast': isContrast,
    };
  }

  static OverlaySnapshot fromMap(Map<dynamic, dynamic> map) {
    return OverlaySnapshot(
      title: (map['title'] as String?) ?? 'GL1TCH PLAYER',
      artist: (map['artist'] as String?) ?? '',
      playing: map['playing'] == true,
      position:
          Duration(milliseconds: (map['positionMs'] as num?)?.toInt() ?? 0),
      duration:
          Duration(milliseconds: (map['durationMs'] as num?)?.toInt() ?? 0),
      artworkPath: map['artworkPath'] as String?,
      expanded: map['expanded'] == true,
      isFavorite: map['isFavorite'] == true,
      accentCyan: (map['accentCyan'] as num?)?.toInt() ?? 0xFF56B8B0,
      accentPink: (map['accentPink'] as num?)?.toInt() ?? 0xFFD698A8,
      bgOverlay: (map['bgOverlay'] as num?)?.toInt() ?? 0xFF14171C,
      textPrimary: (map['textPrimary'] as num?)?.toInt() ?? 0xFFE6EAF0,
      textSecondary: (map['textSecondary'] as num?)?.toInt() ?? 0xFF8E96A4,
      isBlackwall: map['isBlackwall'] == true,
      isContrast: map['isContrast'] == true,
    );
  }
}

/// Channel shared by the two engines.
///
/// `system_alert_window` forwards `sendMessageToOverlay` from the app isolate to
/// the *cached overlay engine*, so the overlay is reachable from the app, but
/// the plugin loops messages from the overlay straight back to the overlay.
/// That is why the overlay talks to the app through `IsolateNameServer` instead.
abstract final class OverlayBridge {
  /// Port name the app isolate listens on.
  static const String mainPortName = 'glitch_player_overlay_main';

  /// Message type used for state pushes (app -> overlay).
  static const String snapshotType = 'snapshot';

  /// Message type used for commands (app -> overlay).
  static const String commandType = 'command';

  /// App -> overlay.
  static void sendToOverlay(Map<String, dynamic> payload) {
    unawaited(SystemAlertWindow.sendMessageToOverlay(payload));
  }

  /// Overlay -> app.
  static void sendToMain(OverlayAction action) {
    ui.IsolateNameServer.lookupPortByName(mainPortName)?.send(action.wire);
  }

  static Stream<Map<dynamic, dynamic>>? _incomingStream;

  /// App -> overlay payloads, seen from inside the overlay isolate.
  ///
  /// `SystemAlertWindow.overlayListener` uses a single-subscription controller,
  /// so exposing a cached broadcast stream prevents `Bad state: Stream has
  /// already been listened to` if the widget remounts in a reused engine.
  static Stream<Map<dynamic, dynamic>> incoming() {
    return _incomingStream ??= SystemAlertWindow.overlayListener
        .where((dynamic event) => event is Map)
        .cast<Map<dynamic, dynamic>>()
        .asBroadcastStream();
  }
}

/// Runtime state of the floating window, as far as the UI is concerned.
enum OverlayStatus {
  /// Not an Android build: the overlay simply does not exist.
  unsupported,

  /// Android, but the "display over other apps" permission is missing.
  permissionMissing,

  /// Permission granted, no window on screen.
  hidden,

  /// Window is on screen.
  visible,
}

/// Floating "island" player for HyperOS/MIUI devices.
///
/// The window is an *optional* surface: every failure path returns `false`
/// (permission denied, window blocked by the OEM, service refused to start) so
/// playback and the media notification keep working without it.
abstract final class OverlayService {
  /// Bounded dimensions in dp for the top Dynamic Island pill and expanded card.
  ///
  /// Passing `WRAP_CONTENT` / `MATCH_PARENT` to `system_alert_window` causes
  /// `FlutterView` inside `WindowServiceNew.java` to expand across the full
  /// display height and intercept all touches on HyperOS.
  static const int compactWidthDp = 184;
  static const int compactHeightDp = 38;
  static const int expandedWidthDp = 344;
  static const int expandedHeightDp = 158;

  static final StreamController<OverlayAction> _actions =
      StreamController<OverlayAction>.broadcast();

  static const MethodChannel _appLauncherChannel =
      MethodChannel('glitch_player/app_launcher');

  static Future<void> bringAppToFront() async {
    if (!isSupported) return;
    try {
      await _appLauncherChannel.invokeMethod<bool>('bringToFront');
    } catch (error) {
      overlayLog('bringAppToFront failed: $error');
    }
  }

  static ReceivePort? _mainPort;
  static StreamSubscription<dynamic>? _portSubscription;
  static bool _visible = false;
  static bool _expanded = false;
  static bool _permissionRequestInFlight = false;

  /// Overlay actions coming from the floating window.
  static Stream<OverlayAction> get actions => _actions.stream;

  static bool get isVisible => _visible;

  static bool get isExpanded => _expanded;

  /// `true` while the app is sending the user into Android Settings to grant
  /// the overlay permission, so lifecycle hooks do not auto-spawn the overlay.
  static bool get isPermissionRequestInFlight => _permissionRequestInFlight;

  /// `SystemAlertWindow` only has an Android implementation; on Windows/Linux
  /// the plugin would throw `MissingPluginException`.
  static bool get isSupported => !kIsWeb && Platform.isAndroid;

  /// Registers the port the overlay isolate sends commands to. Idempotent.
  static void installActionBridge() {
    if (!isSupported) {
      overlayLog('action bridge: skipped, platform is not Android');
      return;
    }
    if (_mainPort != null) return;

    final ReceivePort port = ReceivePort();
    _mainPort = port;
    ui.IsolateNameServer.registerPortWithName(port.sendPort, OverlayBridge.mainPortName);
    overlayLog('action bridge: listening on "${OverlayBridge.mainPortName}"');
    _portSubscription = port.listen((dynamic message) {
      if (message is! String) return;
      final OverlayAction? action = OverlayAction.fromWire(message);
      if (action == null) return;
      overlayLog('action from window: ${action.wire}');
      if (action == OverlayAction.close) {
        _visible = false;
        _expanded = false;
      }
      if (!_actions.isClosed) _actions.add(action);
    });
  }

  /// True when "display over other apps" is currently granted.
  ///
  /// `Overlay` preference mode is mandatory here: on Android 11+ the plugin's
  /// default mode is the *bubble* mode, which needs an extra bubble permission
  /// that a music player does not have.
  static Future<bool> checkOverlayPermission() async {
    if (!isSupported) return false;
    try {
      final bool? granted = await SystemAlertWindow.checkPermissions(
        prefMode: SystemWindowPrefMode.OVERLAY,
      );
      overlayLog('canDrawOverlays = ${granted == true}');
      return granted ?? false;
    } catch (error) {
      overlayLog('canDrawOverlays check threw: $error');
      return false;
    }
  }

  /// Opens the system "display over other apps" screen and reports whether the
  /// permission ended up granted.
  ///
  /// On Xiaomi/Poco (HyperOS/MIUI) the system dialog alone is not enough — the
  /// user also has to enable "Autostart" and "Display pop-up windows while
  /// running in background" in the app's own settings page, otherwise the
  /// overlay is silently dropped by the OEM. The UI surfaces that hint, see
  /// [hyperOsPermissionHint].
  static Future<bool> checkAndRequestOverlayPermission() async {
    if (!isSupported) {
      overlayLog('permission request: skipped, platform is not Android');
      return false;
    }
    if (await checkOverlayPermission()) {
      overlayLog('permission request: already granted');
      return true;
    }

    overlayLog('permission request: opening ACTION_MANAGE_OVERLAY_PERMISSION');
    _permissionRequestInFlight = true;
    try {
      try {
        // Resolves once the user comes back from the settings screen.
        await SystemAlertWindow.requestPermissions(
          prefMode: SystemWindowPrefMode.OVERLAY,
        );
      } catch (error) {
        overlayLog('permission request threw: $error');
        return false;
      }

      // The permission screen can also be closed without granting anything, so
      // re-check a few times before giving up. Never throws, never blocks long.
      for (int attempt = 0; attempt < 12; attempt++) {
        if (await checkOverlayPermission()) {
          overlayLog('permission request: granted after ${attempt + 1} poll(s)');
          return true;
        }
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      overlayLog('permission request: still denied (user closed the screen?)');
      return false;
    } finally {
      _permissionRequestInFlight = false;
    }
  }

  /// Text shown in the app when the overlay is unavailable.
  static const String hyperOsPermissionHint =
      'Основное безопасное управление — системная шторка уведомлений Android. '
      'Для работы оверлея на Xiaomi/Poco включите «Автозапуск» и '
      '«Отображение поверх других окон» в настройках приложения; если HyperOS '
      'блокирует касания или не показывает окно, оставьте оверлей выключенным в настройках.';

  /// Shows the window (or refreshes it when it is already up).
  ///
  /// Returns `false` — without throwing and without bothering the user with a
  /// native toast — when the permission is missing or the OEM refuses the
  /// window. The media notification stays the primary control surface.
  static Future<bool> show(OverlaySnapshot snapshot) async {
    if (!isSupported) {
      overlayLog('show: skipped, platform is not Android');
      return false;
    }
    if (!await checkOverlayPermission()) {
      overlayLog('show: aborted, "display over other apps" is not granted');
      _visible = false;
      return false;
    }

    try {
      if (_visible) {
        await push(snapshot.copyWith(expanded: _expanded));
        return true;
      }

      _expanded = false;
      overlayLog('show: starting top island (${snapshot.title})');
      // In system_alert_window (WindowServiceNew.java), WRAP_CONTENT on a
      // FlutterView expands to full display height and blocks all touches on
      // HyperOS. Use strict bounded dp dimensions at TOP gravity and pass both
      // FLAG_NOT_FOCUSABLE and FLAG_NOT_TOUCH_MODAL so outside touches always
      // pass through to underlying apps and the OS.
      final bool? shown = await SystemAlertWindow.showSystemWindow(
        gravity: SystemWindowGravity.TOP,
        width: compactWidthDp,
        height: compactHeightDp,
        notificationTitle: 'GL1TCH PLAYER',
        notificationBody: 'Overlay controls active',
        prefMode: SystemWindowPrefMode.OVERLAY,
        layoutParamFlags: const <SystemWindowFlags>[
          SystemWindowFlags.FLAG_NOT_FOCUSABLE,
          SystemWindowFlags.FLAG_NOT_TOUCH_MODAL,
        ],
      );
      if (shown != true) {
        // The plugin returns false after its own native toast, e.g. when the
        // OEM revoked the permission between the check and the call.
        overlayLog('show: platform refused to start the window');
        _visible = false;
        _expanded = false;
        return false;
      }

      overlayLog('show: window service started (compact)');
      _visible = true;
      await push(snapshot.copyWith(expanded: false));
      return true;
    } catch (error, stackTrace) {
      // Android 12+ throws ForegroundServiceStartNotAllowedException when the
      // service is started from the background; HyperOS throws its own
      // security exceptions. Both are non-fatal here.
      overlayLog('show failed: $error');
      debugPrintStack(
        label: '[OVERLAY] show stack',
        stackTrace: stackTrace,
        maxFrames: 8,
      );
      _visible = false;
      _expanded = false;
      return false;
    }
  }

  /// Toggles the top Dynamic Island between its compact pill and expanded card.
  static Future<void> setExpanded(
    bool expanded,
    OverlaySnapshot snapshot,
  ) async {
    if (!_visible || !isSupported) return;
    _expanded = expanded;
    try {
      await SystemAlertWindow.updateSystemWindow(
        gravity: SystemWindowGravity.TOP,
        width: expanded ? expandedWidthDp : compactWidthDp,
        height: expanded ? expandedHeightDp : compactHeightDp,
        notificationTitle: 'GL1TCH PLAYER',
        notificationBody: 'Overlay controls active',
        prefMode: SystemWindowPrefMode.OVERLAY,
        layoutParamFlags: const <SystemWindowFlags>[
          SystemWindowFlags.FLAG_NOT_FOCUSABLE,
          SystemWindowFlags.FLAG_NOT_TOUCH_MODAL,
        ],
      );
    } catch (error) {
      overlayLog('setExpanded($expanded) failed: $error');
    }
    await push(snapshot.copyWith(expanded: expanded));
  }

  /// Pushes a new state to the floating window.
  static Future<void> push(OverlaySnapshot snapshot) async {
    if (!_visible || !isSupported) return;
    final Map<String, dynamic> payload = <String, dynamic>{
      'type': OverlayBridge.snapshotType,
      ...snapshot.toMap(),
    };
    try {
      OverlayBridge.sendToOverlay(payload);
      // The overlay engine may mount a frame later than the window: repeat the
      // absolute state once so the first paint is never empty.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (_visible) OverlayBridge.sendToOverlay(payload);
    } catch (error) {
      // Cosmetic feature: a dropped frame is not an error.
      overlayLog('push failed: $error');
    }
  }

  /// Removes the window. Always returns `true` for a "not visible" result.
  static Future<bool> hide() async {
    if (!isSupported) {
      overlayLog('hide: skipped, platform is not Android');
      return false;
    }
    try {
      overlayLog('hide: closing the window');
      await SystemAlertWindow.closeSystemWindow(
        prefMode: SystemWindowPrefMode.OVERLAY,
      );
    } catch (error) {
      // Ignore: the window may already be gone.
      overlayLog('hide: close threw (ignored): $error');
    }
    _visible = false;
    _expanded = false;
    return true;
  }

  static Future<bool> toggle(OverlaySnapshot snapshot) async {
    if (isVisible) {
      await hide();
      return false;
    }
    return show(snapshot);
  }

  @visibleForTesting
  static Future<void> resetForTest() async {
    _visible = false;
    _expanded = false;
    _permissionRequestInFlight = false;
    await _portSubscription?.cancel();
    _portSubscription = null;
    if (_mainPort != null) {
      ui.IsolateNameServer.removePortNameMapping(OverlayBridge.mainPortName);
      _mainPort?.close();
      _mainPort = null;
    }
  }
}

/// Glue between [AudioPlayerHandler] and the floating window.
///
/// It keeps the overlay in sync with playback (title/artist/position/cover) and
/// applies the overlay's transport commands to the player. Attached once from
/// `main()`; the player screen only asks it to toggle.
class OverlayController {
  OverlayController._();

  static final OverlayController instance = OverlayController._();

  final ValueNotifier<OverlayStatus> status =
      ValueNotifier<OverlayStatus>(OverlayStatus.unsupported);

  AudioPlayerHandler? _player;
  VoidCallback? onOpenPlayer;
  StreamSubscription<OverlayAction>? _actionSubscription;
  String? _artworkPath;
  int? _artworkSongId;
  int? _lastSongId;
  bool? _lastPlaying;
  DateTime _lastPush = DateTime.fromMillisecondsSinceEpoch(0);

  /// `true` while an automatic show is in flight; the `hidden` and `paused`
  /// transitions arrive one after another and both try to raise the window.
  bool _autoShowInFlight = false;

  AudioPlayerHandler? get player => _player;

  bool get isAttached => _player != null;

  bool get isVisible => status.value == OverlayStatus.visible;

  /// Wires the controller to the player. Safe to call more than once.
  void attach(AudioPlayerHandler player) {
    if (identical(_player, player)) return;

    _player?.removeListener(_handlePlayerChanged);
    _player = player..addListener(_handlePlayerChanged);
    AppSettings.instance.removeListener(_handleSettingsChanged);
    AppSettings.instance.addListener(_handleSettingsChanged);

    if (!OverlayService.isSupported) {
      overlayLog('controller: overlay unsupported on this platform');
      status.value = OverlayStatus.unsupported;
      return;
    }

    overlayLog('controller: attached to the player');
    OverlayService.installActionBridge();
    _actionSubscription ??= OverlayService.actions.listen(_handleAction);
    status.value = OverlayStatus.hidden;
    unawaited(_refreshPermission());
  }

  Future<void> _refreshPermission() async {
    final bool granted = await OverlayService.checkOverlayPermission();
    overlayLog('controller: permission granted=$granted');
    if (!granted) status.value = OverlayStatus.permissionMissing;
  }

  /// Drives the floating window from the app lifecycle.
  ///
  /// The top Dynamic Island is strictly a background/minimized surface: it
  /// appears when the app leaves the foreground mid-playback and always hides
  /// when the user returns to the app or closes it.
  Future<void> handleLifecycle(AppLifecycleState state) async {
    overlayLog('lifecycle -> ${state.name}');
    switch (state) {
      case AppLifecycleState.resumed:
        if (OverlayService.isVisible) {
          overlayLog('lifecycle: app resumed, hiding floating island');
          await hide();
        }
      case AppLifecycleState.inactive:
        // Focus loss only (notification shade, app switcher preview): the app
        // is still visible, so nothing to do yet.
        break;
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        await _showForBackground();
      case AppLifecycleState.detached:
        await hide();
    }
  }

  /// Raises the window when the app is leaving the foreground mid-playback.
  Future<void> _showForBackground() async {
    if (OverlayService.isPermissionRequestInFlight) {
      overlayLog('auto-show: skipped, permission request in flight');
      return;
    }
    if (_autoShowInFlight) return;
    if (!OverlayService.isSupported) return;
    if (!AppSettings.instance.overlayAutoShow) {
      overlayLog('auto-show: disabled in settings');
      return;
    }
    if (OverlayService.isVisible) return;

    final AudioPlayerHandler? player = _player;
    if (player == null) {
      overlayLog('auto-show: skipped, no player attached');
      return;
    }
    if (!player.hasTrack || !player.isPlaying) {
      overlayLog('auto-show: skipped, nothing is playing');
      return;
    }
    if (!await OverlayService.checkOverlayPermission()) {
      overlayLog('auto-show: skipped, permission missing');
      status.value = OverlayStatus.permissionMissing;
      return;
    }

    _autoShowInFlight = true;
    try {
      final bool shown =
          await OverlayService.show(await _snapshot(expanded: false));
      overlayLog('auto-show: window shown=$shown');
      if (shown) {
        _lastPush = DateTime.now();
        _lastSongId = player.currentSong?.id;
        _lastPlaying = player.isPlaying;
        status.value = OverlayStatus.visible;
      } else {
        // Android 12+ may refuse the foreground service once the app is fully
        // in the background. The next transition (`paused`) retries once.
        status.value = OverlayStatus.permissionMissing;
      }
    } finally {
      _autoShowInFlight = false;
    }
  }

  Future<void> _handleAction(OverlayAction action) async {
    final AudioPlayerHandler? player = _player;
    if (player == null) return;
    switch (action) {
      case OverlayAction.play:
        unawaited(player.play());
      case OverlayAction.pause:
        unawaited(player.pause());
      case OverlayAction.toggle:
        unawaited(player.togglePlay());
      case OverlayAction.next:
        unawaited(player.next());
      case OverlayAction.previous:
        unawaited(player.previous());
      case OverlayAction.expand:
        await OverlayService.setExpanded(true, await _snapshot(expanded: true));
      case OverlayAction.collapse:
        await OverlayService.setExpanded(
          false,
          await _snapshot(expanded: false),
        );
      case OverlayAction.favorite:
        final Song? song = player.currentSong;
        if (song != null) {
          try {
            await DbHelper.instance.toggleFavorite(song);
          } catch (error) {
            overlayLog('favorite toggle failed: $error');
          }
          _lastPush = DateTime.now();
          await _push();
        }
      case OverlayAction.openPlayer:
        await hide();
        await OverlayService.bringAppToFront();
        onOpenPlayer?.call();
      case OverlayAction.close:
        status.value = OverlayStatus.hidden;
    }
  }

  /// Shows or hides the floating window.
  ///
  /// Returns the resulting visibility; `false` also means "the OEM blocked it",
  /// in which case the UI shows [OverlayService.hyperOsPermissionHint].
  Future<bool> toggle() async {
    if (!OverlayService.isSupported) {
      status.value = OverlayStatus.unsupported;
      return false;
    }
    if (OverlayService.isVisible) {
      await OverlayService.hide();
      status.value = OverlayStatus.hidden;
      return false;
    }

    final bool granted = await OverlayService.checkAndRequestOverlayPermission();
    if (!granted) {
      status.value = OverlayStatus.permissionMissing;
      return false;
    }

    final OverlaySnapshot snapshot = await _snapshot(expanded: false);
    final bool shown = await OverlayService.show(snapshot);
    status.value = shown ? OverlayStatus.visible : OverlayStatus.permissionMissing;
    if (shown) {
      _lastPush = DateTime.now();
      _lastSongId = _player?.currentSong?.id;
      _lastPlaying = _player?.isPlaying;
    }
    return shown;
  }

  Future<void> hide() async {
    await OverlayService.hide();
    status.value = OverlayStatus.hidden;
  }

  void _handleSettingsChanged() {
    if (!AppSettings.instance.overlayAutoShow) {
      if (OverlayService.isVisible) {
        unawaited(hide());
      }
      return;
    }
    if (!OverlayService.isVisible) return;
    _lastPush = DateTime.now();
    unawaited(_push());
  }

  void _handlePlayerChanged() {
    if (!OverlayService.isVisible) return;
    final AudioPlayerHandler? player = _player;
    final int? songId = player?.currentSong?.id;
    final bool? playing = player?.isPlaying;
    final bool stateChanged =
        songId != _lastSongId || playing != _lastPlaying;

    // Position events arrive ~20 times a second; throttle routine ticks while
    // flushing track or play/pause transitions immediately.
    final DateTime now = DateTime.now();
    if (!stateChanged &&
        now.difference(_lastPush) < const Duration(milliseconds: 400)) {
      return;
    }
    _lastPush = now;
    _lastSongId = songId;
    _lastPlaying = playing;
    unawaited(_push());
  }

  Future<void> _push() async {
    if (!OverlayService.isVisible) return;
    await OverlayService.push(await _snapshot());
  }

  Future<OverlaySnapshot> _snapshot({bool? expanded}) async {
    final AppSettings settings = AppSettings.instance;
    final AppThemeVariant variant = AppThemeVariant
        .values[settings.themeIndex % AppThemeVariant.values.length];
    final NeonColors palette = AppTheme.colorsFor(
      variant,
      intensity: settings.themeIntensity,
    );
    final bool isContrast = palette.isContrast;

    final AudioPlayerHandler? player = _player;
    if (player == null) {
      return OverlaySnapshot(
        expanded: expanded ?? OverlayService.isExpanded,
        accentCyan: palette.accentCyan.toARGB32(),
        accentPink: palette.accentPink.toARGB32(),
        bgOverlay: palette.bgOverlay.toARGB32(),
        textPrimary: palette.textPrimary.toARGB32(),
        textSecondary: palette.textSecondary.toARGB32(),
        isBlackwall: palette.isBlackwall,
        isContrast: isContrast,
      );
    }

    final Song? song = player.currentSong;
    bool isFavorite = false;
    if (song != null) {
      try {
        isFavorite = await DbHelper.instance.isFavorite(song);
      } catch (_) {
        isFavorite = false;
      }
    }

    return OverlaySnapshot(
      title: song?.title ?? 'GL1TCH PLAYER',
      artist: song?.artist ?? '',
      playing: player.isPlaying,
      position: player.position,
      duration: player.duration,
      artworkPath: await _artworkPathFor(song),
      expanded: expanded ?? OverlayService.isExpanded,
      isFavorite: isFavorite,
      accentCyan: palette.accentCyan.toARGB32(),
      accentPink: palette.accentPink.toARGB32(),
      bgOverlay: palette.bgOverlay.toARGB32(),
      textPrimary: palette.textPrimary.toARGB32(),
      textSecondary: palette.textSecondary.toARGB32(),
      isBlackwall: palette.isBlackwall,
      isContrast: isContrast,
    );
  }

  /// The overlay runs in its own engine and the plugin's codec cannot carry
  /// binary data, so the cover is handed over as a shared temporary file.
  Future<String?> _artworkPathFor(Song? song) async {
    if (song == null) return null;
    if (_artworkSongId == song.id && _artworkPath != null) return _artworkPath;
    _artworkSongId = song.id;
    _artworkPath = null;

    try {
      final Uint8List? bytes = await ArtworkService.artworkFor(song.id);
      if (bytes == null) return null;
      final Directory directory = await getTemporaryDirectory();
      final File file = File(p.join(directory.path, 'overlay_art_${song.id}.jpg'));
      await file.writeAsBytes(bytes, flush: true);
      _artworkPath = file.path;
      return _artworkPath;
    } catch (_) {
      return null;
    }
  }

  /// Drops listeners, e.g. when the app widget is torn down.
  void detach() {
    _player?.removeListener(_handlePlayerChanged);
    _player = null;
    AppSettings.instance.removeListener(_handleSettingsChanged);
    _lastSongId = null;
    _lastPlaying = null;
  }

  void dispose() {
    detach();
    _actionSubscription?.cancel();
    _actionSubscription = null;
    unawaited(OverlayService.hide());
    status.dispose();
  }
}
