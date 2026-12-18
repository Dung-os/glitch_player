import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/models/lyrics_document.dart';
import 'package:glitch_player/models/playlist_model.dart';
import 'package:glitch_player/models/song_model.dart';
import 'package:glitch_player/screens/lrc_editor_screen.dart';
import 'package:glitch_player/screens/search_screen.dart';
import 'package:glitch_player/services/app_settings.dart';
import 'package:glitch_player/services/audio_player_handler.dart';
import 'package:glitch_player/services/cyber_workshop_service.dart';
import 'package:glitch_player/services/db_helper.dart';
import 'package:glitch_player/services/local_lrc_service.dart';
import 'package:glitch_player/services/lyrics_service.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:glitch_player/widgets/cyber_workshop_sheet.dart';
import 'package:glitch_player/widgets/library_grid_view.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAudioPlayerHandler extends ChangeNotifier
    implements AudioPlayerHandler {
  _FakeAudioPlayerHandler({
    Song? song,
    Duration initialPosition = Duration.zero,
    Duration trackDuration = const Duration(minutes: 3),
  })  : _currentSong = song,
        _position = initialPosition,
        _duration = trackDuration;

  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<AudioEngineState> _stateController =
      StreamController<AudioEngineState>.broadcast();
  final StreamController<void> _timelineController =
      StreamController<void>.broadcast();

  Song? _currentSong;
  Duration _position;
  final Duration _duration;
  bool _playing = false;
  double _volume = 1.0;

  void setPositionForTest(Duration next) {
    _position = next;
    _positionController.add(next);
    _timelineController.add(null);
    notifyListeners();
  }

  @override
  List<Song> get queue =>
      _currentSong == null ? const <Song>[] : <Song>[_currentSong!];

  @override
  int get currentIndex => _currentSong == null ? -1 : 0;

  @override
  Song? get currentSong => _currentSong;

  @override
  bool get isPlaying => _playing;

  @override
  bool get hasNext => false;

  @override
  bool get hasPrevious => false;

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  Duration get position => _position;

  @override
  Duration get duration => _duration;

  @override
  bool get hasTrack => _currentSong != null;

  @override
  bool get canPlay => hasTrack;

  @override
  Future<void> addToQueueNext(Song song) async {}

  @override
  bool get isShuffleEnabled => false;

  @override
  AudioRepeatMode get repeatMode => AudioRepeatMode.off;

  @override
  bool get isRepeatEnabled => false;

  @override
  double get volume => _volume;

  @override
  bool get isAdvancing => _playing;

  @override
  Stream<void> get timelineChanges => _timelineController.stream;

  @override
  Stream<Duration> get positionStream => _positionController.stream;

  @override
  Stream<Duration?> get durationStream => _durationController.stream;

  @override
  Stream<AudioEngineState> get playerStateStream => _stateController.stream;

  @override
  void setQueue(List<Song> newQueue) {
    _currentSong = newQueue.isEmpty ? null : newQueue.first;
    notifyListeners();
  }

  @override
  Future<void> moveQueueItem(int oldIndex, int newIndex) async {}

  @override
  Future<void> removeQueueItem(int index) async {}

  @override
  Future<void> playAt(int index) async {
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    _playing = true;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    _playing = false;
    notifyListeners();
  }

  @override
  Future<void> togglePlay() async {
    _playing = !_playing;
    notifyListeners();
  }

  @override
  Future<void> next() async {}

  @override
  Future<void> previous() async {}

  @override
  Future<void> seek(Duration position) async {
    setPositionForTest(position < Duration.zero ? Duration.zero : position);
  }

  @override
  void toggleShuffleMode() {}

  @override
  void cycleRepeatMode() {}

  @override
  Future<void> setVolume(double volume) async {
    _volume = volume;
  }

  @override
  void refreshMediaSession() {}

  @override
  void notifyFavoriteChanged(Song song, bool isFavorite) {}

  @override
  void dispose() {
    _positionController.close();
    _durationController.close();
    _stateController.close();
    _timelineController.close();
    super.dispose();
  }
}

void main() {
  group('LyricsDocument extensions', () {
    test('formatTimestamp formats mm:ss.xx and clamps negative values', () {
      expect(LyricsDocument.formatTimestamp(Duration.zero), '[00:00.00]');
      expect(
        LyricsDocument.formatTimestamp(const Duration(milliseconds: -500)),
        '[00:00.00]',
      );
      expect(
        LyricsDocument.formatTimestamp(
          const Duration(minutes: 1, seconds: 14, milliseconds: 250),
        ),
        '[01:14.25]',
      );
      expect(
        LyricsDocument.formatTimestamp(
          const Duration(seconds: 59, milliseconds: 995),
        ),
        '[01:00.00]',
      );
    });

    test('fromTimedEntries sorts chronologically and ignores empty text', () {
      final LyricsDocument doc = LyricsDocument.fromTimedEntries(
        <({Duration start, String text})>[
          (start: const Duration(seconds: 12), text: 'Вторая строка'),
          (start: const Duration(seconds: 3), text: '   '),
          (start: const Duration(seconds: 2, milliseconds: 500), text: 'Первая строка'),
          (start: const Duration(seconds: 20), text: 'Финал'),
        ],
        trackDuration: const Duration(seconds: 30),
      );

      expect(doc.lines.length, 3);
      expect(doc.lines[0].text, 'Первая строка');
      expect(doc.lines[0].start, const Duration(seconds: 2, milliseconds: 500));
      expect(doc.lines[0].end, const Duration(seconds: 12));
      expect(doc.lines[1].text, 'Вторая строка');
      expect(doc.lines[1].end, const Duration(seconds: 20));
      expect(doc.lines[2].text, 'Финал');
      expect(doc.lines[2].end > doc.lines[2].start, isTrue);
    });

    test('toLrc -> parse round-trip preserves lines and timestamps', () {
      final LyricsDocument original = LyricsDocument.fromTimedEntries(
        <({Duration start, String text})>[
          (start: const Duration(seconds: 1, milliseconds: 250), text: 'Ночной сигнал'),
          (start: const Duration(seconds: 5, milliseconds: 800), text: 'Неоновый дождь'),
          (start: const Duration(minutes: 1, seconds: 2, milliseconds: 40), text: 'Конец эфира'),
        ],
        trackDuration: const Duration(minutes: 2),
      );

      final String lrc = original.toLrc(
        title: 'Киберночь',
        artist: 'Синт-Волна',
      );
      expect(lrc, contains('[ti:Киберночь]'));
      expect(lrc, contains('[ar:Синт-Волна]'));
      expect(lrc, contains('[00:01.25]Ночной сигнал'));
      expect(lrc, contains('[01:02.04]Конец эфира'));

      final LyricsDocument? reparsed = LyricsDocument.parse(
        lrc,
        trackDuration: const Duration(minutes: 2),
      );
      expect(reparsed, isNotNull);
      expect(reparsed!.lines.length, original.lines.length);
      for (int i = 0; i < original.lines.length; i++) {
        expect(reparsed.lines[i].text, original.lines[i].text);
        expect(reparsed.lines[i].start, original.lines[i].start);
      }
    });

    test('shifted(+200ms / -200ms) updates bounds and clamps at Duration.zero', () {
      final LyricsDocument base = LyricsDocument.fromTimedEntries(
        <({Duration start, String text})>[
          (start: const Duration(milliseconds: 100), text: 'Start'),
          (start: const Duration(seconds: 4), text: 'Middle'),
        ],
        trackDuration: const Duration(seconds: 10),
      );

      final LyricsDocument forward =
          base.shifted(const Duration(milliseconds: 200));
      expect(forward.lines[0].start, const Duration(milliseconds: 300));
      expect(forward.lines[1].start, const Duration(seconds: 4, milliseconds: 200));

      final LyricsDocument backward =
          base.shifted(const Duration(milliseconds: -200));
      expect(backward.lines[0].start, Duration.zero);
      expect(backward.lines[0].end > backward.lines[0].start, isTrue);
      expect(backward.lines[1].start, const Duration(seconds: 3, milliseconds: 800));

      final LyricsDocument extremeBack =
          base.shifted(const Duration(seconds: -30));
      for (final LyricsLine line in extremeBack.lines) {
        expect(line.start, Duration.zero);
        expect(line.end > line.start, isTrue);
      }
    });
  });

  group('LocalLrcService & LyricsService.resolveSyncedLyrics', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('glitch_lrc_test_');
      LocalLrcService.testDirectoryOverride = tempDir;
    });

    tearDown(() {
      LocalLrcService.testDirectoryOverride = null;
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('stableKeyFor produces deterministic filesystem-safe keys for Cyrillic', () {
      final String k1 = LocalLrcService.stableKeyFor('Кино / Виктор Цой', 'Группа крови: Live?');
      final String k2 = LocalLrcService.stableKeyFor('  кино / виктор цой ', 'группа крови: live?');
      expect(k1, k2);
      expect(RegExp(r'^[a-z0-9_]+$').hasMatch(k1), isTrue);
    });

    test('saveLrc, loadLrc, and deleteLrc round-trip cleanly in temp dir', () async {
      const String content = '[00:01.00]Строка один\n[00:04.50]Строка два';

      final String savedPath = await LocalLrcService.saveLrc(
        artist: 'Молчат Дома',
        title: 'Судно',
        lrcContent: content,
      );
      expect(File(savedPath).existsSync(), isTrue);

      final String? loaded = await LocalLrcService.loadLrc(
        artist: 'Молчат Дома',
        title: 'Судно',
      );
      expect(loaded, content);

      final bool deleted = await LocalLrcService.deleteLrc(
        artist: 'Молчат Дома',
        title: 'Судно',
      );
      expect(deleted, isTrue);

      final String? afterDelete = await LocalLrcService.loadLrc(
        artist: 'Молчат Дома',
        title: 'Судно',
      );
      expect(afterDelete, isNull);
    });

    test('loadLrc falls back to sidecar .lrc next to audioFilePath', () async {
      final String audioPath = p.join(tempDir.path, 'night_drive.mp3');
      final String sidecarPath = p.join(tempDir.path, 'night_drive.lrc');
      await File(sidecarPath).writeAsString('[00:02.00]Sidecar line');

      final String? loaded = await LocalLrcService.loadLrc(
        artist: 'Unknown',
        title: 'Night Drive',
        audioFilePath: audioPath,
      );
      expect(loaded, '[00:02.00]Sidecar line');
    });

    test('LyricsService.resolveSyncedLyrics prioritizes local .lrc over HTTP', () async {
      await LocalLrcService.saveLrc(
        artist: 'Ghost Signal',
        title: 'Offline Track',
        lrcContent: '[00:00.50]Локальный текст',
      );

      bool httpCalled = false;
      final MockClient client = MockClient((http.Request _) async {
        httpCalled = true;
        return http.Response(
          jsonEncode(<String, Object?>{'syncedLyrics': '[00:01.00]Remote'}),
          200,
        );
      });

      final String? localFirst = await LyricsService.resolveSyncedLyrics(
        trackName: 'Offline Track',
        artistName: 'Ghost Signal',
        client: client,
      );
      expect(localFirst, '[00:00.50]Локальный текст');
      expect(httpCalled, isFalse);

      final String? remoteFallback = await LyricsService.resolveSyncedLyrics(
        trackName: 'Only Remote',
        artistName: 'Ghost Signal',
        client: client,
      );
      expect(remoteFallback, '[00:01.00]Remote');
      expect(httpCalled, isTrue);
    });
  });

  group('CyberWorkshopService', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await CyberWorkshopService.instance.resetToDefaults();
    });

    test('exportPresetJson / importPresetJson round-trip restores all fields', () async {
      final CyberWorkshopService svc = CyberWorkshopService.instance;
      await svc.setAdaptiveCoverAccent(true);
      await svc.setCustomBackdropPath('/wallpapers/night_city.png');
      await svc.setBackdropBlur(BackgroundBlurLevel.heavy);
      await svc.setMiniPlayerStyle(MiniPlayerStyle.compact);
      await svc.setSwipeGesturesEnabled(false);
      await svc.setCollapsibleBottomBar(false);

      final String exported = svc.exportPresetJson();
      await svc.resetToDefaults();

      expect(svc.adaptiveCoverAccent, isFalse);
      expect(svc.customBackdropPath, isNull);
      expect(svc.backdropBlur, BackgroundBlurLevel.medium);
      expect(svc.miniPlayerStyle, MiniPlayerStyle.full);
      expect(svc.swipeGesturesEnabled, isTrue);
      expect(svc.collapsibleBottomBar, isTrue);

      final bool ok = await svc.importPresetJson(exported);
      expect(ok, isTrue);
      expect(svc.adaptiveCoverAccent, isTrue);
      expect(svc.customBackdropPath, '/wallpapers/night_city.png');
      expect(svc.backdropBlur, BackgroundBlurLevel.heavy);
      expect(svc.miniPlayerStyle, MiniPlayerStyle.compact);
      expect(svc.swipeGesturesEnabled, isFalse);
      expect(svc.collapsibleBottomBar, isFalse);
    });

    test('importPresetJson rejects invalid JSON and preserves existing state', () async {
      final CyberWorkshopService svc = CyberWorkshopService.instance;
      await svc.setMiniPlayerStyle(MiniPlayerStyle.compact);

      expect(await svc.importPresetJson(''), isFalse);
      expect(await svc.importPresetJson('{broken json'), isFalse);
      expect(await svc.importPresetJson('[]'), isFalse);
      expect(await svc.importPresetJson('{}'), isFalse);
      expect(
        await svc.importPresetJson('{"backdropBlur":"ultra_invalid"}'),
        isFalse,
      );
      expect(
        await svc.importPresetJson('{"adaptiveCoverAccent":"yes"}'),
        isFalse,
      );

      // State must remain unchanged after rejected imports.
      expect(svc.miniPlayerStyle, MiniPlayerStyle.compact);
      expect(svc.adaptiveCoverAccent, isFalse);
    });

    test('extractAccentFromPixels finds dominant vibrant hue and ignores muddy pixels', () {
      // 8x8 synthetic RGBA buffer: mostly dark background + vibrant neon cyan block.
      const int width = 8;
      const int height = 8;
      final Uint8List rgba = Uint8List(width * height * 4);
      for (int i = 0; i < width * height; i++) {
        final int o = i * 4;
        if (i < 48) {
          // Near-black background (should be ignored).
          rgba[o] = 10;
          rgba[o + 1] = 12;
          rgba[o + 2] = 15;
          rgba[o + 3] = 255;
        } else {
          // Vivid cyan pixels.
          rgba[o] = 0;
          rgba[o + 1] = 230;
          rgba[o + 2] = 220;
          rgba[o + 3] = 255;
        }
      }

      final Color? accent = CyberWorkshopService.extractAccentFromPixels(
        rgba,
        width,
        height,
      );
      expect(accent, isNotNull);
      final HSLColor hsl = HSLColor.fromColor(accent!);
      expect(hsl.hue, inInclusiveRange(150.0, 200.0));
      expect(hsl.saturation, greaterThan(0.45));

      // Pure near-black / greyscale buffer returns null.
      final Uint8List muddy = Uint8List(16 * 4);
      for (int i = 0; i < 16; i++) {
        final int o = i * 4;
        muddy[o] = 20;
        muddy[o + 1] = 20;
        muddy[o + 2] = 20;
        muddy[o + 3] = 255;
      }
      expect(CyberWorkshopService.extractAccentFromPixels(muddy, 4, 4), isNull);
    });
  });

  group('Widget smoke tests at 360dp width', () {
    const List<Song> sampleSongs = <Song>[
      Song(
        id: 1,
        title: 'Неоновый Импульс',
        artist: 'Кибер Горизонт',
        album: 'Ночной Город',
        duration: Duration(minutes: 3, seconds: 15),
        path: '/storage/emulated/0/Music/impulse.mp3',
      ),
      Song(
        id: 2,
        title: 'Дождь Над Сетью',
        artist: 'Синт-Реактор',
        album: 'Офлайн Эфир',
        duration: Duration(minutes: 4, seconds: 2),
        path: '/storage/emulated/0/downloads/rain.mp3',
      ),
    ];

    const List<Playlist> samplePlaylists = <Playlist>[
      Playlist(id: 10, name: 'Ночной Драйв', trackCount: 12),
      Playlist(id: 11, name: 'Архив 2077', trackCount: 5),
    ];

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AppSettings.instance.setFontPreset(AppFontPreset.systemMono);
      await CyberWorkshopService.instance.resetToDefaults();
    });

    tearDown(() async {
      await AppSettings.instance.resetToDefaults();
    });

    void configure360dp(WidgetTester tester) {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('LibraryGridView renders 2-column grid & sort sheet without overflow', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);
      LibrarySortMode? pickedSort;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: LibraryGridView(
              songs: sampleSongs,
              playlists: samplePlaylists,
              favoriteSongs: <Song>[sampleSongs.first],
              downloadDirectory: '/storage/emulated/0/downloads',
              onSortChanged: (LibrarySortMode m) => pickedSort = m,
              onOpenFavorites: () {},
              onOpenDownloaded: (_) {},
              onOpenPlaylist: (_) {},
              onPlayPlaylist: (_) {},
              onOpenAlbum: (_) {},
              onOpenArtist: (_) {},
              onOpenSearch: () {},
              onCreatePlaylist: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ЛЮБИМЫЕ'), findsOneWidget);
      expect(find.text('СКАЧАННЫЕ'), findsOneWidget);
      expect(find.text('Ночной Драйв'), findsOneWidget);
      expect(find.text('Архив 2077'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Open sort bottom sheet and choose "По названию".
      await tester.tap(find.text('СВОЙ ПОРЯДОК'));
      await tester.pumpAndSettle();
      expect(find.text('Недавно добавленные'), findsOneWidget);
      expect(find.text('По названию'), findsOneWidget);
      expect(find.text('Недавно игравшие'), findsOneWidget);

      await tester.tap(find.text('По названию'));
      await tester.pumpAndSettle();
      expect(pickedSort, LibrarySortMode.byTitle);

      // Switch tabs cleanly.
      await tester.tap(find.text('АЛЬБОМЫ'));
      await tester.pumpAndSettle();
      expect(find.text('Ночной Город'), findsOneWidget);

      await tester.tap(find.text('ИСПОЛНИТЕЛИ'));
      await tester.pumpAndSettle();
      expect(find.text('Кибер Горизонт'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SearchScreen filters locally and opens source switcher without overflow', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);
      final _FakeAudioPlayerHandler player =
          _FakeAudioPlayerHandler(song: sampleSongs.first);
      addTearDown(player.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: SearchScreen(
            songs: sampleSongs,
            playlists: samplePlaylists,
            favoriteKeys: <String>{DbHelper.favoriteKey(sampleSongs.first)},
            player: player,
            onPlaySongs: (_, __) {},
            onOpenAlbum: (_) {},
            onOpenArtist: (_) {},
            onOpenPlaylist: (_) {},
            onToggleFavorite: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Type a query and confirm ranked best result & local matches.
      await tester.enterText(find.byType(TextField), 'Неоновый');
      await tester.pumpAndSettle();

      expect(find.text('// ЛУЧШИЙ РЕЗУЛЬТАТ'), findsOneWidget);
      expect(find.text('Неоновый Импульс'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Open source switcher bottom sheet and verify all 3 sources.
      await tester.tap(find.text('ЛОК'));
      await tester.pumpAndSettle();
      expect(find.text('ЛОКАЛЬНЫЕ'), findsOneWidget);
      expect(find.text('ОНЛАЙН JAMENDO'), findsOneWidget);
      expect(find.text('ЯНДЕКС ИМПОРТ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('CyberWorkshopSheet renders all controls at 360dp without overflow', (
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

    testWidgets('LrcEditorScreen stamps lines & switches modes cleanly at 360dp', (
      WidgetTester tester,
    ) async {
      configure360dp(tester);
      final _FakeAudioPlayerHandler player = _FakeAudioPlayerHandler(
        song: sampleSongs.first,
        initialPosition: const Duration(seconds: 7, milliseconds: 500),
      );
      addTearDown(player.dispose);

      final LyricsDocument initialDoc = LyricsDocument.fromTimedEntries(
        <({Duration start, String text})>[
          (start: const Duration(seconds: 2), text: 'Первая строка'),
          (start: const Duration(seconds: 6), text: 'Вторая строка'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: LrcEditorScreen(
            song: sampleSongs.first,
            player: player,
            initialDocument: initialDoc,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('// LRC SYNC STUDIO'), findsOneWidget);
      expect(find.text('[ ТАП В ТАКТ // STAMP ]'), findsOneWidget);
      expect(find.text('[00:02.00]'), findsOneWidget);

      // Tap STAMP button -> stamps active line 0 to 00:07.50.
      await tester.tap(find.text('[ ТАП В ТАКТ // STAMP ]'));
      await tester.pumpAndSettle();
      expect(find.text('[00:07.50]'), findsOneWidget);

      // Switch to text mode and back.
      await tester.tap(find.text('[ ТЕКСТ ]'));
      await tester.pumpAndSettle();
      expect(find.text('[ УБРАТЬ МЕТКИ ]'), findsOneWidget);

      await tester.tap(find.text('[ РАЗМЕТКА TAP ]'));
      await tester.pumpAndSettle();
      expect(find.text('[00:07.50]'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
