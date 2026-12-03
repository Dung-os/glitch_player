import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/playlist_model.dart';
import '../models/song_model.dart';

class DbHelper {
  DbHelper._();
  static final DbHelper instance = DbHelper._();

  static const String _databaseName = 'glitch_player.db';
  static const int _databaseVersion = 2;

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
    final String path = p.join(await getDatabasesPath(), _databaseName);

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
      },
    );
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

    final countResult = await db.rawQuery(
      'SELECT COUNT(*) as count FROM play_history WHERE played_at >= ?',
      [startIso],
    );
    final int totalPlays = (countResult.first['count'] as num?)?.toInt() ?? 0;

    return {
      'totalMs': totalMs,
      'totalPlays': totalPlays,
      'topTracks': topTracks,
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

  Future<void> close() async {
    final Database? db = _database;
    _database = null;
    await db?.close();
  }
}