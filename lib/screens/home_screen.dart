import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/playlist_model.dart';
import '../models/smart_mix.dart';
import '../models/song_model.dart';
import '../services/app_settings.dart';
import '../services/artwork_service.dart';
import '../services/audio_player_handler.dart';
import '../services/cyber_workshop_service.dart';
import '../services/db_helper.dart';
import '../services/desktop_library_service.dart';
import '../services/download_service.dart';
import '../services/glitch_wave_engine.dart';
import '../services/library_cache_service.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../widgets/artwork_thumb.dart';
import '../widgets/cyber_workshop_sheet.dart';
import '../widgets/dsp_studio_sheet.dart';
import '../widgets/glitch_wave_section.dart';
import '../widgets/global_backdrop.dart';
import '../widgets/library_grid_view.dart';
import '../widgets/listener_level_card.dart';
import '../widgets/mini_player.dart';
import '../widgets/playlist_dialogs.dart';
import '../widgets/terminal_button.dart';
import 'analytics_screen.dart';
import 'player_screen.dart';
import 'playlist_detail_screen.dart';
import 'playlists_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  final AudioPlayerHandler player;
  final ThemeController themeController;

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

  List<Song> _songs = <Song>[];
  List<_AlbumEntry> _albums = <_AlbumEntry>[];
  List<_ArtistEntry> _artists = <_ArtistEntry>[];

  int _navIndex = 0; // 0: Главная, 1: Медиатека, 2: Поиск, 3: Хаб
  int _currentTab = 0; // 0: Wave, 1: Tracks, 2: Albums, 3: Artists, 4: Favorites
  String? _filterAlbum;
  String? _filterArtist;
  bool _filterDownloaded = false;

  bool _isLoading = true;
  bool _hasPermission = false;

  /// Keys from [DbHelper.getFavoriteKeys] (`id|path`), so every row can draw a
  /// filled or hollow heart without one query per item.
  Set<String> _favoriteKeys = <String>{};
  Set<String> _dislikedKeys = <String>{};

  /// Rows of the FAVORITES tab (stored independently of the current library).
  List<Song> _favoriteSongs = <Song>[];
  List<Playlist> _playlists = <Playlist>[];
  Map<String, TrackPlaySignal> _signals = <String, TrackPlaySignal>{};
  List<RecentPlayEntry> _recentPlays = <RecentPlayEntry>[];
  ListenerLevelStats _levelStats = ListenerLevelStats.fromCounts(
    totalPlays: 0,
    completedPlays: 0,
    totalListenedMs: 0,
  );
  String? _downloadDirectory;
  late final ValueNotifier<bool> _isPlayingNotifier =
      ValueNotifier<bool>(widget.player.isPlaying);

  /// Root folder of the desktop library (`null` until one is picked/found).
  String? _libraryPath;

  /// The Android media store is the only library source that needs
  /// `on_audio_query` and runtime permissions; everything else is a folder scan.
  static bool get _usesSystemMediaStore => !kIsWeb && Platform.isAndroid;

  /// Cache scope of the current library source, used to store the last snapshot.
  String get _cacheScope => _usesSystemMediaStore
      ? LibraryCacheService.androidScope
      : LibraryCacheService.desktopScope(_libraryPath ?? '');

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_syncPlayingNotifier);
    if (_usesSystemMediaStore) {
      try {
        _notificationClickSub = AudioService.notificationClicked.listen((
          bool clicked,
        ) {
          if (clicked && widget.player.hasTrack) {
            _openPlayerScreen();
          }
        });
      } catch (_) {
        // No media session on this platform: nothing to listen to.
      }
    }
    _init();
  }

  void _syncPlayingNotifier() {
    _isPlayingNotifier.value = widget.player.isPlaying;
  }

  @override
  void dispose() {
    widget.player.removeListener(_syncPlayingNotifier);
    _isPlayingNotifier.dispose();
    _notificationClickSub?.cancel();
    super.dispose();
  }

  void _openPlayerScreen() {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => PlayerScreen(player: widget.player),
          ),
        )
        .then((_) => _refreshHubData());
  }

  void _openSettings() {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (_) => SettingsScreen(
              themeController: widget.themeController,
              onIncrementalScan: _runIncrementalScan,
              onCacheCleared: _handleCacheCleared,
            ),
          ),
        )
        .then((_) {
          if (!mounted || _usesSystemMediaStore) return;
          final String? configured = AppSettings.instance.libraryDirectory;
          if (configured != null && configured != _libraryPath) {
            setState(() {
              _libraryPath = configured;
              _isLoading = true;
            });
            unawaited(_loadDesktopLibrary());
          }
        });
  }

  Future<String> _runIncrementalScan() async {
    if (!_usesSystemMediaStore) {
      final String? configured = AppSettings.instance.libraryDirectory;
      final String? root = configured ??
          _libraryPath ??
          (await DesktopLibraryService.defaultDirectory())?.path;
      if (root == null) {
        return 'ПАПКА БИБЛИОТЕКИ НЕ ВЫБРАНА';
      }
      final String scope = LibraryCacheService.desktopScope(root);
      final LibraryCache cached = await LibraryCacheService.read(scope);
      final DesktopScanResult result = await DesktopLibraryService.scanWithCache(
        root,
        previousCache: cached.files,
      );
      await LibraryCacheService.writeSongs(
        scope,
        result.songs,
        files: result.cache,
      );
      if (mounted) {
        setState(() {
          _songs = result.songs;
          _albums = _groupAlbums(result.songs);
          _artists = _groupArtists(result.songs);
          _libraryPath = root;
          _hasPermission = true;
          _isLoading = false;
        });
      }
      return 'ТРЕКОВ: ${result.songs.length} (КЭШ: ${result.reusedCount}, НОВЫХ: ${result.parsedCount})';
    }

    if (!_hasPermission) {
      await _requestPermissions();
      if (!_hasPermission) {
        return 'НЕТ ДОСТУПА К МЕДИАТЕКЕ';
      }
    }
    await _loadData();
    return 'МЕДИАТЕКА ОБНОВЛЕНА: ${_songs.length} ТРЕКОВ';
  }

  void _handleCacheCleared() {
    if (!mounted) return;
    if (_usesSystemMediaStore) {
      if (_hasPermission) {
        setState(() => _isLoading = true);
        unawaited(_loadData());
      }
      return;
    }
    setState(() {
      _libraryPath = AppSettings.instance.libraryDirectory ?? _libraryPath;
      _isLoading = true;
    });
    unawaited(_loadDesktopLibrary());
  }

  Future<void> _init() async {
    await _refreshHubData();

    if (!_usesSystemMediaStore) {
      await _loadDesktopLibrary();
      return;
    }

    await _loadCachedLibrary();
    await _requestPermissions();
    if (_hasPermission) {
      await _loadData();
    }
  }

  /// Paints the previous snapshot immediately so the list is never empty while
  /// the (slower) real scan is running.
  Future<void> _loadCachedLibrary() async {
    final LibraryCache cache = await LibraryCacheService.read(_cacheScope);
    if (!mounted || cache.songs.isEmpty || _songs.isNotEmpty) return;
    setState(() {
      _songs = cache.songs;
      _albums = _groupAlbums(cache.songs);
      _artists = _groupArtists(cache.songs);
      _hasPermission = true;
    });
  }

  Future<void> _refreshHubData() async {
    await _refreshFavorites();
    try {
      final List<Playlist> playlists = await DbHelper.instance.getPlaylists();
      final Set<String> disliked = await DbHelper.instance.getDislikedKeys();
      final Map<String, TrackPlaySignal> signals =
          await DbHelper.instance.getListeningSignals();
      final List<RecentPlayEntry> recent =
          await DbHelper.instance.getRecentPlays(limit: 24);
      final ListenerLevelStats level =
          await DbHelper.instance.getListenerLevelStats();
      String? downloadDir;
      try {
        downloadDir = await DownloadService.resolveDownloadDirectory();
      } catch (_) {
        downloadDir = AppSettings.instance.downloadDirectory;
      }
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
        _dislikedKeys = disliked;
        _signals = signals;
        _recentPlays = recent;
        _levelStats = level;
        _downloadDirectory = downloadDir;
      });
    } catch (error) {
      debugPrint('[HOME] hub data load failed: $error');
    }
  }

  Future<void> _refreshFavorites() async {
    try {
      final Set<String> keys = await DbHelper.instance.getFavoriteKeys();
      final List<Song> songs = await DbHelper.instance.getFavorites();
      if (!mounted) return;
      setState(() {
        _favoriteKeys = keys;
        _favoriteSongs = songs;
      });
    } catch (error) {
      debugPrint('[HOME] favorites load failed: $error');
    }
  }

  Future<void> _toggleFavorite(Song song) async {
    try {
      final bool isFav = await DbHelper.instance.toggleFavorite(song);
      widget.player.notifyFavoriteChanged(song, isFav);
      await _refreshHubData();
    } catch (error) {
      debugPrint('[HOME] favorite toggle failed: $error');
    }
  }

  Future<void> _createPlaylistFromHub() async {
    final String? name = await showPlaylistNameDialog(context);
    if (name == null || name.trim().isEmpty) return;
    try {
      await DbHelper.instance.createPlaylist(name.trim());
      await _refreshHubData();
    } catch (error) {
      debugPrint('[HOME] create playlist failed: $error');
    }
  }

  Future<void> _openPlaylist(Playlist playlist) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistDetailScreen(
          player: widget.player,
          playlist: playlist,
        ),
      ),
    );
    await _refreshHubData();
  }

  Future<void> _playPlaylistQuick(Playlist playlist) async {
    try {
      final List<PlaylistSong> tracks =
          await DbHelper.instance.getSongsForPlaylist(playlist.id);
      final List<Song> playable =
          tracks.where((Song s) => s.path.trim().isNotEmpty).toList();
      if (playable.isEmpty || !mounted) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'В ПЛЕЙЛИСТЕ НЕТ ЛОКАЛЬНЫХ ТРЕКОВ',
                style: AppType.mono(size: 10),
              ),
            ),
          );
        }
        return;
      }
      _playSong(0, playable);
    } catch (error) {
      debugPrint('[HOME] quick play playlist failed: $error');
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

    // Android 13+ requires runtime POST_NOTIFICATIONS for the media shade.
    // Never let its grant/deny status affect `_hasPermission` for the library.
    try {
      final notificationStatus = await Permission.notification.status;
      if (!notificationStatus.isGranted) {
        final requested = await Permission.notification.request();
        if (requested.isGranted) {
          widget.player.refreshMediaSession();
        }
      }
    } catch (error) {
      debugPrint('[HOME] notification permission request failed: $error');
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
        final ext = song.fileExtension.toLowerCase();
        return !excludedExtensions.contains(ext);
      }).toList();

      final albums = await _audioQuery.queryAlbums();
      final artists = await _audioQuery.queryArtists();

      final List<Song> songs = filtered
          .map((e) => Song(
                id: e.id,
                title: e.title,
                artist: e.artist ?? 'UNKNOWN ARTIST',
                album: e.album ?? 'UNKNOWN ALBUM',
                duration: Duration(milliseconds: e.duration ?? 0),
                path: e.data,
              ))
          .toList();

      if (!mounted) return;
      setState(() {
        _songs = songs;
        _albums = albums
            .map((AlbumModel album) => _AlbumEntry(
                  name: album.album.trim().isEmpty ? 'UNKNOWN ALBUM' : album.album,
                  trackCount: album.numOfSongs,
                ))
            .toList();
        _artists = artists
            .map((ArtistModel artist) => _ArtistEntry(
                  name: artist.artist.trim().isEmpty
                      ? 'UNKNOWN ARTIST'
                      : artist.artist,
                  albumCount: artist.numberOfAlbums ?? 0,
                  trackCount: artist.numberOfTracks ?? 0,
                ))
            .toList();
        _isLoading = false;
      });

      // Snapshot for the next cold start (the media store scan is the slow part).
      unawaited(
        LibraryCacheService.writeSongs(LibraryCacheService.androidScope, songs),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  /// Windows/Linux/macOS: walk a folder instead of querying a media store.
  ///
  /// Uses the incremental scan: only files whose size/mtime changed are parsed
  /// again, and the snapshot is persisted so the next launch paints instantly.
  Future<void> _loadDesktopLibrary() async {
    try {
      final String? configured = AppSettings.instance.libraryDirectory;
      final String? root = _libraryPath ??
          configured ??
          (await DesktopLibraryService.defaultDirectory())?.path;
      if (root == null) {
        if (!mounted) return;
        setState(() {
          _hasPermission = true;
          _isLoading = false;
        });
        return;
      }

      final String scope = LibraryCacheService.desktopScope(root);
      final LibraryCache cached = await LibraryCacheService.read(scope);
      if (!mounted) return;
      if (cached.songs.isNotEmpty && _songs.isEmpty) {
        setState(() {
          _songs = cached.songs;
          _albums = _groupAlbums(cached.songs);
          _artists = _groupArtists(cached.songs);
          _libraryPath = root;
          _hasPermission = true;
        });
      }

      final DesktopScanResult result = await DesktopLibraryService.scanWithCache(
        root,
        previousCache: cached.files,
      );
      if (!mounted) return;
      setState(() {
        _songs = result.songs;
        _albums = _groupAlbums(result.songs);
        _artists = _groupArtists(result.songs);
        _libraryPath = root;
        _hasPermission = true;
        _isLoading = false;
      });

      debugPrint(
        '[LIBRARY] desktop scan: ${result.songs.length} tracks '
        '(${result.reusedCount} cached, ${result.parsedCount} parsed)',
      );
      unawaited(
        LibraryCacheService.writeSongs(scope, result.songs, files: result.cache),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasPermission = true;
        _isLoading = false;
      });
    }
  }

  Future<void> _chooseFolder() async {
    final String? directory = await getDirectoryPath(
      confirmButtonText: 'ИСПОЛЬЗОВАТЬ',
    );
    if (directory == null || !mounted) return;
    setState(() {
      _libraryPath = directory;
      _isLoading = true;
    });
    // Remembered so the next launch opens the same folder.
    unawaited(AppSettings.instance.setLibraryDirectory(directory));
    await _loadDesktopLibrary();
  }

  List<_AlbumEntry> _groupAlbums(List<Song> songs) {
    final Map<String, int> counts = <String, int>{};
    for (final Song song in songs) {
      final String key = song.album.trim().isEmpty ? 'UNKNOWN ALBUM' : song.album;
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final List<_AlbumEntry> entries = counts.entries
        .map((MapEntry<String, int> entry) =>
            _AlbumEntry(name: entry.key, trackCount: entry.value))
        .toList()
      ..sort((_AlbumEntry a, _AlbumEntry b) =>
          a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return entries;
  }

  List<_ArtistEntry> _groupArtists(List<Song> songs) {
    final Map<String, Set<String>> albums = <String, Set<String>>{};
    final Map<String, int> tracks = <String, int>{};
    for (final Song song in songs) {
      final String key =
          song.artist.trim().isEmpty ? 'UNKNOWN ARTIST' : song.artist;
      tracks[key] = (tracks[key] ?? 0) + 1;
      albums.putIfAbsent(key, () => <String>{}).add(song.album);
    }
    final List<_ArtistEntry> entries = tracks.keys
        .map((String name) => _ArtistEntry(
              name: name,
              albumCount: albums[name]?.length ?? 0,
              trackCount: tracks[name] ?? 0,
            ))
        .toList()
      ..sort((_ArtistEntry a, _ArtistEntry b) =>
          a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return entries;
  }

  void _playSong(int index, List<Song> playlist) {
    widget.player.setQueue(playlist);
    widget.player.playAt(index);
    _openPlayerScreen();
  }

  void _openSearch() {
    setState(() => _navIndex = 2);
  }

  List<Song> _getFilteredSongs() {
    if (_filterDownloaded) {
      final String dir = (_downloadDirectory ?? '').trim().toLowerCase();
      if (dir.isEmpty) return const <Song>[];
      return _songs
          .where((Song s) => s.path.toLowerCase().startsWith(dir))
          .toList();
    }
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
      _filterDownloaded = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool isFiltered =
        _filterAlbum != null || _filterArtist != null || _filterDownloaded;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const GlobalBackdrop(showGrid: false, subtle: true),
          SafeArea(
            child: Column(
              children: <Widget>[
                if (_navIndex == 0) ...<Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'GLITCH//PLAYER',
                                style: AppType.pixel(
                                  size: 32,
                                  height: 0.9,
                                  color: colors.textPrimary,
                                  letterSpacing: 1.4,
                                  shadows: <Shadow>[
                                    Shadow(
                                      color: colors.accentCyan
                                          .withValues(alpha: 0.25),
                                      blurRadius: 10,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                isFiltered
                                    ? 'FILTER: ${_filterDownloaded ? 'СКАЧАННЫЕ' : (_filterAlbum ?? _filterArtist)}'
                                    : 'CYBERDECK AUDIO // 音楽',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.mono(
                                  size: 8,
                                  color: isFiltered
                                      ? colors.accentCyan
                                      : colors.accentPink
                                          .withValues(alpha: 0.7),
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
                          icon: Icons.graphic_eq_rounded,
                          tooltip: 'DSP Studio',
                          size: 36,
                          iconSize: 18,
                          onPressed: () => unawaited(
                            DspStudioSheet.show(
                              context,
                              isPlayingListenable: _isPlayingNotifier,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        TerminalIconButton(
                          icon: Icons.tune,
                          tooltip: 'Settings',
                          size: 36,
                          iconSize: 18,
                          onPressed: _openSettings,
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          _buildTab(0, '[ WAVE ]'),
                          const SizedBox(width: 8),
                          _buildTab(1, '[ TRACKS ]'),
                          const SizedBox(width: 8),
                          _buildTab(2, '[ ALBUMS ]'),
                          const SizedBox(width: 8),
                          _buildTab(3, '[ ARTISTS ]'),
                          const SizedBox(width: 8),
                          _buildTab(4, '[ FAVORITES ]'),
                        ],
                      ),
                    ),
                  ),
                  if (isFiltered && _currentTab == 1)
                    Padding(
                      padding:
                          const EdgeInsets.only(top: 10, left: 20, right: 20),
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
                  const SizedBox(height: 10),
                  Container(
                    height: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 20),
                    color: colors.hairline,
                  ),
                ],
                Expanded(
                  child: AnimatedBuilder(
                    animation: Listenable.merge(<Listenable>[
                      widget.player,
                      CyberWorkshopService.instance,
                    ]),
                    builder: (BuildContext context, Widget? _) {
                      return _buildNavContent(colors, widget.player.hasTrack);
                    },
                  ),
                ),
                MiniPlayer(
                  player: widget.player,
                  onPlayerClosed: _refreshHubData,
                ),
                _buildBottomNavBar(colors),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavBar(NeonColors colors) {
    final double opacity = AppSettings.instance.uiOpacity;
    const List<({IconData icon, IconData activeIcon, String label})> items =
        <({IconData icon, IconData activeIcon, String label})>[
      (icon: Icons.home_outlined, activeIcon: Icons.home, label: 'ГЛАВНАЯ'),
      (
        icon: Icons.folder_outlined,
        activeIcon: Icons.folder,
        label: 'МЕДИАТЕКА',
      ),
      (icon: Icons.search, activeIcon: Icons.search, label: 'ПОИСК'),
      (
        icon: Icons.hexagon_outlined,
        activeIcon: Icons.hexagon,
        label: 'ХАБ',
      ),
    ];

    return Container(
      height: 58,
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: (0.88 * opacity).clamp(0.65, 0.96)),
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: Row(
        children: List<Widget>.generate(items.length, (int i) {
          final bool active = _navIndex == i;
          final item = items[i];
          return Expanded(
            child: InkWell(
              onTap: () {
                setState(() => _navIndex = i);
                if (i == 1 || i == 3) {
                  unawaited(_refreshHubData());
                }
              },
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(
                    active ? item.activeIcon : item.icon,
                    size: 20,
                    color: active ? colors.accentCyan : colors.textSecondary,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 8,
                      color: active ? colors.accentCyan : colors.textSecondary,
                      letterSpacing: 0.8,
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _buildNavContent(NeonColors colors, bool hasMiniPlayer) {
    if (_navIndex == 1) {
      return LibraryGridView(
        songs: _songs,
        playlists: _playlists,
        favoriteSongs: _favoriteSongs,
        downloadDirectory: _downloadDirectory,
        recentlyPlayedSongIds:
            _recentPlays.map((RecentPlayEntry e) => e.songId).toList(),
        bottomPadding: 16,
        onOpenFavorites: () {
          setState(() {
            _navIndex = 0;
            _currentTab = 4;
          });
        },
        onOpenDownloaded: (List<Song> _) {
          setState(() {
            _filterDownloaded = true;
            _filterAlbum = null;
            _filterArtist = null;
            _navIndex = 0;
            _currentTab = 1;
          });
        },
        onOpenPlaylist: (Playlist p) => unawaited(_openPlaylist(p)),
        onPlayPlaylist: (Playlist p) => unawaited(_playPlaylistQuick(p)),
        onOpenAlbum: (String album) {
          setState(() {
            _filterAlbum = album;
            _filterArtist = null;
            _filterDownloaded = false;
            _navIndex = 0;
            _currentTab = 1;
          });
        },
        onOpenArtist: (String artist) {
          setState(() {
            _filterArtist = artist;
            _filterAlbum = null;
            _filterDownloaded = false;
            _navIndex = 0;
            _currentTab = 1;
          });
        },
        onOpenSearch: _openSearch,
        onCreatePlaylist: () => unawaited(_createPlaylistFromHub()),
      );
    }

    if (_navIndex == 2) {
      return SearchScreen(
        songs: _songs,
        playlists: _playlists,
        favoriteKeys: _favoriteKeys,
        player: widget.player,
        onPlaySongs: (List<Song> queue, int index) => _playSong(index, queue),
        onOpenAlbum: (String album) {
          setState(() {
            _filterAlbum = album;
            _filterArtist = null;
            _filterDownloaded = false;
            _navIndex = 0;
            _currentTab = 1;
          });
        },
        onOpenArtist: (String artist) {
          setState(() {
            _filterArtist = artist;
            _filterAlbum = null;
            _filterDownloaded = false;
            _navIndex = 0;
            _currentTab = 1;
          });
        },
        onOpenPlaylist: (Playlist p) => unawaited(_openPlaylist(p)),
        onToggleFavorite: (Song s) => unawaited(_toggleFavorite(s)),
        onDownloadComplete: (String _) => unawaited(_runIncrementalScan()),
        onOpenYandexImport: () {
          Navigator.of(context)
              .push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistsScreen(player: widget.player),
                ),
              )
              .then((_) => _refreshHubData());
        },
      );
    }

    if (_navIndex == 3) {
      return _buildSystemHub(colors);
    }

    return _buildBody(colors, hasMiniPlayer);
  }

  Widget _buildSystemHub(NeonColors colors) {
    final double opacity = AppSettings.instance.uiOpacity;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      children: <Widget>[
        Text(
          'CYBER//HUB',
          style: AppType.pixel(
            size: 32,
            height: 0.9,
            color: colors.textPrimary,
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'PROFILE, DSP & SYSTEM CONTROL // 中枢',
          style: AppType.mono(
            size: 8.5,
            color: colors.accentPink.withValues(alpha: 0.78),
            letterSpacing: 1.4,
          ),
        ),
        const SizedBox(height: 16),
        ListenerLevelCard(
          stats: _levelStats,
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const AnalyticsScreen()),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '// СТУДИЯ И КАСТОМИЗАЦИЯ',
          style: AppType.mono(
            size: 9.5,
            color: colors.accentCyan,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 8),
        _hubActionTile(
          colors: colors,
          opacity: opacity,
          icon: Icons.graphic_eq_rounded,
          title: 'DSP STUDIO (10-BAND EQ / 8D / SPEED)',
          subtitle: 'Эквалайзер, Slowed/Nightcore, 8D/16D, реверб и визуализатор',
          onTap: () => unawaited(
            DspStudioSheet.show(
              context,
              isPlayingListenable: _isPlayingNotifier,
            ),
          ),
        ),
        _hubActionTile(
          colors: colors,
          opacity: opacity,
          icon: Icons.auto_fix_high_rounded,
          title: 'КИБЕР-МАСТЕРСКАЯ',
          subtitle: 'Адаптивный цвет обложки, обои, жесты, стиль мини-плеера, JSON',
          onTap: () => unawaited(CyberWorkshopSheet.show(context)),
        ),
        _hubActionTile(
          colors: colors,
          opacity: opacity,
          icon: Icons.brightness_6_outlined,
          title: 'СМЕНИТЬ ТЕМУ ОФОРМЛЕНИЯ',
          subtitle: 'Текущая палитра: ${widget.themeController.variant.name.toUpperCase()}',
          onTap: () => widget.themeController.cycleTheme(),
        ),
        const SizedBox(height: 14),
        Text(
          '// ДАННЫЕ И СИСТЕМА',
          style: AppType.mono(
            size: 9.5,
            color: colors.accentCyan,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 8),
        _hubActionTile(
          colors: colors,
          opacity: opacity,
          icon: Icons.analytics_outlined,
          title: 'АНАЛИТИКА ПРОСЛУШИВАНИЙ',
          subtitle: 'График топ-артистов, топ-треки и время прослушивания',
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const AnalyticsScreen()),
          ),
        ),
        _hubActionTile(
          colors: colors,
          opacity: opacity,
          icon: Icons.cloud_download_outlined,
          title: 'ПЛЕЙЛИСТЫ И ЯНДЕКС.МУЗЫКА',
          subtitle: 'Управление коллекциями и импорт плейлистов',
          onTap: () => Navigator.of(context)
              .push<void>(
                MaterialPageRoute<void>(
                  builder: (_) => PlaylistsScreen(player: widget.player),
                ),
              )
              .then((_) => _refreshHubData()),
        ),
        _hubActionTile(
          colors: colors,
          opacity: opacity,
          icon: Icons.tune_rounded,
          title: 'НАСТРОЙКИ ПРИЛОЖЕНИЯ',
          subtitle: 'Кроссфейд 0–10с, шторка Android, оверлей, кэш и папки',
          onTap: _openSettings,
        ),
      ],
    );
  }

  Widget _hubActionTile({
    required NeonColors colors,
    required double opacity,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.55 * opacity),
        border: Border.all(color: colors.hairline),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: <Widget>[
                Icon(icon, size: 20, color: colors.accentCyan),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: AppType.mono(
                          size: 11.5,
                          color: colors.textPrimary,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.mono(
                          size: 9,
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ],
            ),
          ),
        ),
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

    const double bottomPadding = 16.0;

    if (_currentTab == 0) {
      if (_songs.isEmpty) {
        return _buildEmptyLibrary(colors);
      }
      final SmartMix wave = GlitchWaveEngine.buildGlitchWave(
        library: _songs,
        favoriteKeys: _favoriteKeys,
        dislikedKeys: _dislikedKeys,
        signals: _signals,
      );
      final List<SmartMix> mixes = GlitchWaveEngine.buildAllMixes(
        library: _songs,
        favoriteKeys: _favoriteKeys,
        dislikedKeys: _dislikedKeys,
        signals: _signals,
        seedTrack: widget.player.currentSong ?? _songs.first,
      );
      final List<Song> recentTracks = GlitchWaveEngine.resolveRecentTracks(
        recentPlays: _recentPlays,
        library: _songs,
        dislikedKeys: _dislikedKeys,
      );
      final SimilarArtistsBundle similarBundle =
          GlitchWaveEngine.buildSimilarBundle(
        library: _songs,
        favoriteKeys: _favoriteKeys,
        dislikedKeys: _dislikedKeys,
        signals: _signals,
      );

      return SingleChildScrollView(
        padding: const EdgeInsets.only(top: 10, bottom: bottomPadding),
        child: GlitchWaveSection(
          glitchWave: wave,
          mixes: mixes,
          recentTracks: recentTracks,
          similarBundle: similarBundle,
          activeSongId: widget.player.currentSong?.id,
          isPlaying: widget.player.isPlaying,
          onPlayMix: (SmartMix mix) {
            if (mix.tracks.isEmpty) return;
            _playSong(0, mix.tracks);
          },
          onPlayTrack: (Song song, List<Song> queue) {
            final int idx = queue.indexWhere((Song s) => s.id == song.id);
            _playSong(idx >= 0 ? idx : 0, queue);
          },
          onArtistTap: (String artist) {
            setState(() {
              _filterArtist = artist;
              _filterAlbum = null;
              _filterDownloaded = false;
              _currentTab = 1;
            });
          },
          onOpenAllRecent: () {
            setState(() => _currentTab = 1);
          },
        ),
      );
    } else if (_currentTab == 1) {
      final displaySongs = _getFilteredSongs();
      if (displaySongs.isEmpty) {
        return _buildEmptyLibrary(colors);
      }
      return ListView.separated(
        padding: const EdgeInsets.only(top: 4, bottom: bottomPadding),
        itemCount: displaySongs.length,
        separatorBuilder: (_, __) => Divider(
          height: 1,
          thickness: 1,
          indent: 20,
          endIndent: 20,
          color: colors.hairline,
        ),
        itemBuilder: (context, index) {
          final song = displaySongs[index];
          final isPlaying = widget.player.currentSong?.id == song.id;
          return _buildSongTile(song, index, isPlaying, colors, displaySongs);
        },
      );
    } else if (_currentTab == 2) {
      return _buildGroupedList(
        items: _albums,
        getName: (item) => (item as _AlbumEntry).name,
        buildTile: (item) => _buildAlbumTile(item as _AlbumEntry, colors),
        colors: colors,
        bottomPadding: bottomPadding,
      );
    } else if (_currentTab == 4) {
      if (_favoriteSongs.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Text(
              '[ НЕТ ИЗБРАННОГО ]\nНажми ♥ рядом с треком',
              textAlign: TextAlign.center,
              style: AppType.mono(size: 11, color: colors.textSecondary, height: 1.8),
            ),
          ),
        );
      }
      return ListView.separated(
        padding: const EdgeInsets.only(top: 4, bottom: bottomPadding),
        itemCount: _favoriteSongs.length,
        separatorBuilder: (_, __) => Divider(
          height: 1,
          thickness: 1,
          indent: 20,
          endIndent: 20,
          color: colors.hairline,
        ),
        itemBuilder: (context, index) {
          final Song song = _favoriteSongs[index];
          final bool isPlaying = widget.player.currentSong?.id == song.id;
          return _buildSongTile(
            song,
            index,
            isPlaying,
            colors,
            _favoriteSongs,
          );
        },
      );
    } else {
      return _buildGroupedList(
        items: _artists,
        getName: (item) => (item as _ArtistEntry).name,
        buildTile: (item) => _buildArtistTile(item as _ArtistEntry, colors),
        colors: colors,
        bottomPadding: bottomPadding,
      );
    }
  }

  /// Empty library state. On desktop it also offers the folder picker, which is
  /// the replacement for the Android media-store import.
  Widget _buildEmptyLibrary(NeonColors colors) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '[ NO TRACKS FOUND ]',
            style: AppType.mono(size: 12, color: colors.textSecondary),
          ),
          if (_libraryPath != null) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              _libraryPath!,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 8,
                color: colors.accentPink.withValues(alpha: 0.6),
              ),
            ),
          ],
          if (!_usesSystemMediaStore) ...<Widget>[
            const SizedBox(height: 16),
            TerminalButton(
              label: '[ CHOOSE FOLDER ]',
              compact: true,
              onPressed: _chooseFolder,
            ),
          ],
        ],
      ),
    );
  }

  void _openTrackMenu(Song song) {
    final NeonColors colors = context.neonColors;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      shape: const RoundedRectangleBorder(),
      builder: (BuildContext sheetContext) {
        return SafeArea(
          child: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.accentCyan)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 6),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 11,
                        color: colors.accentCyan,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                ListTile(
                  leading: Icon(Icons.queue_play_next_rounded,
                      color: colors.accentCyan),
                  title: Text('ДОБАВИТЬ В ОЧЕРЕДЬ (СЛЕДУЮЩИМ)',
                      style: AppType.mono(size: 11, color: colors.textPrimary)),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(widget.player.addToQueueNext(song));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        duration: const Duration(seconds: 2),
                        content: Text('+ В ОЧЕРЕДЬ: ${song.title}',
                            style: AppType.mono(size: 10)),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: Icon(Icons.favorite_outline, color: colors.accentPink),
                  title: Text('В ИЗБРАННОЕ / УБРАТЬ',
                      style: AppType.mono(size: 11, color: colors.textPrimary)),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    unawaited(_toggleFavorite(song));
                  },
                ),
                ListTile(
                  leading: Icon(Icons.photo_library_outlined,
                      color: colors.accentCyan),
                  title: Text('СМЕНИТЬ ОБЛОЖКУ (ГАЛЕРЕЯ)',
                      style: AppType.mono(size: 11, color: colors.textPrimary)),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final String? saved =
                        await ArtworkService.pickAndSaveCustomCoverForTrack(
                      title: song.title,
                      artist: song.artist,
                    );
                    if (!mounted || saved == null) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('ОБЛОЖКА ОБНОВЛЕНА',
                            style: AppType.mono(size: 10)),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: Icon(Icons.cloud_download_outlined,
                      color: colors.accentCyan),
                  title: Text('НАЙТИ HD ОБЛОЖКУ В СЕТИ',
                      style: AppType.mono(size: 11, color: colors.textPrimary)),
                  onTap: () async {
                    Navigator.of(sheetContext).pop();
                    final bytes = await ArtworkService.forceRefetchOnlineCover(
                      songId: song.id,
                      title: song.title,
                      artist: song.artist,
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          bytes != null
                              ? 'HD ОБЛОЖКА НАЙДЕНА'
                              : 'ОБЛОЖКА НЕ НАЙДЕНА',
                          style: AppType.mono(size: 10),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _runTrackSwipeAction(TrackSwipeAction action, Song song) async {
    switch (action) {
      case TrackSwipeAction.none:
        return;
      case TrackSwipeAction.addToQueue:
        await widget.player.addToQueueNext(song);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(milliseconds: 1400),
            content: Text('+ В ОЧЕРЕДЬ: ${song.title}',
                style: AppType.mono(size: 10)),
          ),
        );
      case TrackSwipeAction.toggleFavorite:
        await _toggleFavorite(song);
    }
  }

  Widget _buildSwipeBg(TrackSwipeAction action, NeonColors colors, Alignment align) {
    final bool isQueue = action == TrackSwipeAction.addToQueue;
    final Color accent = isQueue ? colors.accentCyan : colors.accentPink;
    return Container(
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      color: accent.withValues(alpha: 0.16),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            isQueue ? Icons.queue_play_next_rounded : Icons.favorite_rounded,
            color: accent,
            size: 18,
          ),
          const SizedBox(width: 6),
          Text(
            isQueue ? '+ В ОЧЕРЕДЬ' : 'ИЗБРАННОЕ',
            style: AppType.mono(size: 9.5, color: accent, letterSpacing: 1),
          ),
        ],
      ),
    );
  }

  Widget _buildSongTile(Song song, int index, bool isPlaying, NeonColors colors, List<Song> currentPlaylist) {
    final CyberWorkshopService workshop = CyberWorkshopService.instance;
    final TrackSwipeAction leftAction = workshop.librarySwipeLeft;
    final TrackSwipeAction rightAction = workshop.librarySwipeRight;

    final Widget tile = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _playSong(index, currentPlaylist),
        onLongPress: () => _openTrackMenu(song),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 16, 10),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  (index + 1).toString().padLeft(2, '0'),
                  style: AppType.mono(
                    size: 10,
                    color: isPlaying
                        ? colors.accentCyan
                        : colors.accentPink.withValues(alpha: 0.55),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ArtworkThumb(
                songId: song.id,
                title: song.title,
                artist: song.artist,
                coverUrl: song.coverUrl,
                size: 46,
                active: isPlaying,
                borderRadius: BorderRadius.circular(3),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 14,
                        height: 1.3,
                        color: isPlaying ? colors.accentCyan : colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${song.artist.toUpperCase()} // ${song.album.toUpperCase()}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 10,
                        height: 1.3,
                        color: isPlaying ? colors.accentPink : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              _buildFavoriteButton(song, colors),
            ],
          ),
        ),
      ),
    );

    if (leftAction == TrackSwipeAction.none &&
        rightAction == TrackSwipeAction.none) {
      return tile;
    }

    final DismissDirection dir = leftAction != TrackSwipeAction.none &&
            rightAction != TrackSwipeAction.none
        ? DismissDirection.horizontal
        : leftAction != TrackSwipeAction.none
            ? DismissDirection.endToStart
            : DismissDirection.startToEnd;

    return Dismissible(
      key: ValueKey<String>('song_swipe_${song.id}_$index'),
      direction: dir,
      background: rightAction != TrackSwipeAction.none
          ? _buildSwipeBg(rightAction, colors, Alignment.centerLeft)
          : const SizedBox.shrink(),
      secondaryBackground: leftAction != TrackSwipeAction.none
          ? _buildSwipeBg(leftAction, colors, Alignment.centerRight)
          : const SizedBox.shrink(),
      confirmDismiss: (DismissDirection direction) async {
        final TrackSwipeAction act = direction == DismissDirection.endToStart
            ? leftAction
            : rightAction;
        unawaited(_runTrackSwipeAction(act, song));
        return false;
      },
      child: tile,
    );
  }

  Widget _buildFavoriteButton(Song song, NeonColors colors) {
    final bool isFavorite = _favoriteKeys.contains(DbHelper.favoriteKey(song));
    return TerminalIconButton(
      icon: isFavorite ? Icons.favorite : Icons.favorite_border,
      tooltip: isFavorite ? 'Убрать из избранного' : 'В избранное',
      size: 34,
      iconSize: 17,
      active: isFavorite,
      inactiveColor: colors.textSecondary.withValues(alpha: 0.55),
      onPressed: () => _toggleFavorite(song),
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

  Widget _buildAlbumTile(_AlbumEntry album, NeonColors colors) {
    return ListTile(
      leading: Icon(Icons.album, color: colors.accentCyan),
      title: Text(
        album.name,
        style: AppType.mono(size: 14.5, height: 1.35, color: colors.textPrimary),
      ),
      subtitle: Text(
        '${album.trackCount} TRACKS',
        style: AppType.mono(size: 10.5, height: 1.35, color: colors.textSecondary),
      ),
      onTap: () {
        setState(() {
          _filterAlbum = album.name;
          _filterArtist = null;
          _filterDownloaded = false;
          _currentTab = 1;
        });
      },
    );
  }

  Widget _buildArtistTile(_ArtistEntry artist, NeonColors colors) {
    return ListTile(
      leading: Icon(Icons.person, color: colors.accentPink),
      title: Text(
        artist.name,
        style: AppType.mono(size: 14.5, height: 1.35, color: colors.textPrimary),
      ),
      subtitle: Text(
        '${artist.albumCount} ALBUMS / ${artist.trackCount} TRACKS',
        style: AppType.mono(size: 10.5, height: 1.35, color: colors.textSecondary),
      ),
      onTap: () {
        setState(() {
          _filterArtist = artist.name;
          _filterAlbum = null;
          _filterDownloaded = false;
          _currentTab = 1;
        });
      },
    );
  }
}

/// Album row of the library, independent of the platform media store.
class _AlbumEntry {
  const _AlbumEntry({required this.name, required this.trackCount});

  final String name;
  final int trackCount;
}

/// Artist row of the library, independent of the platform media store.
class _ArtistEntry {
  const _ArtistEntry({
    required this.name,
    required this.albumCount,
    required this.trackCount,
  });

  final String name;
  final int albumCount;
  final int trackCount;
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