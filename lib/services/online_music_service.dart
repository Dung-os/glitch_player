import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:soundcloud_explode_dart/soundcloud_explode_dart.dart' as sc;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import '../models/song_model.dart';
import 'download_service.dart';

/// Online audio providers supported by [OnlineMusicService].
enum OnlineProvider { youtube, soundcloud, deezer }

class _CachedStreamEntry {
  const _CachedStreamEntry({
    required this.url,
    required this.expiresAt,
  });

  final String url;
  final DateTime expiresAt;
}

/// Wrapper that delegates requests to an externally owned [http.Client] while
/// keeping [close] a no-op so provider SDKs never tear down a shared client.
class _NonClosingHttpClient extends http.BaseClient {
  _NonClosingHttpClient(this._inner);

  final http.Client _inner;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _inner.send(request);

  @override
  void close() {
    // Intentionally left open; owned by caller.
  }
}

/// Multi-source online music search, live stream URL resolver, offline
/// downloader, and HD cover art lookup (YouTube + SoundCloud + Deezer + iTunes).
class OnlineMusicService {
  OnlineMusicService._();

  static final OnlineMusicService instance = OnlineMusicService._();

  static const Duration _providerTimeout = Duration(seconds: 9);
  static const Duration _resolveTimeout = Duration(seconds: 12);
  static const Duration _coverTimeout = Duration(seconds: 6);
  static const Duration _maxTrackDuration = Duration(minutes: 15);
  static const Duration streamCacheTtl = Duration(minutes: 25);

  static final Map<String, _CachedStreamEntry> _streamCache =
      <String, _CachedStreamEntry>{};

  /// Reused across requests when no custom [http.Client] is provided so the
  /// SoundCloud `client_id` bootstrap only runs once per session.
  static sc.SoundcloudClient? _sharedSoundcloudClient;

  /// Injectable clock for deterministic TTL testing.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  /// Clears all cached resolved stream URLs.
  @visibleForTesting
  static void clearStreamCache() {
    _streamCache.clear();
  }

  /// Inserts a pre-resolved stream URL into the in-memory cache (for tests).
  @visibleForTesting
  static void cacheStreamUrl(
    Song song,
    String url, {
    Duration ttl = streamCacheTtl,
  }) {
    _streamCache[_cacheKeyFor(song)] = _CachedStreamEntry(
      url: url,
      expiresAt: clock().add(ttl),
    );
  }

  /// Computes a deterministic negative integer ID for an online track so it
  /// never collides with positive Android MediaStore IDs.
  static int deterministicOnlineId(String source, String remoteId) {
    int hash = 0x811c9dc5;
    final String input = '${source.toUpperCase()}:$remoteId';
    for (int i = 0; i < input.length; i++) {
      hash ^= input.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? -1 : -hash;
  }

  /// Upscales SoundCloud thumbnail URLs (`-large.` / `-t200x200.`) to 500x500.
  static String? upscaleSoundcloudArtwork(String? rawUrl) {
    if (rawUrl == null) return null;
    final String trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.contains('-large.')) {
      return trimmed.replaceFirst('-large.', '-t500x500.');
    }
    if (trimmed.contains('-t200x200.')) {
      return trimmed.replaceFirst('-t200x200.', '-t500x500.');
    }
    return trimmed;
  }

  /// Searches all enabled [providers] in parallel, isolating per-provider
  /// failures and timeouts so one unavailable source never stalls others.
  static Future<List<Song>> searchTracks(
    String query, {
    Set<OnlineProvider> providers = const <OnlineProvider>{
      OnlineProvider.youtube,
      OnlineProvider.soundcloud,
      OnlineProvider.deezer,
    },
    int limitPerProvider = 10,
    http.Client? client,
  }) async {
    final String cleanQuery = query.trim();
    if (cleanQuery.isEmpty || providers.isEmpty || limitPerProvider <= 0) {
      return const <Song>[];
    }

    final List<Future<List<Song>>> futures = <Future<List<Song>>>[
      if (providers.contains(OnlineProvider.youtube))
        _safeProviderCall(
          () => _searchYoutube(
            cleanQuery,
            limit: limitPerProvider,
            client: client,
          ),
        ),
      if (providers.contains(OnlineProvider.soundcloud))
        _safeProviderCall(
          () => _searchSoundcloud(
            cleanQuery,
            limit: limitPerProvider,
            client: client,
          ),
        ),
      if (providers.contains(OnlineProvider.deezer))
        _safeProviderCall(
          () => _searchDeezer(
            cleanQuery,
            limit: limitPerProvider,
            client: client,
          ),
        ),
    ];

    final List<List<Song>> providerBatches = await Future.wait(futures);
    return _rankAndInterleave(cleanQuery, providerBatches);
  }

  /// Resolves a playable direct HTTP(S) stream URL for [song] with an
  /// in-memory 25-minute TTL cache.
  static Future<String?> resolveStreamUrl(
    Song song, {
    http.Client? client,
  }) async {
    final String trimmedPath = song.path.trim();
    if (trimmedPath.startsWith('http://') ||
        trimmedPath.startsWith('https://')) {
      return trimmedPath;
    }

    final String cacheKey = _cacheKeyFor(song);
    final _CachedStreamEntry? cached = _streamCache[cacheKey];
    if (cached != null) {
      if (!clock().isAfter(cached.expiresAt)) {
        return cached.url;
      }
      _streamCache.remove(cacheKey);
    }

    String? resolved;
    try {
      switch (song.sourceTag) {
        case 'YOUTUBE':
          final String? videoId = _extractRemoteId(song, prefix: 'stream://youtube/');
          if (videoId != null && videoId.isNotEmpty) {
            try {
              resolved = await _resolveYoutubeStreamUrl(videoId, client: client);
            } catch (_) {
              resolved = null;
            }
          }
          // Age-restricted or region-blocked YouTube tracks seamlessly fall back
          // to a full-length SoundCloud stream.
          if (resolved == null || resolved.isEmpty) {
            resolved = await _findAndResolveSoundcloudStream(song, client: client);
          }
        case 'SOUNDCLOUD':
          final String? rawId =
              _extractRemoteId(song, prefix: 'stream://soundcloud/');
          final int? trackId = rawId != null ? int.tryParse(rawId) : null;
          if (trackId != null) {
            resolved = await _resolveSoundcloudStreamUrl(trackId, client: client);
          }
        case 'DEEZER':
          resolved = await _resolveDeezerStreamUrl(song, client: client);
        default:
          return null;
      }
    } catch (_) {
      resolved = null;
    }

    if (resolved != null && resolved.trim().isNotEmpty) {
      final String cleanUrl = resolved.trim();
      _streamCache[cacheKey] = _CachedStreamEntry(
        url: cleanUrl,
        expiresAt: clock().add(streamCacheTtl),
      );
      return cleanUrl;
    }
    return null;
  }

  /// Downloads [song] to the app's offline downloads folder while reporting
  /// real `0.0..1.0` progress via [onProgress]. Also attempts a best-effort
  /// sidecar HD cover download without ever failing the track download.
  static Future<String?> downloadTrack(
    Song song, {
    void Function(double progress)? onProgress,
    http.Client? client,
    @visibleForTesting String? directoryOverride,
  }) async {
    File? partFile;
    try {
      onProgress?.call(0.0);

      final String dirPath =
          directoryOverride ?? await DownloadService.resolveDownloadDirectory();
      final Directory dir = Directory(dirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final String safeArtist =
          _sanitizeFileComponent(song.artist, fallback: 'Unknown Artist');
      final String safeTitle =
          _sanitizeFileComponent(song.title, fallback: 'Track');
      final String baseName = '$safeArtist - $safeTitle';

      // Direct YouTube stream client download (handles YouTube range chunking).
      if (song.sourceTag == 'YOUTUBE' &&
          !song.path.startsWith('http://') &&
          !song.path.startsWith('https://')) {
        final String? videoId =
            _extractRemoteId(song, prefix: 'stream://youtube/');
        if (videoId != null && videoId.isNotEmpty) {
          final String? ytSaved = await _downloadFromYoutube(
            videoId: videoId,
            dirPath: dir.path,
            baseName: baseName,
            onProgress: onProgress,
            client: client,
          );
          if (ytSaved != null) {
            await _saveCoverSidecarBestEffort(
              song.coverUrl,
              ytSaved,
              client: client,
            );
            onProgress?.call(1.0);
            return ytSaved;
          }
        }
      }

      // For Deezer, try full-length YouTube download first before preview fallback.
      if (song.sourceTag == 'DEEZER' &&
          !song.path.startsWith('http://') &&
          !song.path.startsWith('https://')) {
        final String? matchedVideoId = await _findYoutubeMatchForSong(
          song,
          client: client,
        );
        if (matchedVideoId != null) {
          final String? ytSaved = await _downloadFromYoutube(
            videoId: matchedVideoId,
            dirPath: dir.path,
            baseName: baseName,
            onProgress: onProgress,
            client: client,
          );
          if (ytSaved != null) {
            await _saveCoverSidecarBestEffort(
              song.coverUrl,
              ytSaved,
              client: client,
            );
            onProgress?.call(1.0);
            return ytSaved;
          }
        }
      }

      // Resolve HTTP(S) URL (for SoundCloud, prefer progressive; if HLS-only,
      // fall back to full YouTube audio so the offline file is standalone).
      String? directUrl;
      if (song.sourceTag == 'SOUNDCLOUD' &&
          !song.path.startsWith('http://') &&
          !song.path.startsWith('https://')) {
        final String? rawId =
            _extractRemoteId(song, prefix: 'stream://soundcloud/');
        final int? trackId = rawId != null ? int.tryParse(rawId) : null;
        if (trackId != null) {
          directUrl = await _resolveSoundcloudStreamUrl(
            trackId,
            client: client,
            progressiveOnly: true,
          );
        }
        if (directUrl == null) {
          final String? matchedVideoId = await _findYoutubeMatchForSong(
            song,
            client: client,
          );
          if (matchedVideoId != null) {
            final String? ytSaved = await _downloadFromYoutube(
              videoId: matchedVideoId,
              dirPath: dir.path,
              baseName: baseName,
              onProgress: onProgress,
              client: client,
            );
            if (ytSaved != null) {
              await _saveCoverSidecarBestEffort(
                song.coverUrl,
                ytSaved,
                client: client,
              );
              onProgress?.call(1.0);
              return ytSaved;
            }
          }
        }
      }

      directUrl ??= await resolveStreamUrl(song, client: client);
      if (directUrl == null || directUrl.trim().isEmpty) {
        return null;
      }

      final http.Client httpClient = client ?? http.Client();
      final bool ownsClient = client == null;
      try {
        final Uri uri = Uri.parse(directUrl);
        final http.Request request = http.Request('GET', uri);
        final http.StreamedResponse response = await httpClient
            .send(request)
            .timeout(const Duration(seconds: 25));

        if (response.statusCode < 200 || response.statusCode >= 300) {
          return null;
        }

        final String ext = _inferAudioExtension(
          contentType: response.headers['content-type'],
          uri: uri,
        );
        final String finalPath = p.join(dir.path, '$baseName.$ext');
        partFile = File('$finalPath.part');
        final IOSink sink = partFile.openWrite();

        final int totalBytes = response.contentLength ?? -1;
        int receivedBytes = 0;
        double lastReported = 0.0;

        try {
          await for (final List<int> chunk in response.stream) {
            sink.add(chunk);
            receivedBytes += chunk.length;
            if (totalBytes > 0) {
              final double progress =
                  (receivedBytes / totalBytes).clamp(0.0, 0.99);
              if (progress - lastReported >= 0.02 || progress >= 0.99) {
                lastReported = progress;
                onProgress?.call(progress);
              }
            }
          }
          await sink.flush();
        } finally {
          await sink.close();
        }

        if (receivedBytes <= 0) {
          await _safeDelete(partFile);
          return null;
        }

        final File finalFile = File(finalPath);
        if (await finalFile.exists()) {
          await finalFile.delete();
        }
        await partFile.rename(finalPath);
        partFile = null;

        await _saveCoverSidecarBestEffort(
          song.coverUrl,
          finalPath,
          client: client,
        );
        onProgress?.call(1.0);
        return finalPath;
      } finally {
        if (ownsClient) httpClient.close();
      }
    } catch (_) {
      if (partFile != null) {
        await _safeDelete(partFile);
      }
      return null;
    }
  }

  /// Queries Deezer's public Search API for an HD cover URL (`cover_xl` /
  /// `cover_big`), falling back to iTunes Search API with `100x100bb` upgraded
  /// to `600x600bb`.
  static Future<String?> fetchHdCoverUrl({
    required String title,
    required String artist,
    http.Client? client,
  }) async {
    final String cleanTitle = title.trim();
    final String cleanArtist = artist.trim();
    final String term = <String>[cleanArtist, cleanTitle]
        .where((String part) => part.isNotEmpty)
        .join(' ')
        .trim();
    if (term.isEmpty) return null;

    final http.Client httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      // 1. Deezer public search API.
      try {
        final Uri deezerUri = Uri.https(
          'api.deezer.com',
          '/search',
          <String, String>{'q': term, 'limit': '3'},
        );
        final http.Response response =
            await httpClient.get(deezerUri).timeout(_coverTimeout);
        if (response.statusCode == 200) {
          final List<Song> tracks =
              parseDeezerSearchResponse(utf8.decode(response.bodyBytes));
          for (final Song track in tracks) {
            final String? cover = track.coverUrl?.trim();
            if (cover != null && cover.isNotEmpty) {
              return cover;
            }
          }
        }
      } catch (_) {
        // Fall through to iTunes.
      }

      // 2. iTunes Search API fallback (100x100bb -> 600x600bb).
      try {
        final Uri itunesUri = Uri.https(
          'itunes.apple.com',
          '/search',
          <String, String>{
            'term': term,
            'media': 'music',
            'limit': '1',
          },
        );
        final http.Response response =
            await httpClient.get(itunesUri).timeout(_coverTimeout);
        if (response.statusCode == 200) {
          final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
          if (decoded is Map<String, dynamic>) {
            final Object? rawResults = decoded['results'];
            if (rawResults is List<dynamic> && rawResults.isNotEmpty) {
              final Object? first = rawResults.first;
              if (first is Map<String, dynamic>) {
                final String rawArt = (first['artworkUrl100'] as String? ??
                        first['artworkUrl60'] as String? ??
                        first['artworkUrl30'] as String? ??
                        '')
                    .trim();
                if (rawArt.isNotEmpty) {
                  return upgradeItunesArtworkUrl(rawArt);
                }
              }
            }
          }
        }
      } catch (_) {
        // Both providers failed.
      }

      return null;
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  /// Upgrades an iTunes artwork thumbnail URL (`100x100bb`) to `600x600bb`.
  static String upgradeItunesArtworkUrl(String url) {
    if (url.contains('100x100bb')) {
      return url.replaceAll('100x100bb', '600x600bb');
    }
    return url.replaceAll(RegExp(r'\d+x\d+bb'), '600x600bb');
  }

  /// Parses Deezer's `/search` JSON payload into [Song] models.
  @visibleForTesting
  static List<Song> parseDeezerSearchResponse(String rawJson) {
    final Object? decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, dynamic>) return const <Song>[];
    final Object? rawList = decoded['data'];
    if (rawList is! List<dynamic>) return const <Song>[];

    final List<Song> songs = <Song>[];
    for (final Object? entry in rawList) {
      if (entry is! Map<String, dynamic>) continue;
      final String id = (entry['id'] ?? '').toString().trim();
      final String title = (entry['title'] as String? ?? '').trim();
      if (id.isEmpty || title.isEmpty) continue;

      final Map<String, dynamic>? artistMap =
          entry['artist'] as Map<String, dynamic>?;
      final Map<String, dynamic>? albumMap =
          entry['album'] as Map<String, dynamic>?;

      final String artist = (artistMap?['name'] as String? ?? '').trim();
      final String album = (albumMap?['title'] as String? ?? '').trim();

      final String? coverUrl = _firstNonEmpty(<Object?>[
        albumMap?['cover_xl'],
        albumMap?['cover_big'],
        albumMap?['cover_medium'],
        albumMap?['cover'],
      ]);

      final Object? rawDuration = entry['duration'];
      final int seconds = rawDuration is num
          ? rawDuration.toInt()
          : int.tryParse(rawDuration?.toString() ?? '') ?? 0;
      final String previewUrl = (entry['preview'] as String? ?? '').trim();

      songs.add(
        Song(
          id: deterministicOnlineId('DEEZER', id),
          title: title,
          artist: artist.isEmpty ? 'Unknown Artist' : artist,
          album: album.isEmpty ? 'Deezer' : album,
          duration: Duration(seconds: seconds < 0 ? 0 : seconds),
          path: 'stream://deezer/$id',
          coverUrl: coverUrl,
          source: 'DEEZER',
          remoteId: previewUrl.isNotEmpty ? '$id|$previewUrl' : id,
        ),
      );
    }
    return songs;
  }

  // --- Provider search helpers ----------------------------------------------

  static Future<List<Song>> _safeProviderCall(
    Future<List<Song>> Function() task,
  ) async {
    try {
      return await task().timeout(_providerTimeout);
    } catch (_) {
      return const <Song>[];
    }
  }

  static Future<List<Song>> _searchYoutube(
    String query, {
    required int limit,
    http.Client? client,
  }) async {
    final yt.YoutubeExplode explode = client != null
        ? yt.YoutubeExplode(
            httpClient: yt.YoutubeHttpClient(_NonClosingHttpClient(client)),
          )
        : yt.YoutubeExplode();
    try {
      final yt.VideoSearchList videos =
          await explode.search.search(query).timeout(_providerTimeout);
      final List<Song> results = <Song>[];
      for (final yt.Video video in videos) {
        if (results.length >= limit) break;
        if (video.isLive) continue;
        final Duration? duration = video.duration;
        if (duration == null ||
            duration <= Duration.zero ||
            duration > _maxTrackDuration) {
          continue;
        }
        final String title = video.title.trim();
        if (title.isEmpty) continue;
        final String artist = _cleanYoutubeAuthor(video.author);
        final String videoId = video.id.value;
        results.add(
          Song(
            id: deterministicOnlineId('YOUTUBE', videoId),
            title: title,
            artist: artist,
            album: 'YouTube',
            duration: duration,
            path: 'stream://youtube/$videoId',
            coverUrl: video.thumbnails.highResUrl,
            source: 'YOUTUBE',
            remoteId: videoId,
          ),
        );
      }
      return results;
    } finally {
      explode.close();
    }
  }

  static Future<List<Song>> _searchSoundcloud(
    String query, {
    required int limit,
    http.Client? client,
  }) async {
    final sc.SoundcloudClient scClient = _obtainSoundcloudClient(client);
    try {
      final List<Song> results = <Song>[];
      await for (final Iterable<sc.TrackSearchResult> batch
          in scClient.search.getTracks(query, limit: limit)) {
        for (final sc.TrackSearchResult track in batch) {
          if (results.length >= limit) break;
          final String title = track.title.trim();
          if (title.isEmpty) continue;
          final Duration duration =
              Duration(milliseconds: track.duration.round());
          if (duration <= Duration.zero || duration > _maxTrackDuration) {
            continue;
          }
          final String artist = track.user.username.trim().isEmpty
              ? 'SoundCloud'
              : track.user.username.trim();
          final String album = (track.genre ?? '').trim().isNotEmpty
              ? track.genre!.trim()
              : 'SoundCloud';
          final String? hdCover = upscaleSoundcloudArtwork(
            track.artworkUrl?.toString() ?? track.user.avatarUrl?.toString(),
          );
          final String remoteId = track.id.toString();
          results.add(
            Song(
              id: deterministicOnlineId('SOUNDCLOUD', remoteId),
              title: title,
              artist: artist,
              album: album,
              duration: duration,
              path: 'stream://soundcloud/$remoteId',
              coverUrl: hdCover,
              source: 'SOUNDCLOUD',
              remoteId: remoteId,
            ),
          );
        }
        // Only fetch the first page so the infinite stream terminates promptly.
        break;
      }
      return results;
    } on sc.ClientUnauthorizedException {
      if (client == null) {
        _sharedSoundcloudClient = null;
      }
      rethrow;
    }
  }

  static Future<List<Song>> _searchDeezer(
    String query, {
    required int limit,
    http.Client? client,
  }) async {
    final http.Client httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final Uri uri = Uri.https(
        'api.deezer.com',
        '/search',
        <String, String>{'q': query, 'limit': '$limit'},
      );
      final http.Response response =
          await httpClient.get(uri).timeout(_providerTimeout);
      if (response.statusCode != 200) return const <Song>[];
      return parseDeezerSearchResponse(utf8.decode(response.bodyBytes));
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  // --- Stream resolution helpers --------------------------------------------

  static final List<yt.YoutubeApiClient> _reliableYtClients =
      <yt.YoutubeApiClient>[
    yt.YoutubeApiClient.androidVr,
    yt.YoutubeApiClient.ios,
    yt.YoutubeApiClient.mweb,
  ];

  static Future<String?> _resolveYoutubeStreamUrl(
    String videoId, {
    http.Client? client,
  }) async {
    final yt.YoutubeExplode explode = client != null
        ? yt.YoutubeExplode(
            httpClient: yt.YoutubeHttpClient(_NonClosingHttpClient(client)),
          )
        : yt.YoutubeExplode();
    try {
      final yt.StreamManifest manifest = await explode.videos.streamsClient
          .getManifest(videoId, ytClients: _reliableYtClients)
          .timeout(_resolveTimeout);
      final yt.StreamInfo? picked = _pickBestYoutubeAudioStream(manifest);
      return picked?.url.toString();
    } finally {
      explode.close();
    }
  }

  static yt.StreamInfo? _pickBestYoutubeAudioStream(yt.StreamManifest manifest) {
    if (manifest.audioOnly.isNotEmpty) {
      final List<yt.AudioOnlyStreamInfo> mp4Audio = manifest.audioOnly
          .where((yt.AudioOnlyStreamInfo s) => s.container == yt.StreamContainer.mp4)
          .toList();
      if (mp4Audio.isNotEmpty) {
        return mp4Audio.withHighestBitrate();
      }
      return manifest.audioOnly.withHighestBitrate();
    }
    if (manifest.muxed.isNotEmpty) {
      return manifest.muxed.withHighestBitrate();
    }
    return null;
  }

  static Future<String?> _resolveSoundcloudStreamUrl(
    int trackId, {
    http.Client? client,
    bool progressiveOnly = false,
  }) async {
    final sc.SoundcloudClient scClient = _obtainSoundcloudClient(client);
    try {
      final List<sc.StreamInfo> streams =
          await scClient.tracks.getStreams(trackId).timeout(_resolveTimeout);
      if (streams.isEmpty) return null;

      bool isProgressive(sc.StreamInfo s) =>
          s.protocol.toLowerCase() == 'progressive';
      bool isMpeg(sc.StreamInfo s) =>
          s.container.toLowerCase().contains('mpeg') ||
          s.container.toLowerCase().contains('mp3');

      final List<sc.StreamInfo> candidates = progressiveOnly
          ? streams.where(isProgressive).toList()
          : streams;
      if (candidates.isEmpty) return null;

      // 1. Full progressive MP3.
      for (final sc.StreamInfo s in candidates) {
        if (!s.isSnipped && isProgressive(s) && isMpeg(s)) return s.url;
      }
      // 2. Any full progressive stream.
      for (final sc.StreamInfo s in candidates) {
        if (!s.isSnipped && isProgressive(s)) return s.url;
      }
      // 3. Any full stream (e.g. HLS, supported natively by libmpv).
      for (final sc.StreamInfo s in candidates) {
        if (!s.isSnipped) return s.url;
      }
      // 4. Fallback progressive / first available.
      for (final sc.StreamInfo s in candidates) {
        if (isProgressive(s)) return s.url;
      }
      return candidates.first.url;
    } on sc.ClientUnauthorizedException {
      if (client == null) {
        _sharedSoundcloudClient = null;
      }
      return null;
    }
  }

  static Future<String?> _findAndResolveSoundcloudStream(
    Song song, {
    http.Client? client,
  }) async {
    final String scQuery = '${song.artist} ${song.title}'.trim();
    if (scQuery.isEmpty) return null;
    try {
      final List<Song> scMatches = await _safeProviderCall(
        () => _searchSoundcloud(scQuery, limit: 3, client: client),
      );
      for (final Song candidate in scMatches) {
        final String? rawId =
            _extractRemoteId(candidate, prefix: 'stream://soundcloud/');
        final int? trackId = rawId != null ? int.tryParse(rawId) : null;
        if (trackId == null) continue;
        final String? url =
            await _resolveSoundcloudStreamUrl(trackId, client: client);
        if (url != null && url.isNotEmpty) return url;
      }
    } catch (_) {
      // Ignore SoundCloud fallback failures.
    }
    return null;
  }

  static Future<String?> _resolveDeezerStreamUrl(
    Song song, {
    http.Client? client,
  }) async {
    final String? previewUrl = _extractDeezerPreviewUrl(song.remoteId);

    // 1. Prefer full-length audio via SoundCloud (no YouTube age-blocks).
    final String? scUrl =
        await _findAndResolveSoundcloudStream(song, client: client);
    if (scUrl != null && scUrl.isNotEmpty) {
      return scUrl;
    }

    // 2. Otherwise try full-length audio via YouTube reliable InnerTube clients.
    try {
      final String? matchedVideoId =
          await _findYoutubeMatchForSong(song, client: client);
      if (matchedVideoId != null) {
        final String? ytUrl =
            await _resolveYoutubeStreamUrl(matchedVideoId, client: client);
        if (ytUrl != null && ytUrl.isNotEmpty) {
          return ytUrl;
        }
      }
    } catch (_) {
      // Fall back to 30s Deezer preview URL below.
    }

    if (previewUrl != null &&
        (previewUrl.startsWith('http://') ||
            previewUrl.startsWith('https://'))) {
      return previewUrl;
    }
    return null;
  }

  static Future<String?> _findYoutubeMatchForSong(
    Song song, {
    http.Client? client,
  }) async {
    final String ytQuery = '${song.artist} ${song.title} official audio'.trim();
    if (ytQuery.isEmpty) return null;

    final List<Song> candidates = await _safeProviderCall(
      () => _searchYoutube(ytQuery, limit: 4, client: client),
    );
    if (candidates.isEmpty) return null;

    if (song.duration > Duration.zero) {
      Song best = candidates.first;
      int bestDiff = (best.duration - song.duration).abs().inSeconds;
      for (final Song candidate in candidates.skip(1)) {
        final int diff = (candidate.duration - song.duration).abs().inSeconds;
        if (diff < bestDiff) {
          bestDiff = diff;
          best = candidate;
        }
      }
      return best.remoteId;
    }
    return candidates.first.remoteId;
  }

  static Future<String?> _downloadFromYoutube({
    required String videoId,
    required String dirPath,
    required String baseName,
    void Function(double progress)? onProgress,
    http.Client? client,
  }) async {
    final yt.YoutubeExplode explode = client != null
        ? yt.YoutubeExplode(
            httpClient: yt.YoutubeHttpClient(_NonClosingHttpClient(client)),
          )
        : yt.YoutubeExplode();
    File? partFile;
    try {
      final yt.StreamManifest manifest = await explode.videos.streamsClient
          .getManifest(videoId, ytClients: _reliableYtClients)
          .timeout(_resolveTimeout);
      final yt.StreamInfo? streamInfo = _pickBestYoutubeAudioStream(manifest);
      if (streamInfo == null) return null;

      final String ext = streamInfo.container == yt.StreamContainer.mp4
          ? 'm4a'
          : streamInfo.container.name;
      final String finalPath = p.join(dirPath, '$baseName.$ext');
      partFile = File('$finalPath.part');
      final IOSink sink = partFile.openWrite();

      final int totalBytes = streamInfo.size.totalBytes;
      int receivedBytes = 0;
      double lastReported = 0.0;

      try {
        await for (final List<int> chunk
            in explode.videos.streamsClient.get(streamInfo)) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          if (totalBytes > 0) {
            final double progress =
                (receivedBytes / totalBytes).clamp(0.0, 0.99);
            if (progress - lastReported >= 0.02 || progress >= 0.99) {
              lastReported = progress;
              onProgress?.call(progress);
            }
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (receivedBytes <= 0) {
        await _safeDelete(partFile);
        return null;
      }

      final File finalFile = File(finalPath);
      if (await finalFile.exists()) {
        await finalFile.delete();
      }
      await partFile.rename(finalPath);
      partFile = null;
      return finalPath;
    } catch (_) {
      if (partFile != null) {
        await _safeDelete(partFile);
      }
      return null;
    } finally {
      explode.close();
    }
  }

  static Future<void> _saveCoverSidecarBestEffort(
    String? coverUrl,
    String audioFilePath, {
    http.Client? client,
  }) async {
    final String url = (coverUrl ?? '').trim();
    if (url.isEmpty ||
        (!url.startsWith('http://') && !url.startsWith('https://'))) {
      return;
    }
    final http.Client httpClient = client ?? http.Client();
    final bool ownsClient = client == null;
    try {
      final http.Response response = await httpClient
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        final String sidecarPath = p.setExtension(audioFilePath, '.jpg');
        await File(sidecarPath).writeAsBytes(response.bodyBytes, flush: true);
      }
    } catch (_) {
      // Best-effort only: never fail the audio download.
    } finally {
      if (ownsClient) httpClient.close();
    }
  }

  // --- Ranking, deduplication & utility helpers -----------------------------

  static List<Song> _rankAndInterleave(
    String query,
    List<List<Song>> providerBatches,
  ) {
    final String lowerQuery = query.toLowerCase();
    final List<String> queryTokens = lowerQuery
        .split(RegExp(r'\s+'))
        .where((String t) => t.isNotEmpty)
        .toList();

    final Map<String, ({Song song, int score})> deduped =
        <String, ({Song song, int score})>{};

    for (final List<Song> batch in providerBatches) {
      for (final Song song in batch) {
        final String key = _dedupKey(song.artist, song.title);
        final int score = _relevanceScore(song, lowerQuery, queryTokens);
        final ({Song song, int score})? existing = deduped[key];
        if (existing == null) {
          deduped[key] = (song: song, score: score);
        } else {
          final bool preferNew = score > existing.score ||
              (score == existing.score &&
                  _sourcePriority(song.sourceTag) >
                      _sourcePriority(existing.song.sourceTag));
          if (preferNew) {
            final Song merged = _mergeCoverIfBetter(song, existing.song);
            deduped[key] = (song: merged, score: score);
          } else {
            final Song merged = _mergeCoverIfBetter(existing.song, song);
            deduped[key] = (song: merged, score: existing.score);
          }
        }
      }
    }

    if (deduped.isEmpty) return const <Song>[];

    // Partition high-relevance exact/prefix hits first, then round-robin
    // interleave remaining results across providers for rich multi-source mix.
    final List<({Song song, int score})> topHits = <({Song song, int score})>[];
    final Map<String, List<({Song song, int score})>> bySource =
        <String, List<({Song song, int score})>>{};

    for (final ({Song song, int score}) entry in deduped.values) {
      if (entry.score >= 95) {
        topHits.add(entry);
      } else {
        bySource
            .putIfAbsent(
              entry.song.sourceTag,
              () => <({Song song, int score})>[],
            )
            .add(entry);
      }
    }

    topHits.sort((a, b) {
      final int cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return _sourcePriority(b.song.sourceTag)
          .compareTo(_sourcePriority(a.song.sourceTag));
    });

    for (final List<({Song song, int score})> list in bySource.values) {
      list.sort((a, b) => b.score.compareTo(a.score));
    }

    // Order provider buckets by their best remaining score.
    final List<List<({Song song, int score})>> orderedBuckets =
        bySource.values.toList()
          ..sort((a, b) => b.first.score.compareTo(a.first.score));

    final List<Song> interleaved = <Song>[
      for (final ({Song song, int score}) hit in topHits) hit.song,
    ];

    int cursor = 0;
    bool addedAny = true;
    while (addedAny) {
      addedAny = false;
      for (final List<({Song song, int score})> bucket in orderedBuckets) {
        if (cursor < bucket.length) {
          interleaved.add(bucket[cursor].song);
          addedAny = true;
        }
      }
      cursor++;
    }

    return interleaved;
  }

  static int _relevanceScore(
    Song song,
    String lowerQuery,
    List<String> queryTokens,
  ) {
    final String title = song.title.trim().toLowerCase();
    final String artist = song.artist.trim().toLowerCase();
    final String combined = '$artist $title';

    int score = 10;
    if (title == lowerQuery) {
      score = 120;
    } else if (combined == lowerQuery || '$title $artist' == lowerQuery) {
      score = 115;
    } else if (title.startsWith(lowerQuery)) {
      score = 100;
    } else if (artist == lowerQuery) {
      score = 88;
    } else if (title
        .split(RegExp(r'[\s\-_/()\[\]]+'))
        .any((String w) => w.startsWith(lowerQuery))) {
      score = 80;
    } else if (title.contains(lowerQuery)) {
      score = 70;
    } else if (artist.startsWith(lowerQuery)) {
      score = 65;
    } else if (artist.contains(lowerQuery)) {
      score = 55;
    }

    if (queryTokens.length > 1) {
      int matched = 0;
      for (final String token in queryTokens) {
        if (combined.contains(token)) matched++;
      }
      if (matched == queryTokens.length) {
        score += 22;
      } else {
        score += matched * 6;
      }
    }

    return score;
  }

  static int _sourcePriority(String sourceTag) => switch (sourceTag) {
        'YOUTUBE' => 3,
        'SOUNDCLOUD' => 2,
        'DEEZER' => 1,
        _ => 0,
      };

  static Song _mergeCoverIfBetter(Song winner, Song other) {
    final String? winnerCover = winner.coverUrl?.trim();
    final String? otherCover = other.coverUrl?.trim();
    if (otherCover == null || otherCover.isEmpty) return winner;
    if (winnerCover == null || winnerCover.isEmpty) {
      return winner.withOnlineMeta(coverUrl: otherCover);
    }
    // Prefer square HD Deezer covers over 4:3 letterboxed YouTube thumbnails.
    if (winner.sourceTag == 'YOUTUBE' && other.sourceTag == 'DEEZER') {
      return winner.withOnlineMeta(coverUrl: otherCover);
    }
    return winner;
  }

  static String _dedupKey(String artist, String title) {
    final String normArtist = _normalizeForDedup(artist);
    final String normTitle = _normalizeForDedup(title);
    if (normArtist.isNotEmpty && normTitle.startsWith(normArtist)) {
      return normTitle;
    }
    return '$normArtist|$normTitle';
  }

  static String _normalizeForDedup(String raw) {
    String cleaned = raw.toLowerCase();
    cleaned = cleaned.replaceAll(
      RegExp(
        r'[\(\[\{]\s*(official\s*(music\s*)?(video|audio|lyric(s)?|visualizer|hd|4k)|lyrics?|audio|hd|4k|explicit|remastered)\s*[\)\]\}]',
        caseSensitive: false,
      ),
      ' ',
    );
    cleaned = cleaned.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');
    return cleaned.trim().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String _cleanYoutubeAuthor(String raw) {
    final String cleaned =
        raw.replaceFirst(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '').trim();
    return cleaned.isEmpty ? 'YouTube' : cleaned;
  }

  static sc.SoundcloudClient _obtainSoundcloudClient(http.Client? client) {
    if (client != null) {
      return sc.SoundcloudClient(httpClient: _NonClosingHttpClient(client));
    }
    return _sharedSoundcloudClient ??= sc.SoundcloudClient();
  }

  static String _cacheKeyFor(Song song) =>
      '${song.sourceTag}:${song.remoteId ?? song.path}';

  static String? _extractRemoteId(Song song, {required String prefix}) {
    final String? explicit = song.remoteId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    if (song.path.startsWith(prefix)) {
      return song.path.substring(prefix.length).trim();
    }
    return null;
  }

  static String? _extractDeezerPreviewUrl(String? remoteId) {
    if (remoteId == null) return null;
    final int sep = remoteId.indexOf('|');
    if (sep < 0 || sep + 1 >= remoteId.length) return null;
    final String url = remoteId.substring(sep + 1).trim();
    return url.isEmpty ? null : url;
  }

  static String? _firstNonEmpty(List<Object?> candidates) {
    for (final Object? value in candidates) {
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
    }
    return null;
  }

  static String _sanitizeFileComponent(
    String raw, {
    required String fallback,
  }) {
    String cleaned = raw
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    while (cleaned.endsWith('.')) {
      cleaned = cleaned.substring(0, cleaned.length - 1).trim();
    }
    if (cleaned.isEmpty) return fallback;
    if (cleaned.length > 80) {
      cleaned = cleaned.substring(0, 80).trim();
    }
    return cleaned;
  }

  static String _inferAudioExtension({
    required String? contentType,
    required Uri uri,
  }) {
    final String ct = (contentType ?? '').toLowerCase();
    if (ct.contains('audio/mpeg') || ct.contains('audio/mp3')) return 'mp3';
    if (ct.contains('audio/mp4') ||
        ct.contains('audio/aac') ||
        ct.contains('video/mp4')) {
      return 'm4a';
    }
    if (ct.contains('audio/webm') || ct.contains('video/webm')) return 'webm';
    if (ct.contains('audio/ogg') || ct.contains('application/ogg')) {
      return 'ogg';
    }
    if (ct.contains('audio/flac')) return 'flac';

    final String pathExt = p.extension(uri.path).toLowerCase();
    if (<String>{'.mp3', '.m4a', '.webm', '.ogg', '.flac', '.aac'}
        .contains(pathExt)) {
      return pathExt.substring(1);
    }
    return 'mp3';
  }

  static Future<void> _safeDelete(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore cleanup errors.
    }
  }
}
