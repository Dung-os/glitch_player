import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/models/playlist_model.dart';
import 'package:glitch_player/models/song_model.dart';
import 'package:glitch_player/screens/search_screen.dart';
import 'package:glitch_player/services/app_settings.dart';
import 'package:glitch_player/services/audio_player_handler.dart';
import 'package:glitch_player/services/cyber_workshop_service.dart';
import 'package:glitch_player/services/db_helper.dart';
import 'package:glitch_player/services/online_music_service.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAudioPlayerHandler extends ChangeNotifier
    implements AudioPlayerHandler {
  _FakeAudioPlayerHandler({Song? song}) : _queue = song == null ? <Song>[] : <Song>[song];

  final StreamController<Duration> _positionController =
      StreamController<Duration>.broadcast();
  final StreamController<Duration?> _durationController =
      StreamController<Duration?>.broadcast();
  final StreamController<AudioEngineState> _stateController =
      StreamController<AudioEngineState>.broadcast();
  final StreamController<void> _timelineController =
      StreamController<void>.broadcast();

  List<Song> _queue;
  bool _playing = false;
  double _volume = 1.0;

  @override
  List<Song> get queue => List<Song>.unmodifiable(_queue);

  @override
  int get currentIndex => _queue.isEmpty ? -1 : 0;

  @override
  Song? get currentSong => _queue.isEmpty ? null : _queue.first;

  @override
  bool get isPlaying => _playing;

  @override
  bool get hasNext => _queue.length > 1;

  @override
  bool get hasPrevious => false;

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  Duration get position => Duration.zero;

  @override
  Duration get duration => const Duration(minutes: 3);

  @override
  bool get hasTrack => _queue.isNotEmpty;

  @override
  bool get canPlay => hasTrack;

  @override
  Future<void> addToQueueNext(Song song) async {
    _queue.add(song);
    notifyListeners();
  }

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
    _queue = List<Song>.of(newQueue);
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
  Future<void> seek(Duration position) async {}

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
  group('Song online stream model extensions', () {
    test('isOnlineStream, isPlayable, and sourceTag preserve Yandex stub invariant', () {
      const Song localTrack = Song(
        id: 42,
        title: 'Night Drive',
        artist: 'Kavinsky',
        album: 'OutRun',
        duration: Duration(minutes: 4, seconds: 18),
        path: '/storage/emulated/0/Music/nightcall.mp3',
      );
      expect(localTrack.isOnlineStream, isFalse);
      expect(localTrack.isPlayable, isTrue);
      expect(localTrack.sourceTag, 'LOCAL');

      const Song youtubeTrack = Song(
        id: -101,
        title: 'Sudno',
        artist: 'Molchat Doma',
        album: 'YouTube',
        duration: Duration(minutes: 2, seconds: 21),
        path: 'stream://youtube/HR5zpFs7YpY',
        coverUrl: 'https://img.youtube.com/vi/HR5zpFs7YpY/hqdefault.jpg',
        source: 'youtube',
        remoteId: 'HR5zpFs7YpY',
      );
      expect(youtubeTrack.isOnlineStream, isTrue);
      expect(youtubeTrack.isPlayable, isTrue);
      expect(youtubeTrack.sourceTag, 'YOUTUBE');

      const Song directHttpTrack = Song(
        id: -102,
        title: 'Live Signal',
        artist: 'Cyber',
        album: 'Net',
        duration: Duration(minutes: 3),
        path: 'https://cdn.example.com/live.mp3',
      );
      expect(directHttpTrack.isOnlineStream, isTrue);
      expect(directHttpTrack.isPlayable, isTrue);

      // Yandex imported stub without local file or remote stream ID MUST NOT be playable!
      const Song yandexStub = Song(
        id: 777,
        title: 'Перенесённый трек',
        artist: 'Кино',
        album: 'Яндекс',
        duration: Duration(minutes: 3, seconds: 50),
        path: '',
      );
      expect(yandexStub.isOnlineStream, isFalse);
      expect(yandexStub.isPlayable, isFalse);
      expect(yandexStub.sourceTag, 'YANDEX');

      const Song blankStub = Song(
        id: 778,
        title: 'Blank Path',
        artist: 'Unknown',
        album: 'Yandex',
        duration: Duration(minutes: 2),
        path: '   ',
      );
      expect(blankStub.isOnlineStream, isFalse);
      expect(blankStub.isPlayable, isFalse);
      expect(blankStub.sourceTag, 'YANDEX');
    });

    test('copyWith updates and preserves online metadata cleanly', () {
      const Song base = Song(
        id: -50,
        title: 'Orig',
        artist: 'Artist',
        album: 'Album',
        duration: Duration(minutes: 3),
        path: 'stream://deezer/999',
        coverUrl: 'https://cdn.example.com/cover.jpg',
        source: 'DEEZER',
        remoteId: '999|https://cdn.example.com/preview.mp3',
      );

      final Song resolved = base.copyWith(
        path: 'https://audio.example.com/full.m4a',
        isDownloading: true,
      );

      expect(resolved.id, base.id);
      expect(resolved.title, base.title);
      expect(resolved.path, 'https://audio.example.com/full.m4a');
      expect(resolved.isDownloading, isTrue);
      expect(resolved.coverUrl, base.coverUrl);
      expect(resolved.source, 'DEEZER');
      expect(resolved.remoteId, base.remoteId);

      final Song rebranded = resolved.withOnlineMeta(
        coverUrl: 'https://cdn.example.com/cover_xl.jpg',
        source: 'YOUTUBE',
        remoteId: 'abc123',
      );
      expect(rebranded.coverUrl, 'https://cdn.example.com/cover_xl.jpg');
      expect(rebranded.source, 'YOUTUBE');
      expect(rebranded.remoteId, 'abc123');
    });
  });

  group('OnlineMusicService', () {
    setUp(() {
      OnlineMusicService.clearStreamCache();
      OnlineMusicService.clock = DateTime.now;
    });

    tearDown(() {
      OnlineMusicService.clearStreamCache();
      OnlineMusicService.clock = DateTime.now;
    });

    test('Deezer JSON search parsing extracts HD cover, preview remoteId, and ranks exact matches first', () async {
      final MockClient mockClient = MockClient((http.Request request) async {
        expect(request.url.host, 'api.deezer.com');
        expect(request.url.path, '/search');
        expect(request.url.queryParameters['q'], 'Sudno');
        return http.Response(
          jsonEncode(<String, Object?>{
            'data': <Map<String, Object?>>[
              <String, Object?>{
                'id': 111,
                'title': 'Sudno (Slowed Remix)',
                'duration': 210,
                'preview': 'https://cdns-preview.dzcdn.net/remix.mp3',
                'artist': <String, Object?>{'name': 'DJ Cyber'},
                'album': <String, Object?>{
                  'title': 'Night Mix',
                  'cover_big': 'https://cdn.dzcdn.net/big_remix.jpg',
                },
              },
              <String, Object?>{
                'id': 222,
                'title': 'Sudno',
                'duration': 141,
                'preview': 'https://cdns-preview.dzcdn.net/sudno.mp3',
                'artist': <String, Object?>{'name': 'Molchat Doma'},
                'album': <String, Object?>{
                  'title': 'Etazhi',
                  'cover_xl': 'https://cdn.dzcdn.net/xl_sudno.jpg',
                  'cover_big': 'https://cdn.dzcdn.net/big_sudno.jpg',
                },
              },
              // Duplicate artist|title with lower cover quality -> should deduplicate.
              <String, Object?>{
                'id': 223,
                'title': 'Sudno (Official Audio)',
                'duration': 141,
                'preview': 'https://cdns-preview.dzcdn.net/sudno_dup.mp3',
                'artist': <String, Object?>{'name': 'Molchat Doma'},
                'album': <String, Object?>{
                  'title': 'Etazhi',
                  'cover_medium': 'https://cdn.dzcdn.net/med_sudno.jpg',
                },
              },
            ],
          }),
          200,
          headers: <String, String>{'content-type': 'application/json; charset=utf-8'},
        );
      });

      final List<Song> results = await OnlineMusicService.searchTracks(
        'Sudno',
        providers: const <OnlineProvider>{OnlineProvider.deezer},
        limitPerProvider: 5,
        client: mockClient,
      );

      expect(results.length, 2);
      final Song top = results.first;
      expect(top.id, isNegative);
      expect(top.title, 'Sudno');
      expect(top.artist, 'Molchat Doma');
      expect(top.album, 'Etazhi');
      expect(top.duration, const Duration(seconds: 141));
      expect(top.path, 'stream://deezer/222');
      expect(top.source, 'DEEZER');
      expect(top.remoteId, '222|https://cdns-preview.dzcdn.net/sudno.mp3');
      expect(top.coverUrl, 'https://cdn.dzcdn.net/xl_sudno.jpg');
      expect(top.isOnlineStream, isTrue);
      expect(top.isPlayable, isTrue);

      expect(results[1].title, 'Sudno (Slowed Remix)');
      expect(results[1].coverUrl, 'https://cdn.dzcdn.net/big_remix.jpg');
    });

    test('upscaleSoundcloudArtwork upgrades -large and -t200x200 to -t500x500', () {
      expect(
        OnlineMusicService.upscaleSoundcloudArtwork(
          'https://i1.sndcdn.com/artworks-000123-large.jpg',
        ),
        'https://i1.sndcdn.com/artworks-000123-t500x500.jpg',
      );
      expect(
        OnlineMusicService.upscaleSoundcloudArtwork(
          'https://i1.sndcdn.com/artworks-000123-t200x200.jpg',
        ),
        'https://i1.sndcdn.com/artworks-000123-t500x500.jpg',
      );
      expect(OnlineMusicService.upscaleSoundcloudArtwork('  '), isNull);
    });

    test('fetchHdCoverUrl returns Deezer cover_xl first and falls back to iTunes 600x600bb', () async {
      int itunesCalls = 0;
      final MockClient deezerHitClient = MockClient((http.Request req) async {
        if (req.url.host == 'api.deezer.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{
                  'id': 1,
                  'title': 'Nightcall',
                  'duration': 258,
                  'artist': <String, Object?>{'name': 'Kavinsky'},
                  'album': <String, Object?>{
                    'title': 'OutRun',
                    'cover_xl': 'https://cdn.dzcdn.net/nightcall_1000.jpg',
                  },
                },
              ],
            }),
            200,
          );
        }
        itunesCalls++;
        return http.Response('{}', 500);
      });

      final String? deezerCover = await OnlineMusicService.fetchHdCoverUrl(
        title: 'Nightcall',
        artist: 'Kavinsky',
        client: deezerHitClient,
      );
      expect(deezerCover, 'https://cdn.dzcdn.net/nightcall_1000.jpg');
      expect(itunesCalls, 0);

      // Now simulate Deezer returning empty -> iTunes fallback upgrades 100x100bb -> 600x600bb.
      final MockClient itunesFallbackClient = MockClient((http.Request req) async {
        if (req.url.host == 'api.deezer.com') {
          return http.Response(jsonEncode(<String, Object?>{'data': <Object>[]}), 200);
        }
        if (req.url.host == 'itunes.apple.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'resultCount': 1,
              'results': <Map<String, Object?>>[
                <String, Object?>{
                  'artworkUrl100':
                      'https://is1-ssl.mzstatic.com/image/thumb/Music/100x100bb.jpg',
                },
              ],
            }),
            200,
          );
        }
        return http.Response('', 404);
      });

      final String? itunesCover = await OnlineMusicService.fetchHdCoverUrl(
        title: 'Resonance',
        artist: 'HOME',
        client: itunesFallbackClient,
      );
      expect(
        itunesCover,
        'https://is1-ssl.mzstatic.com/image/thumb/Music/600x600bb.jpg',
      );
    });

    test('resolveStreamUrl caches URLs with 25-minute TTL and Deezer falls back to preview', () async {
      DateTime fakeNow = DateTime(2026, 12, 19, 12, 0, 0);
      OnlineMusicService.clock = () => fakeNow;

      // Direct HTTP URL returns immediately without cache lookup.
      const Song directSong = Song(
        id: -1,
        title: 'Direct',
        artist: 'Net',
        album: 'Web',
        duration: Duration(minutes: 2),
        path: 'https://stream.example.com/audio.mp3',
        source: 'DEEZER',
      );
      expect(
        await OnlineMusicService.resolveStreamUrl(directSong),
        'https://stream.example.com/audio.mp3',
      );

      // Deezer track with YouTube returning HTTP 500 -> falls back to preview URL and caches it.
      int httpCalls = 0;
      final MockClient failingYtClient = MockClient((http.Request req) async {
        httpCalls++;
        return http.Response('unavailable', 500);
      });

      const Song deezerSong = Song(
        id: -222,
        title: 'Sudno',
        artist: 'Molchat Doma',
        album: 'Etazhi',
        duration: Duration(seconds: 141),
        path: 'stream://deezer/222',
        source: 'DEEZER',
        remoteId: '222|https://cdns-preview.dzcdn.net/sudno.mp3',
      );

      final String? firstResolved = await OnlineMusicService.resolveStreamUrl(
        deezerSong,
        client: failingYtClient,
      );
      expect(firstResolved, 'https://cdns-preview.dzcdn.net/sudno.mp3');
      final int callsAfterFirst = httpCalls;
      expect(callsAfterFirst, greaterThan(0));

      // Within 25-minute TTL -> served strictly from memory cache (zero HTTP calls).
      fakeNow = fakeNow.add(const Duration(minutes: 20));
      final String? cachedResolved = await OnlineMusicService.resolveStreamUrl(
        deezerSong,
        client: failingYtClient,
      );
      expect(cachedResolved, 'https://cdns-preview.dzcdn.net/sudno.mp3');
      expect(httpCalls, callsAfterFirst);

      // Past 25-minute TTL -> cache expires and resolves again.
      fakeNow = fakeNow.add(const Duration(minutes: 10));
      final String? refreshedResolved = await OnlineMusicService.resolveStreamUrl(
        deezerSong,
        client: failingYtClient,
      );
      expect(refreshedResolved, 'https://cdns-preview.dzcdn.net/sudno.mp3');
      expect(httpCalls, greaterThan(callsAfterFirst));
    });

    test('searchTracks isolates failing providers so working providers still return results', () async {
      final MockClient partialFailureClient = MockClient((http.Request req) async {
        if (req.url.host == 'api.deezer.com') {
          return http.Response(
            jsonEncode(<String, Object?>{
              'data': <Map<String, Object?>>[
                <String, Object?>{
                  'id': 501,
                  'title': 'Neon Pulse',
                  'duration': 195,
                  'preview': 'https://cdn.dzcdn.net/neon.mp3',
                  'artist': <String, Object?>{'name': 'Cyber Horizon'},
                  'album': <String, Object?>{
                    'title': 'Night City',
                    'cover_xl': 'https://cdn.dzcdn.net/neon_xl.jpg',
                  },
                },
              ],
            }),
            200,
          );
        }
        // YouTube & SoundCloud fail hard with 500.
        return http.Response('Internal Server Error', 500);
      });

      final List<Song> songs = await OnlineMusicService.searchTracks(
        'Neon Pulse',
        providers: const <OnlineProvider>{
          OnlineProvider.youtube,
          OnlineProvider.soundcloud,
          OnlineProvider.deezer,
        },
        limitPerProvider: 5,
        client: partialFailureClient,
      );

      expect(songs.length, 1);
      expect(songs.first.title, 'Neon Pulse');
      expect(songs.first.sourceTag, 'DEEZER');
    });

    test('downloadTrack streams audio bytes, reports progress 0..1, and writes sidecar cover', () async {
      final Directory tempDir =
          Directory.systemTemp.createTempSync('glitch_online_dl_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final List<int> fakeAudio = List<int>.filled(4096, 0x55);
      final List<int> fakeCover = <int>[0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10];

      final MockClient downloadClient = MockClient.streaming(
        (http.BaseRequest req, http.ByteStream _) async {
          if (req.url.toString() == 'https://cdn.example.com/track.mp3') {
            return http.StreamedResponse(
              Stream<List<int>>.fromIterable(<List<int>>[
                fakeAudio.sublist(0, 2048),
                fakeAudio.sublist(2048),
              ]),
              200,
              contentLength: fakeAudio.length,
              headers: <String, String>{'content-type': 'audio/mpeg'},
            );
          }
          if (req.url.toString() == 'https://cdn.example.com/cover.jpg') {
            return http.StreamedResponse(
              Stream<List<int>>.value(fakeCover),
              200,
              contentLength: fakeCover.length,
              headers: <String, String>{'content-type': 'image/jpeg'},
            );
          }
          return http.StreamedResponse(
            const Stream<List<int>>.empty(),
            404,
          );
        },
      );

      const Song song = Song(
        id: -900,
        title: 'Cyber: Rain / Live?',
        artist: 'Synth*Wave',
        album: 'Net',
        duration: Duration(minutes: 3),
        path: 'https://cdn.example.com/track.mp3',
        coverUrl: 'https://cdn.example.com/cover.jpg',
        source: 'SOUNDCLOUD',
        remoteId: '900',
      );

      final List<double> progressValues = <double>[];
      final String? savedPath = await OnlineMusicService.downloadTrack(
        song,
        client: downloadClient,
        directoryOverride: tempDir.path,
        onProgress: progressValues.add,
      );

      expect(savedPath, isNotNull);
      expect(File(savedPath!).existsSync(), isTrue);
      expect(File(savedPath).readAsBytesSync().length, fakeAudio.length);
      expect(p.extension(savedPath), '.mp3');
      expect(File(p.setExtension(savedPath, '.jpg')).existsSync(), isTrue);
      expect(progressValues, isNotEmpty);
      expect(progressValues.first, 0.0);
      expect(progressValues.last, 1.0);
    });
  });

  group('SearchScreen multi-source widget tests at 360dp', () {
    const List<Song> localSongs = <Song>[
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
    ];

    const List<Song> mockedOnlineSongs = <Song>[
      Song(
        id: -1001,
        title: 'Cyber Drift Live',
        artist: 'Synth Runner',
        album: 'YouTube',
        duration: Duration(minutes: 3, seconds: 17),
        path: 'https://cdn.example.com/yt_audio.m4a',
        source: 'YOUTUBE',
        remoteId: 'yt1001',
      ),
      Song(
        id: -1002,
        title: 'Nightwave Dub',
        artist: 'SC Producer',
        album: 'SoundCloud',
        duration: Duration(minutes: 2, seconds: 36),
        path: 'https://cdn.example.com/sc_audio.mp3',
        source: 'SOUNDCLOUD',
        remoteId: '1002',
      ),
      Song(
        id: -1003,
        title: 'Neon Horizon',
        artist: 'Deezer Artist',
        album: 'LP',
        duration: Duration(minutes: 2, seconds: 45),
        path: 'https://cdn.example.com/dz_audio.mp3',
        source: 'DEEZER',
        remoteId: '1003',
      ),
    ];

    setUp(() async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await AppSettings.instance.setFontPreset(AppFontPreset.systemMono);
      await CyberWorkshopService.instance.resetToDefaults();
    });

    tearDown(() async {
      await CyberWorkshopService.instance.resetToDefaults();
    });

    void configure360dp(WidgetTester tester) {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets(
      'renders active source pill, filters locally, opens multi-source sheet & plays online tracks at 360dp without overflow',
      (WidgetTester tester) async {
        configure360dp(tester);
        final _FakeAudioPlayerHandler player =
            _FakeAudioPlayerHandler(song: localSongs.first);
        addTearDown(player.dispose);

        List<Song>? playedQueue;
        int? playedIndex;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark,
            home: SearchScreen(
              songs: localSongs,
              playlists: samplePlaylists,
              favoriteKeys: <String>{DbHelper.favoriteKey(localSongs.first)},
              player: player,
              onPlaySongs: (List<Song> queue, int index) {
                playedQueue = queue;
                playedIndex = index;
              },
              onOpenAlbum: (_) {},
              onOpenArtist: (_) {},
              onOpenPlaylist: (_) {},
              onToggleFavorite: (_) {},
              onlineSearchOverride: (String q, Set<OnlineProvider> providers) async {
                if (providers.isEmpty) return const <Song>[];
                return mockedOnlineSongs;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Default enabled sources: ЛОК · YT · SC · DZ.
        expect(find.text('ЛОК'), findsOneWidget);
        expect(find.text('YT'), findsOneWidget);
        expect(find.text('SC'), findsOneWidget);
        expect(find.text('DZ'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Open source switcher bottom sheet and verify all providers fit cleanly at 360dp.
        await tester.tap(find.text('ЛОК'));
        await tester.pumpAndSettle();
        expect(find.text('ЛОКАЛЬНЫЕ'), findsOneWidget);
        expect(find.text('YOUTUBE'), findsOneWidget);
        expect(find.text('SOUNDCLOUD'), findsOneWidget);
        expect(find.text('DEEZER'), findsOneWidget);
        expect(find.text('ОНЛАЙН JAMENDO'), findsOneWidget);
        expect(find.text('ЯНДЕКС ИМПОРТ'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Close sheet.
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();

        // Type query + submit to trigger immediate online + local results.
        await tester.enterText(find.byType(TextField), 'Неоновый');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        expect(find.text('// ЛУЧШИЙ РЕЗУЛЬТАТ'), findsOneWidget);
        expect(find.text('LOC 03:15'), findsOneWidget);
        expect(find.text('YT 03:17'), findsOneWidget);
        expect(find.text('SC 02:36'), findsOneWidget);
        expect(find.text('DZ 02:45'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Tap online track -> instant play!
        await tester.tap(find.text('Cyber Drift Live'));
        await tester.pumpAndSettle();
        expect(playedQueue, isNotNull);
        expect(playedIndex, 0);
        expect(playedQueue![0].sourceTag, 'YOUTUBE');

        // Open action menu on an online track and verify menu entries.
        await tester.tap(find.byTooltip('Действия').last);
        await tester.pumpAndSettle();
        expect(find.text('В очередь'), findsOneWidget);
        expect(find.text('В любимые'), findsOneWidget);
        expect(find.text('Скачать в офлайн'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
