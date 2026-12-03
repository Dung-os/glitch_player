import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/song_model.dart';
import '../services/audio_player_handler.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/mini_player.dart';
import '../widgets/terminal_button.dart';
import 'analytics_screen.dart';
import 'player_screen.dart';
import 'playlists_screen.dart';

class HomeScreen extends StatefulWidget {
  final AudioPlayerHandler player;
  final dynamic themeController;

  const HomeScreen({
    super.key,
    required this.player,
    required this.themeController,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final OnAudioQuery _audioQuery = OnAudioQuery();
  StreamSubscription<bool>? _notificationClickSub;

  List<Song> _songs = [];
  List<AlbumModel> _albums = [];
  List<ArtistModel> _artists = [];

  int _currentTab = 0;
  String? _filterAlbum;
  String? _filterArtist;

  bool _isLoading = true;
  bool _hasPermission = false;

  @override
  void initState() {
    super.initState();
    _notificationClickSub = AudioService.notificationClicked.listen((clicked) {
      if (clicked && widget.player.hasTrack) {
        _openPlayerScreen();
      }
    });
    _init();
  }

  @override
  void dispose() {
    _notificationClickSub?.cancel();
    super.dispose();
  }

  void _openPlayerScreen() {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => PlayerScreen(player: widget.player)),
    );
  }

  Future<void> _init() async {
    await _requestPermissions();
    if (_hasPermission) {
      await _loadData();
    }
  }

  Future<void> _requestPermissions() async {
    final statuses = await [Permission.audio, Permission.storage].request();
    bool granted = false;
    for (var status in statuses.values) {
      if (status.isGranted) {
        granted = true;
        break;
      }
    }
    if (!mounted) return;
    setState(() {
      _hasPermission = granted;
      if (!granted) _isLoading = false;
    });
  }

  Future<void> _loadData() async {
    try {
      final allSongs = await _audioQuery.querySongs(
        sortType: SongSortType.DATE_ADDED,
        orderType: OrderType.DESC_OR_GREATER,
        uriType: UriType.EXTERNAL,
        ignoreCase: true,
      );

      final excludedExtensions = ['amr', '3gp', 'aac', 'opus', 'ogg'];
      final filtered = allSongs.where((song) {
        if (song.isMusic != true) return false;
        if (song.size < 500 * 1024) return false;
        final ext = song.fileExtension?.toLowerCase() ?? '';
        return !excludedExtensions.contains(ext);
      }).toList();

      final albums = await _audioQuery.queryAlbums();
      final artists = await _audioQuery.queryArtists();

      if (!mounted) return;
      setState(() {
        _songs = filtered.map((e) => Song(
          id: e.id,
          title: e.title,
          artist: e.artist ?? 'UNKNOWN ARTIST',
          album: e.album ?? 'UNKNOWN ALBUM',
          duration: Duration(milliseconds: e.duration ?? 0),
          path: e.data,
        )).toList();
        _albums = albums;
        _artists = artists;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  void _playSong(int index, List<Song> playlist) {
    widget.player.setQueue(playlist);
    widget.player.playAt(index);
    _openPlayerScreen();
  }

  void _openSearch() {
    final displayList = _getFilteredSongs();
    showSearch(context: context, delegate: GlitchSearchDelegate(displayList, (index) => _playSong(index, displayList)));
  }

  List<Song> _getFilteredSongs() {
    if (_filterAlbum != null) {
      return _songs.where((s) => s.album == _filterAlbum).toList();
    }
    if (_filterArtist != null) {
      return _songs.where((s) => s.artist == _filterArtist).toList();
    }
    return _songs;
  }

  void _resetFilters() {
    setState(() {
      _filterAlbum = null;
      _filterArtist = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final isFiltered = _filterAlbum != null || _filterArtist != null;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AtmosphereBackground(),
          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'GLITCH//PLAYER',
                              style: AppType.pixel(
                                size: 34,
                                height: 0.9,
                                color: colors.textPrimary,
                                letterSpacing: 1.4,
                                shadows: [
                                  Shadow(color: colors.accentCyan.withValues(alpha: 0.25), blurRadius: 10),
                                ],
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              isFiltered 
                                ? 'FILTER: ${_filterAlbum ?? _filterArtist}'
                                : 'LOCAL AUDIO INTERFACE // 音楽',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 8,
                                color: isFiltered ? colors.accentCyan : colors.accentPink.withValues(alpha: 0.7),
                                letterSpacing: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      
                      TerminalIconButton(
                        icon: Icons.brightness_6,
                        tooltip: 'Change Theme',
                        size: 36,
                        iconSize: 18,
                        onPressed: () => widget.themeController.cycleTheme(),
                      ),
                      const SizedBox(width: 6),
                      
                      TerminalIconButton(
                        icon: Icons.search,
                        tooltip: 'Search',
                        size: 36,
                        iconSize: 18,
                        onPressed: _openSearch,
                      ),
                      const SizedBox(width: 6),

                      TerminalIconButton(
                        icon: Icons.analytics_outlined,
                        tooltip: 'Analytics',
                        size: 36,
                        iconSize: 18,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => const AnalyticsScreen()),
                        ),
                      ),
                      const SizedBox(width: 6),

                      TerminalIconButton(
                        icon: Icons.folder_outlined,
                        tooltip: 'Playlists',
                        size: 36,
                        iconSize: 18,
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(builder: (_) => PlaylistsScreen(player: widget.player)),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      _buildTab(0, '[ TRACKS ]'),
                      const SizedBox(width: 8),
                      _buildTab(1, '[ ALBUMS ]'),
                      const SizedBox(width: 8),
                      _buildTab(2, '[ ARTISTS ]'),
                    ],
                  ),
                ),
                
                if (isFiltered && _currentTab == 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, left: 20, right: 20),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TerminalButton(
                        label: '[ RESET FILTER ]',
                        compact: true,
                        filled: false,
                        onPressed: _resetFilters,
                      ),
                    ),
                  ),

                const SizedBox(height: 12),
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  color: colors.hairline,
                ),
                Expanded(
                  child: AnimatedBuilder(
                    animation: widget.player,
                    builder: (context, _) => _buildBody(colors, widget.player.hasTrack),
                  ),
                ),
              ],
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: MiniPlayer(player: widget.player),
          ),
        ],
      ),
    );
  }

  Widget _buildTab(int index, String label) {
    final colors = context.neonColors;
    final isSelected = _currentTab == index;

    return GestureDetector(
      onTap: () => setState(() => _currentTab = index),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? colors.accentCyan.withValues(alpha: 0.15) : Colors.transparent,
          border: Border.all(color: isSelected ? colors.accentCyan : colors.hairline),
        ),
        child: Text(
          label,
          style: AppType.mono(
            size: 9,
            color: isSelected ? colors.accentCyan : colors.textSecondary,
            letterSpacing: 1,
          ),
        ),
      ),
    );
  }

  Widget _buildBody(NeonColors colors, bool hasMiniPlayer) {
    if (_isLoading) return Center(child: CircularProgressIndicator(color: colors.accentCyan));
    if (!_hasPermission) return Center(child: Text('НЕТ ДОСТУПА', style: AppType.mono(size: 14, color: colors.accentPink)));

    final bottomPadding = hasMiniPlayer ? 80.0 : 24.0;

    if (_currentTab == 0) {
      final displaySongs = _getFilteredSongs();
      if (displaySongs.isEmpty) {
        return Center(child: Text('[ NO TRACKS FOUND ]', style: AppType.mono(size: 12, color: colors.textSecondary)));
      }
      return ListView.separated(
        padding: EdgeInsets.only(top: 4, bottom: bottomPadding),
        itemCount: displaySongs.length,
        // 🎯 ИСПРАВЛЕНО: (_, __)
        separatorBuilder: (_, __) => Divider(
          height: 18,
          thickness: 1.5,
          indent: 20,
          endIndent: 20,
          color: colors.accentCyan.withValues(alpha: 0.2),
        ),
        itemBuilder: (context, index) {
          final song = displaySongs[index];
          final isPlaying = widget.player.currentSong?.id == song.id;
          return _buildSongTile(song, index, isPlaying, colors, displaySongs);
        },
      );
    } else if (_currentTab == 1) {
      return _buildGroupedList(
        items: _albums,
        getName: (item) => (item as AlbumModel).album,
        buildTile: (item) => _buildAlbumTile(item as AlbumModel, colors),
        colors: colors,
        bottomPadding: bottomPadding,
      );
    } else {
      return _buildGroupedList(
        items: _artists,
        getName: (item) => (item as ArtistModel).artist,
        buildTile: (item) => _buildArtistTile(item as ArtistModel, colors),
        colors: colors,
        bottomPadding: bottomPadding,
      );
    }
  }

  Widget _buildSongTile(Song song, int index, bool isPlaying, NeonColors colors, List<Song> currentPlaylist) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _playSong(index, currentPlaylist),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 9, 20, 9),
          child: Row(
            children: [
              SizedBox(width: 22, child: Text((index + 1).toString().padLeft(2, '0'), style: AppType.mono(size: 9, color: isPlaying ? colors.accentCyan : colors.accentPink.withValues(alpha: 0.4)))),
              const SizedBox(width: 8),
              Container(
                width: 46, height: 46,
                decoration: BoxDecoration(border: Border.all(color: isPlaying ? colors.accentCyan : colors.hairline), color: colors.bgOverlay.withValues(alpha: 0.5)),
                child: Center(child: Text(colors.isBlackwall ? '壁' : '音', style: AppType.pixel(size: 20, color: isPlaying ? colors.accentCyan : colors.accentPink.withValues(alpha: 0.6)))),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 13, color: isPlaying ? colors.accentCyan : colors.textPrimary)),
                    const SizedBox(height: 4),
                    Text('${song.artist.toUpperCase()} // ${song.album.toUpperCase()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 8, color: isPlaying ? colors.accentPink : colors.textSecondary)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGroupedList({
    required List<dynamic> items,
    required String Function(dynamic item) getName,
    required Widget Function(dynamic item) buildTile,
    required NeonColors colors,
    required double bottomPadding,
  }) {
    final Map<String, List<dynamic>> groups = <String, List<dynamic>>{};
    for (final dynamic item in items) {
      final String letter = _groupLetter(getName(item));
      groups.putIfAbsent(letter, () => <dynamic>[]).add(item);
    }

    final List<String> letters = groups.keys.toList()..sort();
    final List<Widget> children = <Widget>[];
    for (final String letter in letters) {
      children.add(_buildGroupHeader(letter, colors));
      for (final dynamic item in groups[letter]!) {
        children.add(buildTile(item));
      }
    }

    return ListView(
      padding: EdgeInsets.only(top: 4, bottom: bottomPadding),
      children: children,
    );
  }

  String _groupLetter(String name) {
    final String trimmed = name.trim();
    if (trimmed.isEmpty) return '#';
    final int code = trimmed.substring(0, 1).toUpperCase().codeUnitAt(0);
    if (code >= 65 && code <= 90) return String.fromCharCode(code);
    return '#';
  }

  Widget _buildGroupHeader(String letter, NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 6),
      child: Row(
        children: [
          Text(
            '[ $letter ]',
            style: AppType.pixel(
              size: 18,
              height: 0.9,
              color: colors.accentCyan,
              letterSpacing: 2,
              shadows: [
                Shadow(
                  color: colors.accentCyan.withValues(alpha: 0.3),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: colors.hairline)),
        ],
      ),
    );
  }

  Widget _buildAlbumTile(AlbumModel album, NeonColors colors) {
    return ListTile(
      leading: Icon(Icons.album, color: colors.accentCyan),
      title: Text(
        album.album,
        style: AppType.mono(size: 13, color: colors.textPrimary),
      ),
      subtitle: Text(
        '${album.numOfSongs} TRACKS',
        style: AppType.mono(size: 8, color: colors.textSecondary),
      ),
      onTap: () {
        setState(() {
          _filterAlbum = album.album;
          _filterArtist = null;
          _currentTab = 0;
        });
      },
    );
  }

  Widget _buildArtistTile(ArtistModel artist, NeonColors colors) {
    return ListTile(
      leading: Icon(Icons.person, color: colors.accentPink),
      title: Text(
        artist.artist,
        style: AppType.mono(size: 13, color: colors.textPrimary),
      ),
      subtitle: Text(
        '${artist.numberOfAlbums} ALBUMS / ${artist.numberOfTracks} TRACKS',
        style: AppType.mono(size: 8, color: colors.textSecondary),
      ),
      onTap: () {
        setState(() {
          _filterArtist = artist.artist;
          _filterAlbum = null;
          _currentTab = 0;
        });
      },
    );
  }
}

class GlitchSearchDelegate extends SearchDelegate<Song?> {
  final List<Song> songs;
  final Function(int) onSongSelected;

  GlitchSearchDelegate(this.songs, this.onSongSelected);

  @override
  ThemeData appBarTheme(BuildContext context) {
    final colors = context.neonColors;
    return ThemeData(
      scaffoldBackgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBarTheme: AppBarTheme(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: AppType.mono(size: 12, color: colors.textSecondary),
        border: InputBorder.none,
      ),
      textTheme: TextTheme(
        titleLarge: AppType.mono(size: 14, color: colors.textPrimary),
      ),
    );
  }

  @override
  List<Widget>? buildActions(BuildContext context) => [
    IconButton(icon: Icon(Icons.clear, color: context.neonColors.accentPink), onPressed: () => query = ''),
  ];

  @override
  Widget? buildLeading(BuildContext context) => IconButton(
    icon: Icon(Icons.arrow_back, color: context.neonColors.accentCyan),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => _buildSearchResults(context);

  @override
  Widget buildSuggestions(BuildContext context) => _buildSearchResults(context);

  Widget _buildSearchResults(BuildContext context) {
    final colors = context.neonColors;
    final results = songs.where((song) =>
      song.title.toLowerCase().contains(query.toLowerCase()) ||
      song.artist.toLowerCase().contains(query.toLowerCase())
    ).toList();

    if (results.isEmpty) {
      return Center(child: Text('[ NO RESULTS ]', style: AppType.mono(size: 14, color: colors.textSecondary)));
    }

    return ListView.builder(
      itemCount: results.length,
      itemBuilder: (context, index) {
        final song = results[index];
        return ListTile(
          title: Text(song.title, style: AppType.mono(size: 13, color: colors.textPrimary)),
          subtitle: Text(song.artist.toUpperCase(), style: AppType.mono(size: 8, color: colors.textSecondary)),
          leading: Icon(Icons.music_note, color: colors.accentCyan),
          onTap: () {
            final originalIndex = songs.indexOf(song);
            onSongSelected(originalIndex);
            close(context, song);
          },
        );
      },
    );
  }
}