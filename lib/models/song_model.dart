import '../utils/formatters.dart';

/// A single local audio track.
class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.path,
    this.isDownloading = false,
  });

  /// MediaStore / media library identifier.
  final int id;

  final String title;
  final String artist;
  final String album;

  /// Duration reported by the media library. May differ slightly from the
  /// duration decoded by the audio engine.
  final Duration duration;

  /// Absolute path or content URI used as the audio source.
  final String path;

  /// Whether this track is currently being downloaded
  final bool isDownloading;

  String get durationLabel => formatDuration(duration);

  Song copyWith({
    int? id,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    String? path,
    bool? isDownloading,
  }) {
    return Song(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      path: path ?? this.path,
      isDownloading: isDownloading ?? this.isDownloading,
    );
  }

  @override
  String toString() => 'Song($id, $title, $artist)';
}
