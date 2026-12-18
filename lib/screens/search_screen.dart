import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/playlist_model.dart';
import '../models/song_model.dart';
import '../services/audio_player_handler.dart';
import '../services/db_helper.dart';
import '../services/download_service.dart';
import '../services/online_music_service.dart';
import '../theme/app_theme.dart';
import '../utils/formatters.dart';
import '../widgets/artwork_thumb.dart';
import '../widgets/global_backdrop.dart';
import '../widgets/terminal_button.dart';

/// Search backend sources toggleable from the Source Switcher bottom sheet.
enum SearchSource { local, youtube, soundcloud, deezer, jamendo, yandex }

extension SearchSourceX on SearchSource {
  String get label => switch (this) {
    SearchSource.local => 'ЛОКАЛЬНЫЕ',
    SearchSource.youtube => 'YOUTUBE',
    SearchSource.soundcloud => 'SOUNDCLOUD',
    SearchSource.deezer => 'DEEZER',
    SearchSource.jamendo => 'ОНЛАЙН JAMENDO',
    SearchSource.yandex => 'ЯНДЕКС ИМПОРТ',
  };

  String get shortLabel => switch (this) {
    SearchSource.local => 'ЛОК',
    SearchSource.youtube => 'YT',
    SearchSource.soundcloud => 'SC',
    SearchSource.deezer => 'DZ',
    SearchSource.jamendo => 'JAM',
    SearchSource.yandex => 'ЯМ',
  };

  String get subtitle => switch (this) {
    SearchSource.local => 'Треки, альбомы, артисты и плейлисты на устройстве',
    SearchSource.youtube => 'Потоковый поиск и загрузка аудио с YouTube',
    SearchSource.soundcloud => 'Независимые треки, ремиксы и сеты SoundCloud',
    SearchSource.deezer => 'Каталог Deezer с HD-обложками и полным аудио',
    SearchSource.jamendo => 'Онлайн-каталог Creative Commons с загрузкой MP3',
    SearchSource.yandex => 'Импорт плейлистов и поиск по перенесённым трекам',
  };

  IconData get icon => switch (this) {
    SearchSource.local => Icons.sd_storage_outlined,
    SearchSource.youtube => Icons.play_circle_outline,
    SearchSource.soundcloud => Icons.graphic_eq,
    SearchSource.deezer => Icons.album_outlined,
    SearchSource.jamendo => Icons.cloud_outlined,
    SearchSource.yandex => Icons.cloud_sync_outlined,
  };

  OnlineProvider? get onlineProvider => switch (this) {
    SearchSource.youtube => OnlineProvider.youtube,
    SearchSource.soundcloud => OnlineProvider.soundcloud,
    SearchSource.deezer => OnlineProvider.deezer,
    SearchSource.local || SearchSource.jamendo || SearchSource.yandex => null,
  };
}

/// Entity category filter chips in [SearchScreen].
enum SearchFilter { all, tracks, albums, artists, playlists }

extension SearchFilterX on SearchFilter {
  String get label => switch (this) {
    SearchFilter.all => 'ВСЁ',
    SearchFilter.tracks => 'ТРЕКИ',
    SearchFilter.albums => 'АЛЬБОМЫ',
    SearchFilter.artists => 'АРТИСТЫ',
    SearchFilter.playlists => 'ПЛЕЙЛИСТЫ',
  };
}

enum _TrackMenuAction { addToQueue, toggleFavorite, downloadOffline }

class _AlbumSummary {
  const _AlbumSummary({
    required this.name,
    required this.artist,
    required this.trackCount,
    required this.representativeSongId,
  });

  final String name;
  final String artist;
  final int trackCount;
  final int representativeSongId;
}

class _ArtistSummary {
  const _ArtistSummary({
    required this.name,
    required this.trackCount,
    required this.albumCount,
  });

  final String name;
  final int trackCount;
  final int albumCount;
}

class _JamendoTrack {
  const _JamendoTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.duration,
    required this.audioUrl,
    required this.downloadAllowed,
  });

  final String id;
  final String title;
  final String artist;
  final Duration duration;
  final String audioUrl;
  final bool downloadAllowed;
}

enum _BestMatchKind { track, artist, album, playlist }

class _BestMatch {
  const _BestMatch({
    required this.kind,
    required this.score,
    required this.title,
    required this.subtitle,
    this.song,
    this.artist,
    this.album,
    this.playlist,
  });

  final _BestMatchKind kind;
  final int score;
  final String title;
  final String subtitle;
  final Song? song;
  final _ArtistSummary? artist;
  final _AlbumSummary? album;
  final Playlist? playlist;
}

/// Unified Dotify-inspired multi-source search screen in cyberdeck style.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.songs,
    required this.playlists,
    required this.favoriteKeys,
    required this.player,
    required this.onPlaySongs,
    this.onOpenAlbum,
    this.onOpenArtist,
    this.onOpenPlaylist,
    this.onToggleFavorite,
    this.onDownloadComplete,
    this.onOpenYandexImport,
    this.jamendoClientId = '56d30c95',
    this.httpClient,
    this.onlineSearchOverride,
  });

  final List<Song> songs;
  final List<Playlist> playlists;
  final Set<String> favoriteKeys;
  final AudioPlayerHandler player;
  final void Function(List<Song> songs, int index) onPlaySongs;
  final ValueChanged<String>? onOpenAlbum;
  final ValueChanged<String>? onOpenArtist;
  final ValueChanged<Playlist>? onOpenPlaylist;
  final FutureOr<void> Function(Song song)? onToggleFavorite;
  final ValueChanged<String>? onDownloadComplete;
  final VoidCallback? onOpenYandexImport;
  final String jamendoClientId;
  final http.Client? httpClient;

  /// Optional search override for deterministic widget tests.
  final Future<List<Song>> Function(
    String query,
    Set<OnlineProvider> providers,
  )? onlineSearchOverride;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  static const String _kHistoryKey = 'search.history_v1';
  static const int _maxHistoryItems = 15;
  static const Duration _searchDebounceDelay = Duration(milliseconds: 450);
  static const Duration _jamendoTimeout = Duration(seconds: 8);

  final TextEditingController _queryController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  final Set<SearchSource> _sources = <SearchSource>{
    SearchSource.local,
    SearchSource.youtube,
    SearchSource.soundcloud,
    SearchSource.deezer,
  };
  SearchFilter _filter = SearchFilter.all;

  List<String> _history = <String>[];
  late Set<String> _favoriteKeys;

  // Multi-provider online search state (YouTube + SoundCloud + Deezer).
  Timer? _onlineDebounce;
  int _onlineRequestId = 0;
  bool _onlineLoading = false;
  String? _onlineError;
  List<Song> _onlineTracks = const <Song>[];
  String? _resolvingSongKey;
  final Map<String, double> _downloadProgress = <String, double>{};
  final Set<String> _downloadedOnlineKeys = <String>{};

  // Optional legacy Jamendo source state.
  Timer? _jamendoDebounce;
  int _jamendoRequestId = 0;
  bool _jamendoLoading = false;
  String? _jamendoError;
  List<_JamendoTrack> _jamendoTracks = const <_JamendoTrack>[];
  final Set<String> _downloadingJamendoIds = <String>{};
  final Set<String> _downloadedJamendoIds = <String>{};

  @override
  void initState() {
    super.initState();
    _favoriteKeys = Set<String>.of(widget.favoriteKeys);
    unawaited(_loadHistory());
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.favoriteKeys != widget.favoriteKeys) {
      _favoriteKeys = Set<String>.of(widget.favoriteKeys);
    }
  }

  @override
  void dispose() {
    _onlineDebounce?.cancel();
    _jamendoDebounce?.cancel();
    _onlineRequestId++;
    _jamendoRequestId++;
    _queryController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  String get _query => _queryController.text.trim();

  Set<OnlineProvider> get _enabledOnlineProviders => <OnlineProvider>{
    for (final SearchSource s in _sources)
      if (s.onlineProvider != null) s.onlineProvider!,
  };

  List<SearchSource> get _orderedActiveSources => <SearchSource>[
    for (final SearchSource s in SearchSource.values)
      if (_sources.contains(s)) s,
  ];

  static String _songKey(Song song) =>
      '${song.sourceTag}:${song.remoteId ?? song.path}:${song.id}';

  static String _shortBadgeCode(Song song) => switch (song.sourceTag) {
    'YOUTUBE' => 'YT',
    'SOUNDCLOUD' => 'SC',
    'DEEZER' => 'DZ',
    'JAMENDO' => 'JAM',
    'YANDEX' => 'ЯМ',
    _ => 'LOC',
  };

  Color _accentForSourceTag(
    BuildContext context,
    NeonColors colors,
    String sourceTag,
  ) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    return switch (sourceTag.toUpperCase()) {
      'YOUTUBE' || 'YT' =>
        isDark ? const Color(0xFFFF4F6D) : const Color(0xFFD62849),
      'SOUNDCLOUD' || 'SC' =>
        isDark ? const Color(0xFFFF9233) : const Color(0xFFD96B00),
      'DEEZER' || 'DZ' =>
        isDark ? const Color(0xFFA86BFF) : const Color(0xFF7B3FE4),
      'YANDEX' || 'ЯМ' => colors.accentPink,
      _ => colors.accentCyan,
    };
  }

  Color _accentForSearchSource(
    BuildContext context,
    NeonColors colors,
    SearchSource source,
  ) =>
      _accentForSourceTag(context, colors, source.shortLabel);

  // --- History persistence --------------------------------------------------

  Future<void> _loadHistory() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final List<String> saved =
          prefs.getStringList(_kHistoryKey) ?? <String>[];
      if (!mounted) return;
      setState(() => _history = List<String>.of(saved));
    } catch (_) {
      // Fail soft when SharedPreferences is unavailable.
    }
  }

  Future<void> _recordHistory(String rawQuery) async {
    final String cleaned = rawQuery.trim();
    if (cleaned.isEmpty) return;

    final List<String> next = <String>[
      cleaned,
      ..._history.where(
        (String item) => item.toLowerCase() != cleaned.toLowerCase(),
      ),
    ];
    if (next.length > _maxHistoryItems) {
      next.removeRange(_maxHistoryItems, next.length);
    }

    if (mounted) {
      setState(() => _history = next);
    }

    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kHistoryKey, next);
    } catch (_) {
      // Ignore persistence failures.
    }
  }

  Future<void> _removeHistoryItem(String item) async {
    final List<String> next =
        _history.where((String entry) => entry != item).toList();
    setState(() => _history = next);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kHistoryKey, next);
    } catch (_) {
      // Ignore persistence failures.
    }
  }

  Future<void> _clearHistory() async {
    setState(() => _history = <String>[]);
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kHistoryKey);
    } catch (_) {
      // Ignore persistence failures.
    }
  }

  // --- Query & multi-source search orchestration ----------------------------

  void _onQueryChanged(String _) {
    setState(() {});
    _scheduleOnlineSearch();
    _scheduleJamendoSearch();
  }

  void _applyHistoryQuery(String item) {
    _queryController.text = item;
    _queryController.selection = TextSelection.collapsed(offset: item.length);
    setState(() {});
    _scheduleOnlineSearch(immediate: true);
    _scheduleJamendoSearch(immediate: true);
  }

  void _clearQuery() {
    _queryController.clear();
    _onlineDebounce?.cancel();
    _jamendoDebounce?.cancel();
    _onlineRequestId++;
    _jamendoRequestId++;
    setState(() {
      _onlineLoading = false;
      _onlineError = null;
      _onlineTracks = const <Song>[];
      _jamendoLoading = false;
      _jamendoError = null;
      _jamendoTracks = const <_JamendoTrack>[];
    });
  }

  void _scheduleOnlineSearch({bool immediate = false}) {
    _onlineDebounce?.cancel();
    final Set<OnlineProvider> providers = _enabledOnlineProviders;
    if (providers.isEmpty) {
      if (_onlineLoading || _onlineTracks.isNotEmpty || _onlineError != null) {
        setState(() {
          _onlineLoading = false;
          _onlineError = null;
          _onlineTracks = const <Song>[];
        });
      }
      return;
    }

    final String q = _query;
    if (q.length < 2) {
      if (_onlineLoading || _onlineTracks.isNotEmpty || _onlineError != null) {
        setState(() {
          _onlineLoading = false;
          _onlineError = null;
          _onlineTracks = const <Song>[];
        });
      }
      return;
    }

    if (immediate) {
      unawaited(_searchOnline(q, providers));
    } else {
      _onlineDebounce = Timer(
        _searchDebounceDelay,
        () => unawaited(_searchOnline(q, providers)),
      );
    }
  }

  Future<void> _searchOnline(
    String query,
    Set<OnlineProvider> providers,
  ) async {
    final int requestId = ++_onlineRequestId;
    if (!mounted) return;
    setState(() {
      _onlineLoading = true;
      _onlineError = null;
    });

    try {
      final List<Song> results = widget.onlineSearchOverride != null
          ? await widget.onlineSearchOverride!(query, providers)
          : await OnlineMusicService.searchTracks(
              query,
              providers: providers,
              limitPerProvider: 10,
              client: widget.httpClient,
            );
      if (!mounted || requestId != _onlineRequestId) return;
      setState(() {
        _onlineLoading = false;
        _onlineTracks = results;
        _onlineError = null;
      });
    } catch (_) {
      if (!mounted || requestId != _onlineRequestId) return;
      setState(() {
        _onlineLoading = false;
        _onlineError = 'ОНЛАЙН-ПОИСК НЕДОСТУПЕН // ПРОВЕРЬТЕ СЕТЬ';
        _onlineTracks = const <Song>[];
      });
    }
  }

  Future<void> _playOnlineTrack(List<Song> queue, int index) async {
    if (index < 0 || index >= queue.length) return;
    final Song song = queue[index];
    unawaited(_recordHistory(_query));

    if (song.path.startsWith('http://') || song.path.startsWith('https://')) {
      widget.onPlaySongs(queue, index);
      return;
    }

    final String key = _songKey(song);
    if (_resolvingSongKey == key) return;
    setState(() => _resolvingSongKey = key);

    try {
      final String? resolvedUrl = await OnlineMusicService.resolveStreamUrl(
        song,
        client: widget.httpClient,
      );
      if (!mounted) return;
      setState(() {
        if (_resolvingSongKey == key) _resolvingSongKey = null;
      });

      if (resolvedUrl == null || resolvedUrl.isEmpty) {
        _toast('НЕ УДАЛОСЬ ПОЛУЧИТЬ ПОТОК // ${song.title}', isError: true);
        return;
      }

      final List<Song> updatedQueue = List<Song>.of(queue);
      final Song playable = song.copyWith(path: resolvedUrl);
      updatedQueue[index] = playable;

      // Also update cached list entry so subsequent taps are instant.
      final int onlineIdx = _onlineTracks.indexWhere(
        (Song item) => _songKey(item) == key,
      );
      if (onlineIdx >= 0) {
        final List<Song> refreshed = List<Song>.of(_onlineTracks);
        refreshed[onlineIdx] = playable;
        setState(() => _onlineTracks = refreshed);
      }

      widget.onPlaySongs(updatedQueue, index);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (_resolvingSongKey == key) _resolvingSongKey = null;
      });
      _toast('ОШИБКА ПОТОКА // ${song.title}', isError: true);
    }
  }

  Future<void> _downloadOnlineTrack(Song song) async {
    final String key = _songKey(song);
    if (_downloadProgress.containsKey(key)) return;

    setState(() => _downloadProgress[key] = 0.0);
    try {
      final String? savedPath = await OnlineMusicService.downloadTrack(
        song,
        client: widget.httpClient,
        onProgress: (double progress) {
          if (!mounted) return;
          setState(() {
            _downloadProgress[key] = progress.clamp(0.0, 1.0);
          });
        },
      );
      if (!mounted) return;

      if (savedPath != null && savedPath.isNotEmpty) {
        setState(() {
          _downloadProgress.remove(key);
          _downloadedOnlineKeys.add(key);
        });
        widget.onDownloadComplete?.call(savedPath);
        _toast('СКАЧАНО // ${song.title}');
      } else {
        setState(() => _downloadProgress.remove(key));
        _toast('ОШИБКА ЗАГРУЗКИ // ${song.title}', isError: true);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _downloadProgress.remove(key));
      _toast('ОШИБКА ЗАГРУЗКИ // ${song.title}', isError: true);
    }
  }

  Future<void> _addToQueue(Song song) async {
    Song readySong = song;
    if (song.isOnlineStream &&
        !song.path.startsWith('http://') &&
        !song.path.startsWith('https://')) {
      final String key = _songKey(song);
      setState(() => _resolvingSongKey = key);
      final String? resolved = await OnlineMusicService.resolveStreamUrl(
        song,
        client: widget.httpClient,
      );
      if (!mounted) return;
      setState(() {
        if (_resolvingSongKey == key) _resolvingSongKey = null;
      });
      if (resolved == null || resolved.isEmpty) {
        _toast('НЕ УДАЛОСЬ ДОБАВИТЬ В ОЧЕРЕДЬ // ${song.title}', isError: true);
        return;
      }
      readySong = song.copyWith(path: resolved);
    }

    final List<Song> nextQueue = <Song>[...widget.player.queue, readySong];
    widget.player.setQueue(nextQueue);
    _toast('В ОЧЕРЕДИ // ${readySong.title}');
  }

  // --- Optional Jamendo source ----------------------------------------------

  void _scheduleJamendoSearch({bool immediate = false}) {
    _jamendoDebounce?.cancel();
    if (!_sources.contains(SearchSource.jamendo)) {
      if (_jamendoLoading ||
          _jamendoTracks.isNotEmpty ||
          _jamendoError != null) {
        setState(() {
          _jamendoLoading = false;
          _jamendoError = null;
          _jamendoTracks = const <_JamendoTrack>[];
        });
      }
      return;
    }

    final String q = _query;
    if (q.length < 2) {
      setState(() {
        _jamendoLoading = false;
        _jamendoError = null;
        _jamendoTracks = const <_JamendoTrack>[];
      });
      return;
    }

    if (immediate) {
      unawaited(_searchJamendo(q));
    } else {
      _jamendoDebounce = Timer(
        _searchDebounceDelay,
        () => unawaited(_searchJamendo(q)),
      );
    }
  }

  Future<void> _searchJamendo(String query) async {
    final int requestId = ++_jamendoRequestId;
    final String clientId = widget.jamendoClientId.trim();
    if (clientId.isEmpty) {
      if (!mounted) return;
      setState(() {
        _jamendoLoading = false;
        _jamendoError = 'JAMENDO CLIENT ID НЕ ЗАДАН';
        _jamendoTracks = const <_JamendoTrack>[];
      });
      return;
    }

    setState(() {
      _jamendoLoading = true;
      _jamendoError = null;
    });

    final http.Client client = widget.httpClient ?? http.Client();
    final bool ownsClient = widget.httpClient == null;

    try {
      final Uri uri =
          Uri.https('api.jamendo.com', '/v3.0/tracks/', <String, String>{
        'client_id': clientId,
        'format': 'json',
        'limit': '12',
        'search': query,
      });

      final http.Response response =
          await client.get(uri).timeout(_jamendoTimeout);
      if (!mounted || requestId != _jamendoRequestId) return;

      if (response.statusCode != 200) {
        setState(() {
          _jamendoLoading = false;
          _jamendoError = 'ОШИБКА JAMENDO // HTTP ${response.statusCode}';
          _jamendoTracks = const <_JamendoTrack>[];
        });
        return;
      }

      final Object? decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        setState(() {
          _jamendoLoading = false;
          _jamendoError = 'НЕКОРРЕКТНЫЙ ОТВЕТ JAMENDO';
          _jamendoTracks = const <_JamendoTrack>[];
        });
        return;
      }

      final Object? rawList = decoded['results'] ?? decoded['tracks'];
      final List<_JamendoTrack> parsed = <_JamendoTrack>[];
      if (rawList is List<dynamic>) {
        for (final Object? item in rawList) {
          if (item is! Map<String, dynamic>) continue;
          final String audioUrl =
              (item['audiodownload'] as String? ?? '').trim().isNotEmpty
                  ? (item['audiodownload'] as String).trim()
                  : (item['audio'] as String? ?? '').trim();
          final String title = (item['name'] as String? ?? '').trim();
          final String artist = (item['artist_name'] as String? ?? '').trim();
          if (title.isEmpty) continue;
          final Object? rawDuration = item['duration'];
          final int seconds = rawDuration is num
              ? rawDuration.toInt()
              : int.tryParse(rawDuration?.toString() ?? '') ?? 0;
          parsed.add(
            _JamendoTrack(
              id: (item['id'] ?? '$artist|$title').toString(),
              title: title,
              artist: artist.isEmpty ? 'JAMENDO ARTIST' : artist,
              duration: Duration(seconds: seconds < 0 ? 0 : seconds),
              audioUrl: audioUrl,
              downloadAllowed: (item['audiodownload_allowed'] as bool?) ??
                  audioUrl.isNotEmpty,
            ),
          );
        }
      }

      setState(() {
        _jamendoLoading = false;
        _jamendoTracks = parsed;
        _jamendoError = null;
      });
    } on TimeoutException {
      if (!mounted || requestId != _jamendoRequestId) return;
      setState(() {
        _jamendoLoading = false;
        _jamendoError = 'ТАЙМАУТ ПОДКЛЮЧЕНИЯ К JAMENDO';
        _jamendoTracks = const <_JamendoTrack>[];
      });
    } catch (_) {
      if (!mounted || requestId != _jamendoRequestId) return;
      setState(() {
        _jamendoLoading = false;
        _jamendoError = 'JAMENDO НЕДОСТУПЕН // ПРОВЕРЬТЕ СЕТЬ';
        _jamendoTracks = const <_JamendoTrack>[];
      });
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<void> _downloadJamendoTrack(_JamendoTrack track) async {
    if (_downloadingJamendoIds.contains(track.id)) return;
    if (track.audioUrl.isEmpty || !track.downloadAllowed) {
      _toast('СКАЧИВАНИЕ НЕДОСТУПНО ДЛЯ ЭТОГО ТРЕКА', isError: true);
      return;
    }

    setState(() => _downloadingJamendoIds.add(track.id));
    final http.Client client = widget.httpClient ?? http.Client();
    final bool ownsClient = widget.httpClient == null;

    try {
      final http.Response response = await client
          .get(Uri.parse(track.audioUrl))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception('HTTP ${response.statusCode}');
      }

      final String dirPath = await DownloadService.resolveDownloadDirectory();
      final Directory dir = Directory(dirPath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final String safeArtist =
          track.artist.replaceAll(RegExp(r'[<>:/"\\|?*]'), '_').trim();
      final String safeTitle =
          track.title.replaceAll(RegExp(r'[<>:/"\\|?*]'), '_').trim();
      final String filePath = p.join(dir.path, '$safeArtist - $safeTitle.mp3');
      await File(filePath).writeAsBytes(response.bodyBytes, flush: true);

      if (!mounted) return;
      setState(() {
        _downloadingJamendoIds.remove(track.id);
        _downloadedJamendoIds.add(track.id);
      });
      widget.onDownloadComplete?.call(filePath);
      _toast('СКАЧАНО // ${track.title}');
    } catch (_) {
      if (!mounted) return;
      setState(() => _downloadingJamendoIds.remove(track.id));
      _toast('ОШИБКА ЗАГРУЗКИ // ${track.title}', isError: true);
    } finally {
      if (ownsClient) client.close();
    }
  }

  Future<void> _toggleFavorite(Song song) async {
    final String key = DbHelper.favoriteKey(song);
    setState(() {
      if (_favoriteKeys.contains(key)) {
        _favoriteKeys.remove(key);
      } else {
        _favoriteKeys.add(key);
      }
    });
    await widget.onToggleFavorite?.call(song);
  }

  // --- Source Switcher bottom sheet -----------------------------------------

  void _openSourceSwitcher() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        final NeonColors colors = sheetContext.neonColors;
        final double maxSheetHeight =
            MediaQuery.of(sheetContext).size.height * 0.86;
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setSheetState) {
            return SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxSheetHeight),
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.bgOverlay,
                    border: Border(
                      top: BorderSide(color: colors.accentCyan, width: 1.4),
                      left: BorderSide(color: colors.hairline),
                      right: BorderSide(color: colors.hairline),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.layers_outlined,
                              size: 16,
                              color: colors.accentCyan,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '// ИСТОЧНИКИ ПОИСКА',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.mono(
                                  size: 11,
                                  weight: FontWeight.w700,
                                  color: colors.textPrimary,
                                  letterSpacing: 1.1,
                                ),
                              ),
                            ),
                            TerminalIconButton(
                              icon: Icons.close,
                              tooltip: 'Закрыть',
                              size: 28,
                              iconSize: 15,
                              onPressed: () => Navigator.of(ctx).maybePop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final SearchSource source in SearchSource.values)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: _buildSourceOption(
                              ctx: ctx,
                              colors: colors,
                              source: source,
                              selected: _sources.contains(source),
                              onTap: () {
                                setSheetState(() {
                                  if (_sources.contains(source)) {
                                    if (_sources.length > 1) {
                                      _sources.remove(source);
                                    }
                                  } else {
                                    _sources.add(source);
                                  }
                                });
                                setState(() {});
                                _scheduleOnlineSearch(immediate: true);
                                _scheduleJamendoSearch(immediate: true);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSourceOption({
    required BuildContext ctx,
    required NeonColors colors,
    required SearchSource source,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final Color accent = _accentForSearchSource(ctx, colors, source);
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? accent.withValues(alpha: 0.14) : Colors.transparent,
          border: Border.all(
            color: selected ? accent : colors.hairline,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              source.icon,
              size: 17,
              color: selected ? accent : colors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          source.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.mono(
                            size: 10.5,
                            weight: FontWeight.w700,
                            color: selected ? accent : colors.textPrimary,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: selected
                                ? accent.withValues(alpha: 0.7)
                                : colors.hairline,
                          ),
                        ),
                        child: Text(
                          source.shortLabel,
                          style: AppType.mono(
                            size: 7.5,
                            weight: FontWeight.w700,
                            color: selected ? accent : colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    source.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected ? Icons.check_box : Icons.check_box_outline_blank,
              size: 18,
              color: selected ? accent : colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  // --- Local ranking --------------------------------------------------------

  static int _matchScore(String candidate, String lowerQuery) {
    final String c = candidate.trim().toLowerCase();
    if (c.isEmpty || lowerQuery.isEmpty) return 0;
    if (c == lowerQuery) return 100;
    if (c.startsWith(lowerQuery)) return 80;
    if (c
        .split(RegExp(r'[\s\-_/]+'))
        .any((String w) => w.startsWith(lowerQuery))) {
      return 65;
    }
    if (c.contains(lowerQuery)) return 45;
    return 0;
  }

  ({
    List<Song> tracks,
    List<_ArtistSummary> artists,
    List<_AlbumSummary> albums,
    List<Playlist> playlists,
    _BestMatch? best,
  }) _computeLocalResults(String rawQuery) {
    final String lower = rawQuery.toLowerCase();

    final List<({Song song, int score})> scoredTracks =
        <({Song song, int score})>[];
    for (final Song song in widget.songs) {
      final int titleScore = _matchScore(song.title, lower);
      final int artistScore = (_matchScore(song.artist, lower) * 0.85).round();
      final int albumScore = (_matchScore(song.album, lower) * 0.7).round();
      final int bestScore = <int>[titleScore, artistScore, albumScore]
          .reduce((int a, int b) => a > b ? a : b);
      if (bestScore > 0) {
        scoredTracks.add((song: song, score: bestScore));
      }
    }
    scoredTracks.sort((a, b) {
      final int cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return a.song.title.toLowerCase().compareTo(b.song.title.toLowerCase());
    });

    final Map<String, ({int count, Set<String> albums})> artistAgg =
        <String, ({int count, Set<String> albums})>{};
    final Map<String, ({String artist, int count, int songId})> albumAgg =
        <String, ({String artist, int count, int songId})>{};

    for (final Song song in widget.songs) {
      final String artistName =
          song.artist.trim().isEmpty ? 'UNKNOWN ARTIST' : song.artist.trim();
      final ({int count, Set<String> albums})? prevArtist =
          artistAgg[artistName];
      if (prevArtist == null) {
        artistAgg[artistName] = (count: 1, albums: <String>{song.album});
      } else {
        prevArtist.albums.add(song.album);
        artistAgg[artistName] = (
          count: prevArtist.count + 1,
          albums: prevArtist.albums,
        );
      }

      final String albumName =
          song.album.trim().isEmpty ? 'UNKNOWN ALBUM' : song.album.trim();
      final ({String artist, int count, int songId})? prevAlbum =
          albumAgg[albumName];
      if (prevAlbum == null) {
        albumAgg[albumName] = (
          artist: artistName,
          count: 1,
          songId: song.id,
        );
      } else {
        albumAgg[albumName] = (
          artist: prevAlbum.artist,
          count: prevAlbum.count + 1,
          songId: prevAlbum.songId,
        );
      }
    }

    final List<({_ArtistSummary artist, int score})> scoredArtists =
        <({_ArtistSummary artist, int score})>[];
    artistAgg.forEach((String name, ({int count, Set<String> albums}) stats) {
      final int score = _matchScore(name, lower);
      if (score > 0) {
        scoredArtists.add((
          artist: _ArtistSummary(
            name: name,
            trackCount: stats.count,
            albumCount: stats.albums.length,
          ),
          score: score,
        ));
      }
    });
    scoredArtists.sort((a, b) => b.score.compareTo(a.score));

    final List<({_AlbumSummary album, int score})> scoredAlbums =
        <({_AlbumSummary album, int score})>[];
    albumAgg.forEach(
      (String name, ({String artist, int count, int songId}) stats) {
        final int nameScore = _matchScore(name, lower);
        final int artistScore =
            (_matchScore(stats.artist, lower) * 0.75).round();
        final int score = nameScore > artistScore ? nameScore : artistScore;
        if (score > 0) {
          scoredAlbums.add((
            album: _AlbumSummary(
              name: name,
              artist: stats.artist,
              trackCount: stats.count,
              representativeSongId: stats.songId,
            ),
            score: score,
          ));
        }
      },
    );
    scoredAlbums.sort((a, b) => b.score.compareTo(a.score));

    final List<({Playlist playlist, int score})> scoredPlaylists =
        <({Playlist playlist, int score})>[];
    for (final Playlist pl in widget.playlists) {
      final int score = _matchScore(pl.name, lower);
      if (score > 0) {
        scoredPlaylists.add((playlist: pl, score: score));
      }
    }
    scoredPlaylists.sort((a, b) => b.score.compareTo(a.score));

    final List<_BestMatch> candidates = <_BestMatch>[
      if (scoredTracks.isNotEmpty)
        _BestMatch(
          kind: _BestMatchKind.track,
          score: scoredTracks.first.score + 2,
          title: scoredTracks.first.song.title,
          subtitle:
              '${scoredTracks.first.song.artist} • ${scoredTracks.first.song.durationLabel}',
          song: scoredTracks.first.song,
        ),
      if (scoredArtists.isNotEmpty)
        _BestMatch(
          kind: _BestMatchKind.artist,
          score: scoredArtists.first.score + 1,
          title: scoredArtists.first.artist.name,
          subtitle:
              '${scoredArtists.first.artist.trackCount} треков • ${scoredArtists.first.artist.albumCount} альбомов',
          artist: scoredArtists.first.artist,
        ),
      if (scoredAlbums.isNotEmpty)
        _BestMatch(
          kind: _BestMatchKind.album,
          score: scoredAlbums.first.score,
          title: scoredAlbums.first.album.name,
          subtitle:
              '${scoredAlbums.first.album.artist} • ${scoredAlbums.first.album.trackCount} треков',
          album: scoredAlbums.first.album,
        ),
      if (scoredPlaylists.isNotEmpty)
        _BestMatch(
          kind: _BestMatchKind.playlist,
          score: scoredPlaylists.first.score,
          title: scoredPlaylists.first.playlist.name,
          subtitle: '${scoredPlaylists.first.playlist.trackCount} треков',
          playlist: scoredPlaylists.first.playlist,
        ),
    ]..sort((a, b) => b.score.compareTo(a.score));

    return (
      tracks: scoredTracks.map((e) => e.song).toList(growable: false),
      artists: scoredArtists.map((e) => e.artist).toList(growable: false),
      albums: scoredAlbums.map((e) => e.album).toList(growable: false),
      playlists: scoredPlaylists.map((e) => e.playlist).toList(growable: false),
      best: candidates.isEmpty ? null : candidates.first,
    );
  }

  void _toast(String text, {bool isError = false}) {
    if (!mounted) return;
    final NeonColors colors = context.neonColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: colors.bgOverlay,
          duration: const Duration(seconds: 2),
          content: Text(
            text,
            style: AppType.mono(
              size: 10,
              color: isError ? colors.accentPink : colors.accentCyan,
              letterSpacing: 0.7,
            ),
          ),
        ),
      );
  }

  // --- Build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const GlobalBackdrop(showGrid: false, subtle: true),
          SafeArea(
            child: Column(
              children: <Widget>[
                _buildSearchBar(colors),
                _buildToolbarRow(colors),
                Container(height: 1, color: colors.hairline),
                Expanded(
                  child: _query.isEmpty
                      ? _buildHistoryState(colors)
                      : _buildResultsState(colors),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      child: Row(
        children: <Widget>[
          TerminalIconButton(
            icon: Icons.arrow_back,
            tooltip: 'Назад',
            size: 36,
            iconSize: 18,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 38,
              decoration: BoxDecoration(
                color: colors.bgOverlay.withValues(alpha: 0.85),
                border: Border.all(
                  color: _query.isNotEmpty
                      ? colors.accentCyan.withValues(alpha: 0.8)
                      : colors.hairline,
                ),
              ),
              child: Row(
                children: <Widget>[
                  const SizedBox(width: 8),
                  Icon(Icons.search, size: 16, color: colors.accentCyan),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _queryController,
                      focusNode: _focusNode,
                      onChanged: _onQueryChanged,
                      onSubmitted: (String value) {
                        unawaited(_recordHistory(value));
                        _scheduleOnlineSearch(immediate: true);
                        _scheduleJamendoSearch(immediate: true);
                      },
                      textInputAction: TextInputAction.search,
                      style: AppType.mono(
                        size: 11.5,
                        color: colors.textPrimary,
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: 'Треки, артисты, YouTube, SC...',
                        hintStyle: AppType.mono(
                          size: 10.5,
                          color: colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                  if (_onlineLoading)
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.5,
                          color: colors.accentCyan,
                        ),
                      ),
                    ),
                  if (_query.isNotEmpty)
                    InkWell(
                      onTap: _clearQuery,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        child: Icon(
                          Icons.close,
                          size: 16,
                          color: colors.accentPink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Combines the Source Switcher Pill (`ЛОК · YT · SC · DZ`) and horizontal
  /// category filter chips cleanly without horizontal overflow at 360dp.
  Widget _buildToolbarRow(NeonColors colors) {
    final List<SearchSource> activeSources = _orderedActiveSources;
    return SizedBox(
      height: 36,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 7),
        child: Row(
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 162),
              child: InkWell(
                onTap: _openSourceSwitcher,
                child: Container(
                  height: 29,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  decoration: BoxDecoration(
                    color: colors.accentCyan.withValues(alpha: 0.13),
                    border: Border.all(
                      color: colors.accentCyan.withValues(alpha: 0.72),
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.layers_outlined,
                          size: 13,
                          color: colors.accentCyan,
                        ),
                        const SizedBox(width: 5),
                        for (int i = 0; i < activeSources.length; i++) ...<Widget>[
                          if (i > 0)
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 3),
                              child: Text(
                                '·',
                                style: AppType.mono(
                                  size: 9,
                                  weight: FontWeight.w700,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                          Text(
                            activeSources[i].shortLabel,
                            style: AppType.mono(
                              size: 8.5,
                              weight: FontWeight.w700,
                              color: _accentForSearchSource(
                                context,
                                colors,
                                activeSources[i],
                              ),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: SearchFilter.values.length,
                separatorBuilder: (_, __) => const SizedBox(width: 5),
                itemBuilder: (BuildContext context, int index) {
                  final SearchFilter filter = SearchFilter.values[index];
                  final bool active = _filter == filter;
                  return InkWell(
                    onTap: () => setState(() => _filter = filter),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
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
                        filter.label,
                        style: AppType.mono(
                          size: 8.5,
                          weight: active ? FontWeight.w700 : FontWeight.w400,
                          color: active
                              ? colors.accentCyan
                              : colors.textSecondary,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistoryState(NeonColors colors) {
    if (_history.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.manage_search, size: 40, color: colors.textSecondary),
              const SizedBox(height: 10),
              Text(
                '// ЕДИНЫЙ ПОИСК',
                style: AppType.mono(
                  size: 11,
                  weight: FontWeight.w700,
                  color: colors.accentCyan,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Ищите и слушайте треки напрямую с YouTube, SoundCloud, Deezer и в локальной медиатеке.',
                textAlign: TextAlign.center,
                style: AppType.mono(
                  size: 10,
                  color: colors.textSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '// ИСТОРИЯ ПОИСКА',
                style: AppType.mono(
                  size: 9.5,
                  weight: FontWeight.w700,
                  color: colors.accentCyan,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            TerminalButton(
              label: '[ ОЧИСТИТЬ ]',
              compact: true,
              accent: colors.accentPink,
              onPressed: _clearHistory,
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final String item in _history)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.52),
              border: Border.all(color: colors.hairline),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: InkWell(
                    onTap: () => _applyHistoryQuery(item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 10,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(
                            Icons.history,
                            size: 16,
                            color: colors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              item,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 11,
                                color: colors.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                InkWell(
                  onTap: () => unawaited(_removeHistoryItem(item)),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Icon(
                      Icons.close,
                      size: 15,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildResultsState(NeonColors colors) {
    final bool includeLocal = _sources.contains(SearchSource.local);
    final bool includeOnline = _enabledOnlineProviders.isNotEmpty;
    final bool includeJamendo = _sources.contains(SearchSource.jamendo);
    final bool includeYandex = _sources.contains(SearchSource.yandex);

    final ({
      List<Song> tracks,
      List<_ArtistSummary> artists,
      List<_AlbumSummary> albums,
      List<Playlist> playlists,
      _BestMatch? best,
    }) local = includeLocal
        ? _computeLocalResults(_query)
        : (
            tracks: const <Song>[],
            artists: const <_ArtistSummary>[],
            albums: const <_AlbumSummary>[],
            playlists: const <Playlist>[],
            best: null,
          );

    final bool showTracks =
        _filter == SearchFilter.all || _filter == SearchFilter.tracks;
    final bool showArtists =
        _filter == SearchFilter.all || _filter == SearchFilter.artists;
    final bool showAlbums =
        _filter == SearchFilter.all || _filter == SearchFilter.albums;
    final bool showPlaylists =
        _filter == SearchFilter.all || _filter == SearchFilter.playlists;

    final bool hasAnyLocal = (showTracks && local.tracks.isNotEmpty) ||
        (showArtists && local.artists.isNotEmpty) ||
        (showAlbums && local.albums.isNotEmpty) ||
        (showPlaylists && local.playlists.isNotEmpty);

    // Promote top online track to Best Result when local has no best match.
    final _BestMatch? bestMatch = local.best ??
        (includeOnline && _onlineTracks.isNotEmpty
            ? _BestMatch(
                kind: _BestMatchKind.track,
                score: 90,
                title: _onlineTracks.first.title,
                subtitle:
                    '${_onlineTracks.first.artist} • ${_shortBadgeCode(_onlineTracks.first)} ${_onlineTracks.first.durationLabel}',
                song: _onlineTracks.first,
              )
            : null);

    final List<Widget> sections = <Widget>[];

    if (_filter == SearchFilter.all && bestMatch != null) {
      sections.add(_buildSectionLabel(colors, '// ЛУЧШИЙ РЕЗУЛЬТАТ'));
      sections.add(const SizedBox(height: 6));
      sections.add(
        _buildBestResultCard(
          colors,
          bestMatch,
          bestMatch.song?.isOnlineStream == true ? _onlineTracks : local.tracks,
        ),
      );
      sections.add(const SizedBox(height: 14));
    }

    if (includeLocal && showTracks && local.tracks.isNotEmpty) {
      sections.add(
        _buildSectionLabel(colors, '// ЛОКАЛЬНЫЕ ТРЕКИ (${local.tracks.length})'),
      );
      sections.add(const SizedBox(height: 6));
      for (int i = 0; i < local.tracks.length; i++) {
        sections.add(
          _buildTrackRow(colors, local.tracks[i], local.tracks, i),
        );
      }
      sections.add(const SizedBox(height: 12));
    }

    if (includeOnline && showTracks) {
      final String header = _onlineTracks.isNotEmpty
          ? '// ОНЛАЙН ТРЕКИ (${_onlineTracks.length})'
          : '// ОНЛАЙН ПОИСК';
      sections.add(_buildSectionLabel(colors, header));
      sections.add(const SizedBox(height: 6));
      sections.add(_buildOnlineSection(colors));
      sections.add(const SizedBox(height: 12));
    }

    if (includeLocal && showArtists && local.artists.isNotEmpty) {
      sections.add(
        _buildSectionLabel(colors, '// АРТИСТЫ (${local.artists.length})'),
      );
      sections.add(const SizedBox(height: 6));
      for (final _ArtistSummary artist in local.artists) {
        sections.add(_buildArtistRow(colors, artist));
      }
      sections.add(const SizedBox(height: 12));
    }

    if (includeLocal && showAlbums && local.albums.isNotEmpty) {
      sections.add(
        _buildSectionLabel(colors, '// АЛЬБОМЫ (${local.albums.length})'),
      );
      sections.add(const SizedBox(height: 6));
      for (final _AlbumSummary album in local.albums) {
        sections.add(_buildAlbumRow(colors, album));
      }
      sections.add(const SizedBox(height: 12));
    }

    if (includeLocal && showPlaylists && local.playlists.isNotEmpty) {
      sections.add(
        _buildSectionLabel(colors, '// ПЛЕЙЛИСТЫ (${local.playlists.length})'),
      );
      sections.add(const SizedBox(height: 6));
      for (final Playlist playlist in local.playlists) {
        sections.add(_buildPlaylistRow(colors, playlist));
      }
      sections.add(const SizedBox(height: 12));
    }

    if (includeJamendo && showTracks) {
      sections.add(_buildSectionLabel(colors, '// ОНЛАЙН JAMENDO'));
      sections.add(const SizedBox(height: 6));
      sections.add(_buildJamendoSection(colors));
      sections.add(const SizedBox(height: 12));
    }

    if (includeYandex) {
      sections.add(_buildSectionLabel(colors, '// ЯНДЕКС ИМПОРТ'));
      sections.add(const SizedBox(height: 6));
      sections.add(_buildYandexCard(colors));
      sections.add(const SizedBox(height: 12));
    }

    if (!hasAnyLocal &&
        !(includeOnline && showTracks) &&
        !(includeJamendo && showTracks) &&
        !includeYandex) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.search_off, size: 38, color: colors.textSecondary),
              const SizedBox(height: 10),
              Text(
                'НИЧЕГО НЕ НАЙДЕНО',
                style: AppType.mono(
                  size: 11,
                  weight: FontWeight.w700,
                  color: colors.textPrimary,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Попробуйте другой запрос или переключите фильтр на ВСЁ / ТРЕКИ.',
                textAlign: TextAlign.center,
                style: AppType.mono(
                  size: 9.5,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: sections,
    );
  }

  Widget _buildSectionLabel(NeonColors colors, String text) {
    return Text(
      text,
      style: AppType.mono(
        size: 9.5,
        weight: FontWeight.w700,
        color: colors.accentCyan,
        letterSpacing: 1.3,
      ),
    );
  }

  Widget _buildOnlineSection(NeonColors colors) {
    if (_query.length < 2) {
      return _buildInfoBox(
        colors,
        'Введите минимум 2 символа для онлайн-поиска.',
      );
    }
    if (_onlineLoading && _onlineTracks.isEmpty) {
      return _buildOnlineLoadingSkeleton(colors);
    }
    if (_onlineError != null && _onlineTracks.isEmpty) {
      return _buildOnlineErrorBox(colors, _onlineError!);
    }
    if (_onlineTracks.isEmpty) {
      return _buildInfoBox(
        colors,
        'В выбранных онлайн-источниках совпадений не найдено.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_onlineLoading)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: LinearProgressIndicator(
              minHeight: 2,
              backgroundColor: colors.hairline,
              color: colors.accentCyan,
            ),
          ),
        for (int i = 0; i < _onlineTracks.length; i++)
          _buildTrackRow(colors, _onlineTracks[i], _onlineTracks, i),
      ],
    );
  }

  Widget _buildOnlineLoadingSkeleton(NeonColors colors) {
    final String activeList = _orderedActiveSources
        .where((SearchSource s) => s.onlineProvider != null)
        .map((SearchSource s) => s.shortLabel)
        .join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          margin: const EdgeInsets.only(bottom: 6),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.6),
            border: Border.all(color: colors.accentCyan.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  color: colors.accentCyan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'СКАНИРОВАНИЕ ПОТОКОВ: $activeList...',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 9.5,
                    weight: FontWeight.w700,
                    color: colors.accentCyan,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (int i = 0; i < 3; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.42),
              border: Border.all(color: colors.hairline),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  color: colors.hairline,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        height: 10,
                        width: i == 1 ? 130 : 170,
                        color: colors.hairline,
                      ),
                      const SizedBox(height: 6),
                      Container(
                        height: 8,
                        width: 100,
                        color: colors.hairline.withValues(alpha: 0.65),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildOnlineErrorBox(NeonColors colors, String message) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.55),
        border: Border.all(color: colors.accentPink.withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.wifi_off, size: 16, color: colors.accentPink),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: AppType.mono(size: 9.5, color: colors.accentPink),
            ),
          ),
          const SizedBox(width: 8),
          TerminalButton(
            label: '[ ПОВТОР ]',
            compact: true,
            accent: colors.accentCyan,
            onPressed: () => _scheduleOnlineSearch(immediate: true),
          ),
        ],
      ),
    );
  }

  // --- Best Result card -----------------------------------------------------

  Widget _buildBestResultCard(
    NeonColors colors,
    _BestMatch best,
    List<Song> matchedTracks,
  ) {
    final String badge = switch (best.kind) {
      _BestMatchKind.track => best.song?.isOnlineStream == true
          ? 'ТРЕК • ${_shortBadgeCode(best.song!)}'
          : 'ТРЕК',
      _BestMatchKind.artist => 'АРТИСТ',
      _BestMatchKind.album => 'АЛЬБОМ',
      _BestMatchKind.playlist => 'ПЛЕЙЛИСТ',
    };

    void handleOpen() {
      unawaited(_recordHistory(_query));
      switch (best.kind) {
        case _BestMatchKind.track:
          final Song song = best.song!;
          final int idx = matchedTracks.indexWhere((Song s) => s.id == song.id);
          final int safeIdx = idx < 0 ? 0 : idx;
          if (song.isOnlineStream) {
            unawaited(_playOnlineTrack(matchedTracks, safeIdx));
          } else {
            widget.onPlaySongs(matchedTracks, safeIdx);
          }
        case _BestMatchKind.artist:
          widget.onOpenArtist?.call(best.artist!.name);
        case _BestMatchKind.album:
          widget.onOpenAlbum?.call(best.album!.name);
        case _BestMatchKind.playlist:
          widget.onOpenPlaylist?.call(best.playlist!);
      }
    }

    Widget leading;
    switch (best.kind) {
      case _BestMatchKind.track:
        leading = _buildSongThumb(colors, best.song!, size: 54, active: true);
      case _BestMatchKind.album:
        leading = ArtworkThumb(
          songId: best.album!.representativeSongId,
          size: 54,
          active: true,
        );
      case _BestMatchKind.artist:
        leading = _buildArtistAvatar(colors, best.artist!.name, size: 54);
      case _BestMatchKind.playlist:
        leading = Container(
          width: 54,
          height: 54,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.accentCyan.withValues(alpha: 0.14),
            border: Border.all(color: colors.accentCyan),
          ),
          child: Icon(Icons.queue_music, color: colors.accentCyan, size: 24),
        );
    }

    return InkWell(
      onTap: handleOpen,
      child: Container(
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: colors.accentCyan.withValues(alpha: 0.1),
          border: Border.all(color: colors.accentCyan, width: 1.3),
        ),
        child: Row(
          children: <Widget>[
            leading,
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    color: colors.accentCyan,
                    child: Text(
                      badge,
                      style: AppType.mono(
                        size: 8,
                        weight: FontWeight.w700,
                        color: colors.onAccent,
                        letterSpacing: 0.9,
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    best.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 12,
                      weight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    best.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 9.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TerminalIconButton(
              icon: best.kind == _BestMatchKind.track
                  ? Icons.play_arrow
                  : Icons.arrow_forward,
              tooltip: best.kind == _BestMatchKind.track
                  ? 'Воспроизвести'
                  : 'Открыть',
              active: true,
              size: 36,
              iconSize: 18,
              onPressed: handleOpen,
            ),
          ],
        ),
      ),
    );
  }

  // --- Unified Track Row (Local + Online) -----------------------------------

  Widget _buildSongThumb(
    NeonColors colors,
    Song song, {
    double size = 44,
    bool active = false,
  }) {
    if (!song.isOnlineStream) {
      return ArtworkThumb(
        songId: song.id,
        title: song.title,
        artist: song.artist,
        coverUrl: song.coverUrl,
        size: size,
        active: active,
      );
    }

    final Color accent = _accentForSourceTag(context, colors, song.sourceTag);
    final String? cover = song.coverUrl?.trim();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        border: Border.all(
          color: active ? accent : accent.withValues(alpha: 0.55),
        ),
      ),
      child: cover != null && cover.isNotEmpty
          ? Image.network(
              cover,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) =>
                  _buildOnlineCoverPlaceholder(accent, song.sourceTag, size),
              loadingBuilder: (
                BuildContext context,
                Widget child,
                ImageChunkEvent? loadingProgress,
              ) {
                if (loadingProgress == null) return child;
                return _buildOnlineCoverPlaceholder(
                  accent,
                  song.sourceTag,
                  size,
                );
              },
            )
          : _buildOnlineCoverPlaceholder(accent, song.sourceTag, size),
    );
  }

  Widget _buildOnlineCoverPlaceholder(
    Color accent,
    String sourceTag,
    double size,
  ) {
    final IconData icon = switch (sourceTag.toUpperCase()) {
      'YOUTUBE' => Icons.play_circle_outline,
      'SOUNDCLOUD' => Icons.graphic_eq,
      'DEEZER' => Icons.album_outlined,
      _ => Icons.music_note,
    };
    return Center(
      child: Icon(icon, size: size * 0.45, color: accent),
    );
  }

  Widget _buildTrackRow(
    NeonColors colors,
    Song song,
    List<Song> queue,
    int index,
  ) {
    final bool isOnline = song.isOnlineStream;
    final String key = _songKey(song);
    final bool isResolving = _resolvingSongKey == key;
    final double? dlProgress = _downloadProgress[key];
    final bool isDownloading = dlProgress != null;
    final bool isDownloaded = _downloadedOnlineKeys.contains(key);
    final bool isFav = _favoriteKeys.contains(DbHelper.favoriteKey(song));
    final Color badgeAccent =
        _accentForSourceTag(context, colors, song.sourceTag);
    final String badgeText = '${_shortBadgeCode(song)} ${song.durationLabel}';

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: isOnline ? 0.62 : 0.54),
        border: Border.all(
          color: isOnline
              ? badgeAccent.withValues(alpha: 0.32)
              : colors.hairline,
        ),
      ),
      child: InkWell(
        onTap: () {
          if (isOnline) {
            unawaited(_playOnlineTrack(queue, index));
          } else {
            unawaited(_recordHistory(_query));
            widget.onPlaySongs(queue, index);
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: <Widget>[
              Stack(
                alignment: Alignment.center,
                children: <Widget>[
                  _buildSongThumb(colors, song, size: 44),
                  if (isResolving)
                    Container(
                      width: 44,
                      height: 44,
                      color: colors.bgOverlay.withValues(alpha: 0.72),
                      alignment: Alignment.center,
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: badgeAccent,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 11,
                        weight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: <Widget>[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: badgeAccent.withValues(alpha: 0.14),
                            border: Border.all(
                              color: badgeAccent.withValues(alpha: 0.65),
                            ),
                          ),
                          child: Text(
                            badgeText,
                            style: AppType.mono(
                              size: 8,
                              weight: FontWeight.w700,
                              color: badgeAccent,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.mono(
                              size: 9,
                              color: colors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              if (isOnline) ...<Widget>[
                if (isDownloading)
                  Container(
                    width: 34,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.accentCyan.withValues(alpha: 0.12),
                      border: Border.all(color: colors.accentCyan),
                    ),
                    child: Text(
                      '${(dlProgress * 100).round()}%',
                      style: AppType.mono(
                        size: 8,
                        weight: FontWeight.w700,
                        color: colors.accentCyan,
                      ),
                    ),
                  )
                else
                  TerminalIconButton(
                    icon: isDownloaded ? Icons.check : Icons.download,
                    tooltip: isDownloaded ? 'Скачано' : 'Скачать в офлайн',
                    active: isDownloaded,
                    activeColor: colors.accentCyan,
                    size: 30,
                    iconSize: 15,
                    onPressed: isDownloaded
                        ? null
                        : () => unawaited(_downloadOnlineTrack(song)),
                  ),
              ] else if (widget.onToggleFavorite != null) ...<Widget>[
                InkWell(
                  onTap: () => unawaited(_toggleFavorite(song)),
                  child: Padding(
                    padding: const EdgeInsets.all(5),
                    child: Icon(
                      isFav ? Icons.favorite : Icons.favorite_border,
                      size: 17,
                      color: isFav ? colors.accentPink : colors.textSecondary,
                    ),
                  ),
                ),
              ],
              _buildTrackActionMenu(
                colors: colors,
                song: song,
                isFav: isFav,
                isOnline: isOnline,
                isDownloaded: isDownloaded,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTrackActionMenu({
    required NeonColors colors,
    required Song song,
    required bool isFav,
    required bool isOnline,
    required bool isDownloaded,
  }) {
    return PopupMenuButton<_TrackMenuAction>(
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 168),
      color: colors.bgOverlay,
      tooltip: 'Действия',
      icon: Icon(
        Icons.more_vert,
        size: 18,
        color: colors.textSecondary,
      ),
      onSelected: (_TrackMenuAction action) {
        switch (action) {
          case _TrackMenuAction.addToQueue:
            unawaited(_addToQueue(song));
          case _TrackMenuAction.toggleFavorite:
            unawaited(_toggleFavorite(song));
          case _TrackMenuAction.downloadOffline:
            unawaited(_downloadOnlineTrack(song));
        }
      },
      itemBuilder: (BuildContext ctx) => <PopupMenuEntry<_TrackMenuAction>>[
        PopupMenuItem<_TrackMenuAction>(
          value: _TrackMenuAction.addToQueue,
          child: Row(
            children: <Widget>[
              Icon(Icons.playlist_add, size: 16, color: colors.accentCyan),
              const SizedBox(width: 8),
              Text(
                'В очередь',
                style: AppType.mono(size: 10, color: colors.textPrimary),
              ),
            ],
          ),
        ),
        if (widget.onToggleFavorite != null)
          PopupMenuItem<_TrackMenuAction>(
            value: _TrackMenuAction.toggleFavorite,
            child: Row(
              children: <Widget>[
                Icon(
                  isFav ? Icons.favorite : Icons.favorite_border,
                  size: 16,
                  color: colors.accentPink,
                ),
                const SizedBox(width: 8),
                Text(
                  isFav ? 'Убрать из любимых' : 'В любимые',
                  style: AppType.mono(size: 10, color: colors.textPrimary),
                ),
              ],
            ),
          ),
        if (isOnline && !isDownloaded)
          PopupMenuItem<_TrackMenuAction>(
            value: _TrackMenuAction.downloadOffline,
            child: Row(
              children: <Widget>[
                Icon(Icons.download, size: 16, color: colors.accentCyan),
                const SizedBox(width: 8),
                Text(
                  'Скачать в офлайн',
                  style: AppType.mono(size: 10, color: colors.textPrimary),
                ),
              ],
            ),
          ),
      ],
    );
  }

  // --- Local Artist / Album / Playlist rows ---------------------------------

  Widget _buildArtistRow(NeonColors colors, _ArtistSummary artist) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.54),
        border: Border.all(color: colors.hairline),
      ),
      child: InkWell(
        onTap: () {
          unawaited(_recordHistory(_query));
          widget.onOpenArtist?.call(artist.name);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: <Widget>[
              _buildArtistAvatar(colors, artist.name, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      artist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 11,
                        weight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${artist.trackCount} треков • ${artist.albumCount} альбомов',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(size: 9, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildArtistAvatar(
    NeonColors colors,
    String artistName, {
    double size = 42,
  }) {
    final String initials = _initialsFor(artistName);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.accentPink.withValues(alpha: 0.14),
        border: Border.all(color: colors.accentPink.withValues(alpha: 0.7)),
      ),
      child: Text(
        initials,
        style: AppType.mono(
          size: size * 0.34,
          weight: FontWeight.w700,
          color: colors.accentPink,
        ),
      ),
    );
  }

  Widget _buildAlbumRow(NeonColors colors, _AlbumSummary album) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.54),
        border: Border.all(color: colors.hairline),
      ),
      child: InkWell(
        onTap: () {
          unawaited(_recordHistory(_query));
          widget.onOpenAlbum?.call(album.name);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: <Widget>[
              ArtworkThumb(songId: album.representativeSongId, size: 42),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      album.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 11,
                        weight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${album.artist} • ${album.trackCount} треков',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(size: 9, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlaylistRow(NeonColors colors, Playlist playlist) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.54),
        border: Border.all(color: colors.hairline),
      ),
      child: InkWell(
        onTap: () {
          unawaited(_recordHistory(_query));
          widget.onOpenPlaylist?.call(playlist);
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.accentCyan.withValues(alpha: 0.12),
                  border: Border.all(
                    color: colors.accentCyan.withValues(alpha: 0.5),
                  ),
                ),
                child: Icon(
                  Icons.folder_outlined,
                  size: 20,
                  color: colors.accentCyan,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 11,
                        weight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${playlist.trackCount} треков',
                      style: AppType.mono(size: 9, color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: colors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  // --- Jamendo & Yandex sections --------------------------------------------

  Widget _buildJamendoSection(NeonColors colors) {
    if (_query.length < 2) {
      return _buildInfoBox(
        colors,
        'Введите минимум 2 символа для поиска в каталоге Jamendo.',
      );
    }
    if (_jamendoLoading) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.bgOverlay.withValues(alpha: 0.55),
          border: Border.all(color: colors.hairline),
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                color: colors.accentCyan,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              'ПОИСК В JAMENDO...',
              style: AppType.mono(size: 10, color: colors.accentCyan),
            ),
          ],
        ),
      );
    }
    if (_jamendoError != null) {
      return _buildInfoBox(colors, _jamendoError!, isError: true);
    }
    if (_jamendoTracks.isEmpty) {
      return _buildInfoBox(colors, 'В каталоге Jamendo совпадений не найдено.');
    }

    return Column(
      children: _jamendoTracks
          .map((_JamendoTrack track) => _buildJamendoRow(colors, track))
          .toList(growable: false),
    );
  }

  Widget _buildJamendoRow(NeonColors colors, _JamendoTrack track) {
    final bool isDownloading = _downloadingJamendoIds.contains(track.id);
    final bool isDownloaded = _downloadedJamendoIds.contains(track.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.6),
        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.32)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.cloud_outlined, size: 18, color: colors.accentCyan),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 11,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  track.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(size: 9, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              border: Border.all(color: colors.hairline),
            ),
            child: Text(
              'JAM ${formatDuration(track.duration)}',
              style: AppType.mono(size: 8.5, color: colors.textSecondary),
            ),
          ),
          const SizedBox(width: 8),
          if (isDownloading)
            SizedBox(
              width: 30,
              height: 30,
              child: Center(
                child: SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.6,
                    color: colors.accentCyan,
                  ),
                ),
              ),
            )
          else
            TerminalIconButton(
              icon: isDownloaded ? Icons.check : Icons.download,
              tooltip: isDownloaded ? 'Скачано' : 'Скачать MP3 офлайн',
              active: isDownloaded,
              size: 30,
              iconSize: 15,
              onPressed: isDownloaded
                  ? null
                  : () => unawaited(_downloadJamendoTrack(track)),
            ),
        ],
      ),
    );
  }

  Widget _buildYandexCard(NeonColors colors) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.6),
        border: Border.all(color: colors.accentPink.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: <Widget>[
          Icon(Icons.cloud_sync_outlined, size: 22, color: colors.accentPink),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'ИМПОРТ ЯНДЕКС МУЗЫКИ',
                  style: AppType.mono(
                    size: 10.5,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Перенесите плейлисты из Яндекс Музыки для офлайн-коллекции.',
                  style: AppType.mono(size: 9, color: colors.textSecondary),
                ),
              ],
            ),
          ),
          if (widget.onOpenYandexImport != null) ...<Widget>[
            const SizedBox(width: 8),
            TerminalButton(
              label: '[ ИМПОРТ ]',
              compact: true,
              accent: colors.accentPink,
              onPressed: widget.onOpenYandexImport,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInfoBox(
    NeonColors colors,
    String text, {
    bool isError = false,
  }) {
    final Color accent = isError ? colors.accentPink : colors.textSecondary;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.5),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Text(
        text,
        style: AppType.mono(size: 9.5, color: accent),
      ),
    );
  }

  static String _initialsFor(String name) {
    final List<String> parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
  }
}
