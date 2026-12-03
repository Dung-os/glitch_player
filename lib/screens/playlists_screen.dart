import 'dart:async';

import 'package:flutter/material.dart';

import '../models/playlist_model.dart';
import '../services/audio_player_handler.dart';
import '../services/db_helper.dart';
import '../services/yandex_auth_service.dart';
import '../services/yandex_import_service.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/playlist_dialogs.dart';
import '../widgets/terminal_button.dart';
import 'playlist_detail_screen.dart';
import 'yandex_auth_screen.dart';

class PlaylistsScreen extends StatefulWidget {
  const PlaylistsScreen({super.key, required this.player});

  final AudioPlayerHandler player;

  @override
  State<PlaylistsScreen> createState() => _PlaylistsScreenState();
}

class _PlaylistsScreenState extends State<PlaylistsScreen> {
  List<Playlist> _playlists = const <Playlist>[];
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
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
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
      _showError('CREATE FAILED // ${_shortError(error)}');
    }
  }

  Future<void> _importFromYandex() async {
    final String? token = await YandexAuthService.instance.getToken();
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
      
      final List<Map<String, String>> playlistsStringData = playlistsData.map((e) {
        return e.map((key, value) => MapEntry(key, value.toString()));
      }).toList();

      final Map<String, String>? selected = await showYandexPlaylistPickerDialog(
        context,
        playlists: playlistsStringData,
      );

      if (!mounted || selected == null) return;

      final String playlistName = selected['title'] ?? 'Yandex Import';
      final int playlistId = await DbHelper.instance.createPlaylist(playlistName);

      final List<Map<String, String>> tracksData = await YandexImportService.fetchTracksFromPlaylist(
        token,
        selected,
      );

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
      await _loadPlaylists();
    } catch (error) {
      if (!mounted) return;
      _showError('YANDEX IMPORT FAILED // ${_shortError(error)}');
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
      _showError('DELETE FAILED // ${_shortError(error)}');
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

  void _showError(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: AppType.mono(size: 10, color: context.neonColors.accentPink),
          ),
          backgroundColor: context.neonColors.bgOverlay,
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
          const AtmosphereBackground(),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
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
                                size: 38,
                                height: 0.9,
                                color: colors.textPrimary,
                                letterSpacing: 1.4,
                                shadows: <Shadow>[
                                  Shadow(
                                    color: colors.accentCyan.withValues(
                                      alpha: 0.25,
                                    ),
                                    blurRadius: 10,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'LOCAL FOLDERS // 音楽',
                              style: AppType.mono(
                                size: 8,
                                color: colors.accentPink.withValues(alpha: 0.7),
                                letterSpacing: 1.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        '${_playlists.length.toString().padLeft(2, '0')} DIRS',
                        style: AppType.mono(
                          size: 8,
                          color: colors.textSecondary,
                          letterSpacing: 1,
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: <Widget>[
                      TerminalButton(
                        label: '[ + NEW PLAYLIST ]',
                        compact: true,
                        filled: true,
                        onPressed: _createPlaylist,
                      ),
                      TerminalButton(
                        label: '[ YANDEX ]',
                        compact: true,
                        filled: true,
                        onPressed: _importFromYandex,
                      ),
                      const Spacer(),
                      Text(
                        'SQL // LOCAL',
                        style: AppType.mono(
                          size: 7,
                          color: colors.textSecondary,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  color: colors.hairline,
                ),
                Expanded(child: _buildBody()),
              ],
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
        icon: Icons.warning_amber,
        title: 'DATABASE FAULT',
        message: _shortError(_error!),
        actionLabel: '[ RETRY ]',
        onAction: _loadPlaylists,
      );
    }

    if (_playlists.isEmpty) {
      return _EmptyArchive(
        icon: Icons.folder_open,
        title: 'NO PLAYLISTS YET',
        message: 'Create a local folder and add tracks from the archive.',
        actionLabel: '[ + NEW PLAYLIST ]',
        onAction: _createPlaylist,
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
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
        itemCount: _playlists.length,
        // 🎯 ИСПРАВЛЕНО: (_, __)
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (BuildContext context, int index) {
          final Playlist playlist = _playlists[index];
          return _PlaylistTile(
            playlist: playlist,
            onTap: () => _openPlaylist(playlist),
            onDelete: () => _deletePlaylist(playlist),
          );
        },
      ),
    );
  }
}

class _PlaylistTile extends StatelessWidget {
  const _PlaylistTile({
    required this.playlist,
    required this.onTap,
    required this.onDelete,
  });

  final Playlist playlist;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onDelete,
        splashColor: colors.accentCyan.withValues(alpha: 0.06),
        highlightColor: colors.accentCyan.withValues(alpha: 0.035),
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.52),
            border: Border.all(color: colors.hairline),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: colors.accentCyan.withValues(alpha: 0.32),
                  ),
                ),
                child: Icon(
                  Icons.folder_outlined,
                  size: 21,
                  color: colors.accentCyan,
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
                        size: 13,
                        color: colors.textPrimary,
                        letterSpacing: 0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${playlist.trackCount.toString().padLeft(2, '0')} TRACKS // LOCAL',
                      style: AppType.mono(
                        size: 8,
                        color: colors.accentPink.withValues(alpha: 0.65),
                        letterSpacing: 0.8,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                tooltip: 'Delete playlist',
                icon: const Icon(Icons.delete_outline),
                iconSize: 19,
                color: colors.accentPink.withValues(alpha: 0.7),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 34,
                  height: 34,
                ),
                visualDensity: VisualDensity.compact,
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
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 20, 28, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 42,
              color: colors.accentCyan.withValues(alpha: 0.8),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppType.pixel(
                size: 34,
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
                  size: 9,
                  height: 1.7,
                  color: colors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 20),
            TerminalButton(
              label: actionLabel,
              compact: true,
              filled: true,
              onPressed: onAction,
            ),
          ],
        ),
      ),
    );
  }
}