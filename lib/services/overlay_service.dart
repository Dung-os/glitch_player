import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:system_alert_window/system_alert_window.dart';
import 'package:system_alert_window/utils/constants.dart' as saw;

import '../models/song_model.dart';
import 'app_settings.dart';
import 'artwork_service.dart';
import 'audio_player_handler.dart';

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
  });

  final String title;
  final String artist;
  final bool playing;
  final Duration position;
  final Duration duration;
  final String? artworkPath;

  OverlaySnapshot copyWith({
    String? title,
    String? artist,
    bool? playing,
    Duration? position,
    Duration? duration,
    String? artworkPath,
  }) {
    return OverlaySnapshot(
      title: title ?? this.title,
      artist: artist ?? this.artist,
      playing: playing ?? this.playing,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      artworkPath: artworkPath ?? this.artworkPath,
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
    };
  }

  static OverlaySnapshot fromMap(Map<dynamic, dynamic> map) {
    return OverlaySnapshot(
      title: (map['title'] as String?) ?? 'GL1TCH PLAYER',
      artist: (map['artist'] as String?) ?? '',
      playing: map['playing'] == true,
      position: Duration(milliseconds: (map['positionMs'] as num?)?.toInt() ?? 0),
      duration: Duration(milliseconds: (map['durationMs'] as num?)?.toInt() ?? 0),
      artworkPath: map['artworkPath'] as String?,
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

  /// App -> overlay payloads, seen from inside the overlay isolate.
  static Stream<Map<dynamic, dynamic>> incoming() {
    return SystemAlertWindow.overlayListener.where(
      (dynamic event) => event is Map,
    ).cast<Map<dynamic, dynamic>>();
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
  static final StreamController<OverlayAction> _actions =
      StreamController<OverlayAction>.broadcast();

  static ReceivePort? _mainPort;
  static StreamSubscription<dynamic>? _portSubscription;
  static bool _visible = false;

  /// Overlay actions coming from the floating window.
  static Stream<OverlayAction> get actions => _actions.stream;

  static bool get isVisible => _visible;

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
      if (action == OverlayAction.close) _visible = false;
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
  }

  /// Text shown in the app when the overlay is unavailable.
  static const String hyperOsPermissionHint =
      'Для работы оверлея на Xiaomi/Poco необходимо также включить '
      '"Автозапуск" и "Отображение поверх других окон" в настройках приложения';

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
        await push(snapshot);
        return true;
      }

      overlayLog('show: starting WindowServiceNew (${snapshot.title})');
      final bool? shown = await SystemAlertWindow.showSystemWindow(
        gravity: SystemWindowGravity.BOTTOM,
        width: saw.Constants.MATCH_PARENT,
        height: saw.Constants.WRAP_CONTENT,
        notificationTitle: 'GL1TCH PLAYER',
        notificationBody: 'Overlay controls active',
        prefMode: SystemWindowPrefMode.OVERLAY,
        layoutParamFlags: const <SystemWindowFlags>[
          SystemWindowFlags.FLAG_NOT_FOCUSABLE,
        ],
      );
      if (shown != true) {
        // The plugin returns false after its own native toast, e.g. when the
        // OEM revoked the permission between the check and the call.
        overlayLog('show: platform refused to start the window');
        _visible = false;
        return false;
      }

      overlayLog('show: window service started');
      _visible = true;
      await push(snapshot);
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
      return false;
    }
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
  StreamSubscription<OverlayAction>? _actionSubscription;
  String? _artworkPath;
  int? _artworkSongId;
  DateTime _lastPush = DateTime.fromMillisecondsSinceEpoch(0);

  /// `true` when the window was raised by the lifecycle hook because the app
  /// went to the background. A manual toggle never sets it, so returning to the
  /// app does not close a window the user opened on purpose.
  bool _autoShown = false;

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
  /// The island exists for *background* playback: it goes up when the app
  /// leaves the foreground with music playing and goes away when the app comes
  /// back. `hidden` is handled on purpose — on Android it is delivered before
  /// `paused`, and starting the overlay foreground service is far more likely
  /// to be accepted while the activity has not been fully stopped yet.
  Future<void> handleLifecycle(AppLifecycleState state) async {
    overlayLog('lifecycle -> ${state.name}');
    switch (state) {
      case AppLifecycleState.resumed:
        if (_autoShown) {
          _autoShown = false;
          overlayLog('lifecycle: app is back, closing the automatic window');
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
        _autoShown = false;
        await hide();
    }
  }

  /// Raises the window when the app is leaving the foreground mid-playback.
  Future<void> _showForBackground() async {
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
      final bool shown = await OverlayService.show(await _snapshot());
      overlayLog('auto-show: window shown=$shown');
      if (shown) {
        _autoShown = true;
        _lastPush = DateTime.now();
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
      _autoShown = false;
      await OverlayService.hide();
      status.value = OverlayStatus.hidden;
      return false;
    }

    final bool granted = await OverlayService.checkAndRequestOverlayPermission();
    if (!granted) {
      status.value = OverlayStatus.permissionMissing;
      return false;
    }

    final OverlaySnapshot snapshot = await _snapshot();
    final bool shown = await OverlayService.show(snapshot);
    status.value = shown ? OverlayStatus.visible : OverlayStatus.permissionMissing;
    _autoShown = false;
    if (shown) _lastPush = DateTime.now();
    return shown;
  }

  Future<void> hide() async {
    _autoShown = false;
    await OverlayService.hide();
    status.value = OverlayStatus.hidden;
  }

  void _handlePlayerChanged() {
    if (!OverlayService.isVisible) return;
    // Position events arrive ~20 times a second; the floating window only needs
    // a few updates per second to feel live.
    final DateTime now = DateTime.now();
    if (now.difference(_lastPush) < const Duration(milliseconds: 400)) return;
    _lastPush = now;
    unawaited(_push());
  }

  Future<void> _push() async {
    if (!OverlayService.isVisible) return;
    await OverlayService.push(await _snapshot());
  }

  Future<OverlaySnapshot> _snapshot() async {
    final AudioPlayerHandler? player = _player;
    if (player == null) return const OverlaySnapshot();

    final Song? song = player.currentSong;
    return OverlaySnapshot(
      title: song?.title ?? 'GL1TCH PLAYER',
      artist: song?.artist ?? '',
      playing: player.isPlaying,
      position: player.position,
      duration: player.duration,
      artworkPath: await _artworkPathFor(song),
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

  /// Drops the player listener, e.g. when the app widget is torn down.
  void detach() {
    _player?.removeListener(_handlePlayerChanged);
    _player = null;
    _autoShown = false;
  }

  void dispose() {
    detach();
    _actionSubscription?.cancel();
    _actionSubscription = null;
    unawaited(OverlayService.hide());
    status.dispose();
  }
}
