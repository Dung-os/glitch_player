import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'services/app_settings.dart';
import 'services/audio_player_handler.dart';
import 'services/custom_audio_handler.dart';
import 'services/db_helper.dart';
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
      return await AudioService.init(
        builder: () => CustomAudioHandler(),
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.example.glitch_player.audio',
          androidNotificationChannelName: 'Glitch Player Audio',
          androidNotificationChannelDescription: 'Playback controls for GL1TCH PLAYER',
          // The channel icon also becomes the media-session icon the lock
          // screen draws next to the track.
          androidNotificationIcon: 'mipmap/ic_launcher',
          androidShowNotificationBadge: true,
          androidNotificationClickStartsActivity: true,
          androidResumeOnClick: true,
          // The service must stay in the foreground while paused, otherwise
          // Android drops the media session and the lock-screen player
          // disappears the moment playback pauses. `androidNotificationOngoing`
          // cannot be combined with this flag (audio_service asserts on it).
          androidStopForegroundOnPause: false,
        ),
      );
    } catch (error) {
      // Audio session unavailable: keep playback alive without the notification.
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
  late final AudioPlayerHandler _player = AudioPlayerHandler(handler: widget.audioHandler);
  final ThemeController _themeController = ThemeController();
  bool _showSplash = true;

  @override
  void initState() {
    super.initState();
    OverlayController.instance.attach(_player);
    WidgetsBinding.instance.addObserver(this);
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
    OverlayController.instance.detach();
    _player.dispose();
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (BuildContext context, Widget? child) {
        return MaterialApp(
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
