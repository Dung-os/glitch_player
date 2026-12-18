import 'dart:async';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/playlist_model.dart';
import '../models/song_model.dart';
import '../services/download_service.dart';
import '../theme/app_theme.dart';
import 'artwork_thumb.dart';
import 'terminal_button.dart';

/// Sort modes available in the Library Sort BottomSheet.
enum LibrarySortMode { custom, recentlyAdded, byTitle, recentlyPlayed }

extension LibrarySortModeX on LibrarySortMode {
  String get label => switch (this) {
    LibrarySortMode.custom => 'Свой порядок',
    LibrarySortMode.recentlyAdded => 'Недавно добавленные',
    LibrarySortMode.byTitle => 'По названию',
    LibrarySortMode.recentlyPlayed => 'Недавно игравшие',
  };

  IconData get icon => switch (this) {
    LibrarySortMode.custom => Icons.drag_indicator,
    LibrarySortMode.recentlyAdded => Icons.schedule,
    LibrarySortMode.byTitle => Icons.sort_by_alpha,
    LibrarySortMode.recentlyPlayed => Icons.history,
  };
}

/// Top-level filter tabs inside [LibraryGridView].
enum LibraryFilterTab { all, playlists, albums, artists }

extension LibraryFilterTabX on LibraryFilterTab {
  String get label => switch (this) {
    LibraryFilterTab.all => 'ВСЕ',
    LibraryFilterTab.playlists => 'ПЛЕЙЛИСТЫ',
    LibraryFilterTab.albums => 'АЛЬБОМЫ',
    LibraryFilterTab.artists => 'ИСПОЛНИТЕЛИ',
  };
}

class _LibraryAlbum {
  const _LibraryAlbum({
    required this.name,
    required this.artist,
    required this.trackCount,
    required this.representativeSongId,
    required this.latestSongId,
    required this.songIds,
  });

  final String name;
  final String artist;
  final int trackCount;
  final int representativeSongId;
  final int latestSongId;
  final List<int> songIds;
}

class _LibraryArtist {
  const _LibraryArtist({
    required this.name,
    required this.trackCount,
    required this.albumCount,
    required this.latestSongId,
    required this.songIds,
  });

  final String name;
  final int trackCount;
  final int albumCount;
  final int latestSongId;
  final List<int> songIds;
}

/// Dotify-inspired 2-column cyberdeck Library view with sort sheet, system
/// collection cards (Favorites / Downloaded), user playlists, albums, and
/// artists.
class LibraryGridView extends StatefulWidget {
  const LibraryGridView({
    super.key,
    required this.songs,
    required this.playlists,
    required this.favoriteSongs,
    this.downloadDirectory,
    this.recentlyPlayedSongIds = const <int>[],
    this.onOpenFavorites,
    this.onOpenDownloaded,
    this.onOpenPlaylist,
    this.onPlayPlaylist,
    this.onOpenAlbum,
    this.onOpenArtist,
    this.onOpenSearch,
    this.onCreatePlaylist,
    this.initialSortMode = LibrarySortMode.custom,
    this.onSortChanged,
    this.bottomPadding = 96,
  });

  final List<Song> songs;
  final List<Playlist> playlists;
  final List<Song> favoriteSongs;

  /// Optional explicit downloads directory path used to identify downloaded
  /// tracks. When omitted, resolves [DownloadService.resolveDownloadDirectory].
  final String? downloadDirectory;

  /// Song IDs ordered most-recently-played first (used by
  /// [LibrarySortMode.recentlyPlayed]).
  final List<int> recentlyPlayedSongIds;

  final VoidCallback? onOpenFavorites;
  final ValueChanged<List<Song>>? onOpenDownloaded;
  final ValueChanged<Playlist>? onOpenPlaylist;
  final ValueChanged<Playlist>? onPlayPlaylist;
  final ValueChanged<String>? onOpenAlbum;
  final ValueChanged<String>? onOpenArtist;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onCreatePlaylist;
  final LibrarySortMode initialSortMode;
  final ValueChanged<LibrarySortMode>? onSortChanged;
  final double bottomPadding;

  @override
  State<LibraryGridView> createState() => _LibraryGridViewState();
}

class _LibraryGridViewState extends State<LibraryGridView> {
  late LibrarySortMode _sortMode;
  LibraryFilterTab _activeTab = LibraryFilterTab.all;
  String? _resolvedDownloadDir;

  @override
  void initState() {
    super.initState();
    _sortMode = widget.initialSortMode;
    _resolvedDownloadDir = widget.downloadDirectory;
    if (_resolvedDownloadDir == null) {
      unawaited(_resolveDownloadDir());
    }
  }

  @override
  void didUpdateWidget(covariant LibraryGridView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.downloadDirectory != widget.downloadDirectory &&
        widget.downloadDirectory != null) {
      _resolvedDownloadDir = widget.downloadDirectory;
    }
  }

  Future<void> _resolveDownloadDir() async {
    try {
      final String dir = await DownloadService.resolveDownloadDirectory();
      if (!mounted) return;
      setState(() => _resolvedDownloadDir = dir);
    } catch (_) {
      // Fail soft on test hosts without path_provider plugin.
    }
  }

  List<Song> _computeDownloadedSongs() {
    final String? dir = _resolvedDownloadDir;
    final String? normalizedDir = dir == null || dir.trim().isEmpty
        ? null
        : p.normalize(dir).toLowerCase();

    return widget.songs.where((Song song) {
      final String rawPath = song.path.trim();
      if (rawPath.isEmpty) return false;
      final String normalized = p.normalize(rawPath).toLowerCase();
      if (normalizedDir != null) {
        if (normalized == normalizedDir) return true;
        if (normalized.startsWith('$normalizedDir${p.separator}') ||
            normalized.startsWith('$normalizedDir/') ||
            normalized.startsWith('$normalizedDir\\')) {
          return true;
        }
      }
      return normalized.contains('/downloads/') ||
          normalized.contains('\\downloads\\');
    }).toList(growable: false);
  }

  Map<int, int> get _recencyRank {
    final Map<int, int> ranks = <int, int>{};
    for (int i = 0; i < widget.recentlyPlayedSongIds.length; i++) {
      ranks.putIfAbsent(widget.recentlyPlayedSongIds[i], () => i);
    }
    return ranks;
  }

  List<Playlist> _sortedPlaylists() {
    final List<Playlist> copy = List<Playlist>.of(widget.playlists);
    switch (_sortMode) {
      case LibrarySortMode.custom:
        return copy;
      case LibrarySortMode.recentlyAdded:
        copy.sort((Playlist a, Playlist b) => b.id.compareTo(a.id));
        return copy;
      case LibrarySortMode.byTitle:
        copy.sort(
          (Playlist a, Playlist b) =>
              a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return copy;
      case LibrarySortMode.recentlyPlayed:
        copy.sort((Playlist a, Playlist b) {
          final int cmp = b.trackCount.compareTo(a.trackCount);
          return cmp != 0 ? cmp : b.id.compareTo(a.id);
        });
        return copy;
    }
  }

  List<_LibraryAlbum> _sortedAlbums() {
    final Map<String, ({String artist, int count, int firstId, int maxId, List<int> ids})>
        map = <String, ({String artist, int count, int firstId, int maxId, List<int> ids})>{};

    for (final Song song in widget.songs) {
      final String key =
          song.album.trim().isEmpty ? 'UNKNOWN ALBUM' : song.album.trim();
      final String artist =
          song.artist.trim().isEmpty ? 'UNKNOWN ARTIST' : song.artist.trim();
      final prev = map[key];
      if (prev == null) {
        map[key] = (
          artist: artist,
          count: 1,
          firstId: song.id,
          maxId: song.id,
          ids: <int>[song.id],
        );
      } else {
        prev.ids.add(song.id);
        map[key] = (
          artist: prev.artist,
          count: prev.count + 1,
          firstId: prev.firstId,
          maxId: song.id > prev.maxId ? song.id : prev.maxId,
          ids: prev.ids,
        );
      }
    }

    final List<_LibraryAlbum> list = map.entries
        .map(
          (e) => _LibraryAlbum(
            name: e.key,
            artist: e.value.artist,
            trackCount: e.value.count,
            representativeSongId: e.value.firstId,
            latestSongId: e.value.maxId,
            songIds: e.value.ids,
          ),
        )
        .toList();

    final Map<int, int> ranks = _recencyRank;
    int bestRank(List<int> ids) {
      int best = 1 << 30;
      for (final int id in ids) {
        final int? r = ranks[id];
        if (r != null && r < best) best = r;
      }
      return best;
    }

    switch (_sortMode) {
      case LibrarySortMode.custom:
        return list;
      case LibrarySortMode.recentlyAdded:
        list.sort((a, b) => b.latestSongId.compareTo(a.latestSongId));
        return list;
      case LibrarySortMode.byTitle:
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return list;
      case LibrarySortMode.recentlyPlayed:
        list.sort((a, b) {
          final int cmp = bestRank(a.songIds).compareTo(bestRank(b.songIds));
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
        return list;
    }
  }

  List<_LibraryArtist> _sortedArtists() {
    final Map<String, ({int count, Set<String> albums, int maxId, List<int> ids})>
        map = <String, ({int count, Set<String> albums, int maxId, List<int> ids})>{};

    for (final Song song in widget.songs) {
      final String key =
          song.artist.trim().isEmpty ? 'UNKNOWN ARTIST' : song.artist.trim();
      final prev = map[key];
      if (prev == null) {
        map[key] = (
          count: 1,
          albums: <String>{song.album},
          maxId: song.id,
          ids: <int>[song.id],
        );
      } else {
        prev.albums.add(song.album);
        prev.ids.add(song.id);
        map[key] = (
          count: prev.count + 1,
          albums: prev.albums,
          maxId: song.id > prev.maxId ? song.id : prev.maxId,
          ids: prev.ids,
        );
      }
    }

    final List<_LibraryArtist> list = map.entries
        .map(
          (e) => _LibraryArtist(
            name: e.key,
            trackCount: e.value.count,
            albumCount: e.value.albums.length,
            latestSongId: e.value.maxId,
            songIds: e.value.ids,
          ),
        )
        .toList();

    final Map<int, int> ranks = _recencyRank;
    int bestRank(List<int> ids) {
      int best = 1 << 30;
      for (final int id in ids) {
        final int? r = ranks[id];
        if (r != null && r < best) best = r;
      }
      return best;
    }

    switch (_sortMode) {
      case LibrarySortMode.custom:
        return list;
      case LibrarySortMode.recentlyAdded:
        list.sort((a, b) => b.latestSongId.compareTo(a.latestSongId));
        return list;
      case LibrarySortMode.byTitle:
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return list;
      case LibrarySortMode.recentlyPlayed:
        list.sort((a, b) {
          final int cmp = bestRank(a.songIds).compareTo(bestRank(b.songIds));
          return cmp != 0
              ? cmp
              : a.name.toLowerCase().compareTo(b.name.toLowerCase());
        });
        return list;
    }
  }

  void _openSortSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        final NeonColors colors = sheetContext.neonColors;
        return SafeArea(
          top: false,
          child: Container(
            decoration: BoxDecoration(
              color: colors.bgOverlay,
              border: Border(
                top: BorderSide(color: colors.accentCyan, width: 1.4),
                left: BorderSide(color: colors.hairline),
                right: BorderSide(color: colors.hairline),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.swap_vert, size: 18, color: colors.accentCyan),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '// СОРТИРОВКА БИБЛИОТЕКИ',
                        style: AppType.mono(
                          size: 11,
                          weight: FontWeight.w700,
                          color: colors.textPrimary,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    TerminalIconButton(
                      icon: Icons.close,
                      tooltip: 'Закрыть',
                      size: 30,
                      iconSize: 15,
                      onPressed: () => Navigator.of(sheetContext).maybePop(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final LibrarySortMode mode in LibrarySortMode.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InkWell(
                      onTap: () {
                        setState(() => _sortMode = mode);
                        widget.onSortChanged?.call(mode);
                        Navigator.of(sheetContext).pop();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        decoration: BoxDecoration(
                          color: _sortMode == mode
                              ? colors.accentCyan.withValues(alpha: 0.14)
                              : Colors.transparent,
                          border: Border.all(
                            color: _sortMode == mode
                                ? colors.accentCyan
                                : colors.hairline,
                          ),
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              mode.icon,
                              size: 17,
                              color: _sortMode == mode
                                  ? colors.accentCyan
                                  : colors.textSecondary,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                mode.label,
                                style: AppType.mono(
                                  size: 11,
                                  weight: _sortMode == mode
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                  color: _sortMode == mode
                                      ? colors.accentCyan
                                      : colors.textPrimary,
                                ),
                              ),
                            ),
                            if (_sortMode == mode)
                              Icon(Icons.check,
                                  size: 17, color: colors.accentCyan),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static String _pluralTracks(int count) {
    final int mod100 = count % 100;
    final int mod10 = count % 10;
    if (mod100 >= 11 && mod100 <= 14) return '$count ТРЕКОВ';
    if (mod10 == 1) return '$count ТРЕК';
    if (mod10 >= 2 && mod10 <= 4) return '$count ТРЕКА';
    return '$count ТРЕКОВ';
  }

  static String _initialsFor(String name) {
    final List<String> parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final List<Song> downloaded = _computeDownloadedSongs();
    final List<Playlist> playlists = _sortedPlaylists();
    final List<_LibraryAlbum> albums = _sortedAlbums();
    final List<_LibraryArtist> artists = _sortedArtists();

    return Column(
      children: <Widget>[
        _buildToolbar(colors),
        _buildFilterTabs(colors),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 14),
          color: colors.hairline,
        ),
        Expanded(
          child: CustomScrollView(
            slivers: <Widget>[
              if (_activeTab == LibraryFilterTab.all ||
                  _activeTab == LibraryFilterTab.playlists) ...<Widget>[
                _buildSectionHeaderSliver(colors, '// СИСТЕМНЫЕ'),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  sliver: SliverGrid(
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      mainAxisExtent: 122,
                    ),
                    delegate: SliverChildListDelegate(<Widget>[
                      _buildSystemCard(
                        colors: colors,
                        icon: Icons.favorite,
                        accent: colors.accentPink,
                        title: 'ЛЮБИМЫЕ',
                        subtitle: _pluralTracks(widget.favoriteSongs.length),
                        onTap: widget.onOpenFavorites,
                      ),
                      _buildSystemCard(
                        colors: colors,
                        icon: Icons.download,
                        accent: colors.accentCyan,
                        title: 'СКАЧАННЫЕ',
                        subtitle: _pluralTracks(downloaded.length),
                        onTap: widget.onOpenDownloaded == null
                            ? null
                            : () => widget.onOpenDownloaded!(downloaded),
                      ),
                    ]),
                  ),
                ),
                _buildSectionHeaderSliver(
                  colors,
                  '// ПЛЕЙЛИСТЫ (${playlists.length})',
                ),
                if (playlists.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: _buildEmptyPlaylistsBox(colors),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        mainAxisExtent: 152,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (BuildContext context, int index) =>
                            _buildPlaylistCard(colors, playlists[index]),
                        childCount: playlists.length,
                      ),
                    ),
                  ),
              ],
              if (_activeTab == LibraryFilterTab.albums ||
                  (_activeTab == LibraryFilterTab.all &&
                      albums.isNotEmpty)) ...<Widget>[
                _buildSectionHeaderSliver(
                  colors,
                  '// АЛЬБОМЫ (${albums.length})',
                ),
                if (albums.isEmpty)
                  SliverToBoxAdapter(
                    child: _buildEmptyHint(colors, 'АЛЬБОМЫ НЕ НАЙДЕНЫ'),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        mainAxisExtent: 168,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (BuildContext context, int index) =>
                            _buildAlbumCard(colors, albums[index]),
                        childCount: albums.length,
                      ),
                    ),
                  ),
              ],
              if (_activeTab == LibraryFilterTab.artists ||
                  (_activeTab == LibraryFilterTab.all &&
                      artists.isNotEmpty)) ...<Widget>[
                _buildSectionHeaderSliver(
                  colors,
                  '// ИСПОЛНИТЕЛИ (${artists.length})',
                ),
                if (artists.isEmpty)
                  SliverToBoxAdapter(
                    child: _buildEmptyHint(colors, 'ИСПОЛНИТЕЛИ НЕ НАЙДЕНЫ'),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    sliver: SliverGrid(
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        mainAxisExtent: 138,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (BuildContext context, int index) =>
                            _buildArtistCard(colors, artists[index]),
                        childCount: artists.length,
                      ),
                    ),
                  ),
              ],
              SliverToBoxAdapter(
                child: SizedBox(height: widget.bottomPadding),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToolbar(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: InkWell(
              onTap: _openSortSheet,
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: colors.bgOverlay.withValues(alpha: 0.65),
                  border: Border.all(
                    color: colors.accentCyan.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(Icons.swap_vert, size: 16, color: colors.accentCyan),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _sortMode.label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(
                          size: 9.5,
                          weight: FontWeight.w700,
                          color: colors.textPrimary,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          TerminalIconButton(
            icon: Icons.search,
            tooltip: 'Поиск',
            size: 36,
            iconSize: 18,
            onPressed: widget.onOpenSearch,
          ),
          const SizedBox(width: 6),
          TerminalIconButton(
            icon: Icons.add,
            tooltip: 'Создать плейлист',
            active: true,
            size: 36,
            iconSize: 18,
            onPressed: widget.onCreatePlaylist,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTabs(NeonColors colors) {
    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
        itemCount: LibraryFilterTab.values.length,
        separatorBuilder: (_, __) => const SizedBox(width: 6),
        itemBuilder: (BuildContext context, int index) {
          final LibraryFilterTab tab = LibraryFilterTab.values[index];
          final bool active = _activeTab == tab;
          return InkWell(
            onTap: () => setState(() => _activeTab = tab),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? colors.accentCyan.withValues(alpha: 0.16)
                    : Colors.transparent,
                border: Border.all(
                  color: active ? colors.accentCyan : colors.hairline,
                ),
              ),
              child: Text(
                tab.label,
                style: AppType.mono(
                  size: 9,
                  weight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active ? colors.accentCyan : colors.textSecondary,
                  letterSpacing: 0.9,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSectionHeaderSliver(NeonColors colors, String title) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Text(
          title,
          style: AppType.mono(
            size: 9.5,
            weight: FontWeight.w700,
            color: colors.accentCyan,
            letterSpacing: 1.3,
          ),
        ),
      ),
    );
  }

  Widget _buildSystemCard({
    required NeonColors colors,
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              accent.withValues(alpha: 0.18),
              colors.bgOverlay.withValues(alpha: 0.85),
            ],
          ),
          border: Border.all(color: accent.withValues(alpha: 0.65)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.16),
                border: Border.all(color: accent.withValues(alpha: 0.7)),
              ),
              child: Icon(icon, size: 18, color: accent),
            ),
            const Spacer(),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 11,
                weight: FontWeight.w700,
                color: colors.textPrimary,
                letterSpacing: 0.9,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 9,
                color: accent,
                letterSpacing: 0.6,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaylistCard(NeonColors colors, Playlist playlist) {
    return InkWell(
      onTap: () => widget.onOpenPlaylist?.call(playlist),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.bgOverlay.withValues(alpha: 0.7),
          border: Border.all(color: colors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      colors.accentCyan.withValues(alpha: 0.14),
                      colors.accentPink.withValues(alpha: 0.08),
                    ],
                  ),
                  border: Border.all(
                    color: colors.accentCyan.withValues(alpha: 0.3),
                  ),
                ),
                child: Stack(
                  children: <Widget>[
                    Center(
                      child: Icon(
                        Icons.queue_music,
                        size: 28,
                        color: colors.accentCyan.withValues(alpha: 0.75),
                      ),
                    ),
                    if (widget.onPlayPlaylist != null)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: InkWell(
                          onTap: () => widget.onPlayPlaylist?.call(playlist),
                          child: Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: colors.accentCyan,
                            ),
                            child: Icon(
                              Icons.play_arrow,
                              size: 17,
                              color: colors.onAccent,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              playlist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 10.5,
                weight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              _pluralTracks(playlist.trackCount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(size: 8.5, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAlbumCard(NeonColors colors, _LibraryAlbum album) {
    return InkWell(
      onTap: () => widget.onOpenAlbum?.call(album.name),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.bgOverlay.withValues(alpha: 0.7),
          border: Border.all(color: colors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Center(
                child: ArtworkThumb(
                  songId: album.representativeSongId,
                  title: album.name,
                  artist: album.artist,
                  size: 88,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              album.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 10.5,
                weight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${album.artist} • ${album.trackCount}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(size: 8.5, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArtistCard(NeonColors colors, _LibraryArtist artist) {
    return InkWell(
      onTap: () => widget.onOpenArtist?.call(artist.name),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: colors.bgOverlay.withValues(alpha: 0.7),
          border: Border.all(color: colors.hairline),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: colors.accentPink.withValues(alpha: 0.14),
                border: Border.all(
                  color: colors.accentPink.withValues(alpha: 0.7),
                ),
              ),
              child: Text(
                _initialsFor(artist.name),
                style: AppType.mono(
                  size: 16,
                  weight: FontWeight.w700,
                  color: colors.accentPink,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              artist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: AppType.mono(
                size: 10.5,
                weight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${artist.trackCount} тр. • ${artist.albumCount} алб.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(size: 8.5, color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyPlaylistsBox(NeonColors colors) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.55),
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.playlist_add, size: 22, color: colors.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Плейлистов пока нет',
              style: AppType.mono(size: 10, color: colors.textSecondary),
            ),
          ),
          if (widget.onCreatePlaylist != null)
            TerminalButton(
              label: '[ СОЗДАТЬ ]',
              compact: true,
              onPressed: widget.onCreatePlaylist,
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyHint(NeonColors colors, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: Text(
        text,
        style: AppType.mono(size: 10, color: colors.textSecondary),
      ),
    );
  }
}
