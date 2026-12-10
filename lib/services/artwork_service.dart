import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:on_audio_query/on_audio_query.dart';

/// Loads embedded cover art through on_audio_query and caches the result for
/// the lifetime of the process.
///
/// The service is intentionally forgiving: a missing artwork entry, an
/// unsupported platform or a plugin error all resolve to `null` so the UI can
/// fall back to its generated neon cover.
abstract final class ArtworkService {
  static final OnAudioQuery _query = OnAudioQuery();
  static final Map<int, Future<Uint8List?>> _cache =
      <int, Future<Uint8List?>>{};

  /// `on_audio_query` only exists on Android/iOS; desktop builds have no media
  /// store to ask for artwork.
  static bool get isSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  static Future<Uint8List?> artworkFor(int songId) {
    if (!isSupported) return Future<Uint8List?>.value(null);
    return _cache.putIfAbsent(songId, () => _load(songId));
  }

  /// Drops all cached cover-art futures so subsequent lookups re-query storage.
  static void clearCache() {
    _cache.clear();
  }

  static Future<Uint8List?> _load(int songId) async {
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
}
