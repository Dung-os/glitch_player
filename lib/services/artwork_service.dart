import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/foundation.dart'
    show ValueNotifier, debugPrint, kIsWeb, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'cyber_workshop_service.dart';

/// v2 HD Artwork Engine.
///
/// Resolves track cover art through a deterministic priority chain:
/// 1. User custom cover (`<appSupport>/custom_art/<stableKey>.jpg`) — always wins
/// 2. Explicit `coverUrl` with disk cache (`<appSupport>/art_cache/<urlHash>.jpg`)
/// 3. Embedded Android/iOS MediaStore artwork (`on_audio_query`)
/// 4. Automatic HD online cover lookup (Deezer public API -> iTunes fallback)
///    with disk caching and concurrency limit (max 3 simultaneous HTTP lookups)
/// 5. Global custom default cover (`CyberWorkshopService.instance.defaultCoverPath`)
abstract final class ArtworkService {
  static final OnAudioQuery _query = OnAudioQuery();

  /// Notifies all artwork consumers whenever a custom cover is updated/cleared
  /// or caches are invalidated.
  static final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// Optional override for unit tests so cache & custom art are isolated in a
  /// temporary directory without touching real app storage.
  @visibleForTesting
  static Directory? testCacheDirOverride;

  static const int _maxMemoryEntries = 140;
  static const int _maxConcurrentLookups = 3;
  static const Duration _httpTimeout = Duration(seconds: 8);

  static final Map<int, Future<Uint8List?>> _embeddedCache =
      <int, Future<Uint8List?>>{};
  static final LinkedHashMap<String, Uint8List> _memoryCache =
      LinkedHashMap<String, Uint8List>();
  static final Map<String, Future<Uint8List?>> _inFlight =
      <String, Future<Uint8List?>>{};
  static final Set<String> _negativeMisses = <String>{};

  static int _activeNetworkLookups = 0;
  static final Queue<Completer<void>> _networkWaiters =
      Queue<Completer<void>>();

  static String? _cachedDefaultPath;
  static DateTime? _cachedDefaultModified;
  static Uint8List? _cachedDefaultBytes;

  /// `on_audio_query` only exists on Android/iOS; desktop builds have no media
  /// store to ask for embedded artwork.
  static bool get isSupported =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Instant synchronous read from RAM cache for flicker-free scrolling.
  static Uint8List? cachedMemoryFor(String key) {
    final Uint8List? hit = _memoryCache.remove(key);
    if (hit != null) {
      // Promote to most-recently-used.
      _memoryCache[key] = hit;
    }
    return hit;
  }

  /// Deterministic filesystem-safe track identifier for custom art & disk cache.
  static String stableTrackKey(String title, String artist) {
    final String normArtist = _normalize(artist);
    final String normTitle = _normalize(title);
    final String canonical = '$normArtist\u0000$normTitle';
    final String hashHex = _fnv1a64Hex(utf8.encode(canonical));
    final String slug = _asciiSlug('${normArtist}_$normTitle');
    return '${slug}_$hashHex';
  }

  /// Deterministic cache key for an explicit [coverUrl].
  static String urlCacheKey(String coverUrl) {
    final String normalized = coverUrl.trim();
    return 'url_${_fnv1a64Hex(utf8.encode(normalized))}';
  }

  /// Composite RAM cache key used by widgets for synchronous [cachedMemoryFor]
  /// lookups before launching async work.
  static String trackMemoryKey({
    required int songId,
    String? title,
    String? artist,
    String? coverUrl,
  }) {
    final String? cleanUrl = _cleanHttpUrl(coverUrl);
    final String t = title?.trim() ?? '';
    final String a = artist?.trim() ?? '';
    if (t.isNotEmpty || a.isNotEmpty) {
      final String base = stableTrackKey(t, a);
      return cleanUrl == null ? 'trk:$base' : 'trk:$base:${urlCacheKey(cleanUrl)}';
    }
    if (cleanUrl != null) {
      return 'url:${urlCacheKey(cleanUrl)}';
    }
    return 'id:$songId';
  }

  /// Loads embedded cover art through `on_audio_query` (or falls back to global
  /// default cover if configured).
  static Future<Uint8List?> artworkFor(int songId) async {
    final String memKey = 'id:$songId';
    final Uint8List? memHit = cachedMemoryFor(memKey);
    if (memHit != null) return memHit;

    Uint8List? embedded;
    if (isSupported && songId > 0) {
      embedded = await _embeddedCache.putIfAbsent(songId, () => _loadEmbedded(songId));
      if (embedded != null && embedded.isNotEmpty) {
        _putMemory(memKey, embedded);
        return embedded;
      }
    }

    return _loadGlobalDefaultCover();
  }

  /// Resolves track artwork via the full v2 priority chain:
  /// custom cover -> explicit `coverUrl` -> embedded MediaStore ->
  /// Deezer/iTunes HD online lookup -> global default cover.
  static Future<Uint8List?> artworkForTrack({
    required int songId,
    required String title,
    required String artist,
    String? coverUrl,
    bool allowOnlineLookup = true,
    http.Client? client,
  }) async {
    final String trackKey = stableTrackKey(title, artist);
    final String memKey = trackMemoryKey(
      songId: songId,
      title: title,
      artist: artist,
      coverUrl: coverUrl,
    );

    final Uint8List? memHit = cachedMemoryFor(memKey);
    if (memHit != null) return memHit;

    // Also allow instant hit on track-only key (e.g. set via setCustomCoverBytes).
    final Uint8List? trackHit = cachedMemoryFor('trk:$trackKey');
    if (trackHit != null) {
      _putMemory(memKey, trackHit);
      return trackHit;
    }

    // Deduplicate concurrent calls for the same track when using default client.
    if (client == null) {
      final Future<Uint8List?>? existing = _inFlight[memKey];
      if (existing != null) return existing;
    }

    final Future<Uint8List?> task = _resolveTrackInternal(
      songId: songId,
      title: title,
      artist: artist,
      trackKey: trackKey,
      memKey: memKey,
      coverUrl: coverUrl,
      allowOnlineLookup: allowOnlineLookup,
      client: client,
    );

    if (client != null) return task;

    _inFlight[memKey] = task;
    try {
      return await task;
    } finally {
      if (identical(_inFlight[memKey], task)) {
        _inFlight.remove(memKey);
      }
    }
  }

  static Future<Uint8List?> _resolveTrackInternal({
    required int songId,
    required String title,
    required String artist,
    required String trackKey,
    required String memKey,
    required String? coverUrl,
    required bool allowOnlineLookup,
    required http.Client? client,
  }) async {
    // 1. User custom cover for this track — ALWAYS wins.
    if (title.trim().isNotEmpty || artist.trim().isNotEmpty) {
      final Uint8List? custom = await _readCustomCover(trackKey);
      if (custom != null && custom.isNotEmpty) {
        _putMemory(memKey, custom);
        _putMemory('trk:$trackKey', custom);
        return custom;
      }
    }

    // 2. Explicit coverUrl (online YouTube / SoundCloud / Deezer tracks).
    final String? cleanUrl = _cleanHttpUrl(coverUrl);
    if (cleanUrl != null) {
      final String uKey = urlCacheKey(cleanUrl);
      final Uint8List? diskUrl = await _readArtCache(uKey);
      if (diskUrl != null && diskUrl.isNotEmpty) {
        _putMemory(memKey, diskUrl);
        return diskUrl;
      }
      final String missKey = 'url:$uKey';
      if (!_negativeMisses.contains(missKey)) {
        final Uint8List? fetched = await _withNetworkSlot<Uint8List?>(
          () => _downloadImageBytes(cleanUrl, client: client),
        );
        if (fetched != null && fetched.isNotEmpty) {
          await _writeArtCache(uKey, fetched);
          _putMemory(memKey, fetched);
          return fetched;
        }
        _negativeMisses.add(missKey);
      }
    }

    // 3. Embedded Android/iOS MediaStore artwork.
    if (isSupported && songId > 0) {
      final Uint8List? embedded = await _embeddedCache.putIfAbsent(
        songId,
        () => _loadEmbedded(songId),
      );
      if (embedded != null && embedded.isNotEmpty) {
        _putMemory(memKey, embedded);
        _putMemory('id:$songId', embedded);
        return embedded;
      }
    }

    // 4. Automatic HD Online Cover lookup (Deezer -> iTunes fallback).
    if (allowOnlineLookup &&
        CyberWorkshopService.instance.autoFetchOnlineCovers &&
        title.trim().isNotEmpty) {
      final Uint8List? diskOnline = await _readArtCache(trackKey);
      if (diskOnline != null && diskOnline.isNotEmpty) {
        _putMemory(memKey, diskOnline);
        _putMemory('trk:$trackKey', diskOnline);
        return diskOnline;
      }

      final String missKey = 'online:$trackKey';
      if (!_negativeMisses.contains(missKey)) {
        final Uint8List? fetched = await _withNetworkSlot<Uint8List?>(
          () => _lookupOnlineCoverBytes(
            title: title,
            artist: artist,
            client: client,
          ),
        );
        if (fetched != null && fetched.isNotEmpty) {
          await _writeArtCache(trackKey, fetched);
          _putMemory(memKey, fetched);
          _putMemory('trk:$trackKey', fetched);
          return fetched;
        }
        _negativeMisses.add(missKey);
      }
    }

    // 5. Global Custom Default Cover fallback.
    return _loadGlobalDefaultCover();
  }

  /// Picks an image from the device gallery (or desktop file dialog) and saves
  /// it as the persistent custom cover for [title] + [artist].
  static Future<String?> pickAndSaveCustomCoverForTrack({
    required String title,
    required String artist,
  }) async {
    try {
      String? pickedPath;
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        final XFile? picked = await ImagePicker().pickImage(
          source: ImageSource.gallery,
          maxWidth: 1200,
          imageQuality: 90,
        );
        pickedPath = picked?.path;
      } else {
        const fs.XTypeGroup imageGroup = fs.XTypeGroup(
          label: 'Обложки',
          extensions: <String>['png', 'jpg', 'jpeg', 'webp'],
        );
        final fs.XFile? file = await fs.openFile(
          acceptedTypeGroups: const <fs.XTypeGroup>[imageGroup],
        );
        pickedPath = file?.path;
      }

      if (pickedPath == null || pickedPath.trim().isEmpty) return null;
      final File source = File(pickedPath);
      if (!await source.exists()) return null;

      final Uint8List bytes = await source.readAsBytes();
      if (bytes.isEmpty) return null;

      await setCustomCoverBytes(title: title, artist: artist, bytes: bytes);
      final File saved = await _customCoverFile(stableTrackKey(title, artist));
      return saved.path;
    } catch (error) {
      debugPrint('[ARTWORK] pickAndSaveCustomCoverForTrack failed: $error');
      return null;
    }
  }

  /// Persists raw image [bytes] as the highest-priority custom cover for
  /// [title] + [artist], refreshes RAM cache, and bumps [revision].
  static Future<void> setCustomCoverBytes({
    required String title,
    required String artist,
    required Uint8List bytes,
  }) async {
    if (bytes.isEmpty) return;
    final String trackKey = stableTrackKey(title, artist);
    final File file = await _customCoverFile(trackKey);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);

    _evictTrackMemory(trackKey);
    _negativeMisses.remove('online:$trackKey');
    _putMemory('trk:$trackKey', bytes);
    revision.value++;
  }

  /// Deletes the user custom cover for [title] + [artist], evicts RAM entries,
  /// and bumps [revision].
  static Future<void> clearCustomCoverForTrack({
    required String title,
    required String artist,
  }) async {
    final String trackKey = stableTrackKey(title, artist);
    try {
      final File file = await _customCoverFile(trackKey);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Ignore deletion errors.
    }
    _evictTrackMemory(trackKey);
    revision.value++;
  }

  /// Returns `true` when a user custom cover exists for [title] + [artist].
  static Future<bool> hasCustomCoverForTrack({
    required String title,
    required String artist,
  }) async {
    try {
      final File file = await _customCoverFile(stableTrackKey(title, artist));
      return await file.exists();
    } catch (_) {
      return false;
    }
  }

  /// Clears any negative miss and cached online art for [title] + [artist],
  /// then fetches fresh HD artwork from Deezer / iTunes.
  static Future<Uint8List?> forceRefetchOnlineCover({
    required int songId,
    required String title,
    required String artist,
    http.Client? client,
  }) async {
    if (title.trim().isEmpty) return null;
    final String trackKey = stableTrackKey(title, artist);
    _negativeMisses.remove('online:$trackKey');
    _evictTrackMemory(trackKey);
    _embeddedCache.remove(songId);

    try {
      final File cached = await _artCacheFile(trackKey);
      if (await cached.exists()) {
        await cached.delete();
      }
    } catch (_) {
      // Ignore stale file cleanup failure.
    }

    final Uint8List? fresh = await _withNetworkSlot<Uint8List?>(
      () => _lookupOnlineCoverBytes(
        title: title,
        artist: artist,
        client: client,
      ),
    );

    if (fresh != null && fresh.isNotEmpty) {
      await _writeArtCache(trackKey, fresh);
      _putMemory('trk:$trackKey', fresh);
      revision.value++;
      return fresh;
    }
    return null;
  }

  /// Drops all in-memory cover-art caches & negative-miss records so subsequent
  /// lookups re-check disk / storage / network.
  static void clearCache() {
    _embeddedCache.clear();
    _memoryCache.clear();
    _inFlight.clear();
    _negativeMisses.clear();
    _cachedDefaultPath = null;
    _cachedDefaultModified = null;
    _cachedDefaultBytes = null;
    revision.value++;
  }

  static Future<Uint8List?> _loadEmbedded(int songId) async {
    try {
      return await _query.queryArtwork(
        songId,
        ArtworkType.AUDIO,
        format: ArtworkFormat.JPEG,
        size: 800,
        quality: 90,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _lookupOnlineCoverBytes({
    required String title,
    required String artist,
    http.Client? client,
  }) async {
    final String query = _buildSearchQuery(title: title, artist: artist);
    if (query.isEmpty) return null;

    final bool ownsClient = client == null;
    final http.Client httpClient = client ?? http.Client();
    try {
      // Primary: Deezer public search API.
      final String? deezerUrl = await _queryDeezerCoverUrl(query, httpClient);
      if (deezerUrl != null) {
        final Uint8List? bytes = await _downloadImageBytes(
          deezerUrl,
          client: httpClient,
        );
        if (bytes != null && bytes.isNotEmpty) return bytes;
      }

      // Fallback: iTunes Search API (upgraded to 600x600bb HD).
      final String? itunesUrl = await _queryItunesCoverUrl(query, httpClient);
      if (itunesUrl != null) {
        final Uint8List? bytes = await _downloadImageBytes(
          itunesUrl,
          client: httpClient,
        );
        if (bytes != null && bytes.isNotEmpty) return bytes;
      }

      return null;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  static Future<String?> _queryDeezerCoverUrl(
    String query,
    http.Client client,
  ) async {
    try {
      final Uri uri = Uri.https(
        'api.deezer.com',
        '/search',
        <String, String>{'q': query, 'limit': '1'},
      );
      final http.Response response = await client.get(uri).timeout(_httpTimeout);
      if (response.statusCode != 200 || response.body.isEmpty) return null;

      final Object? decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final Object? data = decoded['data'];
      if (data is! List || data.isEmpty) return null;
      final Object? first = data.first;
      if (first is! Map) return null;

      final Object? album = first['album'];
      if (album is Map) {
        for (final String key in const <String>[
          'cover_xl',
          'cover_big',
          'cover_medium',
          'cover',
        ]) {
          final String? candidate = _cleanHttpUrl(album[key]?.toString());
          if (candidate != null) return candidate;
        }
      }
      for (final String key in const <String>['cover_xl', 'cover_big']) {
        final String? candidate = _cleanHttpUrl(first[key]?.toString());
        if (candidate != null) return candidate;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _queryItunesCoverUrl(
    String query,
    http.Client client,
  ) async {
    try {
      final Uri uri = Uri.https(
        'itunes.apple.com',
        '/search',
        <String, String>{
          'term': query,
          'entity': 'song',
          'limit': '1',
        },
      );
      final http.Response response = await client.get(uri).timeout(_httpTimeout);
      if (response.statusCode != 200 || response.body.isEmpty) return null;

      final Object? decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final Object? results = decoded['results'];
      if (results is! List || results.isEmpty) return null;
      final Object? first = results.first;
      if (first is! Map) return null;

      final String? raw = _cleanHttpUrl(
        (first['artworkUrl100'] ?? first['artworkUrl60'])?.toString(),
      );
      if (raw == null) return null;
      return raw.replaceAll(RegExp(r'\d+x\d+bb'), '600x600bb');
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _downloadImageBytes(
    String url, {
    http.Client? client,
  }) async {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
      return null;
    }

    final bool ownsClient = client == null;
    final http.Client httpClient = client ?? http.Client();
    try {
      final http.Response response = await httpClient
          .get(uri)
          .timeout(_httpTimeout);
      if (response.statusCode != 200) return null;
      final Uint8List bytes = response.bodyBytes;
      if (bytes.isEmpty) return null;
      return bytes;
    } catch (_) {
      return null;
    } finally {
      if (ownsClient) {
        httpClient.close();
      }
    }
  }

  static Future<T> _withNetworkSlot<T>(Future<T> Function() action) async {
    if (_activeNetworkLookups >= _maxConcurrentLookups) {
      final Completer<void> waiter = Completer<void>();
      _networkWaiters.addLast(waiter);
      await waiter.future;
    }
    _activeNetworkLookups++;
    try {
      return await action();
    } finally {
      _activeNetworkLookups--;
      if (_networkWaiters.isNotEmpty) {
        _networkWaiters.removeFirst().complete();
      }
    }
  }

  static Future<Uint8List?> _loadGlobalDefaultCover() async {
    final String? path = CyberWorkshopService.instance.defaultCoverPath;
    if (path == null || path.isEmpty) return null;
    try {
      final File file = File(path);
      if (!await file.exists()) return null;
      final FileStat stat = await file.stat();
      if (_cachedDefaultPath == path &&
          _cachedDefaultModified == stat.modified &&
          _cachedDefaultBytes != null) {
        return _cachedDefaultBytes;
      }
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      _cachedDefaultPath = path;
      _cachedDefaultModified = stat.modified;
      _cachedDefaultBytes = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<Directory> _resolveBaseDirectory() async {
    final Directory? override = testCacheDirOverride;
    if (override != null) return override;
    return getApplicationSupportDirectory();
  }

  static Future<File> _customCoverFile(String trackKey) async {
    final Directory base = await _resolveBaseDirectory();
    return File(p.join(base.path, 'custom_art', '$trackKey.jpg'));
  }

  static Future<File> _artCacheFile(String cacheKey) async {
    final Directory base = await _resolveBaseDirectory();
    return File(p.join(base.path, 'art_cache', '$cacheKey.jpg'));
  }

  static Future<Uint8List?> _readCustomCover(String trackKey) async {
    try {
      final File file = await _customCoverFile(trackKey);
      if (!await file.exists()) return null;
      final Uint8List bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<Uint8List?> _readArtCache(String cacheKey) async {
    try {
      final File file = await _artCacheFile(cacheKey);
      if (!await file.exists()) return null;
      final Uint8List bytes = await file.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _writeArtCache(String cacheKey, Uint8List bytes) async {
    try {
      final File file = await _artCacheFile(cacheKey);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(bytes, flush: true);
    } catch (_) {
      // Disk caching is best-effort.
    }
  }

  static void _putMemory(String key, Uint8List bytes) {
    if (bytes.isEmpty) return;
    _memoryCache.remove(key);
    _memoryCache[key] = bytes;
    while (_memoryCache.length > _maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  static void _evictTrackMemory(String trackKey) {
    final String prefix = 'trk:$trackKey';
    final List<String> toRemove = _memoryCache.keys
        .where((String k) => k == prefix || k.startsWith('$prefix:'))
        .toList();
    for (final String key in toRemove) {
      _memoryCache.remove(key);
    }
  }

  static String _buildSearchQuery({
    required String title,
    required String artist,
  }) {
    final String cleanTitle = title.trim();
    final String cleanArtist = artist.trim();
    final String lowerArtist = cleanArtist.toLowerCase();
    final bool usableArtist = cleanArtist.isNotEmpty &&
        lowerArtist != 'unknown' &&
        lowerArtist != '<unknown>' &&
        lowerArtist != 'unknown artist' &&
        lowerArtist != 'неизвестный исполнитель' &&
        lowerArtist != 'неизвестен';
    if (usableArtist && cleanTitle.isNotEmpty) {
      return '$cleanArtist $cleanTitle';
    }
    return cleanTitle.isNotEmpty ? cleanTitle : (usableArtist ? cleanArtist : '');
  }

  static String? _cleanHttpUrl(String? raw) {
    final String trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    return null;
  }

  static String _normalize(String input) {
    return input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String _asciiSlug(String input) {
    final String cleaned = input
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'art';
    return cleaned.length > 32 ? cleaned.substring(0, 32) : cleaned;
  }

  static String _fnv1a64Hex(List<int> bytes) {
    final BigInt offsetBasis = BigInt.parse('cbf29ce484222325', radix: 16);
    final BigInt prime = BigInt.parse('100000001b3', radix: 16);
    final BigInt mask = BigInt.parse('ffffffffffffffff', radix: 16);

    BigInt hash = offsetBasis;
    for (final int byte in bytes) {
      hash = (hash ^ BigInt.from(byte & 0xff)) & mask;
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
