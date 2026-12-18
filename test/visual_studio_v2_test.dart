import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/services/app_settings.dart';
import 'package:glitch_player/services/artwork_service.dart';
import 'package:glitch_player/services/cyber_workshop_service.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:glitch_player/widgets/artwork_thumb.dart';
import 'package:glitch_player/widgets/atmosphere.dart';
import 'package:glitch_player/widgets/custom_seekbars.dart';
import 'package:glitch_player/widgets/cyber_workshop_sheet.dart';
import 'package:glitch_player/widgets/global_backdrop.dart';
import 'package:glitch_player/widgets/vinyl_cover.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// Minimal valid 1x1 PNG image bytes for real Image.memory / Image.file rendering.
final Uint8List _kPngBytesA = Uint8List.fromList(<int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
  0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
  0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
  0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
  0x42, 0x60, 0x82,
]);

/// Distinct valid byte sequence for distinguishing cover sources in unit tests.
final Uint8List _kPngBytesB = Uint8List.fromList(<int>[
  ..._kPngBytesA,
  0x00,
]);

void main() {
  group('CyberWorkshopService v2', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tempDir = Directory.systemTemp.createTempSync('glitch_workshop_v2_');
      CyberWorkshopService.testStorageDirOverride = tempDir;
      await CyberWorkshopService.instance.resetToDefaults();
    });

    tearDown(() async {
      CyberWorkshopService.testStorageDirOverride = null;
      await CyberWorkshopService.instance.resetToDefaults();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('clamps numeric sliders and updates all new enums & toggles', () async {
      final CyberWorkshopService svc = CyberWorkshopService.instance;

      await svc.setGlassOpacity(0.05);
      expect(svc.glassOpacity, closeTo(0.15, 0.001));
      await svc.setGlassOpacity(1.5);
      expect(svc.glassOpacity, closeTo(1.0, 0.001));
      await svc.setGlassOpacity(0.62);
      expect(svc.glassOpacity, closeTo(0.62, 0.001));

      await svc.setGlassBlur(-5);
      expect(svc.glassBlur, 0.0);
      await svc.setGlassBlur(40);
      expect(svc.glassBlur, 24.0);
      await svc.setGlassBlur(12.5);
      expect(svc.glassBlur, closeTo(12.5, 0.001));

      await svc.setBackdropBlurPx(99);
      expect(svc.backdropBlurPx, 30.0);
      await svc.setBackdropBlurPx(11.0);
      expect(svc.backdropBlurPx, closeTo(11.0, 0.001));

      await svc.setBackdropDim(0.99);
      expect(svc.backdropDim, closeTo(0.85, 0.001));
      await svc.setBackdropDim(0.35);
      expect(svc.backdropDim, closeTo(0.35, 0.001));

      await svc.setShowPlatformBadges(false);
      await svc.setAutoFetchOnlineCovers(false);
      await svc.setPlayerStyle(PlayerVisualStyle.vinyl);
      await svc.setPlayerBackdropMode(PlayerBackdropMode.blended);
      await svc.setSeekbarStyle(SeekbarStyle.waveform);
      await svc.setMiniPlayerStyle(MiniPlayerStyle.capsule);
      await svc.setMiniCoverShape(CoverShape.circle);
      await svc.setMiniProgressStyle(MiniProgressStyle.bottomLine);
      await svc.setMiniPlayerArtTint(false);
      await svc.setLibrarySwipeLeft(TrackSwipeAction.toggleFavorite);
      await svc.setLibrarySwipeRight(TrackSwipeAction.none);
      await svc.setMiniPlayerSwipeSkip(false);

      expect(svc.showPlatformBadges, isFalse);
      expect(svc.autoFetchOnlineCovers, isFalse);
      expect(svc.playerStyle, PlayerVisualStyle.vinyl);
      expect(svc.playerBackdropMode, PlayerBackdropMode.blended);
      expect(svc.seekbarStyle, SeekbarStyle.waveform);
      expect(svc.miniPlayerStyle, MiniPlayerStyle.capsule);
      expect(svc.miniCoverShape, CoverShape.circle);
      expect(svc.miniProgressStyle, MiniProgressStyle.bottomLine);
      expect(svc.miniPlayerArtTint, isFalse);
      expect(svc.librarySwipeLeft, TrackSwipeAction.toggleFavorite);
      expect(svc.librarySwipeRight, TrackSwipeAction.none);
      expect(svc.miniPlayerSwipeSkip, isFalse);
    });

    test('importFileToLibrary, assignSlot, and removeImageFromLibrary manage files & slots', () async {
      final CyberWorkshopService svc = CyberWorkshopService.instance;
      final File sourceFile = File(p.join(tempDir.path, 'source_wall.png'));
      await sourceFile.writeAsBytes(_kPngBytesA);

      final String? imported = await svc.importFileToLibrary(sourceFile.path);
      expect(imported, isNotNull);
      expect(File(imported!).existsSync(), isTrue);
      expect(imported, contains('visual_library'));
      expect(svc.visualLibraryPaths, contains(imported));

      await svc.assignSlot(VisualSlot.appBackdrop, imported);
      await svc.assignSlot(VisualSlot.playerBackdrop, imported);
      await svc.assignSlot(VisualSlot.defaultCover, imported);

      expect(svc.appBackdropPath, imported);
      expect(svc.customBackdropPath, imported);
      expect(svc.playerBackdropMode, PlayerBackdropMode.custom);
      expect(svc.defaultCoverPath, imported);
      expect(
        svc.slotsForPath(imported),
        containsAll(<VisualSlot>[
          VisualSlot.appBackdrop,
          VisualSlot.playerBackdrop,
          VisualSlot.defaultCover,
        ]),
      );

      await svc.removeImageFromLibrary(imported);
      expect(svc.visualLibraryPaths, isNot(contains(imported)));
      expect(svc.appBackdropPath, isNull);
      expect(svc.customBackdropPath, isNull);
      expect(svc.defaultCoverPath, isNull);
      expect(svc.playerBackdropMode, PlayerBackdropMode.artwork);
      expect(File(imported).existsSync(), isFalse);
    });

    test('saveNamedPreset, applyNamedPreset, deleteNamedPreset & JSON round-trip', () async {
      final CyberWorkshopService svc = CyberWorkshopService.instance;
      await svc.setPlayerStyle(PlayerVisualStyle.largeCover);
      await svc.setSeekbarStyle(SeekbarStyle.neonLine);
      await svc.setMiniPlayerStyle(MiniPlayerStyle.deck);
      await svc.setGlassOpacity(0.55);
      await svc.setBackdropBlurPx(18.0);
      await svc.setLibrarySwipeLeft(TrackSwipeAction.none);

      final WorkshopPreset preset = await svc.saveNamedPreset('Night Deck');
      expect(svc.savedPresets.length, 1);
      expect(preset.name, 'Night Deck');

      final String exported = svc.exportPresetJson();

      // Mutate state away from preset.
      await svc.setPlayerStyle(PlayerVisualStyle.standard);
      await svc.setSeekbarStyle(SeekbarStyle.win95Blocks);
      await svc.setMiniPlayerStyle(MiniPlayerStyle.full);
      await svc.setGlassOpacity(0.95);

      // Re-apply named preset.
      final bool applied = await svc.applyNamedPreset(preset.id);
      expect(applied, isTrue);
      expect(svc.playerStyle, PlayerVisualStyle.largeCover);
      expect(svc.seekbarStyle, SeekbarStyle.neonLine);
      expect(svc.miniPlayerStyle, MiniPlayerStyle.deck);
      expect(svc.glassOpacity, closeTo(0.55, 0.001));
      expect(svc.backdropBlurPx, closeTo(18.0, 0.001));
      expect(svc.librarySwipeLeft, TrackSwipeAction.none);

      // Delete named preset.
      await svc.deleteNamedPreset(preset.id);
      expect(svc.savedPresets, isEmpty);
      expect(await svc.applyNamedPreset(preset.id), isFalse);

      // Full v2 JSON round-trip after reset.
      await svc.resetToDefaults();
      expect(await svc.importPresetJson(exported), isTrue);
      expect(svc.playerStyle, PlayerVisualStyle.largeCover);
      expect(svc.seekbarStyle, SeekbarStyle.neonLine);
      expect(svc.miniPlayerStyle, MiniPlayerStyle.deck);
      expect(svc.glassOpacity, closeTo(0.55, 0.001));
      expect(svc.backdropBlurPx, closeTo(18.0, 0.001));
    });
  });

  group('ArtworkService v2', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tempDir = Directory.systemTemp.createTempSync('glitch_art_v2_');
      ArtworkService.testCacheDirOverride = tempDir;
      ArtworkService.clearCache();
      await CyberWorkshopService.instance.resetToDefaults();
    });

    tearDown(() async {
      ArtworkService.testCacheDirOverride = null;
      ArtworkService.clearCache();
      await CyberWorkshopService.instance.resetToDefaults();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('setCustomCoverBytes wins over coverUrl/online and clearCustomCoverForTrack removes it', () async {
      final int initialRev = ArtworkService.revision.value;

      await ArtworkService.setCustomCoverBytes(
        title: 'Neon Ghost',
        artist: 'Cyber Runner',
        bytes: _kPngBytesA,
      );
      expect(ArtworkService.revision.value, greaterThan(initialRev));

      final String memKey = ArtworkService.trackMemoryKey(
        songId: 42,
        title: 'Neon Ghost',
        artist: 'Cyber Runner',
      );
      expect(ArtworkService.cachedMemoryFor('trk:${ArtworkService.stableTrackKey('Neon Ghost', 'Cyber Runner')}'), equals(_kPngBytesA));

      bool httpCalled = false;
      final MockClient mockClient = MockClient((http.Request _) async {
        httpCalled = true;
        return http.Response.bytes(_kPngBytesB, 200);
      });

      final Uint8List? resolved = await ArtworkService.artworkForTrack(
        songId: 42,
        title: 'Neon Ghost',
        artist: 'Cyber Runner',
        coverUrl: 'https://cdn.example.com/remote.jpg',
        client: mockClient,
      );
      expect(resolved, equals(_kPngBytesA));
      expect(httpCalled, isFalse);
      expect(ArtworkService.cachedMemoryFor(memKey), isNotNull);

      final int revBeforeClear = ArtworkService.revision.value;
      await ArtworkService.clearCustomCoverForTrack(
        title: 'Neon Ghost',
        artist: 'Cyber Runner',
      );
      expect(ArtworkService.revision.value, greaterThan(revBeforeClear));
      expect(
        await ArtworkService.hasCustomCoverForTrack(
          title: 'Neon Ghost',
          artist: 'Cyber Runner',
        ),
        isFalse,
      );
    });

    test('fetches HD art from Deezer API and serves subsequent calls from disk cache', () async {
      int requestCount = 0;
      final MockClient client = MockClient((http.Request req) async {
        requestCount++;
        if (req.url.host == 'api.deezer.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{
                  'album': <String, Object?>{
                    'cover_xl': 'https://e-cdns-images.dzcdn.net/cover_xl.jpg',
                  },
                },
              ],
            }),
            200,
          );
        }
        if (req.url.toString() == 'https://e-cdns-images.dzcdn.net/cover_xl.jpg') {
          return http.Response.bytes(_kPngBytesA, 200);
        }
        return http.Response('not found', 404);
      });

      final Uint8List? fetched = await ArtworkService.artworkForTrack(
        songId: 101,
        title: 'Nightcall',
        artist: 'Kavinsky',
        client: client,
      );
      expect(fetched, equals(_kPngBytesA));
      expect(requestCount, 2);

      // Clear RAM cache only -> must read from disk art_cache without HTTP.
      ArtworkService.clearCache();
      final MockClient failingClient = MockClient((http.Request _) async {
        throw StateError('Should have hit disk cache');
      });

      final Uint8List? fromDisk = await ArtworkService.artworkForTrack(
        songId: 101,
        title: 'Nightcall',
        artist: 'Kavinsky',
        client: failingClient,
      );
      expect(fromDisk, equals(_kPngBytesA));
    });

    test('falls back to iTunes 600x600bb when Deezer has no match and supports forceRefetchOnlineCover', () async {
      String? requestedImageUrl;
      final MockClient itunesClient = MockClient((http.Request req) async {
        if (req.url.host == 'api.deezer.com') {
          return http.Response(jsonEncode(<String, Object?>{'data': <Object>[]}), 200);
        }
        if (req.url.host == 'itunes.apple.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'results': <Map<String, Object?>>[
                <String, Object?>{
                  'artworkUrl100': 'https://is1-ssl.mzstatic.com/image/thumb/100x100bb.jpg',
                },
              ],
            }),
            200,
          );
        }
        requestedImageUrl = req.url.toString();
        return http.Response.bytes(_kPngBytesB, 200);
      });

      final Uint8List? fetched = await ArtworkService.artworkForTrack(
        songId: 202,
        title: 'After Dark',
        artist: 'Mr.Kitty',
        client: itunesClient,
      );
      expect(fetched, equals(_kPngBytesB));
      expect(requestedImageUrl, contains('600x600bb'));

      // Force refetch replaces disk cache with new bytes.
      final MockClient refreshClient = MockClient((http.Request req) async {
        if (req.url.host == 'api.deezer.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{
                  'album': <String, Object?>{
                    'cover_big': 'https://cdn.deezer.test/fresh.jpg',
                  },
                },
              ],
            }),
            200,
          );
        }
        return http.Response.bytes(_kPngBytesA, 200);
      });

      final Uint8List? refreshed = await ArtworkService.forceRefetchOnlineCover(
        songId: 202,
        title: 'After Dark',
        artist: 'Mr.Kitty',
        client: refreshClient,
      );
      expect(refreshed, equals(_kPngBytesA));
    });

    test('falls back to global custom defaultCoverPath when no track art exists', () async {
      final File defaultArtFile = File(p.join(tempDir.path, 'default_cover.png'));
      await defaultArtFile.writeAsBytes(_kPngBytesB);
      await CyberWorkshopService.instance.setDefaultCoverPath(defaultArtFile.path);
      await CyberWorkshopService.instance.setAutoFetchOnlineCovers(false);

      final Uint8List? fallback = await ArtworkService.artworkForTrack(
        songId: 999,
        title: 'Local Unknown',
        artist: 'Offline Artist',
      );
      expect(fallback, equals(_kPngBytesB));
    });

    test('caps concurrent network lookups at max 3 simultaneous requests', () async {
      int active = 0;
      int maxActive = 0;
      final List<Completer<void>> gates = <Completer<void>>[];

      final MockClient slowClient = MockClient((http.Request req) async {
        if (req.url.host == 'cdn.slow.test') {
          active++;
          if (active > maxActive) maxActive = active;
          final Completer<void> gate = Completer<void>();
          gates.add(gate);
          await gate.future;
          active--;
          return http.Response.bytes(_kPngBytesA, 200);
        }
        return http.Response('', 404);
      });

      final List<Future<Uint8List?>> futures = List<Future<Uint8List?>>.generate(
        6,
        (int i) => ArtworkService.artworkForTrack(
          songId: 500 + i,
          title: 'Concurrent $i',
          artist: 'Artist $i',
          coverUrl: 'https://cdn.slow.test/$i.jpg',
          allowOnlineLookup: false,
          client: slowClient,
        ),
      );

      // Give microtasks time to enter the network semaphore.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(maxActive, lessThanOrEqualTo(3));
      expect(gates.length, 3);

      // Release first wave, then second wave.
      for (final Completer<void> g in List<Completer<void>>.of(gates)) {
        g.complete();
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(maxActive, lessThanOrEqualTo(3));

      for (final Completer<void> g in gates.where((Completer<void> c) => !c.isCompleted)) {
        g.complete();
      }
      final List<Uint8List?> results = await Future.wait<Uint8List?>(futures);
      expect(results.every((Uint8List? b) => b != null), isTrue);
      expect(maxActive, 3);
    });
  });

  group('Visual Studio v2 widget smoke tests at 360x780', () {
    late Directory tempDir;

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tempDir = Directory.systemTemp.createTempSync('glitch_ui_v2_');
      CyberWorkshopService.testStorageDirOverride = tempDir;
      ArtworkService.testCacheDirOverride = tempDir;
      ArtworkService.clearCache();
      await AppSettings.instance.setFontPreset(AppFontPreset.systemMono);
      await CyberWorkshopService.instance.resetToDefaults();
    });

    tearDown(() async {
      CyberWorkshopService.testStorageDirOverride = null;
      ArtworkService.testCacheDirOverride = null;
      ArtworkService.clearCache();
      await CyberWorkshopService.instance.resetToDefaults();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void configure360dp(WidgetTester tester) {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('VinylCover renders paused, spinning, and disposes cleanly', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 240,
                child: VinylCover(
                  artwork: _kPngBytesA,
                  trigger: 1,
                  isPlaying: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(find.byType(VinylCover), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Pause & show loading overlay.
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: Center(
              child: SizedBox(
                width: 240,
                height: 240,
                child: VinylCover(
                  artwork: null,
                  trigger: 2,
                  isPlaying: false,
                  loading: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('[ SYNC ]'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CyberSeekbar renders all 3 styles and handles interactive tap seek', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);
      double? lastSeek;

      for (final SeekbarStyle style in SeekbarStyle.values) {
        lastSeek = null;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: CyberSeekbar(
                  position: const Duration(minutes: 1, seconds: 15),
                  duration: const Duration(minutes: 3, seconds: 0),
                  enabled: true,
                  isPlaying: style == SeekbarStyle.waveform,
                  styleOverride: style,
                  onSeek: (double f) => lastSeek = f,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 120));

        expect(find.text('01:15'), findsOneWidget);
        expect(find.text('03:00'), findsOneWidget);

        await tester.tap(find.byType(GestureDetector).first);
        await tester.pump(const Duration(milliseconds: 50));
        expect(lastSeek, isNotNull);
        expect(lastSeek!, inInclusiveRange(0.0, 1.0));
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('GlobalBackdrop switches between AtmosphereBackground and custom wallpaper', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                GlobalBackdrop(),
                Center(
                  child: CyberGlassContainer(
                    padding: EdgeInsets.all(12),
                    child: Text('GLASS HUD'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AtmosphereBackground), findsOneWidget);
      expect(find.text('GLASS HUD'), findsOneWidget);

      final File wall = File(p.join(tempDir.path, 'app_bg.png'));
      wall.writeAsBytesSync(_kPngBytesA);
      await CyberWorkshopService.instance.assignSlot(
        VisualSlot.appBackdrop,
        wall.path,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(AtmosphereBackground), findsNothing);
      expect(find.byType(Image), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ArtworkThumb clips with borderRadius and reacts to custom cover updates', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);
      await CyberWorkshopService.instance.setAutoFetchOnlineCovers(false);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Center(
              child: ArtworkThumb(
                songId: 77,
                title: 'Static Signal',
                artist: 'Test Unit',
                size: 64,
                borderRadius: BorderRadius.circular(32),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(ClipRRect), findsOneWidget);

      await tester.runAsync(() async {
        await ArtworkService.setCustomCoverBytes(
          title: 'Static Signal',
          artist: 'Test Unit',
          bytes: _kPngBytesA,
        );
        await Future<void>.delayed(const Duration(milliseconds: 25));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(Image), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CyberWorkshopSheet preserves legacy tab-0 controls & tap targets at 360dp', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: const Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: CyberWorkshopSheet(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('// КИБЕР-МАСТЕРСКАЯ'), findsOneWidget);
      expect(find.text('АДАПТИВНЫЙ АКЦЕНТ ОБЛОЖКИ'), findsOneWidget);
      expect(find.text('ПОЛНЫЙ'), findsOneWidget);
      expect(find.text('КОМПАКТНЫЙ'), findsOneWidget);
      expect(find.text('[ ЭКСПОРТ JSON ]'), findsOneWidget);
      expect(find.text('[ ИМПОРТ JSON ]'), findsOneWidget);

      await tester.tap(find.text('КОМПАКТНЫЙ'));
      await tester.pumpAndSettle();
      expect(
        CyberWorkshopService.instance.miniPlayerStyle,
        MiniPlayerStyle.compact,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('CyberWorkshopSheet navigates all 5 tabs at 360x780 with zero overflow', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);
      final File sampleImg = File(p.join(tempDir.path, 'gallery_pick.png'));
      sampleImg.writeAsBytesSync(_kPngBytesA);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: CyberWorkshopSheet(
                onPickBackdrop: () async => sampleImg.path,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0: [ КАСТОМ ]
      expect(find.text('Фон приложения'), findsOneWidget);
      expect(find.text('Фон плеера'), findsOneWidget);
      expect(find.text('Обложка по умолчанию'), findsOneWidget);
      expect(find.text('Ползунок'), findsOneWidget);
      expect(find.text('[ + ГАЛЕРЕЯ ]'), findsOneWidget);

      // Import image into visual library & assign via action strip.
      await tester.runAsync(() async {
        await tester.tap(find.text('[ + ГАЛЕРЕЯ ]'));
        await Future<void>.delayed(const Duration(milliseconds: 40));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(CyberWorkshopService.instance.visualLibraryPaths.length, 1);
      expect(find.text('[ ФОН ПРИЛОЖЕНИЯ ]'), findsOneWidget);

      await tester.tap(find.text('[ ФОН ПРИЛОЖЕНИЯ ]'));
      await tester.pumpAndSettle();
      expect(CyberWorkshopService.instance.appBackdropPath, isNotNull);
      expect(tester.takeException(), isNull);

      // Tab 1: [ ВИД ]
      await tester.tap(find.text('[ ВИД ]'));
      await tester.pumpAndSettle();
      expect(find.text('ПРОЗРАЧНОСТЬ ПАНЕЛЕЙ (%)'), findsOneWidget);
      expect(find.text('РАЗМЫТИЕ СТЕКЛА (px)'), findsOneWidget);
      expect(find.text('РАЗМЫТИЕ ФОНА (px)'), findsOneWidget);
      expect(find.text('ЗАТЕМНЕНИЕ ФОНА (%)'), findsOneWidget);
      expect(find.text('АВТО-ОБЛОЖКИ ИЗ СЕТИ (DEEZER/ITUNES)'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Tab 2: [ ПЛЕЕР ]
      await tester.tap(find.text('[ ПЛЕЕР ]'));
      await tester.pumpAndSettle();
      expect(find.text('Стандартный'), findsOneWidget);
      expect(find.text('Пластинка'), findsOneWidget);
      expect(find.text('Большой'), findsOneWidget);
      expect(find.text('Win95 Блоки'), findsOneWidget);
      expect(find.text('Волна'), findsOneWidget);
      expect(find.text('Неон-линия'), findsOneWidget);

      await tester.tap(find.text('Пластинка'));
      await tester.pumpAndSettle();
      expect(CyberWorkshopService.instance.playerStyle, PlayerVisualStyle.vinyl);

      await tester.tap(find.text('Волна'));
      await tester.pumpAndSettle();
      expect(CyberWorkshopService.instance.seekbarStyle, SeekbarStyle.waveform);
      expect(tester.takeException(), isNull);

      // Tab 3: [ МИНИ ]
      await tester.tap(find.text('[ МИНИ ]'));
      await tester.pumpAndSettle();
      expect(find.text('// LIVE ПРЕВЬЮ'), findsOneWidget);
      expect(find.text('Капсула'), findsOneWidget);
      expect(find.text('Минимализм'), findsOneWidget);
      expect(find.text('Колода'), findsOneWidget);

      await tester.tap(find.text('Капсула'));
      await tester.pumpAndSettle();
      expect(CyberWorkshopService.instance.miniPlayerStyle, MiniPlayerStyle.capsule);
      expect(tester.takeException(), isNull);

      // Tab 4: [ ЖЕСТЫ ]
      await tester.tap(find.text('[ ЖЕСТЫ ]'));
      await tester.pumpAndSettle();
      expect(find.text('// БИБЛИОТЕКА ТРЕКОВ'), findsOneWidget);
      expect(find.text('СВАЙП МИНИ-ПЛЕЕРА'), findsOneWidget);
      expect(find.text('СВАЙПЫ В ПЛЕЕРЕ'), findsOneWidget);

      await tester.tap(find.text('СВАЙП МИНИ-ПЛЕЕРА'));
      await tester.pumpAndSettle();
      expect(CyberWorkshopService.instance.miniPlayerSwipeSkip, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
