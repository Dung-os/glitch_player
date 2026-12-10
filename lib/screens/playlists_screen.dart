import 'dart:async';

import 'package:flutter/material.dart';

import '../models/playlist_model.dart';
import '../models/song_model.dart';
import '../services/audio_player_handler.dart';
import '../services/db_helper.dart';
import '../services/yandex_auth_service.dart';
import '../services/yandex_import_service.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/playlist_dialogs.dart';
import '../widgets/terminal_button.dart';
import 'player_screen.dart';
import 'playlist_detail_screen.dart';
import 'queue_screen.dart';
import 'yandex_auth_screen.dart';

class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key, required this.player});

  final AudioPlayerHandler player;

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  List<Playlist> _playlists = const <Playlist>[];
  List<Song> _favorites = const <Song>[];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPlaylists());
  }

  Future<void> _loadPlaylists() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final List<Playlist> playlists = await DbHelper.instance.getPlaylists();
      List<Song> favorites = const <Song>[];
      try {
        favorites = await DbHelper.instance.getFavorites();
      } catch (_) {
        favorites = const <Song>[];
      }
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
        _favorites = favorites;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _isLoading = false;
      });
    }
  }

  Future<void> _createPlaylist() async {
    final String? name = await showPlaylistNameDialog(context);
    if (!mounted || name == null) return;

    try {
      await DbHelper.instance.createPlaylist(name);
      if (!mounted) return;
      await _loadPlaylists();
    } catch (error) {
      if (!mounted) return;
      _showNotice('CREATE FAILED // ${_shortError(error)}', isError: true);
    }
  }

  Future<void> _importFromYandex() async {
    final String? token = await YandexAuthService.instance.getToken();
    if (!mounted) return;
    if (token == null) {
      await Navigator.of(context).push<Map<String, String>>(
        MaterialPageRoute<Map<String, String>>(
          builder: (BuildContext context) => const YandexAuthScreen(),
        ),
      );
      return;
    }

    try {
      final List<Map<String, dynamic>> playlistsData =
          await YandexImportService.fetchPlaylists(token);
      if (!mounted) return;

      final List<Map<String, String>> playlistsStringData = playlistsData
          .map((Map<String, dynamic> e) {
            return e.map(
              (String key, dynamic value) => MapEntry(key, value.toString()),
            );
          })
          .toList();

      final Map<String, String>? selected =
          await showYandexPlaylistPickerDialog(
            context,
            playlists: playlistsStringData,
          );

      if (!mounted || selected == null) return;

      final String playlistName = selected['title'] ?? 'Yandex Import';
      final int playlistId = await DbHelper.instance.createPlaylist(
        playlistName,
      );

      final List<Map<String, String>> tracksData =
          await YandexImportService.fetchTracksFromPlaylist(token, selected);

      for (final Map<String, String> trackData in tracksData) {
        final PlaylistSong playlistSong = PlaylistSong(
          entryId: 0,
          trackId: int.tryParse(trackData['trackId'] ?? '') ?? 0,
          source: trackData['source'] ?? 'YANDEX',
          id: int.tryParse(trackData['id'] ?? '') ?? 0,
          title: trackData['title'] ?? 'UNTITLED',
          artist: trackData['artist'] ?? 'UNKNOWN ARTIST',
          album: trackData['album'] ?? 'YANDEX MUSIC',
          duration: Duration.zero,
          path: '',
        );
        await DbHelper.instance.addSongToPlaylist(playlistId, playlistSong);
      }
      if (!mounted) return;
      await _loadPlaylists();
    } catch (error) {
      if (!mounted) return;
      _showNotice(
        'YANDEX IMPORT FAILED // ${_shortError(error)}',
        isError: true,
      );
    }
  }

  Future<void> _playFavorites() async {
    final List<Song> playable = _favorites
        .where((Song s) => s.path.trim().isNotEmpty)
        .toList(growable: false);
    if (playable.isEmpty) {
      _showNotice('В ИЗБРАННОМ ПОКА НЕТ ЛОКАЛЬНЫХ ТРЕКОВ');
      return;
    }
    widget.player.setQueue(playable);
    unawaited(widget.player.playAt(0));
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => PlayerScreen(player: widget.player),
      ),
    );
    if (!mounted) return;
    await _loadPlaylists();
  }

  Future<void> _openQueue() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => QueueScreen(player: widget.player),
      ),
    );
  }

  Future<void> _playPlaylist(Playlist playlist) async {
    try {
      final List<PlaylistSong> songs = await DbHelper.instance
          .getSongsForPlaylist(playlist.id);
      if (!mounted) return;
      // Preserve the STREAM / YANDEX invariant: tracks with empty path are
      // non-playable metadata entries and must be filtered out before queuing.
      final List<Song> playable = songs
          .where((PlaylistSong s) => s.path.trim().isNotEmpty)
          .toList(growable: false);
      if (playable.isEmpty) {
        _showNotice('НЕТ ЛОКАЛЬНЫХ ТРЕКОВ ДЛЯ ВОСПРОИЗВЕДЕНИЯ');
        return;
      }
      widget.player.setQueue(playable);
      unawaited(widget.player.playAt(0));
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (BuildContext context) =>
              PlayerScreen(player: widget.player),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _showNotice('PLAY FAILED // ${_shortError(error)}', isError: true);
    }
  }

  Future<void> _deletePlaylist(Playlist playlist) async {
    final NeonColors colors = context.neonColors;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.6),
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: colors.bgOverlay,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
            side: BorderSide(color: colors.accentPink.withValues(alpha: 0.4)),
          ),
          title: Text(
            'DELETE PLAYLIST?',
            style: AppType.pixel(
              size: 25,
              height: 1,
              color: colors.textPrimary,
              letterSpacing: 1,
            ),
          ),
          content: Text(
            '"${playlist.name}"\nSongs will stay in your library.',
            style: AppType.mono(
              size: 10,
              height: 1.6,
              color: colors.textSecondary,
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(
                foregroundColor: colors.textSecondary,
              ),
              child: Text(
                '[ CANCEL ]',
                style: AppType.mono(size: 9, letterSpacing: 0.8),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: colors.accentPink),
              child: Text(
                '[ DELETE ]',
                style: AppType.mono(size: 9, letterSpacing: 0.8),
              ),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    try {
      await DbHelper.instance.deletePlaylist(playlist.id);
      if (!mounted) return;
      await _loadPlaylists();
    } catch (error) {
      if (!mounted) return;
      _showNotice('DELETE FAILED // ${_shortError(error)}', isError: true);
    }
  }

  Future<void> _openPlaylist(Playlist playlist) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) =>
            PlaylistDetailScreen(player: widget.player, playlist: playlist),
      ),
    );
    if (!mounted) return;
    await _loadPlaylists();
  }

  void _showNotice(String message, {bool isError = false}) {
    final NeonColors colors = context.neonColors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: AppType.mono(
              size: 10,
              color: isError ? colors.accentPink : colors.accentCyan,
            ),
          ),
          backgroundColor: colors.bgOverlay,
        ),
      );
  }

  String _shortError(Object error) {
    final String raw = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (raw.length <= 100) return raw;
    return '${raw.substring(0, 97)}...';
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const AtmosphereBackground(showGrid: false, subtle: true),
          SafeArea(
            child: Column(
              children: <Widget>[
                _buildHeader(colors),
                _buildActionCards(colors),
                const SizedBox(height: 10),
                _buildSmartCollections(colors),
                const SizedBox(height: 14),
                _buildSectionDivider(colors),
                Expanded(child: _buildBody()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
      child: Row(
        children: <Widget>[
          TerminalIconButton(
            icon: Icons.arrow_back,
            tooltip: 'Back',
            size: 38,
            iconSize: 18,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'PLAYLISTS',
                  style: AppType.pixel(
                    size: 36,
                    height: 0.9,
                    color: colors.textPrimary,
                    letterSpacing: 1.4,
                    shadows: <Shadow>[
                      Shadow(
                        color: colors.accentCyan.withValues(alpha: 0.25),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'COLLECTIONS & ARCHIVES // 音楽',
                  style: AppType.mono(
                    size: 8.5,
                    color: colors.accentPink.withValues(alpha: 0.78),
                    letterSpacing: 1.4,
                  ),
                ),
              ],
            ),
          ),
          Text(
            '${_playlists.length.toString().padLeft(2, '0')} DIRS',
            style: AppType.mono(
              size: 8.5,
              color: colors.textSecondary,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionCards(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _CyberActionCard(
              icon: Icons.add_box_outlined,
              label: 'СОЗДАТЬ',
              accent: colors.accentCyan,
              onTap: _createPlaylist,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _CyberActionCard(
              icon: Icons.cloud_download_outlined,
              label: 'ЯНДЕКС.МУЗЫКА',
              accent: colors.accentPink,
              onTap: _importFromYandex,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSmartCollections(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _SmartCollectionCard(
              icon: Icons.favorite_rounded,
              title: 'ИЗБРАННОЕ',
              subtitle: '${_favorites.length} ТРЕКОВ',
              accent: colors.accentPink,
              onTap: () => unawaited(_playFavorites()),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: AnimatedBuilder(
              animation: widget.player,
              builder: (BuildContext context, Widget? _) {
                return _SmartCollectionCard(
                  icon: Icons.bolt_rounded,
                  title: 'UP NEXT',
                  subtitle: '${widget.player.queue.length} В ОЧЕРЕДИ',
                  accent: colors.accentCyan,
                  onTap: () => unawaited(_openQueue()),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionDivider(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
      child: Row(
        children: <Widget>[
          Text(
            '// МОИ ПЛЕЙЛИСТЫ',
            style: AppType.mono(
              size: 9.5,
              color: colors.accentCyan,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: colors.hairline)),
          const SizedBox(width: 10),
          Text(
            'SQL // LOCAL',
            style: AppType.mono(
              size: 7.5,
              color: colors.textSecondary,
              letterSpacing: 1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    final NeonColors colors = context.neonColors;

    if (_isLoading) {
      return Center(
        child: SizedBox(
          width: 36,
          height: 36,
          child: CircularProgressIndicator(
            strokeWidth: 1.2,
            color: colors.accentCyan,
            backgroundColor: colors.accentCyan.withValues(alpha: 0.1),
          ),
        ),
      );
    }

    if (_error != null) {
      return _EmptyArchive(
        icon: Icons.warning_amber_rounded,
        title: 'DATABASE FAULT',
        message: _shortError(_error!),
        primaryLabel: '[ ПОВТОРИТЬ ]',
        onPrimary: _loadPlaylists,
      );
    }

    if (_playlists.isEmpty) {
      return _EmptyArchive(
        icon: Icons.folder_open_rounded,
        title: 'ПЛЕЙЛИСТОВ ПОКА НЕТ',
        message:
            'Создайте локальный плейлист для любимых треков или импортируйте подборки из Яндекс.Музыки.',
        primaryLabel: '[ + СОЗДАТЬ ]',
        onPrimary: _createPlaylist,
        secondaryLabel: '[ ИМПОРТ ЯНДЕКС ]',
        onSecondary: _importFromYandex,
      );
    }

    return RefreshIndicator(
      color: colors.accentCyan,
      backgroundColor: colors.bgOverlay,
      onRefresh: _loadPlaylists,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        itemCount: _playlists.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (BuildContext context, int index) {
          final Playlist playlist = _playlists[index];
          return _PlaylistTile(
            index: index + 1,
            playlist: playlist,
            onTap: () => _openPlaylist(playlist),
            onPlay: () => unawaited(_playPlaylist(playlist)),
            onDelete: () => _deletePlaylist(playlist),
          );
        },
      ),
    );
  }
}

class _CyberActionCard extends StatelessWidget {
  const _CyberActionCard({
    required this.icon,
    required this.label,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: accent.withValues(alpha: 0.12),
        highlightColor: accent.withValues(alpha: 0.06),
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: contrast ? 0.16 : 0.1),
            border: Border.all(
              color: accent.withValues(alpha: contrast ? 0.85 : 0.52),
              width: contrast ? 1.2 : 1,
            ),
            boxShadow: contrast
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(alpha: 0.2),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, size: 17, color: accent),
                const SizedBox(width: 7),
                Text(
                  label,
                  style: AppType.mono(
                    size: 10,
                    weight: FontWeight.w700,
                    color: accent,
                    letterSpacing: 1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SmartCollectionCard extends StatelessWidget {
  const _SmartCollectionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.accent,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: accent.withValues(alpha: 0.1),
        highlightColor: accent.withValues(alpha: 0.05),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.62),
            border: Border.all(
              color: contrast ? accent.withValues(alpha: 0.55) : colors.hairline,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: contrast ? 0.18 : 0.11),
                  border: Border.all(
                    color: accent.withValues(alpha: contrast ? 0.75 : 0.4),
                  ),
                ),
                child: Icon(icon, size: 17, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 10.5,
                        weight: FontWeight.w700,
                        color: colors.textPrimary,
                        letterSpacing: 0.8,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 8.5,
                        color: accent.withValues(alpha: 0.88),
                        letterSpacing: 0.7,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.index,
    required this.playlist,
    required this.onTap,
    required this.onPlay,
    required this.onDelete,
  });

  final int index;
  final Playlist playlist;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        splashColor: colors.accentCyan.withValues(alpha: 0.06),
        highlightColor: colors.accentCyan.withValues(alpha: 0.035),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.56),
            border: Border.all(
              color: contrast
                  ? colors.accentCyan.withValues(alpha: 0.35)
                  : colors.hairline,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: colors.accentCyan.withValues(
                    alpha: contrast ? 0.14 : 0.07,
                  ),
                  border: Border.all(
                    color: colors.accentCyan.withValues(
                      alpha: contrast ? 0.7 : 0.36,
                    ),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      Icons.folder_outlined,
                      size: 18,
                      color: colors.accentCyan,
                    ),
                    const SizedBox(height: 1),
                    Text(
                      index.toString().padLeft(2, '0'),
                      style: AppType.mono(
                        size: 8.5,
                        color: colors.textSecondary,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      playlist.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 14.5,
                        weight: FontWeight.w600,
                        color: colors.textPrimary,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: <Widget>[
                        Text(
                          '${playlist.trackCount.toString().padLeft(2, '0')} ТРЕКОВ',
                          style: AppType.mono(
                            size: 8.5,
                            color: colors.textSecondary,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: colors.accentPink.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            'LOCAL',
                            style: AppType.mono(
                              size: 7,
                              color: colors.accentPink,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TerminalIconButton(
                icon: Icons.play_arrow_rounded,
                tooltip: 'Play playlist',
                size: 34,
                iconSize: 19,
                active: true,
                onPressed: onPlay,
              ),
              const SizedBox(width: 6),
              TerminalIconButton(
                icon: Icons.delete_outline,
                tooltip: 'Delete playlist',
                size: 34,
                iconSize: 18,
                inactiveColor: colors.accentPink,
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyArchive extends StatelessWidget {
  const _EmptyArchive({
    required this.icon,
    required this.title,
    required this.message,
    required this.primaryLabel,
    required this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });

  final IconData icon;
  final String title;
  final String message;
  final String primaryLabel;
  final VoidCallback onPrimary;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.56),
            border: Border.all(
              color: contrast
                  ? colors.accentCyan.withValues(alpha: 0.5)
                  : colors.hairline,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: colors.accentCyan.withValues(alpha: 0.1),
                  border: Border.all(
                    color: colors.accentCyan.withValues(alpha: 0.5),
                  ),
                ),
                child: Icon(icon, size: 28, color: colors.accentCyan),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: AppType.pixel(
                  size: 30,
                  height: 0.95,
                  color: colors.textPrimary,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: AppType.mono(
                    size: 9.5,
                    height: 1.65,
                    color: colors.textSecondary,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: <Widget>[
                  TerminalButton(
                    label: primaryLabel,
                    compact: true,
                    filled: true,
                    onPressed: onPrimary,
                  ),
                  if (secondaryLabel != null && onSecondary != null)
                    TerminalButton(
                      label: secondaryLabel!,
                      compact: true,
                      accent: colors.accentPink,
                      onPressed: onSecondary,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
