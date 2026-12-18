import '../utils/formatters.dart';

/// A single local or online audio track.
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.path,
    this.isDownloading = false,
    this.coverUrl,
    this.source,
    this.remoteId,
  });

  /// MediaStore / media library identifier (or deterministic negative ID for
  /// online tracks).
  final int id;

  final String title;
  final String artist;
  final String album;

  /// Duration reported by the media library. May differ slightly from the
  /// duration decoded by the audio engine.
  final Duration duration;

  /// Absolute file path, content URI, HTTP(S) URL, or `stream://` locator.
  final String path;

  /// Whether this track is currently being downloaded.
  final bool isDownloading;

  /// Optional remote cover artwork URL (e.g. YouTube, SoundCloud, Deezer).
  final String? coverUrl;

  /// Optional explicit origin tag: `'LOCAL'`, `'YOUTUBE'`, `'SOUNDCLOUD'`,
  /// `'DEEZER'`, `'YANDEX'`.
  final String? source;

  /// Optional provider-specific remote identifier (used to resolve streams).
  final String? remoteId;

  String get durationLabel => formatDuration(duration);

  bool get isOnlineStream =>
      path.startsWith('http://') ||
      path.startsWith('https://') ||
      path.startsWith('stream://') ||
      (remoteId != null && remoteId!.isNotEmpty);

  bool get isPlayable => path.trim().isNotEmpty || isOnlineStream;

  String get sourceTag {
    final String? explicit = source?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit.toUpperCase();
    }
    return path.trim().isEmpty ? 'YANDEX' : 'LOCAL';
  }

  /// Returns a copy with updated core fields while preserving [coverUrl] and
  /// [remoteId]. Signature intentionally stays compatible with
  /// `PlaylistSong.copyWith`.
  Song copyWith({
    int? id,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    String? path,
    bool? isDownloading,
    String? source,
  }) {
    return Song(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      path: path ?? this.path,
      isDownloading: isDownloading ?? this.isDownloading,
      coverUrl: coverUrl,
      source: source ?? this.source,
      remoteId: remoteId,
    );
  }

  /// Returns a copy with updated online streaming metadata ([coverUrl],
  /// [source], [remoteId], or resolved [path]).
  Song withOnlineMeta({
    String? coverUrl,
    String? source,
    String? remoteId,
    String? path,
  }) {
    return Song(
      id: id,
      title: title,
      artist: artist,
      album: album,
      duration: duration,
      path: path ?? this.path,
      isDownloading: isDownloading,
      coverUrl: coverUrl ?? this.coverUrl,
      source: source ?? this.source,
      remoteId: remoteId ?? this.remoteId,
    );
  }

  @override
  String toString() => 'Song($id, $title, $artist)';
}
