import 'package:flutter/foundation.dart';

import 'song_model.dart';

/// Aggregated listening telemetry for a single track derived from `play_history`.
@immutable
class TrackPlaySignal {
  const TrackPlaySignal({
    required this.songId,
    required this.title,
    required this.artist,
    required this.playCount,
    required this.completedCount,
    required this.skipCount,
    required this.nightPlayCount,
    required this.totalListenedMs,
    this.lastPlayedAt,
  });

  final int songId;
  final String title;
  final String artist;
  final int playCount;
  final int completedCount;

  /// Number of plays where `completed == 0 && duration_ms < 30000`.
  final int skipCount;

  /// Number of plays recorded between 21:00 and 05:59 (`hour >= 21 || hour <= 5`).
  final int nightPlayCount;

  final int totalListenedMs;
  final DateTime? lastPlayedAt;

  /// Canonical lookup key independent of filesystem/MediaStore ID shifts.
  static String normalizedTrackKey(String title, String artist) =>
      '${title.trim().toLowerCase()}|${artist.trim().toLowerCase()}';

  /// Lookup key scoped to a numeric `Song.id`.
  static String songIdKey(int songId) => 'id:$songId';

  String get normalizedKey => normalizedTrackKey(title, artist);

  double get completionRatio =>
      playCount > 0 ? (completedCount / playCount).clamp(0.0, 1.0) : 0.0;

  double get skipRatio =>
      playCount > 0 ? (skipCount / playCount).clamp(0.0, 1.0) : 0.0;

  double get nightRatio =>
      playCount > 0 ? (nightPlayCount / playCount).clamp(0.0, 1.0) : 0.0;

  TrackPlaySignal copyWith({
    int? songId,
    String? title,
    String? artist,
    int? playCount,
    int? completedCount,
    int? skipCount,
    int? nightPlayCount,
    int? totalListenedMs,
    DateTime? lastPlayedAt,
  }) {
    return TrackPlaySignal(
      songId: songId ?? this.songId,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      playCount: playCount ?? this.playCount,
      completedCount: completedCount ?? this.completedCount,
      skipCount: skipCount ?? this.skipCount,
      nightPlayCount: nightPlayCount ?? this.nightPlayCount,
      totalListenedMs: totalListenedMs ?? this.totalListenedMs,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
    );
  }
}

/// Deduplicated entry returned by `DbHelper.getRecentPlays`.
@immutable
class RecentPlayEntry {
  const RecentPlayEntry({
    required this.songId,
    required this.title,
    required this.artist,
    required this.playedAt,
  });

  final int songId;
  final String title;
  final String artist;
  final DateTime playedAt;

  String get normalizedKey => TrackPlaySignal.normalizedTrackKey(title, artist);
}

/// Cyberdeck listener progression computed from listening history counters.
@immutable
class ListenerLevelStats {
  const ListenerLevelStats({
    required this.totalPlays,
    required this.completedPlays,
    required this.totalListenedMs,
    required this.level,
    required this.rankTitle,
    required this.currentXp,
    required this.nextLevelXp,
    required this.totalXp,
    required this.progress,
  });

  static const ListenerLevelStats empty = ListenerLevelStats(
    totalPlays: 0,
    completedPlays: 0,
    totalListenedMs: 0,
    level: 1,
    rankTitle: 'SIGNAL_INIT',
    currentXp: 0,
    nextLevelXp: 100,
    totalXp: 0,
    progress: 0.0,
  );

  final int totalPlays;
  final int completedPlays;
  final int totalListenedMs;
  final int level;
  final String rankTitle;

  /// XP accumulated within the current level (`0 .. nextLevelXp - 1`).
  final int currentXp;

  /// XP required to advance from [level] to `level + 1`.
  final int nextLevelXp;

  /// Lifetime cumulative XP.
  final int totalXp;

  /// Normalized `0.0..1.0` progress toward the next level.
  final double progress;

  /// Pure deterministic calculator so progression math can be verified without
  /// touching SQLite.
  factory ListenerLevelStats.fromCounts({
    required int totalPlays,
    required int completedPlays,
    required int totalListenedMs,
  }) {
    final int safePlays = totalPlays < 0 ? 0 : totalPlays;
    final int safeCompleted = completedPlays < 0 ? 0 : completedPlays;
    final int safeMs = totalListenedMs < 0 ? 0 : totalListenedMs;

    final int listenedMinutes = safeMs ~/ 60000;
    final int totalXp =
        safePlays * 10 + safeCompleted * 15 + listenedMinutes * 2;

    int level = 1;
    int remainingXp = totalXp;
    int stepXp = xpForLevelStep(level);

    while (remainingXp >= stepXp) {
      remainingXp -= stepXp;
      level++;
      stepXp = xpForLevelStep(level);
    }

    final double progress =
        stepXp > 0 ? (remainingXp / stepXp).clamp(0.0, 1.0) : 0.0;

    return ListenerLevelStats(
      totalPlays: safePlays,
      completedPlays: safeCompleted,
      totalListenedMs: safeMs,
      level: level,
      rankTitle: rankTitleForLevel(level),
      currentXp: remainingXp,
      nextLevelXp: stepXp,
      totalXp: totalXp,
      progress: progress,
    );
  }

  /// XP step required to advance out of [level].
  static int xpForLevelStep(int level) => 100 + (level - 1) * 50;

  /// Cyber-rank milestone mapping for [level].
  static String rankTitleForLevel(int level) {
    if (level >= 12) return 'NIGHT_CITY_LEGEND';
    if (level >= 8) return 'BLACKWALL_GHOST';
    if (level >= 5) return 'NEON_PHANTOM';
    if (level >= 3) return 'DATA_RUNNER';
    if (level >= 2) return 'STREET_DECKER';
    return 'SIGNAL_INIT';
  }
}

/// Categories of auto-generated recommendations produced by `GlitchWaveEngine`.
enum SmartMixType {
  glitchWave,
  forYou,
  nightVibe,
  forgottenHits,
  trackRadio,
}

/// An auto-generated playlist / radio stream ready for immediate playback.
@immutable
class SmartMix {
  const SmartMix({
    required this.id,
    required this.type,
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.artistPreview,
    required this.tracks,
  });

  final String id;
  final SmartMixType type;
  final String title;
  final String subtitle;
  final String tag;
  final List<String> artistPreview;
  final List<Song> tracks;

  bool get isEmpty => tracks.isEmpty;
  bool get isNotEmpty => tracks.isNotEmpty;
  int get trackCount => tracks.length;
  Song? get coverSong => tracks.isEmpty ? null : tracks.first;
}

/// Mixed track & artist recommendations anchored to the listener's top artists.
@immutable
class SimilarArtistsBundle {
  const SimilarArtistsBundle({
    required this.seedArtists,
    required this.tracks,
    required this.artists,
  });

  static const SimilarArtistsBundle empty = SimilarArtistsBundle(
    seedArtists: <String>[],
    tracks: <Song>[],
    artists: <String>[],
  );

  final List<String> seedArtists;
  final List<Song> tracks;
  final List<String> artists;

  bool get isEmpty => tracks.isEmpty && artists.isEmpty;
  bool get isNotEmpty => !isEmpty;

  String get headerTitle {
    if (seedArtists.isEmpty) return 'ПОХОЖЕ НА ВАШ ВКУС';
    return 'ПОХОЖЕ НА ${seedArtists.take(3).join(', ').toUpperCase()}';
  }
}
