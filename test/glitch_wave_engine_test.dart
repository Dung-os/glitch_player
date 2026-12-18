import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/models/smart_mix.dart';
import 'package:glitch_player/models/song_model.dart';
import 'package:glitch_player/services/app_settings.dart';
import 'package:glitch_player/services/db_helper.dart';
import 'package:glitch_player/services/glitch_wave_engine.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:glitch_player/widgets/glitch_wave_section.dart';
import 'package:glitch_player/widgets/listener_level_card.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Song _song(
  int id, {
  String? title,
  String artist = 'PERTURBATOR',
  String album = 'DANGEROUS DAYS',
  Duration duration = const Duration(minutes: 3, seconds: 30),
  String? path,
}) {
  return Song(
    id: id,
    title: title ?? 'TRACK_$id',
    artist: artist,
    album: album,
    duration: duration,
    path: path ?? '/music/track_$id.mp3',
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppSettings.instance.setFontPreset(AppFontPreset.systemMono);
  });

  group('GlitchWaveEngine exclusions & invariants', () {
    test('strictly excludes disliked tracks and empty-path STREAM/YANDEX stubs across ALL mixes', () {
      final Song playable1 = _song(1, artist: 'PERTURBATOR', album: 'A1');
      final Song playable2 = _song(2, artist: 'CARPENTER BRUT', album: 'A2');
      final Song playable3 = _song(3, artist: 'KAVINSKY', album: 'A3');
      final Song streamStub = _song(
        4,
        title: 'YANDEX STREAM STUB',
        artist: 'PERTURBATOR',
        album: 'YANDEX MUSIC',
        path: '',
      );
      final Song whitespaceStub = _song(
        5,
        title: 'WHITESPACE STUB',
        artist: 'PERTURBATOR',
        path: '   ',
      );
      final Song dislikedSong = _song(
        6,
        title: 'DISLIKED BANGER',
        artist: 'PERTURBATOR',
        album: 'A1',
      );

      final List<Song> library = <Song>[
        playable1,
        playable2,
        playable3,
        streamStub,
        whitespaceStub,
        dislikedSong,
      ];

      final Set<String> dislikedKeys = <String>{
        DbHelper.favoriteKey(dislikedSong),
      };
      // Give the disliked track and stream stub huge boosts to prove exclusion
      // happens before scoring.
      final Set<String> favoriteKeys = <String>{
        DbHelper.favoriteKey(dislikedSong),
        DbHelper.favoriteKey(streamStub),
      };
      final DateTime now = DateTime(2026, 6, 15, 22, 0);
      final Map<String, TrackPlaySignal> signals = <String, TrackPlaySignal>{
        TrackPlaySignal.songIdKey(dislikedSong.id): TrackPlaySignal(
          songId: dislikedSong.id,
          title: dislikedSong.title,
          artist: dislikedSong.artist,
          playCount: 50,
          completedCount: 50,
          skipCount: 0,
          nightPlayCount: 50,
          totalListenedMs: 999999,
          lastPlayedAt: now.subtract(const Duration(days: 40)),
        ),
        TrackPlaySignal.songIdKey(streamStub.id): TrackPlaySignal(
          songId: streamStub.id,
          title: streamStub.title,
          artist: streamStub.artist,
          playCount: 50,
          completedCount: 50,
          skipCount: 0,
          nightPlayCount: 50,
          totalListenedMs: 999999,
          lastPlayedAt: now.subtract(const Duration(days: 40)),
        ),
      };

      final SmartMix wave = GlitchWaveEngine.buildGlitchWave(
        library: library,
        favoriteKeys: favoriteKeys,
        dislikedKeys: dislikedKeys,
        signals: signals,
        seed: 42,
        now: now,
      );
      final List<SmartMix> allMixes = GlitchWaveEngine.buildAllMixes(
        library: library,
        favoriteKeys: favoriteKeys,
        dislikedKeys: dislikedKeys,
        signals: signals,
        seedTrack: playable1,
        seed: 42,
        now: now,
      );
      final SimilarArtistsBundle similar = GlitchWaveEngine.buildSimilarBundle(
        library: library,
        favoriteKeys: favoriteKeys,
        dislikedKeys: dislikedKeys,
        signals: signals,
        seed: 42,
        now: now,
      );

      final List<SmartMix> mixesToVerify = <SmartMix>[wave, ...allMixes];
      expect(mixesToVerify.length, 5);

      for (final SmartMix mix in mixesToVerify) {
        expect(mix.tracks, isNotEmpty, reason: '${mix.id} should contain tracks');
        for (final Song s in mix.tracks) {
          expect(s.path.trim(), isNotEmpty, reason: '${mix.id} leaked empty path');
          expect(
            dislikedKeys.contains(DbHelper.favoriteKey(s)),
            isFalse,
            reason: '${mix.id} leaked disliked song',
          );
        }
      }

      for (final Song s in similar.tracks) {
        expect(s.path.trim(), isNotEmpty);
        expect(dislikedKeys.contains(DbHelper.favoriteKey(s)), isFalse);
      }

      final List<Song> resolvedRecent = GlitchWaveEngine.resolveRecentTracks(
        recentPlays: <RecentPlayEntry>[
          RecentPlayEntry(
            songId: dislikedSong.id,
            title: dislikedSong.title,
            artist: dislikedSong.artist,
            playedAt: now,
          ),
          RecentPlayEntry(
            songId: streamStub.id,
            title: streamStub.title,
            artist: streamStub.artist,
            playedAt: now,
          ),
          RecentPlayEntry(
            songId: playable2.id,
            title: playable2.title,
            artist: playable2.artist,
            playedAt: now,
          ),
        ],
        library: library,
        dislikedKeys: dislikedKeys,
      );
      expect(resolvedRecent.map((Song s) => s.id), <int>[2]);
    });
  });

  group('GlitchWaveEngine scoring & mix logic', () {
    test('completed plays and favorites outrank heavily skipped tracks', () {
      final Song favTrack = _song(1, artist: 'ALPHA');
      final Song completedTrack = _song(2, artist: 'BETA');
      final Song neutralTrack = _song(3, artist: 'GAMMA');
      final Song skippedTrack = _song(4, artist: 'DELTA');

      final DateTime now = DateTime(2026, 6, 15, 14, 0);
      final Map<String, TrackPlaySignal> signals = <String, TrackPlaySignal>{
        TrackPlaySignal.normalizedTrackKey(completedTrack.title, completedTrack.artist):
            TrackPlaySignal(
          songId: completedTrack.id,
          title: completedTrack.title,
          artist: completedTrack.artist,
          playCount: 4,
          completedCount: 4,
          skipCount: 0,
          nightPlayCount: 0,
          totalListenedMs: 840000,
          lastPlayedAt: now.subtract(const Duration(days: 2)),
        ),
        TrackPlaySignal.normalizedTrackKey(skippedTrack.title, skippedTrack.artist):
            TrackPlaySignal(
          songId: skippedTrack.id,
          title: skippedTrack.title,
          artist: skippedTrack.artist,
          playCount: 5,
          completedCount: 0,
          skipCount: 5,
          nightPlayCount: 0,
          totalListenedMs: 45000,
          lastPlayedAt: now.subtract(const Duration(days: 2)),
        ),
      };

      final SmartMix wave = GlitchWaveEngine.buildGlitchWave(
        library: <Song>[skippedTrack, neutralTrack, completedTrack, favTrack],
        favoriteKeys: <String>{DbHelper.favoriteKey(favTrack)},
        signals: signals,
        seed: 7,
        now: now,
      );

      final List<int> ids = wave.tracks.map((Song s) => s.id).toList();
      expect(ids.indexOf(completedTrack.id), lessThan(ids.indexOf(neutralTrack.id)));
      expect(ids.indexOf(favTrack.id), lessThan(ids.indexOf(neutralTrack.id)));
      expect(ids.last, skippedTrack.id);
    });

    test('НОЧНОЙ ВАЙБ prioritizes 21:00–05:00 night plays and falls back to >=3m tracks', () {
      final Song nightTrack = _song(
        1,
        artist: 'NIGHT_ARTIST',
        duration: const Duration(minutes: 2, seconds: 40),
      );
      final Song dayTrack = _song(
        2,
        artist: 'DAY_ARTIST',
        duration: const Duration(minutes: 4, seconds: 30),
      );
      final Song shortTrack = _song(
        3,
        artist: 'SHORT_ARTIST',
        duration: const Duration(minutes: 1, seconds: 30),
      );
      final Song atmosphericTrack = _song(
        4,
        artist: 'AMBIENT_ARTIST',
        duration: const Duration(minutes: 5, seconds: 10),
      );

      final DateTime now = DateTime(2026, 6, 15, 23, 0);
      final Map<String, TrackPlaySignal> signals = <String, TrackPlaySignal>{
        '1': TrackPlaySignal(
          songId: 1,
          title: nightTrack.title,
          artist: nightTrack.artist,
          playCount: 3,
          completedCount: 2,
          skipCount: 0,
          nightPlayCount: 3,
          totalListenedMs: 450000,
          lastPlayedAt: now.subtract(const Duration(days: 1)),
        ),
        '2': TrackPlaySignal(
          songId: 2,
          title: dayTrack.title,
          artist: dayTrack.artist,
          playCount: 3,
          completedCount: 2,
          skipCount: 0,
          nightPlayCount: 0,
          totalListenedMs: 540000,
          lastPlayedAt: now.subtract(const Duration(days: 1)),
        ),
      };

      final SmartMix nightMix = GlitchWaveEngine.buildNightVibeMix(
        library: <Song>[shortTrack, dayTrack, atmosphericTrack, nightTrack],
        signals: signals,
        seed: 11,
        now: now,
      );

      expect(nightMix.title, 'НОЧНОЙ ВАЙБ');
      expect(nightMix.tracks.first.id, nightTrack.id);

      // Sparse history fallback: no signals at all -> >=3 min tracks outrank <2 min.
      final SmartMix fallbackMix = GlitchWaveEngine.buildNightVibeMix(
        library: <Song>[shortTrack, atmosphericTrack],
        seed: 11,
        now: now,
      );
      expect(fallbackMix.tracks.first.id, atmosphericTrack.id);
    });

    test('ЗАБЫТЫЕ ХИТЫ prioritizes >=14-day unplayed high-score tracks with graceful fallback', () {
      final DateTime now = DateTime(2026, 6, 15, 12, 0);
      final Song forgottenFav = _song(1, artist: 'ARCHIVE_A');
      final Song forgottenCompleted = _song(2, artist: 'ARCHIVE_B');
      final Song playedYesterday = _song(3, artist: 'RECENT_C');
      final Song unplayedTrack = _song(4, artist: 'FRESH_D');

      final Map<String, TrackPlaySignal> signals = <String, TrackPlaySignal>{
        '1': TrackPlaySignal(
          songId: 1,
          title: forgottenFav.title,
          artist: forgottenFav.artist,
          playCount: 6,
          completedCount: 5,
          skipCount: 0,
          nightPlayCount: 1,
          totalListenedMs: 1200000,
          lastPlayedAt: now.subtract(const Duration(days: 30)),
        ),
        '2': TrackPlaySignal(
          songId: 2,
          title: forgottenCompleted.title,
          artist: forgottenCompleted.artist,
          playCount: 4,
          completedCount: 4,
          skipCount: 0,
          nightPlayCount: 0,
          totalListenedMs: 800000,
          lastPlayedAt: now.subtract(const Duration(days: 18)),
        ),
        '3': TrackPlaySignal(
          songId: 3,
          title: playedYesterday.title,
          artist: playedYesterday.artist,
          playCount: 20,
          completedCount: 20,
          skipCount: 0,
          nightPlayCount: 5,
          totalListenedMs: 4000000,
          lastPlayedAt: now.subtract(const Duration(days: 1)),
        ),
      };

      final SmartMix mix = GlitchWaveEngine.buildForgottenHitsMix(
        library: <Song>[playedYesterday, unplayedTrack, forgottenCompleted, forgottenFav],
        favoriteKeys: <String>{DbHelper.favoriteKey(forgottenFav)},
        signals: signals,
        seed: 19,
        now: now,
      );

      expect(mix.title, 'ЗАБЫТЫЕ ХИТЫ');
      expect(mix.tracks[0].id, forgottenFav.id);
      expect(mix.tracks[1].id, forgottenCompleted.id);

      // Graceful fallback when NO track is >= 14 days old.
      final Song olderRecent = _song(10, artist: 'OLDER');
      final Song todayTrack = _song(11, artist: 'TODAY');
      final SmartMix fallback = GlitchWaveEngine.buildForgottenHitsMix(
        library: <Song>[todayTrack, olderRecent],
        signals: <String, TrackPlaySignal>{
          '10': TrackPlaySignal(
            songId: 10,
            title: olderRecent.title,
            artist: olderRecent.artist,
            playCount: 2,
            completedCount: 2,
            skipCount: 0,
            nightPlayCount: 0,
            totalListenedMs: 360000,
            lastPlayedAt: now.subtract(const Duration(days: 10)),
          ),
          '11': TrackPlaySignal(
            songId: 11,
            title: todayTrack.title,
            artist: todayTrack.artist,
            playCount: 2,
            completedCount: 2,
            skipCount: 0,
            nightPlayCount: 0,
            totalListenedMs: 360000,
            lastPlayedAt: now.subtract(const Duration(hours: 2)),
          ),
        },
        seed: 19,
        now: now,
      );
      expect(fallback.tracks.first.id, olderRecent.id);
    });

    test('ВКУС ПО ТРЕКУ ranks same artist > same album > closest duration highest', () {
      final Song seed = _song(
        1,
        title: 'SEED TRACK',
        artist: 'PERTURBATOR',
        album: 'NEW MODEL',
        duration: const Duration(minutes: 3, seconds: 30),
      );
      final Song sameArtist = _song(
        2,
        title: 'SAME ARTIST',
        artist: 'PERTURBATOR',
        album: 'OTHER ALBUM',
        duration: const Duration(minutes: 5, seconds: 0),
      );
      final Song sameAlbum = _song(
        3,
        title: 'SAME ALBUM',
        artist: 'GUEST ARTIST',
        album: 'NEW MODEL',
        duration: const Duration(minutes: 5, seconds: 30),
      );
      final Song closeDuration = _song(
        4,
        title: 'CLOSE DURATION',
        artist: 'DIFFERENT A',
        album: 'DIFFERENT ALBUM A',
        duration: const Duration(minutes: 3, seconds: 32),
      );
      final Song farTrack = _song(
        5,
        title: 'FAR TRACK',
        artist: 'DIFFERENT B',
        album: 'DIFFERENT ALBUM B',
        duration: const Duration(minutes: 9, seconds: 0),
      );

      final SmartMix radio = GlitchWaveEngine.buildTrackRadio(
        seed,
        library: <Song>[farTrack, closeDuration, sameAlbum, sameArtist, seed],
        seed: 33,
      );

      expect(radio.title, 'ВКУС ПО ТРЕКУ');
      expect(
        radio.tracks.map((Song s) => s.id).toList(),
        <int>[sameArtist.id, sameAlbum.id, closeDuration.id, farTrack.id],
      );
    });

    test('artist anti-clustering prevents 3 consecutive songs by same artist when alternatives exist', () {
      final List<Song> library = <Song>[
        for (int i = 1; i <= 6; i++) _song(i, artist: 'DOMINANT_ARTIST'),
        _song(10, artist: 'ALT_ONE'),
        _song(11, artist: 'ALT_TWO'),
        _song(12, artist: 'ALT_THREE'),
      ];

      // Make all 6 DOMINANT_ARTIST songs favorites so raw score puts all 6 first.
      final Set<String> favs = library
          .where((Song s) => s.artist == 'DOMINANT_ARTIST')
          .map(DbHelper.favoriteKey)
          .toSet();

      final SmartMix wave = GlitchWaveEngine.buildGlitchWave(
        library: library,
        favoriteKeys: favs,
        seed: 99,
      );

      expect(wave.tracks.length, library.length);
      for (int i = 2; i < wave.tracks.length; i++) {
        final String a = wave.tracks[i - 2].artist;
        final String b = wave.tracks[i - 1].artist;
        final String c = wave.tracks[i].artist;
        expect(
          a == b && b == c,
          isFalse,
          reason: 'Found 3 consecutive songs by $a at index $i: ${wave.tracks.map((s) => s.artist).toList()}',
        );
      }
    });
  });

  group('ListenerLevelStats progression math', () {
    test('computes monotonic levels, cyber-rank titles, and bounded progress', () {
      final ListenerLevelStats lvl1 = ListenerLevelStats.fromCounts(
        totalPlays: 0,
        completedPlays: 0,
        totalListenedMs: 0,
      );
      expect(lvl1.level, 1);
      expect(lvl1.rankTitle, 'SIGNAL_INIT');
      expect(lvl1.currentXp, 0);
      expect(lvl1.nextLevelXp, 100);
      expect(lvl1.progress, 0.0);

      // 4 completed 3-min tracks => 4*10 + 4*15 + 12*2 = 124 XP => LVL 2 (24 / 150)
      final ListenerLevelStats lvl2 = ListenerLevelStats.fromCounts(
        totalPlays: 4,
        completedPlays: 4,
        totalListenedMs: const Duration(minutes: 12).inMilliseconds,
      );
      expect(lvl2.level, 2);
      expect(lvl2.rankTitle, 'STREET_DECKER');
      expect(lvl2.currentXp, 24);
      expect(lvl2.nextLevelXp, 150);
      expect(lvl2.progress, closeTo(24 / 150, 1e-6));

      // 10 completed 3-min tracks => 100 + 150 + 60 = 310 XP => LVL 3 (60 / 200)
      final ListenerLevelStats lvl3 = ListenerLevelStats.fromCounts(
        totalPlays: 10,
        completedPlays: 10,
        totalListenedMs: const Duration(minutes: 30).inMilliseconds,
      );
      expect(lvl3.level, 3);
      expect(lvl3.rankTitle, 'DATA_RUNNER');

      // 25 completed 3-min tracks => 250 + 375 + 150 = 775 XP => LVL 5
      final ListenerLevelStats lvl5 = ListenerLevelStats.fromCounts(
        totalPlays: 25,
        completedPlays: 25,
        totalListenedMs: const Duration(minutes: 75).inMilliseconds,
      );
      expect(lvl5.level, 5);
      expect(lvl5.rankTitle, 'NEON_PHANTOM');

      // 60 completed 3-min tracks => 600 + 900 + 360 = 1860 XP => LVL 8
      final ListenerLevelStats lvl8 = ListenerLevelStats.fromCounts(
        totalPlays: 60,
        completedPlays: 60,
        totalListenedMs: const Duration(minutes: 180).inMilliseconds,
      );
      expect(lvl8.level, 8);
      expect(lvl8.rankTitle, 'BLACKWALL_GHOST');

      // 140 completed 3-min tracks => 1400 + 2100 + 840 = 4340 XP => LVL 12+
      final ListenerLevelStats lvl12 = ListenerLevelStats.fromCounts(
        totalPlays: 140,
        completedPlays: 140,
        totalListenedMs: const Duration(minutes: 420).inMilliseconds,
      );
      expect(lvl12.level, greaterThanOrEqualTo(12));
      expect(lvl12.rankTitle, 'NIGHT_CITY_LEGEND');
      expect(lvl12.progress, inInclusiveRange(0.0, 1.0));

      // Negative values safely clamped to level 1.
      final ListenerLevelStats negative = ListenerLevelStats.fromCounts(
        totalPlays: -5,
        completedPlays: -2,
        totalListenedMs: -1000,
      );
      expect(negative.level, 1);
      expect(negative.totalXp, 0);
      expect(negative.progress, 0.0);
    });
  });

  group('DbHelper v3 -> v4 schema migration & signals SQL', () {
    test('safely upgrades v3 database to v4, is idempotent, and computes signals', () async {
      sqfliteFfiInit();
      final Database db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (Database db, int version) async {
            await db.execute('''
              CREATE TABLE playlists (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                name TEXT NOT NULL,
                created_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE playlist_songs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                playlist_id INTEGER,
                song_id INTEGER,
                title TEXT,
                artist TEXT,
                data_path TEXT
              )
            ''');
            await db.execute('''
              CREATE TABLE play_history (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                song_id INTEGER,
                title TEXT,
                artist TEXT,
                duration_ms INTEGER,
                played_at TEXT NOT NULL
              )
            ''');
            await db.execute('''
              CREATE TABLE favorites (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                song_id INTEGER,
                title TEXT,
                artist TEXT,
                album TEXT,
                data_path TEXT,
                duration_ms INTEGER,
                added_at TEXT NOT NULL
              )
            ''');
          },
        ),
      );
      addTearDown(db.close);

      // Run migration twice to verify idempotency of ALTER TABLE statements.
      await DbHelper.upgradeTables(db, 3, 4);
      await DbHelper.upgradeTables(db, 3, 4);

      // Insert completed night play + early skip play for testing queries.
      await db.insert('play_history', <String, Object?>{
        'song_id': 101,
        'title': 'Humans Are Such Easy Prey',
        'artist': 'Perturbator',
        'duration_ms': 240000,
        'played_at': '2026-06-14T23:15:00.000',
        'track_duration_ms': 260000,
        'completed': 1,
        'hour_of_day': 23,
      });
      await db.insert('play_history', <String, Object?>{
        'song_id': 101,
        'title': 'Humans Are Such Easy Prey',
        'artist': 'Perturbator',
        'duration_ms': 12000,
        'played_at': '2026-06-15T01:30:00.000',
        'track_duration_ms': 260000,
        'completed': 0,
        'hour_of_day': 1,
      });

      final Map<String, TrackPlaySignal> signals =
          await DbHelper.queryListeningSignals(db);
      final String key = TrackPlaySignal.normalizedTrackKey(
        'Humans Are Such Easy Prey',
        'Perturbator',
      );
      expect(signals.containsKey(key), isTrue);
      final TrackPlaySignal signal = signals[key]!;
      expect(signal.playCount, 2);
      expect(signal.completedCount, 1);
      expect(signal.skipCount, 1);
      expect(signal.nightPlayCount, 2);
      expect(signal.totalListenedMs, 252000);

      final List<RecentPlayEntry> recent = await DbHelper.queryRecentPlays(db);
      expect(recent.length, 1);
      expect(recent.first.songId, 101);

      final ListenerLevelStats stats = await DbHelper.queryListenerLevelStats(db);
      expect(stats.totalPlays, 2);
      expect(stats.completedPlays, 1);
      expect(stats.totalListenedMs, 252000);

      // Verify dislikes table & unique index exist.
      await db.insert('dislikes', <String, Object?>{
        'song_id': 101,
        'title': 'Humans Are Such Easy Prey',
        'artist': 'Perturbator',
        'data_path': '/music/101.mp3',
        'created_at': '2026-06-15T02:00:00.000',
      });
      final List<Map<String, Object?>> dislikes = await db.query('dislikes');
      expect(dislikes.length, 1);
    });
  });

  group('Widget smoke tests (360dp width)', () {
    testWidgets('GlitchWaveSection and ListenerLevelCard render without overflow on 360dp', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final List<Song> library = <Song>[
        _song(1, title: 'NEON OVERDRIVE PROTOCOL EXTENDED', artist: 'PERTURBATOR'),
        _song(2, title: 'TURBO KILLER', artist: 'CARPENTER BRUT'),
        _song(3, title: 'NIGHTCALL', artist: 'KAVINSKY'),
        _song(4, title: 'ROLLER MOBSTER', artist: 'CARPENTER BRUT'),
        _song(5, title: 'RESONANCE', artist: 'HOME'),
        _song(6, title: 'SUNSET', artist: 'THE MIDNIGHT'),
      ];

      final SmartMix wave = GlitchWaveEngine.buildGlitchWave(
        library: library,
        seed: 5,
      );
      final List<SmartMix> mixes = GlitchWaveEngine.buildAllMixes(
        library: library,
        seedTrack: library.first,
        seed: 5,
      );
      final SimilarArtistsBundle similar = GlitchWaveEngine.buildSimilarBundle(
        library: library,
        seed: 5,
      );
      final ListenerLevelStats levelStats = ListenerLevelStats.fromCounts(
        totalPlays: 28,
        completedPlays: 24,
        totalListenedMs: const Duration(hours: 2, minutes: 14).inMilliseconds,
      );

      SmartMix? playedMix;
      Song? playedTrack;
      String? tappedArtist;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: ListenerLevelCard(stats: levelStats),
                  ),
                  GlitchWaveSection(
                    glitchWave: wave,
                    mixes: mixes,
                    recentTracks: library,
                    similarBundle: similar,
                    activeSongId: 1,
                    isPlaying: true,
                    onPlayMix: (SmartMix mix) => playedMix = mix,
                    onPlayTrack: (Song song, List<Song> queue) =>
                        playedTrack = song,
                    onArtistTap: (String artist) => tappedArtist = artist,
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ),
      );

      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);

      expect(find.text('NEON_PHANTOM'), findsOneWidget);
      expect(find.text('28 ТРЕКОВ'), findsOneWidget);
      expect(find.text('// МОЯ ГЛИТЧ-ВОЛНА'), findsOneWidget);
      expect(find.text('[ ЗАПУСТИТЬ ВОЛНУ ]'), findsOneWidget);
      expect(find.text('// МОЙ ВКУС'), findsOneWidget);
      expect(find.text('ДЛЯ ВАС'), findsOneWidget);
      expect(find.text('// НЕДАВНЕЕ'), findsOneWidget);

      await tester.tap(find.text('[ ЗАПУСТИТЬ ВОЛНУ ]'));
      await tester.pump();
      expect(playedMix?.type, SmartMixType.glitchWave);

      await tester.ensureVisible(find.text('NEON OVERDRIVE PROTOCOL EXTENDED').first);
      await tester.pump();
      await tester.tap(find.text('NEON OVERDRIVE PROTOCOL EXTENDED').first);
      await tester.pump();
      expect(playedTrack?.id, 1);

      final Finder artistBadge = find.text('АРТИСТ');
      if (artistBadge.evaluate().isNotEmpty) {
        await tester.ensureVisible(artistBadge.first);
        await tester.pump();
        await tester.tap(artistBadge.first);
        await tester.pump();
        expect(tappedArtist, isNotNull);
      }

      expect(tester.takeException(), isNull);
    });
  });
}
