import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home_screen.dart';
import 'screens/player_screen.dart';
import 'screens/splash_screen.dart';
import 'services/app_settings.dart';
import 'services/audio_player_handler.dart';
import 'services/custom_audio_handler.dart';
import 'services/cyber_workshop_service.dart';
import 'services/db_helper.dart';
import 'services/dsp_settings_controller.dart';
import 'services/overlay_service.dart';
import 'theme/theme_controller.dart';
import 'widgets/overlay_widget.dart';

/// Entry point of the floating island engine.
///
/// `system_alert_window` boots a second Flutter engine with this exact entry
/// point name (`DartEntrypoint(bundlePath, 'overlayMain')`), so the name must
/// stay as is and the annotation is required for release builds (otherwise the
/// entry point is tree-shaken away and the overlay never draws).
@pragma('vm:entry-point')
void overlayMain() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OverlayApp());
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Native mpv library for media_kit (Android/iOS/macOS/Windows/Linux).
  MediaKit.ensureInitialized();

  // sqflite needs the FFI implementation on desktop; on mobile this is a no-op.
  DbHelper.ensureBackend();

  // Preferences are read before the first frame so the restored theme is the
  // one the splash screen already draws with.
  await AppSettings.instance.load();
  await DspSettingsController.instance.load();
  await CyberWorkshopService.instance.load();

  final CustomAudioHandler audioHandler = await _initializeAudioHandler();

  // Register the isolate port the floating window talks to before the UI
  // mounts. Harmless when the overlay is not available on this platform.
  OverlayService.installActionBridge();

  runApp(GlitchPlayerApp(audioHandler: audioHandler));
}

/// Wraps the handler into the platform media session when one exists, and keeps
/// working headless everywhere else (Windows/Linux have no audio_service
/// implementation and would otherwise throw `MissingPluginException`).
Future<CustomAudioHandler> _initializeAudioHandler() async {
  final bool hasMediaSession = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  if (hasMediaSession) {
    try {
      final CustomAudioHandler handler = await AudioService.init(
        builder: () => CustomAudioHandler(),
        config: const AudioServiceConfig(
          // Fresh v2 channel ID ensures HyperOS / Android 14–16 recreates the
          // notification channel cleanly after POST_NOTIFICATIONS is granted.
          androidNotificationChannelId: 'com.example.glitch_player.audio.v2',
          androidNotificationChannelName: 'Glitch Player Audio',
          androidNotificationChannelDescription:
              'Playback controls for GL1TCH PLAYER',
          // Monochrome 24dp vector small notification icon required by Android
          // 14–16 / HyperOS (adaptive launcher icons are rejected or blanked).
          androidNotificationIcon: 'drawable/ic_stat_glitch',
          // Keep the foreground media session alive on pause so the notification
          // shade and HyperOS Dynamic Island never vanish when pausing or
          // tapping shuffle/repeat/favorite — matching Spotify & Yandex Music.
          androidNotificationOngoing: false,
          androidStopForegroundOnPause: false,
          notificationColor: Color(0xFF00F0FF),
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
          androidShowNotificationBadge: true,
          androidNotificationClickStartsActivity: true,
          androidResumeOnClick: true,
        ),
      );
      MediaSessionDiagnostics.initialized = true;
      MediaSessionDiagnostics.lastError = null;
      return handler;
    } catch (error) {
      // Audio session unavailable: keep playback alive without the notification.
      MediaSessionDiagnostics.initialized = false;
      MediaSessionDiagnostics.lastError = error.toString();
      debugPrint('[PLAYER] audio session unavailable: $error');
    }
  }
  return CustomAudioHandler();
}

class GlitchPlayerApp extends StatefulWidget {
  const GlitchPlayerApp({super.key, required this.audioHandler});

  final CustomAudioHandler audioHandler;

  @override
  State<GlitchPlayerApp> createState() => _GlitchPlayerAppState();
}

class _GlitchPlayerAppState extends State<GlitchPlayerApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final AudioPlayerHandler _player = AudioPlayerHandler(handler: widget.audioHandler);
  final ThemeController _themeController = ThemeController();
  bool _showSplash = true;
  bool _playerScreenOpen = false;

  @override
  void initState() {
    super.initState();
    OverlayController.instance.attach(_player);
    OverlayController.instance.onOpenPlayer = _openPlayerFromOverlay;
    WidgetsBinding.instance.addObserver(this);
  }

  void _openPlayerFromOverlay() {
    if (!mounted) return;
    if (_showSplash) {
      setState(() => _showSplash = false);
    }
    if (!_player.hasTrack || _playerScreenOpen) return;
    final NavigatorState? navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    _playerScreenOpen = true;
    unawaited(
      navigator
          .push<void>(
            MaterialPageRoute<void>(
              settings: const RouteSettings(name: '/player'),
              builder: (_) => PlayerScreen(player: _player),
            ),
          )
          .whenComplete(() => _playerScreenOpen = false),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // The floating island is a background feature: it appears when the app is
    // pushed to the background during playback and disappears on return.
    unawaited(OverlayController.instance.handleLifecycle(state));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // The overlay controller lives for the whole process: only release the
    // player reference so a rebuilt app can attach a fresh one.
    OverlayController.instance.onOpenPlayer = null;
    OverlayController.instance.detach();
    _player.dispose();
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        _themeController,
        AppSettings.instance,
      ]),
      builder: (BuildContext context, Widget? child) {
        return MaterialApp(
          navigatorKey: _navigatorKey,
          title: 'Glitch Player',
          debugShowCheckedModeBanner: false,
          theme: _themeController.themeData,
          home: _showSplash
              ? SplashScreen(onComplete: () => setState(() => _showSplash = false))
              : HomeScreen(player: _player, themeController: _themeController),
        );
      },
    );
  }
}
