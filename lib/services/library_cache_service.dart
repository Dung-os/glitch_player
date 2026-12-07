import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/song_model.dart';
import 'desktop_library_service.dart';

/// Library snapshot restored between launches.
class LibraryCache {
  const LibraryCache({
    this.songs = const <Song>[],
    this.files = const <String, CachedTrack>{},
    this.scannedAt,
  });

  final List<Song> songs;

  /// `path -> CachedTrack` from the previous desktop scan.
  final Map<String, CachedTrack> files;

  final DateTime? scannedAt;

  bool get isEmpty => songs.isEmpty;
}

/// Incremental scan cache.
///
/// Two different things are stored:
///  * the **song list**, so the library paints instantly on a cold start while
///    the real scan runs in the background;
///  * for desktop folders, the **per-file fingerprint and tags**, so a rescan
///    only parses files whose size or modification time changed.
///
/// SharedPreferences is used on purpose: the payload is small JSON, and the
/// platform implementation (file on desktop, XML on Android) is already part of
/// the app's dependency set.
class LibraryCacheService {
  static const String androidScope = 'android';

  static const String _songsPrefix = 'library.songs.';
  static const String _filesPrefix = 'library.files.';
  static const String _metaPrefix = 'library.meta.';

  /// Cache scope for a desktop library folder.
  static String desktopScope(String rootPath) {
    return 'desktop:${DesktopLibraryService.idForPath(rootPath)}';
  }

  static Future<LibraryCache> read(String scope) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();

      final List<Song> songs = <Song>[];
      final String? songsJson = prefs.getString('$_songsPrefix$scope');
      if (songsJson != null) {
        final Object? decoded = jsonDecode(songsJson);
        if (decoded is List) {
          for (final Object? entry in decoded) {
            final Song? song = _songFromJson(entry);
            if (song != null) songs.add(song);
          }
        }
      }

      final Map<String, CachedTrack> files = <String, CachedTrack>{};
      final String? filesJson = prefs.getString('$_filesPrefix$scope');
      if (filesJson != null) {
        final Object? decoded = jsonDecode(filesJson);
        if (decoded is Map) {
          decoded.forEach((Object? path, Object? value) {
            if (path is! String) return;
            final CachedTrack? track = CachedTrack.fromJson(value);
            if (track != null) files[path] = track;
          });
        }
      }

      DateTime? scannedAt;
      final String? metaJson = prefs.getString('$_metaPrefix$scope');
      if (metaJson != null) {
        final Object? decoded = jsonDecode(metaJson);
        if (decoded is Map) {
          final Object? stamp = decoded['scannedAt'];
          if (stamp is String) scannedAt = DateTime.tryParse(stamp);
        }
      }

      return LibraryCache(songs: songs, files: files, scannedAt: scannedAt);
    } catch (error) {
      debugPrint('[LIBRARY CACHE] read failed for "$scope": $error');
      return const LibraryCache();
    }
  }

  static Future<void> writeSongs(
    String scope,
    List<Song> songs, {
    Map<String, CachedTrack>? files,
  }) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_songsPrefix$scope',
        jsonEncode(songs.map(_songToJson).toList(growable: false)),
      );
      if (files != null) {
        await prefs.setString(
          '$_filesPrefix$scope',
          jsonEncode(files.map((String path, CachedTrack track) =>
              MapEntry<String, Object?>(path, track.toJson()))),
        );
      }
      await prefs.setString(
        '$_metaPrefix$scope',
        jsonEncode(<String, Object?>{
          'scannedAt': DateTime.now().toIso8601String(),
          'count': songs.length,
        }),
      );
    } catch (error) {
      debugPrint('[LIBRARY CACHE] write failed for "$scope": $error');
    }
  }

  /// Drops every stored snapshot (the "reset scan cache" button in settings).
  static Future<void> clearAll() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> keys = prefs
          .getKeys()
          .where((String key) =>
              key.startsWith(_songsPrefix) ||
              key.startsWith(_filesPrefix) ||
              key.startsWith(_metaPrefix))
          .toList(growable: false);
      for (final String key in keys) {
        await prefs.remove(key);
      }
    } catch (error) {
      debugPrint('[LIBRARY CACHE] clear failed: $error');
    }
  }

  static Map<String, Object?> _songToJson(Song song) => <String, Object?>{
        'i': song.id,
        't': song.title,
        'a': song.artist,
        'b': song.album,
        'd': song.duration.inMilliseconds,
        'p': song.path,
      };

  static Song? _songFromJson(Object? value) {
    if (value is! Map) return null;
    final Object? id = value['i'];
    final Object? path = value['p'];
    if (id is! num || path is! String) return null;
    final Object? duration = value['d'];
    return Song(
      id: id.toInt(),
      title: value['t'] as String? ?? 'UNTITLED',
      artist: value['a'] as String? ?? 'UNKNOWN ARTIST',
      album: value['b'] as String? ?? 'UNKNOWN ALBUM',
      duration:
          Duration(milliseconds: duration is num ? duration.toInt() : 0),
      path: path,
    );
  }
}
