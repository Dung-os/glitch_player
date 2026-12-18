import 'dart:math' as math;

import '../models/smart_mix.dart';
import '../models/song_model.dart';
import 'db_helper.dart';

/// Pure, deterministic, zero-DB recommendation engine powering Glitch Wave,
/// themed auto-mixes, track radio, and similar-artist discovery.
///
/// Every entry point enforces two invariants:
/// 1. Non-playable tracks (`song.path.trim().isEmpty`, e.g. unresolved
///    `STREAM / YANDEX` stubs) are always excluded.
/// 2. Disliked tracks (`dislikedKeys.contains(DbHelper.favoriteKey(song))`)
///    are always excluded.
abstract final class GlitchWaveEngine {
  static const double _favoriteBoost = 35.0;
  static const double _completedPlayWeight = 12.0;
  static const double _artistAffinityMax = 10.0;
  static const double _skipPenaltyWeight = 15.0;
  static const double _maxRecencyPenalty = 8.0;
  static const double _recencyWindowHours = 6.0;
  static const Duration _forgottenThreshold = Duration(days: 14);
  static const Duration _atmosphericThreshold = Duration(minutes: 3);

  /// Primary infinite-feel personalized radio stream (`МОЯ ГЛИТЧ-ВОЛНА`).
  static SmartMix buildGlitchWave({
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    int maxTracks = 40,
    int? seed,
    DateTime? now,
  }) {
    final DateTime effectiveNow = now ?? DateTime.now();
    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    if (playable.isEmpty || maxTracks <= 0) {
      return const SmartMix(
        id: 'glitch_wave',
        type: SmartMixType.glitchWave,
        title: 'МОЯ ГЛИТЧ-ВОЛНА',
        subtitle: 'МОЙ ВКУС // УМНЫЙ ПОТОК',
        tag: 'WAVE // AUTO',
        artistPreview: <String>[],
        tracks: <Song>[],
      );
    }

    final Map<String, double> artistAffinity = _computeArtistAffinity(
      playable: playable,
      favoriteKeys: favoriteKeys,
      signals: signals,
    );
    final math.Random rng = math.Random(_resolveSeed(seed, effectiveNow, 101));

    final List<_ScoredSong> scored = playable.map((Song song) {
      final TrackPlaySignal? signal = _signalFor(song, signals);
      final double base = _baseAffinityScore(
        song: song,
        favoriteKeys: favoriteKeys,
        signal: signal,
        artistAffinity: artistAffinity,
        now: effectiveNow,
      );
      final double artistBonus = artistAffinity[_normArtist(song.artist)] ?? 0;
      // Gentle discovery lift for unplayed tracks from artists the user likes.
      final double discoveryLift =
          (signal == null && artistBonus >= 5.0) ? 5.0 : 0.0;
      final double jitter = rng.nextDouble() * 1.8;
      return _ScoredSong(song, base + discoveryLift + jitter);
    }).toList();

    final List<Song> ordered = _sortAndAntiCluster(scored, maxTracks);

    return SmartMix(
      id: 'glitch_wave',
      type: SmartMixType.glitchWave,
      title: 'МОЯ ГЛИТЧ-ВОЛНА',
      subtitle: 'МОЙ ВКУС // УМНЫЙ ПОТОК',
      tag: 'WAVE // AUTO',
      artistPreview: _extractArtistPreview(ordered),
      tracks: ordered,
    );
  }

  /// Personalized mix blending top affinity tracks with discovery from
  /// favorite/high-completion artists (`ДЛЯ ВАС`).
  static SmartMix buildForYouMix({
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    int maxTracks = 25,
    int? seed,
    DateTime? now,
  }) {
    final DateTime effectiveNow = now ?? DateTime.now();
    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    if (playable.isEmpty || maxTracks <= 0) {
      return const SmartMix(
        id: 'for_you',
        type: SmartMixType.forYou,
        title: 'ДЛЯ ВАС',
        subtitle: 'ЛЮБИМЫЕ ТРЕКИ И АРТИСТЫ',
        tag: 'FOR YOU',
        artistPreview: <String>[],
        tracks: <Song>[],
      );
    }

    final Map<String, double> artistAffinity = _computeArtistAffinity(
      playable: playable,
      favoriteKeys: favoriteKeys,
      signals: signals,
    );
    final math.Random rng = math.Random(_resolveSeed(seed, effectiveNow, 202));

    final List<_ScoredSong> scored = playable.map((Song song) {
      final TrackPlaySignal? signal = _signalFor(song, signals);
      final double base = _baseAffinityScore(
        song: song,
        favoriteKeys: favoriteKeys,
        signal: signal,
        artistAffinity: artistAffinity,
        now: effectiveNow,
      );
      final double artistBonus = artistAffinity[_normArtist(song.artist)] ?? 0;
      final double discoveryBoost =
          (signal == null || signal.playCount <= 1) && artistBonus >= 5.0
              ? 12.0
              : 0.0;
      final double completionBonus =
          signal != null && signal.completedCount > 0
              ? 6.0 * signal.completionRatio
              : 0.0;
      final double jitter = rng.nextDouble() * 1.2;
      return _ScoredSong(song, base + discoveryBoost + completionBonus + jitter);
    }).toList();

    final List<Song> ordered = _sortAndAntiCluster(scored, maxTracks);

    return SmartMix(
      id: 'for_you',
      type: SmartMixType.forYou,
      title: 'ДЛЯ ВАС',
      subtitle: 'ЛЮБИМЫЕ ТРЕКИ И АРТИСТЫ',
      tag: 'FOR YOU',
      artistPreview: _extractArtistPreview(ordered),
      tracks: ordered,
    );
  }

  /// Late-night mix (`НОЧНОЙ ВАЙБ`) heavily favoring tracks played between
  /// 21:00 and 05:59, falling back gracefully to atmospheric `>= 3 min` tracks
  /// when night history is sparse.
  static SmartMix buildNightVibeMix({
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    int maxTracks = 25,
    int? seed,
    DateTime? now,
  }) {
    final DateTime effectiveNow = now ?? DateTime.now();
    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    if (playable.isEmpty || maxTracks <= 0) {
      return const SmartMix(
        id: 'night_vibe',
        type: SmartMixType.nightVibe,
        title: 'НОЧНОЙ ВАЙБ',
        subtitle: '21:00–05:00 // ПОЗДНИЙ ЭФИР',
        tag: 'NIGHT // 21-05',
        artistPreview: <String>[],
        tracks: <Song>[],
      );
    }

    final Map<String, double> artistAffinity = _computeArtistAffinity(
      playable: playable,
      favoriteKeys: favoriteKeys,
      signals: signals,
    );
    final math.Random rng = math.Random(_resolveSeed(seed, effectiveNow, 303));

    final List<_ScoredSong> scored = playable.map((Song song) {
      final TrackPlaySignal? signal = _signalFor(song, signals);
      final bool isFav = favoriteKeys.contains(DbHelper.favoriteKey(song));
      double score = 0.0;

      if (signal != null && signal.nightPlayCount > 0) {
        score += 36.0 * signal.nightPlayCount;
        score += 20.0 * signal.nightRatio;
      }

      if (song.duration >= _atmosphericThreshold) {
        score += 14.0;
        if (song.duration >= const Duration(minutes: 4)) {
          score += 4.0;
        }
      } else if (song.duration > Duration.zero &&
          song.duration < const Duration(minutes: 2)) {
        score -= 4.0;
      }

      if (isFav) score += 12.0;
      if (signal != null) {
        score += 4.0 * signal.completedCount;
        score -= _skipPenaltyWeight * signal.skipCount;
      }
      score += (artistAffinity[_normArtist(song.artist)] ?? 0) * 0.5;
      score += rng.nextDouble() * 1.2;

      return _ScoredSong(song, score);
    }).toList();

    final List<Song> ordered = _sortAndAntiCluster(scored, maxTracks);

    return SmartMix(
      id: 'night_vibe',
      type: SmartMixType.nightVibe,
      title: 'НОЧНОЙ ВАЙБ',
      subtitle: '21:00–05:00 // ПОЗДНИЙ ЭФИР',
      tag: 'NIGHT // 21-05',
      artistPreview: _extractArtistPreview(ordered),
      tracks: ordered,
    );
  }

  /// Rediscovery mix (`ЗАБЫТЫЕ ХИТЫ`) surfacing favorites and heavily played
  /// tracks not played for 14+ days, with a graceful fallback to
  /// least-recently-played favorites/tracks when history is fresh.
  static SmartMix buildForgottenHitsMix({
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    int maxTracks = 25,
    int? seed,
    DateTime? now,
  }) {
    final DateTime effectiveNow = now ?? DateTime.now();
    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    if (playable.isEmpty || maxTracks <= 0) {
      return const SmartMix(
        id: 'forgotten_hits',
        type: SmartMixType.forgottenHits,
        title: 'ЗАБЫТЫЕ ХИТЫ',
        subtitle: 'ДАВНО НЕ ЗВУЧАЛИ // 14+ ДНЕЙ',
        tag: 'ARCHIVE // 14D+',
        artistPreview: <String>[],
        tracks: <Song>[],
      );
    }

    final Map<String, double> artistAffinity = _computeArtistAffinity(
      playable: playable,
      favoriteKeys: favoriteKeys,
      signals: signals,
    );
    final math.Random rng = math.Random(_resolveSeed(seed, effectiveNow, 404));

    final List<_ScoredSong> scored = playable.map((Song song) {
      final TrackPlaySignal? signal = _signalFor(song, signals);
      final bool isFav = favoriteKeys.contains(DbHelper.favoriteKey(song));
      final DateTime? lastPlayed = signal?.lastPlayedAt;
      final Duration? elapsed =
          lastPlayed == null ? null : effectiveNow.difference(lastPlayed);

      double score = 0.0;

      final bool isForgottenHit = signal != null &&
          elapsed != null &&
          elapsed >= _forgottenThreshold &&
          (signal.playCount > 0 || isFav);

      if (isForgottenHit) {
        final double daysSince =
            math.min(elapsed.inHours / 24.0, 180.0).clamp(14.0, 180.0);
        score += 120.0;
        if (isFav) score += _favoriteBoost;
        score += _completedPlayWeight * signal.completedCount;
        score += 5.0 * signal.playCount;
        score += daysSince * 0.3;
        score -= _skipPenaltyWeight * signal.skipCount;
      } else if (signal == null && isFav) {
        // Favorite with no recent history gets strong fallback placement.
        score += 55.0;
      } else if (signal != null && elapsed != null) {
        // Played within the last 14 days: older plays rank ahead of today's.
        final double daysSince = (elapsed.inHours / 24.0).clamp(0.0, 14.0);
        score += 15.0 + daysSince * 2.5;
        if (isFav) score += 25.0;
        score += 5.0 * signal.completedCount;
        score -= _skipPenaltyWeight * signal.skipCount;
      } else {
        // Unplayed non-favorite fallback.
        score += 5.0 + (artistAffinity[_normArtist(song.artist)] ?? 0);
      }

      score += rng.nextDouble() * 1.2;
      return _ScoredSong(song, score);
    }).toList();

    final List<Song> ordered = _sortAndAntiCluster(scored, maxTracks);

    return SmartMix(
      id: 'forgotten_hits',
      type: SmartMixType.forgottenHits,
      title: 'ЗАБЫТЫЕ ХИТЫ',
      subtitle: 'ДАВНО НЕ ЗВУЧАЛИ // 14+ ДНЕЙ',
      tag: 'ARCHIVE // 14D+',
      artistPreview: _extractArtistPreview(ordered),
      tracks: ordered,
    );
  }

  /// Seed-based radio (`ВКУС ПО ТРЕКУ`) prioritizing same artist > same album
  /// > closest duration while honoring playable and dislike invariants.
  static SmartMix buildTrackRadio(
    Song seedTrack, {
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    int maxTracks = 25,
    int? seed,
    DateTime? now,
  }) {
    final DateTime effectiveNow = now ?? DateTime.now();
    final String seedSubtitle = seedTrack.title.trim().isNotEmpty
        ? seedTrack.title.trim().toUpperCase()
        : seedTrack.artist.trim().toUpperCase();

    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    if (playable.isEmpty || maxTracks <= 0) {
      return SmartMix(
        id: 'track_radio_${seedTrack.id}',
        type: SmartMixType.trackRadio,
        title: 'ВКУС ПО ТРЕКУ',
        subtitle: seedSubtitle,
        tag: 'RADIO // SEED',
        artistPreview: const <String>[],
        tracks: const <Song>[],
      );
    }

    final String seedKey = DbHelper.favoriteKey(seedTrack);
    final List<Song> withoutSeed = playable
        .where((Song s) => DbHelper.favoriteKey(s) != seedKey)
        .toList(growable: false);
    final List<Song> candidates =
        withoutSeed.isNotEmpty ? withoutSeed : playable;

    final String seedArtist = _normArtist(seedTrack.artist);
    final String seedAlbum = _normAlbum(seedTrack.album);
    final int seedDurationMs = seedTrack.duration.inMilliseconds;
    final math.Random rng = math.Random(_resolveSeed(seed, effectiveNow, 505));

    final List<_ScoredSong> scored = candidates.map((Song song) {
      final TrackPlaySignal? signal = _signalFor(song, signals);
      final bool isFav = favoriteKeys.contains(DbHelper.favoriteKey(song));
      double score = 0.0;

      final String candidateArtist = _normArtist(song.artist);
      final String candidateAlbum = _normAlbum(song.album);

      if (!_isUnknownName(seedArtist) && candidateArtist == seedArtist) {
        score += 65.0;
      }
      if (!_isUnknownName(seedAlbum) && candidateAlbum == seedAlbum) {
        score += 32.0;
      }
      if (seedDurationMs > 0 && song.duration.inMilliseconds > 0) {
        final double diffSec =
            (seedDurationMs - song.duration.inMilliseconds).abs() / 1000.0;
        score += 20.0 * math.exp(-diffSec / 90.0);
      }

      // Mild taste tie-breaker that never overrides artist > album hierarchy.
      if (isFav) score += 6.0;
      if (signal != null) {
        score += math.min(signal.completedCount * 1.5, 6.0);
        score -= _skipPenaltyWeight * signal.skipCount;
      }
      score += rng.nextDouble() * 0.5;

      return _ScoredSong(song, score);
    }).toList();

    final List<Song> ordered = _sortAndAntiCluster(scored, maxTracks);

    return SmartMix(
      id: 'track_radio_${seedTrack.id}',
      type: SmartMixType.trackRadio,
      title: 'ВКУС ПО ТРЕКУ',
      subtitle: seedSubtitle,
      tag: 'RADIO // SEED',
      artistPreview: _extractArtistPreview(ordered),
      tracks: ordered,
    );
  }

  /// Builds the `ПОХОЖЕ НА <top 2-3 artists>` strip containing mixed tracks
  /// and related artists.
  static SimilarArtistsBundle buildSimilarBundle({
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    int maxTracks = 12,
    int maxArtists = 8,
    int? seed,
    DateTime? now,
  }) {
    final DateTime effectiveNow = now ?? DateTime.now();
    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    if (playable.isEmpty) return SimilarArtistsBundle.empty;

    final Map<String, _ArtistStats> statsByNorm = <String, _ArtistStats>{};
    for (final Song song in playable) {
      final String norm = _normArtist(song.artist);
      if (_isUnknownName(norm)) continue;
      final _ArtistStats stats = statsByNorm.putIfAbsent(
        norm,
        () => _ArtistStats(displayName: song.artist.trim()),
      );
      stats.trackCount++;
      stats.totalDurationMs += song.duration.inMilliseconds;
      if (favoriteKeys.contains(DbHelper.favoriteKey(song))) {
        stats.favCount++;
      }
      final TrackPlaySignal? signal = _signalFor(song, signals);
      if (signal != null) {
        stats.completedCount += signal.completedCount;
        stats.playCount += signal.playCount;
        stats.skipCount += signal.skipCount;
      }
    }

    if (statsByNorm.isEmpty) {
      return SimilarArtistsBundle(
        seedArtists: const <String>[],
        tracks: playable.take(maxTracks).toList(growable: false),
        artists: const <String>[],
      );
    }

    final List<MapEntry<String, _ArtistStats>> rankedArtists =
        statsByNorm.entries.toList()
          ..sort((a, b) {
            final int cmp = b.value.tasteScore.compareTo(a.value.tasteScore);
            if (cmp != 0) return cmp;
            final int countCmp =
                b.value.trackCount.compareTo(a.value.trackCount);
            if (countCmp != 0) return countCmp;
            return a.key.compareTo(b.key);
          });

    final List<String> seedArtistNorms =
        rankedArtists.take(3).map((e) => e.key).toList(growable: false);
    final List<String> seedArtists = rankedArtists
        .take(3)
        .map((e) => e.value.displayName)
        .toList(growable: false);
    final Set<String> seedSet = seedArtistNorms.toSet();

    // Average track duration profile of the listener's seed artists.
    double seedAvgMs = 0;
    int seedCountForAvg = 0;
    for (final String norm in seedArtistNorms) {
      final _ArtistStats s = statsByNorm[norm]!;
      if (s.averageDurationMs > 0) {
        seedAvgMs += s.averageDurationMs;
        seedCountForAvg++;
      }
    }
    if (seedCountForAvg > 0) {
      seedAvgMs /= seedCountForAvg;
    }

    // Pick artists for circular cards: prefer non-seed artists with close
    // listening profile / strong affinity, then include seed artists to ensure
    // the row stays populated on smaller libraries.
    final List<MapEntry<String, _ArtistStats>> otherArtists = rankedArtists
        .where((e) => !seedSet.contains(e.key))
        .toList()
      ..sort((a, b) {
        final double scoreA = a.value.tasteScore +
            _durationProximityBonus(a.value.averageDurationMs, seedAvgMs);
        final double scoreB = b.value.tasteScore +
            _durationProximityBonus(b.value.averageDurationMs, seedAvgMs);
        final int cmp = scoreB.compareTo(scoreA);
        if (cmp != 0) return cmp;
        return a.key.compareTo(b.key);
      });

    final List<String> recommendedArtists = <String>[
      ...otherArtists.take(maxArtists).map((e) => e.value.displayName),
    ];
    for (final String seedName in seedArtists) {
      if (recommendedArtists.length >= maxArtists) break;
      if (!recommendedArtists.contains(seedName)) {
        recommendedArtists.add(seedName);
      }
    }

    final Map<String, double> artistAffinity = _computeArtistAffinity(
      playable: playable,
      favoriteKeys: favoriteKeys,
      signals: signals,
    );
    final math.Random rng = math.Random(_resolveSeed(seed, effectiveNow, 606));

    final List<_ScoredSong> scoredTracks = playable.map((Song song) {
      final TrackPlaySignal? signal = _signalFor(song, signals);
      final String norm = _normArtist(song.artist);
      double score = _baseAffinityScore(
        song: song,
        favoriteKeys: favoriteKeys,
        signal: signal,
        artistAffinity: artistAffinity,
        now: effectiveNow,
      );
      if (seedSet.contains(norm)) {
        score += 18.0;
      } else if (seedAvgMs > 0 && song.duration.inMilliseconds > 0) {
        score += _durationProximityBonus(
          song.duration.inMilliseconds.toDouble(),
          seedAvgMs,
        );
      }
      score += rng.nextDouble() * 1.5;
      return _ScoredSong(song, score);
    }).toList();

    final List<Song> tracks = _sortAndAntiCluster(scoredTracks, maxTracks);

    return SimilarArtistsBundle(
      seedArtists: seedArtists,
      tracks: tracks,
      artists: recommendedArtists,
    );
  }

  /// Convenience aggregator building the full horizontal mix carousel:
  /// `[forYou, (trackRadio?), nightVibe, forgottenHits]`.
  static List<SmartMix> buildAllMixes({
    required List<Song> library,
    Set<String> favoriteKeys = const <String>{},
    Set<String> dislikedKeys = const <String>{},
    Map<String, TrackPlaySignal> signals = const <String, TrackPlaySignal>{},
    Song? seedTrack,
    int maxTracksPerMix = 25,
    int? seed,
    DateTime? now,
  }) {
    final List<SmartMix> mixes = <SmartMix>[
      buildForYouMix(
        library: library,
        favoriteKeys: favoriteKeys,
        dislikedKeys: dislikedKeys,
        signals: signals,
        maxTracks: maxTracksPerMix,
        seed: seed,
        now: now,
      ),
      if (seedTrack != null)
        buildTrackRadio(
          seedTrack,
          library: library,
          favoriteKeys: favoriteKeys,
          dislikedKeys: dislikedKeys,
          signals: signals,
          maxTracks: maxTracksPerMix,
          seed: seed,
          now: now,
        ),
      buildNightVibeMix(
        library: library,
        favoriteKeys: favoriteKeys,
        dislikedKeys: dislikedKeys,
        signals: signals,
        maxTracks: maxTracksPerMix,
        seed: seed,
        now: now,
      ),
      buildForgottenHitsMix(
        library: library,
        favoriteKeys: favoriteKeys,
        dislikedKeys: dislikedKeys,
        signals: signals,
        maxTracks: maxTracksPerMix,
        seed: seed,
        now: now,
      ),
    ];
    return mixes;
  }

  /// Maps deduplicated `RecentPlayEntry` records onto playable, non-disliked
  /// library `Song`s while preserving newest-first order.
  static List<Song> resolveRecentTracks({
    required List<RecentPlayEntry> recentPlays,
    required List<Song> library,
    Set<String> dislikedKeys = const <String>{},
    int limit = 16,
  }) {
    if (recentPlays.isEmpty || library.isEmpty || limit <= 0) {
      return const <Song>[];
    }

    final List<Song> playable = _filterPlayable(library, dislikedKeys);
    final Map<int, Song> byId = <int, Song>{};
    final Map<String, Song> byNorm = <String, Song>{};

    for (final Song song in playable) {
      byId.putIfAbsent(song.id, () => song);
      byNorm.putIfAbsent(
        TrackPlaySignal.normalizedTrackKey(song.title, song.artist),
        () => song,
      );
    }

    final List<Song> resolved = <Song>[];
    final Set<String> seenKeys = <String>{};

    for (final RecentPlayEntry entry in recentPlays) {
      if (resolved.length >= limit) break;
      final Song? match = byId[entry.songId] ?? byNorm[entry.normalizedKey];
      if (match == null) continue;
      final String key = DbHelper.favoriteKey(match);
      if (seenKeys.add(key)) {
        resolved.add(match);
      }
    }
    return resolved;
  }

  // --- INTERNAL SCORING & ORDERING ---

  static List<Song> _filterPlayable(
    List<Song> library,
    Set<String> dislikedKeys,
  ) {
    final List<Song> result = <Song>[];
    final Set<String> seen = <String>{};
    for (final Song song in library) {
      if (song.path.trim().isEmpty) continue;
      final String key = DbHelper.favoriteKey(song);
      if (dislikedKeys.contains(key)) continue;
      if (seen.add(key)) {
        result.add(song);
      }
    }
    return result;
  }

  static TrackPlaySignal? _signalFor(
    Song song,
    Map<String, TrackPlaySignal> signals,
  ) {
    if (signals.isEmpty) return null;
    return signals[TrackPlaySignal.songIdKey(song.id)] ??
        signals['${song.id}'] ??
        signals[DbHelper.favoriteKey(song)] ??
        signals[TrackPlaySignal.normalizedTrackKey(song.title, song.artist)];
  }

  static Map<String, double> _computeArtistAffinity({
    required List<Song> playable,
    required Set<String> favoriteKeys,
    required Map<String, TrackPlaySignal> signals,
  }) {
    final Map<String, _ArtistStats> statsByNorm = <String, _ArtistStats>{};
    for (final Song song in playable) {
      final String norm = _normArtist(song.artist);
      if (_isUnknownName(norm)) continue;
      final _ArtistStats stats = statsByNorm.putIfAbsent(
        norm,
        () => _ArtistStats(displayName: song.artist.trim()),
      );
      stats.trackCount++;
      if (favoriteKeys.contains(DbHelper.favoriteKey(song))) {
        stats.favCount++;
      }
      final TrackPlaySignal? signal = _signalFor(song, signals);
      if (signal != null) {
        stats.completedCount += signal.completedCount;
        stats.playCount += signal.playCount;
        stats.skipCount += signal.skipCount;
      }
    }

    final Map<String, double> affinity = <String, double>{};
    statsByNorm.forEach((String norm, _ArtistStats stats) {
      final double favRatio = stats.trackCount > 0
          ? (stats.favCount / stats.trackCount).clamp(0.0, 1.0)
          : 0.0;
      final double favComponent =
          stats.favCount > 0 ? 0.5 + 0.5 * favRatio : 0.0;
      final double completedComponent = stats.playCount > 0
          ? (stats.completedCount / stats.playCount).clamp(0.0, 1.0)
          : 0.0;
      final double skipPenalty = stats.playCount > 0
          ? (stats.skipCount / stats.playCount).clamp(0.0, 1.0) * 0.4
          : 0.0;
      final double positive = math.max(
        favComponent,
        completedComponent * 0.85 + favComponent * 0.15,
      );
      affinity[norm] =
          ((positive - skipPenalty).clamp(0.0, 1.0)) * _artistAffinityMax;
    });
    return affinity;
  }

  static double _baseAffinityScore({
    required Song song,
    required Set<String> favoriteKeys,
    required TrackPlaySignal? signal,
    required Map<String, double> artistAffinity,
    required DateTime now,
  }) {
    double score = 0.0;
    if (favoriteKeys.contains(DbHelper.favoriteKey(song))) {
      score += _favoriteBoost;
    }
    if (signal != null) {
      score += _completedPlayWeight * signal.completedCount;
      score -= _skipPenaltyWeight * signal.skipCount;

      final DateTime? lastPlayed = signal.lastPlayedAt;
      if (lastPlayed != null) {
        final double hoursSince =
            now.difference(lastPlayed).inMinutes / 60.0;
        if (hoursSince >= 0 && hoursSince < _recencyWindowHours) {
          final double decayFactor = 1.0 - (hoursSince / _recencyWindowHours);
          score -= _maxRecencyPenalty * decayFactor;
        }
      }
    }
    score += artistAffinity[_normArtist(song.artist)] ?? 0.0;
    return score;
  }

  static List<Song> _sortAndAntiCluster(
    List<_ScoredSong> scored,
    int maxTracks,
  ) {
    scored.sort((a, b) {
      final int cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.song.id.compareTo(b.song.id);
    });

    final List<Song> ordered =
        scored.map((e) => e.song).toList(growable: false);
    final List<Song> spread = _antiCluster(ordered);
    return spread.take(maxTracks).toList(growable: false);
  }

  /// Ensures no 3 consecutive tracks share the same artist whenever an
  /// alternative artist exists in the remaining pool.
  static List<Song> _antiCluster(List<Song> ordered) {
    if (ordered.length <= 2) return List<Song>.of(ordered, growable: false);

    final List<Song> remaining = List<Song>.of(ordered);
    final List<Song> result = <Song>[];

    while (remaining.isNotEmpty) {
      int pickIndex = 0;
      if (result.length >= 2) {
        final String last1 = _normArtist(result[result.length - 1].artist);
        final String last2 = _normArtist(result[result.length - 2].artist);
        if (last1.isNotEmpty && last1 == last2) {
          final int alt = remaining.indexWhere(
            (Song candidate) => _normArtist(candidate.artist) != last1,
          );
          if (alt != -1) {
            pickIndex = alt;
          }
        }
      }
      result.add(remaining.removeAt(pickIndex));
    }

    return result;
  }

  static List<String> _extractArtistPreview(
    List<Song> tracks, {
    int limit = 3,
  }) {
    final List<String> preview = <String>[];
    final Set<String> seen = <String>{};
    for (final Song song in tracks) {
      final String norm = _normArtist(song.artist);
      if (_isUnknownName(norm)) continue;
      if (seen.add(norm)) {
        preview.add(song.artist.trim());
        if (preview.length >= limit) break;
      }
    }
    return preview;
  }

  static double _durationProximityBonus(double candidateMs, double targetMs) {
    if (candidateMs <= 0 || targetMs <= 0) return 0.0;
    final double diffSec = (candidateMs - targetMs).abs() / 1000.0;
    return 10.0 * math.exp(-diffSec / 90.0);
  }

  static int _resolveSeed(int? seed, DateTime now, int salt) {
    if (seed != null) return seed ^ salt;
    final int dayStamp = now.year * 10000 + now.month * 100 + now.day;
    return dayStamp ^ salt;
  }

  static String _normArtist(String artist) => artist.trim().toLowerCase();

  static String _normAlbum(String album) => album.trim().toLowerCase();

  static bool _isUnknownName(String normalized) =>
      normalized.isEmpty ||
      normalized == 'unknown' ||
      normalized == 'unknown artist' ||
      normalized == 'unknown album' ||
      normalized == '<unknown>' ||
      normalized == 'неизвестный исполнитель' ||
      normalized == 'неизвестный альбом';
}

class _ScoredSong {
  const _ScoredSong(this.song, this.score);

  final Song song;
  final double score;
}

class _ArtistStats {
  _ArtistStats({required this.displayName});

  final String displayName;
  int trackCount = 0;
  int favCount = 0;
  int completedCount = 0;
  int playCount = 0;
  int skipCount = 0;
  int totalDurationMs = 0;

  double get averageDurationMs =>
      trackCount > 0 ? totalDurationMs / trackCount : 0.0;

  double get tasteScore =>
      favCount * 20.0 +
      completedCount * 8.0 +
      playCount * 2.0 -
      skipCount * 10.0;
}
