import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Offline storage for user-edited and sidecar `.lrc` lyrics files.
///
/// App-managed `.lrc` files live under `<appSupport>/lyrics/<stableKey>.lrc`
/// and always take priority over sidecar files next to audio files and remote
/// LRCLIB lookups.
abstract final class LocalLrcService {
  /// Optional override used by unit tests to redirect reads/writes into an
  /// isolated temporary directory without touching real app storage.
  @visibleForTesting
  static Directory? testDirectoryOverride;

  /// Generates a deterministic, filesystem-safe filename stem for [artist] and
  /// [title] combining an ASCII slug with a 64-bit FNV-1a hash.
  ///
  /// Works reliably with Cyrillic, CJK, and arbitrary punctuation on both
  /// Windows and Android.
  static String stableKeyFor(String artist, String title) {
    final String normArtist = _normalize(artist);
    final String normTitle = _normalize(title);
    final String canonical = '$normArtist\u0000$normTitle';
    final String hashHex = _fnv1a64Hex(utf8.encode(canonical));

    final String slug = _asciiSlug('${normArtist}_$normTitle');
    return '${slug}_$hashHex';
  }

  /// Loads locally stored `.lrc` content if present.
  ///
  /// Lookup order:
  /// 1. App-managed `<appSupport>/lyrics/<key>.lrc`
  /// 2. Optional sidecar `<audioStem>.lrc` next to [audioFilePath]
  static Future<String?> loadLrc({
    required String artist,
    required String title,
    String? audioFilePath,
  }) async {
    try {
      final Directory dir = await _resolveLyricsDirectory();
      final File managed = File(p.join(dir.path, '${stableKeyFor(artist, title)}.lrc'));
      if (await managed.exists()) {
        final String content = await managed.readAsString(encoding: utf8);
        if (content.trim().isNotEmpty) return content;
      }
    } catch (_) {
      // Fall through to sidecar lookup.
    }

    final String? sidecar = await _loadSidecar(audioFilePath);
    if (sidecar != null && sidecar.trim().isNotEmpty) {
      return sidecar;
    }

    return null;
  }

  /// Writes [lrcContent] as UTF-8 into `<appSupport>/lyrics/<key>.lrc` and
  /// returns the saved file path.
  static Future<String> saveLrc({
    required String artist,
    required String title,
    required String lrcContent,
  }) async {
    final Directory dir = await _resolveLyricsDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final File file = File(p.join(dir.path, '${stableKeyFor(artist, title)}.lrc'));
    await file.writeAsString(lrcContent, encoding: utf8, flush: true);
    return file.path;
  }

  /// Deletes the app-managed `.lrc` file for [artist] + [title].
  ///
  /// Returns `true` if a file was deleted, `false` if none existed or deletion
  /// failed.
  static Future<bool> deleteLrc({
    required String artist,
    required String title,
  }) async {
    try {
      final Directory dir = await _resolveLyricsDirectory();
      final File file = File(p.join(dir.path, '${stableKeyFor(artist, title)}.lrc'));
      if (!await file.exists()) return false;
      await file.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<Directory> _resolveLyricsDirectory() async {
    final Directory? override = testDirectoryOverride;
    if (override != null) {
      return Directory(p.join(override.path, 'lyrics'));
    }
    final Directory support = await getApplicationSupportDirectory();
    return Directory(p.join(support.path, 'lyrics'));
  }

  static Future<String?> _loadSidecar(String? audioFilePath) async {
    final String rawPath = audioFilePath?.trim() ?? '';
    if (rawPath.isEmpty) return null;
    if (rawPath.startsWith('content://') ||
        rawPath.startsWith('http://') ||
        rawPath.startsWith('https://')) {
      return null;
    }
    try {
      final String sidecarPath = p.setExtension(rawPath, '.lrc');
      if (sidecarPath == rawPath) return null;
      final File sidecar = File(sidecarPath);
      if (!await sidecar.exists()) return null;
      return await sidecar.readAsString(encoding: utf8);
    } catch (_) {
      return null;
    }
  }

  static String _normalize(String input) {
    return input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  static String _asciiSlug(String input) {
    final String cleaned = input
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'track';
    return cleaned.length > 36 ? cleaned.substring(0, 36) : cleaned;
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
