import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/models/dsp_profile.dart';
import 'package:glitch_player/services/app_settings.dart';
import 'package:glitch_player/services/dsp_filter_builder.dart';
import 'package:glitch_player/services/dsp_settings_controller.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:glitch_player/widgets/dsp_studio_sheet.dart';
import 'package:glitch_player/widgets/glitch_spectrum_visualizer.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    GoogleFonts.config.allowRuntimeFetching = false;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await AppSettings.instance.setFontPreset(AppFontPreset.systemMono);
    DspSettingsController.instance.resetForTesting();
    await DspSettingsController.instance.load();
  });

  group('DspProfile', () {
    test('exposes all 5 built-in presets with exact 10-band curves', () {
      expect(kDspBandFrequencies, <int>[
        31,
        62,
        125,
        250,
        500,
        1000,
        2000,
        4000,
        8000,
        16000,
      ]);
      expect(kDspBandLabels, <String>[
        '31',
        '62',
        '125',
        '250',
        '500',
        '1k',
        '2k',
        '4k',
        '8k',
        '16k',
      ]);
      expect(DspProfile.builtInPresets.length, 5);

      expect(DspProfile.flat.id, 'flat');
      expect(DspProfile.flat.name, 'НЕЙТРАЛЬНЫЙ');
      expect(DspProfile.flat.isBuiltIn, isTrue);
      expect(
        DspProfile.flat.bands,
        <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0],
      );

      expect(DspProfile.cyberBass.id, 'cyber_bass');
      expect(DspProfile.cyberBass.name, 'CYBER BASS');
      expect(
        DspProfile.cyberBass.bands,
        <double>[6.5, 5.5, 4.0, 2.0, 0.0, -0.5, 0.5, 1.5, 2.5, 3.0],
      );

      expect(DspProfile.vocal.id, 'vocal');
      expect(DspProfile.vocal.name, 'ВОКАЛ');
      expect(
        DspProfile.vocal.bands,
        <double>[-2.0, -1.5, -0.5, 1.5, 3.5, 4.5, 3.5, 2.0, 0.5, -0.5],
      );

      expect(DspProfile.highs.id, 'highs');
      expect(DspProfile.highs.name, 'ВЫСОКИЕ');
      expect(
        DspProfile.highs.bands,
        <double>[-1.0, -0.5, 0.0, 0.0, 0.5, 1.5, 3.0, 4.5, 5.5, 6.0],
      );

      expect(DspProfile.nightcore.id, 'nightcore');
      expect(DspProfile.nightcore.name, 'NIGHTCORE');
      expect(
        DspProfile.nightcore.bands,
        <double>[3.5, 2.5, 1.0, 0.5, 1.5, 2.5, 3.5, 4.0, 4.5, 4.0],
      );
    });

    test('clamps gain bounds (-12..12 dB), normalizes length to 10, and round-trips JSON', () {
      final DspProfile created = DspProfile(
        id: 'custom_1',
        name: 'OVERDRIVE',
        bands: const <double>[25.0, -19.5, double.nan, 4.25],
      );

      expect(created.bands.length, 10);
      expect(created.bands[0], 12.0);
      expect(created.bands[1], -12.0);
      expect(created.bands[2], 0.0);
      expect(created.bands[3], 4.25);
      expect(created.bands.sublist(4), <double>[0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
      expect(() => created.bands[0] = 1.0, throwsUnsupportedError);

      final Map<String, dynamic> json = created.toJson();
      final DspProfile restored = DspProfile.fromJson(json);
      expect(restored, created);

      final DspProfile overlong = DspProfile.fromJson(const <String, dynamic>{
        'id': 'long',
        'name': 'LONG',
        'bands': <dynamic>[99, -99, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
      });
      expect(overlong.bands.length, 10);
      expect(overlong.bands.first, 12.0);
      expect(overlong.bands[1], -12.0);
      expect(overlong.bands.last, 8.0);
    });
  });

  group('DspFilterBuilder', () {
    test('returns empty string when disabled or when all stages are inactive', () {
      expect(
        DspFilterBuilder.buildAudioFilter(
          enabled: false,
          bands: DspProfile.cyberBass.bands,
          spatialMode: SpatialMode.spatial16d,
          reverbAmount: 0.8,
        ),
        '',
      );

      expect(
        DspFilterBuilder.buildAudioFilter(
          enabled: true,
          bands: const <double>[0.0, 0.04, -0.04, 0, 0, 0, 0, 0, 0, 0],
          spatialMode: SpatialMode.normal,
          reverbAmount: 0.01,
        ),
        '',
      );
    });

    test('builds multi-band equalizer stages skipping near-zero bands', () {
      final String filter = DspFilterBuilder.buildAudioFilter(
        enabled: true,
        bands: const <double>[6.5, 0.0, -2.25, 0.04, 0, 3.0, 0, 0, 0, -0.5],
        spatialMode: SpatialMode.normal,
        reverbAmount: 0.0,
      );

      expect(
        filter,
        'lavfi=['
        'equalizer=f=31:width_type=o:w=1.0:g=6.50,'
        'equalizer=f=125:width_type=o:w=1.0:g=-2.25,'
        'equalizer=f=1000:width_type=o:w=1.0:g=3.00,'
        'equalizer=f=16000:width_type=o:w=1.0:g=-0.50'
        ']',
      );
    });

    test('builds 8D and 16D spatial apulsator filters', () {
      expect(
        DspFilterBuilder.buildAudioFilter(
          enabled: true,
          bands: DspProfile.flat.bands,
          spatialMode: SpatialMode.spatial8d,
          reverbAmount: 0.0,
        ),
        'lavfi=[apulsator=hz=0.125:amount=0.85]',
      );

      expect(
        DspFilterBuilder.buildAudioFilter(
          enabled: true,
          bands: DspProfile.flat.bands,
          spatialMode: SpatialMode.spatial16d,
          reverbAmount: 0.0,
        ),
        'lavfi=[apulsator=hz=0.25:amount=0.95]',
      );
    });

    test('scales reverb delay (35..110ms) and decay (0.15..0.62) and combines all stages', () {
      final String lowReverb = DspFilterBuilder.buildAudioFilter(
        enabled: true,
        bands: DspProfile.flat.bands,
        spatialMode: SpatialMode.normal,
        reverbAmount: 0.2,
      );
      expect(lowReverb, 'lavfi=[aecho=0.8:0.88:50:0.24]');

      final String fullReverb = DspFilterBuilder.buildAudioFilter(
        enabled: true,
        bands: DspProfile.flat.bands,
        spatialMode: SpatialMode.normal,
        reverbAmount: 1.0,
      );
      expect(fullReverb, 'lavfi=[aecho=0.8:0.88:110:0.62]');

      final String combined = DspFilterBuilder.buildAudioFilter(
        enabled: true,
        bands: const <double>[4.0, 0, 0, 0, 0, 0, 0, 0, 0, 2.0],
        spatialMode: SpatialMode.spatial8d,
        reverbAmount: 0.5,
      );
      expect(
        combined,
        'lavfi=['
        'equalizer=f=31:width_type=o:w=1.0:g=4.00,'
        'equalizer=f=16000:width_type=o:w=1.0:g=2.00,'
        'apulsator=hz=0.125:amount=0.85,'
        'aecho=0.8:0.88:73:0.39'
        ']',
      );
    });

    test('clamps effectiveSpeed to 0.5..2.0 and guards non-finite input', () {
      expect(DspFilterBuilder.effectiveSpeed(0.2), 0.5);
      expect(DspFilterBuilder.effectiveSpeed(1.25), 1.25);
      expect(DspFilterBuilder.effectiveSpeed(4.5), 2.0);
      expect(DspFilterBuilder.effectiveSpeed(double.nan), 1.0);
      expect(DspFilterBuilder.effectiveSpeed(double.infinity), 1.0);
    });
  });

  group('DspSettingsController', () {
    test('starts with neutral defaults and persists changes across reload', () async {
      final DspSettingsController dsp = DspSettingsController.instance;
      expect(dsp.enabled, isTrue);
      expect(dsp.activeProfileId, 'flat');
      expect(dsp.bands, DspProfile.flat.bands);
      expect(dsp.customProfiles, isEmpty);
      expect(dsp.playbackSpeed, 1.0);
      expect(dsp.preservePitch, isTrue);
      expect(dsp.spatialMode, SpatialMode.normal);
      expect(dsp.reverbAmount, 0.0);
      expect(dsp.currentSpeedPreset, SpeedPreset.normal);
      expect(dsp.buildCurrentFilterGraph(), '');

      await dsp.selectProfile('cyber_bass');
      await dsp.setBandGain(0, 8.5);
      final DspProfile? saved = await dsp.saveCustomProfile('SUB DECK');
      expect(saved, isNotNull);
      await dsp.applySpeedPreset(SpeedPreset.nightcore);
      await dsp.setSpatialMode(SpatialMode.spatial16d);
      await dsp.setReverbAmount(0.6);
      await dsp.setEnabled(false);

      // Simulate cold app restart against the same SharedPreferences store.
      dsp.resetForTesting();
      await dsp.load();

      expect(dsp.enabled, isFalse);
      expect(dsp.activeProfileId, saved!.id);
      expect(dsp.bands[0], closeTo(8.5, 0.001));
      expect(dsp.customProfiles.length, 1);
      expect(dsp.customProfiles.first.name, 'SUB DECK');
      expect(dsp.playbackSpeed, closeTo(1.25, 0.001));
      expect(dsp.preservePitch, isFalse);
      expect(dsp.currentSpeedPreset, SpeedPreset.nightcore);
      expect(dsp.spatialMode, SpatialMode.spatial16d);
      expect(dsp.reverbAmount, closeTo(0.6, 0.001));
      expect(dsp.buildCurrentFilterGraph(), '');

      await dsp.setEnabled(true);
      expect(dsp.buildCurrentFilterGraph(), contains('equalizer=f=31'));
      expect(dsp.buildCurrentFilterGraph(), contains('apulsator=hz=0.25'));
      expect(dsp.buildCurrentFilterGraph(), contains('aecho=0.8:0.88:'));
    });

    test('applies speed presets and pitch-lock rules accurately', () async {
      final DspSettingsController dsp = DspSettingsController.instance;

      await dsp.applySpeedPreset(SpeedPreset.slowed);
      expect(dsp.playbackSpeed, closeTo(0.85, 0.001));
      expect(dsp.preservePitch, isFalse);
      expect(dsp.currentSpeedPreset, SpeedPreset.slowed);

      await dsp.applySpeedPreset(SpeedPreset.speedUp);
      expect(dsp.playbackSpeed, closeTo(1.2, 0.001));
      expect(dsp.preservePitch, isTrue);
      expect(dsp.currentSpeedPreset, SpeedPreset.speedUp);

      await dsp.applySpeedPreset(SpeedPreset.nightcore);
      expect(dsp.playbackSpeed, closeTo(1.25, 0.001));
      expect(dsp.preservePitch, isFalse);
      expect(dsp.currentSpeedPreset, SpeedPreset.nightcore);

      await dsp.setPlaybackSpeed(1.25, preservePitch: true);
      expect(dsp.currentSpeedPreset, SpeedPreset.custom);

      await dsp.applySpeedPreset(SpeedPreset.normal);
      expect(dsp.playbackSpeed, closeTo(1.0, 0.001));
      expect(dsp.preservePitch, isTrue);
      expect(dsp.currentSpeedPreset, SpeedPreset.normal);
    });

    test('saves, selects, deletes custom profiles and resets live settings via resetAll', () async {
      final DspSettingsController dsp = DspSettingsController.instance;

      expect(await dsp.saveCustomProfile('   '), isNull);

      await dsp.setBandGain(1, 7.0);
      await dsp.setBandGain(8, -3.5);
      expect(dsp.activeProfileId, 'custom');

      final DspProfile? profile = await dsp.saveCustomProfile('NEON CLUB');
      expect(profile, isNotNull);
      expect(dsp.activeProfileId, profile!.id);
      expect(dsp.customProfiles.length, 1);

      await dsp.selectProfile('vocal');
      expect(dsp.activeProfileId, 'vocal');
      expect(dsp.bands, DspProfile.vocal.bands);

      await dsp.selectProfile(profile.id);
      expect(dsp.activeProfileId, profile.id);
      expect(dsp.bands[1], closeTo(7.0, 0.001));
      expect(dsp.bands[8], closeTo(-3.5, 0.001));

      // Built-in profiles cannot be deleted.
      await dsp.deleteCustomProfile('vocal');
      expect(DspProfile.builtInById('vocal'), isNotNull);

      await dsp.deleteCustomProfile(profile.id);
      expect(dsp.customProfiles, isEmpty);
      expect(dsp.activeProfileId, 'flat');
      expect(dsp.bands, DspProfile.flat.bands);

      // Mutate everything, then call resetAll().
      await dsp.selectProfile('highs');
      await dsp.applySpeedPreset(SpeedPreset.slowed);
      await dsp.setSpatialMode(SpatialMode.spatial8d);
      await dsp.setReverbAmount(0.75);
      await dsp.setEnabled(false);

      await dsp.resetAll();
      expect(dsp.enabled, isTrue);
      expect(dsp.activeProfileId, 'flat');
      expect(dsp.bands, DspProfile.flat.bands);
      expect(dsp.playbackSpeed, 1.0);
      expect(dsp.preservePitch, isTrue);
      expect(dsp.spatialMode, SpatialMode.normal);
      expect(dsp.reverbAmount, 0.0);
      expect(dsp.buildCurrentFilterGraph(), '');
    });
  });

  group('Widget smoke & layout tests', () {
    testWidgets('GlitchSpectrumVisualizer animates at 60fps and disposes cleanly', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: Center(
              child: GlitchSpectrumVisualizer(
                isPlaying: true,
                bands: <double>[6, 4, 2, 0, -1, 1, 3, 5, 6, 4],
                playbackSpeed: 1.25,
              ),
            ),
          ),
        ),
      );

      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(GlitchSpectrumVisualizer), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch to paused state & alternate bar count.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.forVariant(
            AppThemeVariant.blackwall,
            intensity: ThemeIntensity.contrast,
          ),
          home: Scaffold(
            body: Center(
              child: GlitchSpectrumVisualizer(
                isPlaying: false,
                bands: DspProfile.flat.bands,
                playbackSpeed: 0.85,
                barCount: 20,
                height: 72,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.takeException(), isNull);

      // Unmount and confirm Ticker disposes cleanly.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('DspStudioSheet renders and interacts cleanly at 360x780 without overflow', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(true);
      addTearDown(isPlaying.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Builder(
              builder: (BuildContext context) {
                return Center(
                  child: ElevatedButton(
                    onPressed: () => DspStudioSheet.show(
                      context,
                      isPlayingListenable: isPlaying,
                    ),
                    child: const Text('OPEN DSP'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('OPEN DSP'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('// DSP STUDIO'), findsOneWidget);
      expect(find.text('// СКОРОСТЬ / PITCH'), findsOneWidget);
      expect(find.text('SLOWED'), findsOneWidget);
      expect(find.text('PITCH LOCK'), findsOneWidget);
      expect(find.text('// 10-ПОЛОСНЫЙ EQ'), findsOneWidget);
      expect(find.text('[ ★ ЗАПОМНИТЬ ПРОФИЛЬ ]'), findsOneWidget);
      expect(find.byType(GlitchSpectrumVisualizer), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tap SLOWED speed preset chip.
      await tester.tap(find.text('SLOWED'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(DspSettingsController.instance.playbackSpeed, closeTo(0.85, 0.001));
      expect(DspSettingsController.instance.preservePitch, isFalse);

      // Scroll down to verify spatial & reverb sections with zero overflow.
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -320));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('// ПРОСТРАНСТВО'), findsOneWidget);
      expect(find.text('8D'), findsOneWidget);
      expect(find.text('16D'), findsOneWidget);
      expect(find.text('// РЕВЕРБ'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('8D'));
      await tester.pump(const Duration(milliseconds: 50));
      expect(DspSettingsController.instance.spatialMode, SpatialMode.spatial8d);

      // Open save profile dialog via bottom CTA and save a custom profile.
      await tester.tap(find.text('[ ★ ЗАПОМНИТЬ ПРОФИЛЬ ]'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('[ ЗАПОМНИТЬ ПРОФИЛЬ ]'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey<String>('dsp_profile_name_field')),
        'NIGHT DECK',
      );
      await tester.tap(find.text('[ СОХРАНИТЬ ]'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(
        DspSettingsController.instance.customProfiles.any(
          (DspProfile p) => p.name == 'NIGHT DECK',
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);

      // Toggle Master DSP OFF and back ON in header.
      await tester.tap(find.byKey(const ValueKey<String>('dsp_master_toggle')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(DspSettingsController.instance.enabled, isFalse);
      await tester.tap(find.byKey(const ValueKey<String>('dsp_master_toggle')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(DspSettingsController.instance.enabled, isTrue);

      // Tap [ RESET ] in header.
      await tester.tap(find.text('[ RESET ]'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(DspSettingsController.instance.playbackSpeed, 1.0);
      expect(DspSettingsController.instance.spatialMode, SpatialMode.normal);
      expect(tester.takeException(), isNull);

      // Close sheet cleanly to ensure no ticker leaks.
      Navigator.of(tester.element(find.byType(DspStudioSheet))).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.takeException(), isNull);
    });
  });
}
