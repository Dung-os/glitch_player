import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';

import 'screens/home_screen.dart';
import 'screens/splash_screen.dart';
import 'services/audio_player_handler.dart';
import 'services/custom_audio_handler.dart';
import 'theme/theme_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final CustomAudioHandler audioHandler = await AudioService.init(
    builder: () => CustomAudioHandler(),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.example.glitch_player.audio',
      androidNotificationChannelName: 'Glitch Player Audio',
      androidNotificationOngoing: true,
    ),
  );

  runApp(GlitchPlayerApp(audioHandler: audioHandler));
}

class GlitchPlayerApp extends StatefulWidget {
  const GlitchPlayerApp({super.key, required this.audioHandler});

  final CustomAudioHandler audioHandler;

  @override
  State<GlitchPlayerApp> createState() => _GlitchPlayerAppState();
}

class _GlitchPlayerAppState extends State<GlitchPlayerApp> {
  late final AudioPlayerHandler _player =
      AudioPlayerHandler(handler: widget.audioHandler);
  final ThemeController _themeController = ThemeController();

  bool _showSplash = true;

  @override
  void dispose() {
    _player.dispose();
    _themeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _themeController,
      builder: (context, _) {
        return MaterialApp(
          title: 'Glitch Player',
          debugShowCheckedModeBanner: false,
          theme: _themeController.themeData,
          home: _showSplash
              ? SplashScreen(
                  onComplete: () {
                    setState(() => _showSplash = false);
                  },
                )
              : HomeScreen(
                  player: _player,
                  themeController: _themeController,
                ),
        );
      },
    );
  }
}
