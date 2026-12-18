import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'local_lrc_service.dart';

/// Fetches time-synced lyrics from the public LRCLIB API.
///
/// The service is deliberately fail-soft: network errors, malformed payloads,
/// missing songs and plain-only lyrics all resolve to `null`. The player then
/// renders its `[ LYRICS NOT FOUND ]` state.
abstract final class LyricsService {
  static const Duration _requestTimeout = Duration(seconds: 10);
  static const String _userAgent =
      'GL1TCH-PLAYER/1.0 (Flutter; local music player)';

  /// Looks up `artistName` + `trackName` on LRCLIB and returns the raw LRC
  /// string when the API provides synchronized lyrics.
  ///
  /// Pass [client] in tests to avoid real network calls. A client created by
  /// this method is closed automatically; an injected client remains owned by
  /// the caller.
  static Future<String?> fetchSyncedLyrics({
    required String trackName,
    required String artistName,
    http.Client? client,
  }) async {
    final String track = trackName.trim();
    final String artist = artistName.trim();
    if (track.isEmpty || artist.isEmpty) return null;

    final http.Client httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    final Uri uri = Uri.https('lrclib.net', '/api/get', <String, String>{
      'artist_name': artist,
      'track_name': track,
    });

    try {
      final http.Response response = await httpClient
          .get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'User-Agent': _userAgent,
            },
          )
          .timeout(_requestTimeout);

      if (response.statusCode != 200) return null;

      final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return null;

      final Object? synced = decoded['syncedLyrics'];
      if (synced is! String) return null;

      final String lyrics = synced.trim();
      return lyrics.isEmpty ? null : lyrics;
    } on TimeoutException {
      return null;
    } on FormatException {
      return null;
    } on http.ClientException {
      return null;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Resolves time-synced LRC lyrics with offline-first priority:
  /// 1. Checks [LocalLrcService.loadLrc] (app-managed `.lrc`, then audio sidecar).
  /// 2. Falls back to remote [fetchSyncedLyrics] from LRCLIB if nothing local
  ///    is available.
  static Future<String?> resolveSyncedLyrics({
    required String trackName,
    required String artistName,
    String? audioFilePath,
    http.Client? client,
  }) async {
    final String? local = await LocalLrcService.loadLrc(
      artist: artistName,
      title: trackName,
      audioFilePath: audioFilePath,
    );
    if (local != null && local.trim().isNotEmpty) {
      return local;
    }
    return fetchSyncedLyrics(
      trackName: trackName,
      artistName: artistName,
      client: client,
    );
  }
}
