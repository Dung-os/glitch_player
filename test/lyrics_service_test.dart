import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/services/lyrics_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('LyricsService.fetchSyncedLyrics', () {
    test('queries LRCLIB and returns synced LRC', () async {
      Uri? requestedUri;
      final MockClient client = MockClient((http.Request request) async {
        requestedUri = request.url;
        return http.Response(
          jsonEncode(<String, Object?>{
            'syncedLyrics': '[00:01.00]NEON\n[00:04.00]静寂',
            'plainLyrics': 'NEON\n静寂',
          }),
          200,
          headers: <String, String>{
            'content-type': 'application/json; charset=utf-8',
          },
        );
      });

      final String? lyrics = await LyricsService.fetchSyncedLyrics(
        trackName: 'NEON STATIC',
        artistName: 'GHOST SIGNAL',
        client: client,
      );

      expect(lyrics, '[00:01.00]NEON\n[00:04.00]静寂');
      expect(requestedUri?.host, 'lrclib.net');
      expect(requestedUri?.path, '/api/get');
      expect(requestedUri?.queryParameters['track_name'], 'NEON STATIC');
      expect(requestedUri?.queryParameters['artist_name'], 'GHOST SIGNAL');
    });

    test('returns null when only plain lyrics are available', () async {
      final MockClient client = MockClient((_) async {
        return http.Response(
          jsonEncode(<String, Object?>{
            'syncedLyrics': null,
            'plainLyrics': 'only plain text',
          }),
          200,
        );
      });

      final String? lyrics = await LyricsService.fetchSyncedLyrics(
        trackName: 'PALE SIGNAL',
        artistName: 'GLASS TEETH',
        client: client,
      );

      expect(lyrics, isNull);
    });

    test('returns null for a missing song (404)', () async {
      final MockClient client = MockClient(
        (_) async => http.Response('not found', 404),
      );

      final String? lyrics = await LyricsService.fetchSyncedLyrics(
        trackName: 'MISSING',
        artistName: 'NOBODY',
        client: client,
      );

      expect(lyrics, isNull);
    });

    test('returns null on transport errors', () async {
      final MockClient client = MockClient((_) async {
        throw http.ClientException('offline');
      });

      final String? lyrics = await LyricsService.fetchSyncedLyrics(
        trackName: 'NEON STATIC',
        artistName: 'GHOST SIGNAL',
        client: client,
      );

      expect(lyrics, isNull);
    });

    test('returns null for malformed or empty lyrics', () async {
      final MockClient malformed = MockClient(
        (_) async => http.Response('{not json', 200),
      );
      final MockClient empty = MockClient(
        (_) async => http.Response(
          jsonEncode(<String, Object?>{'syncedLyrics': '   '}),
          200,
        ),
      );

      expect(
        await LyricsService.fetchSyncedLyrics(
          trackName: 'A',
          artistName: 'B',
          client: malformed,
        ),
        isNull,
      );
      expect(
        await LyricsService.fetchSyncedLyrics(
          trackName: 'A',
          artistName: 'B',
          client: empty,
        ),
        isNull,
      );
    });

    test('does not call the API without track and artist', () async {
      bool called = false;
      final MockClient client = MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      });

      final String? lyrics = await LyricsService.fetchSyncedLyrics(
        trackName: '  ',
        artistName: 'GHOST SIGNAL',
        client: client,
      );

      expect(lyrics, isNull);
      expect(called, isFalse);
    });
  });
}
