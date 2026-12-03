import 'package:yandex_music/yandex_music.dart';

/// Error surfaced by the Yandex import flow.
class YandexImportException implements Exception {
  const YandexImportException(this.message, {this.tokenExpired = false});

  final String message;
  final bool tokenExpired;

  @override
  String toString() => message;
}

/// Reads playlists and tracks from Yandex Music using the saved OAuth token.
abstract final class YandexImportService {
  static Future<List<Map<String, String>>> fetchPlaylists(
    String token,
  ) async {
    if (token.trim().isEmpty) {
      throw const YandexImportException('EMPTY TOKEN', tokenExpired: true);
    }

    return _guard(() async {
      final YandexMusic client = YandexMusic(token: token);
      await client.init();

      final List<Playlist> playlists = await client.playlists.getUsersPlaylists();

      return playlists.map((Playlist playlist) {
        final Object? rawCount = playlist.raw['trackCount'];
        final int trackCount = rawCount is int ? rawCount : playlist.tracks.length;
        final String title = playlist.title.trim();

        return <String, String>{
          'kind': playlist.kind.toString(),
          'owner_uid': playlist.ownerUid.toString(),
          'title': title.isEmpty ? 'UNTITLED PLAYLIST' : title,
          'track_count': trackCount.toString(),
        };
      }).toList(growable: false);
    });
  }

  static Future<List<Map<String, String>>> fetchTracksFromPlaylist(
    String token,
    dynamic playlist,
  ) async {
    if (token.trim().isEmpty) {
      throw const YandexImportException('EMPTY TOKEN', tokenExpired: true);
    }
    if (playlist is! Map) {
      throw const YandexImportException('INVALID PLAYLIST DATA');
    }

    final int? kind = int.tryParse(playlist['kind']?.toString() ?? '');
    if (kind == null) {
      throw const YandexImportException('PLAYLIST KIND IS MISSING');
    }

    final dynamic owner = playlist['owner'];
    final dynamic ownerUidRaw = owner is Map
        ? owner['uid']
        : (playlist['owner_uid'] ?? playlist['uid']);
    final int? ownerUid = int.tryParse(ownerUidRaw?.toString() ?? '');

    return _guard(() async {
      final YandexMusic client = YandexMusic(token: token);
      await client.init();

      final Playlist fullPlaylist = await client.playlists.getPlaylist(
        kind,
        accountId: ownerUid,
      );

      return fullPlaylist.tracks.map((Track track) {
        final String artist = track.artists.isNotEmpty
            ? track.artists.first.title
            : 'UNKNOWN ARTIST';
            
        // 🎯 ИСПРАВЛЕНИЕ: Достаем ID и альбом, чтобы база данных видела,
        // что все треки разные, а не 150 нулей.
        final String trackId = track.id.toString();
        final String album = track.albums.isNotEmpty && track.albums.first.title != null
            ? track.albums.first.title!
            : 'YANDEX MUSIC';

        return <String, String>{
          'id': trackId,           // <--- КРИТИЧЕСКИ ВАЖНО
          'trackId': trackId,      // <--- КРИТИЧЕСКИ ВАЖНО
          'source': 'YANDEX',      // <--- Полезно для UI
          'title': track.title.trim().isEmpty ? 'UNTITLED' : track.title.trim(),
          'artist': artist.trim().isEmpty ? 'UNKNOWN ARTIST' : artist.trim(),
          'album': album,
        };
      }).toList(growable: false);
    });
  }

  static Future<T> _guard<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } on YandexMusicException catch (error) {
      final bool tokenExpired =
          error.type == YandexMusicExceptionType.unauthorized ||
          error.type == YandexMusicExceptionType.initialization ||
          error.code == 401;
      throw YandexImportException(
        error.message,
        tokenExpired: tokenExpired,
      );
    } catch (error) {
      if (error is YandexImportException) rethrow;
      throw YandexImportException(error.toString());
    }
  }
}