import 'song_model.dart';

/// A local playlist / library folder.
class Playlist {
  const Playlist({
    required this.id,
    required this.name,
    required this.trackCount,
  });

  final int id;
  final String name;
  final int trackCount;

  @override
  String toString() => 'Playlist($id, $name, $trackCount tracks)';
}

/// A song row inside a playlist. [entryId] is the playlist_songs primary key
/// and is used when removing the entry. All playback fields live in [Song].
class PlaylistSong extends Song {
  const PlaylistSong({
    required this.entryId,
    required this.trackId,
    required this.source,
    required super.id,
    required super.title,
    required super.artist,
    required super.album,
    required super.duration,
    required super.path,
    super.isDownloading = false,
  });

  final int entryId;
  final int? trackId;
  final String source;

  PlaylistSong copyWith({
    int? entryId,
    int? id,
    String? title,
    String? artist,
    String? album,
    Duration? duration,
    String? path,
    bool? isDownloading,
    int? trackId,
    String? source,
  }) {
    return PlaylistSong(
      entryId: entryId ?? this.entryId,
      trackId: trackId ?? this.trackId,
      source: source ?? this.source,
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      duration: duration ?? this.duration,
      path: path ?? this.path,
      isDownloading: isDownloading ?? this.isDownloading,
    );
  }
}
