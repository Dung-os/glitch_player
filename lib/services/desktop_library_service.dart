import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/song_model.dart';

/// Tags read from a desktop audio file.
class TrackMetadata {
  const TrackMetadata({this.title, this.artist, this.album, this.duration});

  final String? title;
  final String? artist;
  final String? album;
  final Duration? duration;
}

/// One file remembered from a previous scan.
///
/// Tag parsing is by far the most expensive part of the desktop scan (a random
/// access read plus frame decoding per file), so a file whose modification time
/// and size did not change is rebuilt from this record instead of being parsed
/// again.
class CachedTrack {
  const CachedTrack({
    required this.modifiedMs,
    required this.size,
    this.title,
    this.artist,
    this.album,
    this.durationMs = 0,
  });

  final int modifiedMs;
  final int size;
  final String? title;
  final String? artist;
  final String? album;
  final int durationMs;

  /// Cheap equality token: a file is unchanged when both parts match.
  String get fingerprint => '$modifiedMs:$size';

  bool matches({required int modifiedMs, required int size}) =>
      this.modifiedMs == modifiedMs && this.size == size;

  TrackMetadata toMetadata() => TrackMetadata(
        title: title,
        artist: artist,
        album: album,
        duration: durationMs > 0 ? Duration(milliseconds: durationMs) : null,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'modifiedMs': modifiedMs,
        'size': size,
        'title': title,
        'artist': artist,
        'album': album,
        'durationMs': durationMs,
      };

  /// Tolerant decoder: a malformed or outdated entry is simply dropped, which
  /// costs one tag re-read instead of a failed scan.
  static CachedTrack? fromJson(Object? value) {
    if (value is! Map) return null;
    final Object? modified = value['modifiedMs'];
    final Object? size = value['size'];
    if (modified is! num || size is! num) return null;
    final Object? duration = value['durationMs'];
    return CachedTrack(
      modifiedMs: modified.toInt(),
      size: size.toInt(),
      title: value['title'] as String?,
      artist: value['artist'] as String?,
      album: value['album'] as String?,
      durationMs: duration is num ? duration.toInt() : 0,
    );
  }
}

/// Result of [DesktopLibraryService.scanWithCache].
class DesktopScanResult {
  const DesktopScanResult({
    required this.songs,
    required this.cache,
    required this.reusedCount,
    required this.parsedCount,
  });

  final List<Song> songs;

  /// Fresh record per file, ready to be persisted for the next scan.
  final Map<String, CachedTrack> cache;

  final int reusedCount;
  final int parsedCount;

  int get totalCount => songs.length;
}

/// Filesystem music library for Windows/Linux/macOS.
///
/// `on_audio_query` is an Android/iOS media-store wrapper, so on desktop the
/// library is built by walking a folder and reading tags directly: ID3v2 for
/// MP3, STREAMINFO + Vorbis comments for FLAC. Anything unreadable falls back to
/// the file name, which keeps the player usable without extra dependencies.
abstract final class DesktopLibraryService {
  static const Set<String> supportedExtensions = <String>{
    'mp3',
    'flac',
    'wav',
    'm4a',
    'aac',
    'ogg',
    'opus',
    'wma',
    'aiff',
    'm4b',
  };

  static const List<String> _preferredFolderNames = <String>[
    'Music',
    'Музыка',
    'Downloads',
  ];

  /// First existing music folder for the current user, or `null`.
  static Future<Directory?> defaultDirectory() async {
    final List<String> candidates = <String>[];
    try {
      final String? home =
          Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        for (final String folder in _preferredFolderNames) {
          candidates.add(p.join(home, folder));
        }
        candidates.add(p.join(home, 'Downloads', 'Music'));
      }
      final Directory documents = await getApplicationDocumentsDirectory();
      candidates.add(documents.path);
    } catch (_) {
      // Path provider is optional here; the home folder alone is enough.
    }

    for (final String candidate in candidates) {
      final Directory directory = Directory(candidate);
      if (await directory.exists()) return directory;
    }
    return null;
  }

  /// Recursively collects playable files below [directoryPath].
  static Future<List<Song>> scan(String directoryPath) async {
    return (await scanWithCache(directoryPath)).songs;
  }

  /// Same walk as [scan], but reuses [previousCache] so unchanged files keep
  /// their already parsed tags. The returned [DesktopScanResult.cache] replaces
  /// the previous one, which also prunes files that disappeared from disk.
  static Future<DesktopScanResult> scanWithCache(
    String directoryPath, {
    Map<String, CachedTrack> previousCache = const <String, CachedTrack>{},
  }) async {
    final List<File> files = await _collectFiles(directoryPath);
    final Map<String, CachedTrack> cache = <String, CachedTrack>{};
    final List<Song> songs = <Song>[];
    int reused = 0;
    int parsed = 0;

    for (final File file in files) {
      final String extension =
          p.extension(file.path).replaceFirst('.', '').toLowerCase();
      if (!supportedExtensions.contains(extension)) continue;

      final FileStat stat = await file.stat();
      final int modifiedMs = stat.modified.millisecondsSinceEpoch;
      final int size = stat.size;
      final CachedTrack? previous = previousCache[file.path];

      final TrackMetadata metadata;
      if (previous != null &&
          previous.matches(modifiedMs: modifiedMs, size: size)) {
        metadata = previous.toMetadata();
        reused++;
      } else {
        metadata = await readMetadata(file);
        parsed++;
      }

      songs.add(_songFor(file.path, metadata));
      cache[file.path] = CachedTrack(
        modifiedMs: modifiedMs,
        size: size,
        title: metadata.title,
        artist: metadata.artist,
        album: metadata.album,
        durationMs: metadata.duration?.inMilliseconds ?? 0,
      );
    }

    songs.sort(
      (Song a, Song b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    );
    return DesktopScanResult(
      songs: songs,
      cache: cache,
      reusedCount: reused,
      parsedCount: parsed,
    );
  }

  static Future<List<File>> _collectFiles(String directoryPath) async {
    final Directory root = Directory(directoryPath);
    if (!await root.exists()) return <File>[];

    final List<File> files = <File>[];
    try {
      await for (final FileSystemEntity entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File) files.add(entity);
      }
    } catch (_) {
      // Unreadable subfolder: keep whatever was collected so far.
    }
    return files;
  }

  static Song _songFor(String path, TrackMetadata metadata) {
    return Song(
      id: idForPath(path),
      title: _orFallback(metadata.title, p.basenameWithoutExtension(path)),
      artist: _orFallback(metadata.artist, 'UNKNOWN ARTIST'),
      album: _orFallback(
        metadata.album,
        p.basename(p.dirname(path)).isEmpty
            ? 'UNKNOWN ALBUM'
            : p.basename(p.dirname(path)),
      ),
      duration: metadata.duration ?? Duration.zero,
      path: path,
    );
  }

  static String _orFallback(String? value, String fallback) {
    final String? trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return fallback;
    return trimmed;
  }

  /// Stable 31-bit id for a path (used for artwork lookups and queue identity).
  static int idForPath(String path) {
    int hash = 0x811C9DC5;
    for (final int unit in path.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7FFFFFFF;
    }
    return hash == 0 ? 1 : hash;
  }

  static Future<TrackMetadata> readMetadata(File file) async {
    final String extension = p.extension(file.path).toLowerCase();
    try {
      if (extension == '.mp3') return await _readMp3(file);
      if (extension == '.flac') return await _readFlac(file);
      return const TrackMetadata();
    } catch (_) {
      return const TrackMetadata();
    }
  }

  // ---------------------------------------------------------------------------
  // MP3: ID3v2 frames for the tags, frame headers for the duration.
  // ---------------------------------------------------------------------------

  static const List<int> _mpeg1Bitrates = <int>[
    0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320,
  ];
  static const List<int> _mpeg2Bitrates = <int>[
    0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160,
  ];
  static const List<int> _mpeg1Rates = <int>[44100, 48000, 32000];
  static const List<int> _mpeg2Rates = <int>[22050, 24000, 16000];
  static const List<int> _mpeg25Rates = <int>[11025, 12000, 8000];

  static Future<TrackMetadata> _readMp3(File file) async {
    final RandomAccessFile handle = await file.open();
    try {
      final int length = await file.length();
      final Uint8List header = await _readAt(handle, 0, 10);

      String? title;
      String? artist;
      String? album;
      Duration? duration;
      int audioStart = 0;

      if (header.length >= 10 && _text(header, 0, 3) == 'ID3') {
        final int tagSize = _syncSafe(header, 6);
        final int total = tagSize + 10;
        final Uint8List tag = await _readAt(
          handle,
          0,
          total > 4 * 1024 * 1024 ? 4 * 1024 * 1024 : total,
        );
        final Map<String, String> frames = _parseId3Frames(tag);
        title = frames['TIT2'];
        artist = frames['TPE1'];
        album = frames['TALB'];
        final int? taggedLength = int.tryParse(frames['TLEN']?.trim() ?? '');
        if (taggedLength != null && taggedLength > 0) {
          duration = Duration(milliseconds: taggedLength);
        }
        audioStart = total;
      }

      duration ??= await _mp3Duration(handle, audioStart, length);
      return TrackMetadata(
        title: title,
        artist: artist,
        album: album,
        duration: duration,
      );
    } finally {
      await handle.close();
    }
  }

  static Future<Duration?> _mp3Duration(
    RandomAccessFile handle,
    int start,
    int fileLength,
  ) async {
    const int window = 256 * 1024;
    final Uint8List data = await _readAt(handle, start, window);
    if (data.length < 4) return null;

    for (int index = 0; index + 4 <= data.length; index++) {
      if (data[index] != 0xFF || (data[index + 1] & 0xE0) != 0xE0) continue;

      final int versionBits = (data[index + 1] >> 3) & 0x03;
      final int layerBits = (data[index + 1] >> 1) & 0x03;
      final int bitrateIndex = (data[index + 2] >> 4) & 0x0F;
      final int sampleIndex = (data[index + 2] >> 2) & 0x03;
      final int channelMode = (data[index + 3] >> 6) & 0x03;

      if (versionBits == 1 || layerBits == 0) continue;
      if (bitrateIndex == 0 || bitrateIndex == 0x0F || sampleIndex == 3) continue;

      final bool mpeg1 = versionBits == 3;
      final List<int> bitrateTable = mpeg1
          ? _mpeg1Bitrates
          : _mpeg2Bitrates;
      final int bitrate = bitrateTable[bitrateIndex] * 1000;
      if (bitrate <= 0) continue;

      final int sampleRate = switch (versionBits) {
        3 => _mpeg1Rates[sampleIndex],
        2 => _mpeg2Rates[sampleIndex],
        _ => _mpeg25Rates[sampleIndex],
      };
      if (sampleRate <= 0) continue;

      final bool mono = channelMode == 3;
      final int sideInfo = switch ((mpeg1, mono)) {
        (true, true) => 17,
        (true, false) => 32,
        (false, true) => 9,
        (false, false) => 17,
      };

      // Xing/Info header: exact frame count for VBR files.
      final int xingOffset = index + 4 + sideInfo;
      if (xingOffset + 12 <= data.length) {
        final String marker = _text(data, xingOffset, 4);
        if (marker == 'Xing' || marker == 'Info') {
          final int flags = _uint32(data, xingOffset + 4);
          if ((flags & 0x01) != 0) {
            final int frames = _uint32(data, xingOffset + 8);
            final int samplesPerFrame = mpeg1 ? 1152 : 576;
            if (frames > 0) {
              final double seconds =
                  frames * samplesPerFrame / sampleRate;
              return Duration(microseconds: (seconds * 1000000).round());
            }
          }
        }
      }

      // Constant-bitrate estimate from the first frame to the end of file.
      final int audioBytes = fileLength - (start + index);
      if (audioBytes <= 0) return null;
      final double seconds = audioBytes * 8 / bitrate;
      return Duration(microseconds: (seconds * 1000000).round());
    }
    return null;
  }

  static Map<String, String> _parseId3Frames(Uint8List tag) {
    final Map<String, String> result = <String, String>{};
    if (tag.length < 10) return result;

    final int majorVersion = tag[3];
    const Set<String> wanted = <String>{'TIT2', 'TPE1', 'TALB', 'TLEN'};
    int offset = 10;

    // Extended header (v2.3/v2.4) sits between the tag header and the frames.
    if ((tag[5] & 0x40) != 0 && offset + 4 <= tag.length) {
      offset += majorVersion >= 4 ? _syncSafe(tag, offset) : _uint32(tag, offset);
    }

    while (offset + 10 <= tag.length) {
      final String id = _text(tag, offset, 4);
      if (!RegExp(r'^[A-Z0-9]{4}$').hasMatch(id)) break;

      final int size = majorVersion >= 4
          ? _syncSafe(tag, offset + 4)
          : _uint32(tag, offset + 4);
      if (size <= 0 || offset + 10 + size > tag.length) break;

      if (wanted.contains(id)) {
        final String? value = _decodeTextFrame(
          tag.sublist(offset + 10, offset + 10 + size),
        );
        if (value != null && value.isNotEmpty) result[id] = value;
      }
      offset += 10 + size;
    }
    return result;
  }

  static String? _decodeTextFrame(Uint8List body) {
    if (body.isEmpty) return null;
    final int encoding = body[0];
    final Uint8List payload = body.sublist(1);

    final String text = switch (encoding) {
      0 => latin1.decode(payload, allowInvalid: true),
      1 => _decodeUtf16(payload),
      2 => _decodeUtf16(payload, littleEndianOverride: false),
      3 => utf8.decode(payload, allowMalformed: true),
      _ => '',
    };
    final String cleaned = text.replaceAll('\u0000', '').trim();
    return cleaned.isEmpty ? null : cleaned;
  }

  static String _decodeUtf16(
    Uint8List bytes, {
    bool? littleEndianOverride,
  }) {
    int start = 0;
    bool little = littleEndianOverride ?? true;
    if (littleEndianOverride == null && bytes.length >= 2) {
      if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
        start = 2;
      } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
        start = 2;
        little = false;
      }
    }

    final int available = bytes.length - start;
    if (available < 2) return '';
    final Uint8List even = Uint8List(available - available % 2);
    even.setRange(0, even.length, bytes, start);
    final ByteData data = ByteData.sublistView(even);

    final StringBuffer buffer = StringBuffer();
    for (int index = 0; index + 2 <= even.length; index += 2) {
      buffer.writeCharCode(
        data.getUint16(index, little ? Endian.little : Endian.big),
      );
    }
    return buffer.toString();
  }

  // ---------------------------------------------------------------------------
  // FLAC: STREAMINFO for the duration, Vorbis comments for the tags.
  // ---------------------------------------------------------------------------

  static Future<TrackMetadata> _readFlac(File file) async {
    final RandomAccessFile handle = await file.open();
    try {
      final Uint8List magic = await _readAt(handle, 0, 4);
      if (_text(magic, 0, 4) != 'fLaC') return const TrackMetadata();

      String? title;
      String? artist;
      String? album;
      Duration? duration;
      int offset = 4;

      while (offset + 4 <= await file.length()) {
        final Uint8List header = await _readAt(handle, offset, 4);
        if (header.length < 4) break;

        final bool last = (header[0] & 0x80) != 0;
        final int type = header[0] & 0x7F;
        final int size = (header[1] << 16) | (header[2] << 8) | header[3];
        offset += 4;
        if (size < 0 || offset + size > await file.length()) break;

        if (type == 0 && size >= 34) {
          final Uint8List info = await _readAt(handle, offset, size);
          if (info.length >= 18) {
            final int sampleRate = ((info[10] & 0xFF) << 12) |
                ((info[11] & 0xFF) << 4) |
                ((info[12] & 0xF0) >> 4);
            final int totalSamples = ((info[13] & 0x0F) << 32) |
                ((info[14] & 0xFF) << 24) |
                ((info[15] & 0xFF) << 16) |
                ((info[16] & 0xFF) << 8) |
                (info[17] & 0xFF);
            if (sampleRate > 0 && totalSamples > 0) {
              duration = Duration(
                microseconds: (totalSamples * 1000000 / sampleRate).round(),
              );
            }
          }
        } else if (type == 4 && size > 8) {
          final Map<String, String> tags = _parseVorbisComments(
            await _readAt(handle, offset, size),
          );
          title = tags['TITLE'];
          artist = tags['ARTIST'];
          album = tags['ALBUM'];
        }

        offset += size;
        if (last) break;
      }

      return TrackMetadata(
        title: title,
        artist: artist,
        album: album,
        duration: duration,
      );
    } finally {
      await handle.close();
    }
  }

  static Map<String, String> _parseVorbisComments(Uint8List data) {
    final Map<String, String> result = <String, String>{};
    if (data.length < 8) return result;

    final ByteData view = ByteData.sublistView(data);
    int offset = 0;
    final int vendorLength = view.getUint32(0, Endian.little);
    offset = 4 + vendorLength;
    if (offset + 4 > data.length) return result;

    final int count = view.getUint32(offset, Endian.little);
    offset += 4;

    for (int index = 0; index < count && offset + 4 <= data.length; index++) {
      final int length = view.getUint32(offset, Endian.little);
      offset += 4;
      if (length <= 0 || offset + length > data.length) break;

      final String entry = utf8.decode(
        data.sublist(offset, offset + length),
        allowMalformed: true,
      );
      offset += length;

      final int separator = entry.indexOf('=');
      if (separator <= 0) continue;
      result[entry.substring(0, separator).toUpperCase()] =
          entry.substring(separator + 1);
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  static Future<Uint8List> _readAt(
    RandomAccessFile handle,
    int offset,
    int count,
  ) async {
    if (count <= 0) return Uint8List(0);
    await handle.setPosition(offset);
    final Uint8List buffer = Uint8List(count);
    int read = 0;
    while (read < count) {
      final int chunk = await handle.readInto(buffer, read, count);
      if (chunk <= 0) break;
      read += chunk;
    }
    return read == count ? buffer : Uint8List.sublistView(buffer, 0, read);
  }

  static String _text(Uint8List data, int offset, int length) {
    if (offset < 0 || offset + length > data.length) return '';
    return String.fromCharCodes(data.sublist(offset, offset + length));
  }

  static int _uint32(Uint8List data, int offset) {
    if (offset + 4 > data.length) return 0;
    return (data[offset] << 24) |
        (data[offset + 1] << 16) |
        (data[offset + 2] << 8) |
        data[offset + 3];
  }

  static int _syncSafe(Uint8List data, int offset) {
    if (offset + 4 > data.length) return 0;
    return ((data[offset] & 0x7F) << 21) |
        ((data[offset + 1] & 0x7F) << 14) |
        ((data[offset + 2] & 0x7F) << 7) |
        (data[offset + 3] & 0x7F);
  }
}
