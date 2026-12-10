import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

import '../models/playlist_model.dart';
import '../models/song_model.dart';

/// Sqflite needs a different backend off Android/iOS: the plugin ships a native
/// SQLite wrapper for the mobile platforms only, while desktop builds talk to
/// the bundled `sqlite3` library through `sqflite_common_ffi`.
class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();

  static const String _databaseName = 'glitch_player.db';
  static const int _databaseVersion = 3;

  /// True on Windows/Linux/macOS, where the sqflite plugin has no native side.
  static bool get isDesktopPlatform =>
      !Platform.isAndroid && !Platform.isIOS;

  static bool _backendReady = false;

  /// Installs the FFI database factory on desktop. Safe to call repeatedly and
  /// a no-op on Android/iOS, where the sqflite plugin provides the factory.
  static void ensureBackend() {
    if (_backendReady) return;
    _backendReady = true;
    if (!isDesktopPlatform) return;
    ffi.sqfliteFfiInit();
    databaseFactory = ffi.databaseFactoryFfi;
  }

  Database? _database;
  Future<Database>? _opening;

  Future<Database> get database {
    final Database? existing = _database;
    if (existing != null) return Future<Database>.value(existing);
    return _opening ??= _openDatabaseSafely();
  }

  Future<Database> _openDatabaseSafely() async {
    try {
      final Database database = await _openDatabase();
      _database = database;
      return database;
    } finally {
      _opening = null;
    }
  }

  Future<Database> _openDatabase() async {
    ensureBackend();

    final String path = await _resolveDatabasePath();

    return openDatabase(
      path,
      version: _databaseVersion,
      onCreate: (Database db, int version) async {
        await _createTables(db);
      },
      onUpgrade: (Database db, int oldVersion, int newVersion) async {
        if (oldVersion < 2) {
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
        }
        if (oldVersion < 3) {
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
          await db.execute('''
            CREATE UNIQUE INDEX idx_favorites_unique
            ON favorites(song_id, data_path)
          ''');
        }
        // Indexes are idempotent, so they are (re)created on every upgrade path
        // to repair databases created by older builds.
        await _createIndexes(db);
      },
    );
  }

  /// Android/iOS keep using the plugin's sandboxed database directory so the
  /// already installed app keeps its analytics and playlists. Desktop has no
  /// such directory, so the file lives next to the app's support data.
  Future<String> _resolveDatabasePath() async {
    if (!isDesktopPlatform) {
      return p.join(await getDatabasesPath(), _databaseName);
    }
    final Directory support = await getApplicationSupportDirectory();
    if (!await support.exists()) {
      await support.create(recursive: true);
    }
    return p.join(support.path, _databaseName);
  }

  Future<void> _createTables(Database db) async {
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
      CREATE UNIQUE INDEX idx_playlist_songs_unique
      ON playlist_songs(playlist_id, song_id)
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

    await db.execute('''
      CREATE UNIQUE INDEX idx_favorites_unique
      ON favorites(song_id, data_path)
    ''');

    await _createIndexes(db);
  }

  /// Query-support indexes. `play_history` is read with `played_at >= ?` by the
  /// analytics screen, and `playlist_songs` is always filtered by playlist, so
  /// both access paths get an index.
  Future<void> _createIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_play_history_played_at
      ON play_history(played_at)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_play_history_song
      ON play_history(song_id)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_playlist_songs_playlist
      ON playlist_songs(playlist_id)
    ''');
  }

  // --- МЕТОДЫ АНАЛИТИКИ ---

  Future<void> logPlay(Song song, int listenedMs) async {
    if (listenedMs < 1000) return; // Не пишем, если послушали меньше секунды

    final db = await database;
    await db.insert('play_history', {
      'song_id': song.id,
      'title': song.title,
      'artist': song.artist,
      'duration_ms': listenedMs, // Записываем РЕАЛЬНОЕ время
      'played_at': DateTime.now().toIso8601String(),
    });
  }

  Future<Map<String, dynamic>> getAnalytics(DateTime startDate) async {
    final db = await database;
    final String startIso = startDate.toIso8601String();

    final timeResult = await db.rawQuery(
      'SELECT SUM(duration_ms) as total FROM play_history WHERE played_at >= ?',
      [startIso],
    );
    final int totalMs = (timeResult.first['total'] as num?)?.toInt() ?? 0;

    final topTracks = await db.rawQuery('''
      SELECT title, artist, COUNT(*) as play_count, SUM(duration_ms) as total_ms
      FROM play_history
      WHERE played_at >= ?
      GROUP BY title, artist
      ORDER BY play_count DESC
      LIMIT 5
    ''', [startIso]);

    final topArtists = await db.rawQuery('''
      SELECT artist, COUNT(*) as play_count, SUM(duration_ms) as total_ms
      FROM play_history
      WHERE played_at >= ?
      GROUP BY artist
      ORDER BY total_ms DESC, play_count DESC
      LIMIT 6
    ''', [startIso]);

    final countResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM play_history WHERE played_at >= ?',
      [startIso],
    );
    final int totalPlays = (countResult.first['count'] as num?)?.toInt() ?? 0;

    return {
      'totalMs': totalMs,
      'totalPlays': totalPlays,
      'topTracks': topTracks,
      'topArtists': topArtists,
    };
  }

  // --- МЕТОДЫ ПЛЕЙЛИСТОВ ---

  Future<int> createPlaylist(String name) async {
    final String trimmedName = name.trim();
    if (trimmedName.isEmpty) throw ArgumentError('Playlist name is empty');

    final Database db = await database;
    return db.insert('playlists', <String, Object?>{
      'name': trimmedName,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<List<Playlist>> getPlaylists() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.rawQuery('''
      SELECT p.id, p.name, COUNT(ps.id) AS track_count
      FROM playlists p
      LEFT JOIN playlist_songs ps ON ps.playlist_id = p.id
      GROUP BY p.id, p.name, p.created_at
      ORDER BY p.created_at DESC, p.id DESC
    ''');

    return rows.map((row) => Playlist(
      id: (row['id'] as num).toInt(),
      name: row['name'] as String? ?? 'UNTITLED',
      trackCount: (row['track_count'] as num?)?.toInt() ?? 0,
    )).toList(growable: false);
  }

  Future<void> deletePlaylist(int id) async {
    final Database db = await database;
    await db.transaction((txn) async {
      await txn.delete('playlist_songs', where: 'playlist_id = ?', whereArgs: [id]);
      await txn.delete('playlists', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<int> addSongToPlaylist(int playlistId, Song song) async {
    final Database db = await database;
    if (song.path.trim().isEmpty && song is! PlaylistSong) {
       throw ArgumentError.value(song.path, 'song.path', 'Empty audio path');
    }
    return db.insert('playlist_songs', <String, Object?>{
      'playlist_id': playlistId,
      'song_id': song.id,
      'title': song.title,
      'artist': song.artist,
      'data_path': song.path,
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  Future<List<PlaylistSong>> getSongsForPlaylist(int playlistId) async {
    final Database db = await database;
    final rows = await db.query('playlist_songs', where: 'playlist_id = ?', whereArgs: [playlistId], orderBy: 'id ASC');

    return rows.map((row) {
      final String path = (row['data_path'] as String? ?? '').trim();
      final int entryId = (row['id'] as num).toInt();
      final int songId = (row['song_id'] as num?)?.toInt() ?? 0;
      return PlaylistSong(
        entryId: entryId,
        trackId: songId,
        source: path.isEmpty ? 'YANDEX' : 'LOCAL',
        id: songId,
        title: (row['title'] as String? ?? 'UNTITLED').trim(),
        artist: (row['artist'] as String? ?? 'UNKNOWN').trim(),
        album: path.isEmpty ? 'YANDEX MUSIC' : 'PLAYLIST',
        duration: Duration.zero,
        path: path,
      );
    }).toList();
  }

  Future<void> removeSongFromPlaylist(int id) async {
    final Database db = await database;
    await db.delete('playlist_songs', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateTrackDataPath(int entryId, String dataPath) async {
    final Database db = await database;
    await db.update('playlist_songs', {'data_path': dataPath}, where: 'id = ?', whereArgs: [entryId]);
  }

  // --- МЕТОДЫ ИЗБРАННОГО ---

  /// In-memory key matching [getFavoriteKeys]; `Song.id` alone is not enough on
  /// desktop, where two libraries can produce colliding 31-bit path hashes.
  static String favoriteKey(Song song) => '${song.id}|${song.path}';

  /// Keys of every favourite, so the list screen can paint hearts without one
  /// query per row.
  Future<Set<String>> getFavoriteKeys() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows =
        await db.query('favorites', columns: const <String>['song_id', 'data_path']);
    return rows
        .map((Map<String, Object?> row) =>
            '${(row['song_id'] as num?)?.toInt() ?? 0}|${row['data_path'] as String? ?? ''}')
        .toSet();
  }

  Future<List<Song>> getFavorites() async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'favorites',
      orderBy: 'added_at DESC, id DESC',
    );
    return rows.map((Map<String, Object?> row) {
      final Object? duration = row['duration_ms'];
      return Song(
        id: (row['song_id'] as num?)?.toInt() ?? 0,
        title: (row['title'] as String? ?? 'UNTITLED').trim(),
        artist: (row['artist'] as String? ?? 'UNKNOWN ARTIST').trim(),
        album: (row['album'] as String? ?? 'UNKNOWN ALBUM').trim(),
        duration: Duration(milliseconds: duration is num ? duration.toInt() : 0),
        path: (row['data_path'] as String? ?? '').trim(),
      );
    }).toList(growable: false);
  }

  Future<bool> isFavorite(Song song) async {
    final Database db = await database;
    final List<Map<String, Object?>> rows = await db.query(
      'favorites',
      columns: const <String>['id'],
      where: 'song_id = ? AND data_path = ?',
      whereArgs: <Object?>[song.id, song.path],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  /// Adds or removes [song] and returns the new state (`true` = favourite now).
  Future<bool> toggleFavorite(Song song) async {
    final bool current = await isFavorite(song);
    if (current) {
      await removeFavorite(song);
      return false;
    }
    await addFavorite(song);
    return true;
  }

  Future<void> addFavorite(Song song) async {
    final Database db = await database;
    await db.insert(
      'favorites',
      <String, Object?>{
        'song_id': song.id,
        'title': song.title,
        'artist': song.artist,
        'album': song.album,
        'data_path': song.path,
        'duration_ms': song.duration.inMilliseconds,
        'added_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> removeFavorite(Song song) async {
    final Database db = await database;
    await db.delete(
      'favorites',
      where: 'song_id = ? AND data_path = ?',
      whereArgs: <Object?>[song.id, song.path],
    );
  }

  /// Row counts for the "about" block in settings.
  Future<Map<String, int>> getStorageStats() async {
    final Database db = await database;
    Future<int> count(String table) async {
      final List<Map<String, Object?>> rows =
          await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
      final Object? value = rows.isEmpty ? null : rows.first['c'];
      return value is num ? value.toInt() : 0;
    }

    return <String, int>{
      'plays': await count('play_history'),
      'favorites': await count('favorites'),
      'playlists': await count('playlists'),
      'playlistTracks': await count('playlist_songs'),
    };
  }

  Future<void> close() async {
    final Database? db = _database;
    _database = null;
    await db?.close();
  }
}