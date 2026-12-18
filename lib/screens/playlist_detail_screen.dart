import 'dart:async';

import 'package:flutter/material.dart';

import '../models/playlist_model.dart';
import '../models/song_model.dart';
import '../services/audio_player_handler.dart';
import '../services/db_helper.dart';
import '../services/download_service.dart';
import '../theme/app_theme.dart';
import '../widgets/artwork_thumb.dart';
import '../widgets/global_backdrop.dart';
import '../widgets/terminal_button.dart';
import 'player_screen.dart';

class PlaylistDetailScreen extends StatefulWidget {
  const PlaylistDetailScreen({
    super.key,
    required this.player,
    required this.playlist,
  });

  final AudioPlayerHandler player;
  final Playlist playlist;

  @override
  State<PlaylistDetailScreen> createState() => _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends State<PlaylistDetailScreen> {
  List<PlaylistSong> _tracks = const <PlaylistSong>[];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerChanged);
    unawaited(_loadTracks());
  }

  @override
  void dispose() {
    widget.player.removeListener(_onPlayerChanged);
    super.dispose();
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _loadTracks() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final List<PlaylistSong> tracks = await DbHelper.instance
          .getSongsForPlaylist(widget.playlist.id);
      if (!mounted) return;
      setState(() {
        _tracks = tracks;
        _isLoading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _shortError(error);
        _isLoading = false;
      });
    }
  }

  Future<void> _removeTrack(PlaylistSong track) async {
    final List<PlaylistSong> previous = _tracks;
    setState(() {
      _tracks = _tracks
          .where((PlaylistSong item) => item.entryId != track.entryId)
          .toList(growable: false);
    });

    try {
      await DbHelper.instance.removeSongFromPlaylist(track.entryId);
      if (!mounted) return;
      _showMessage('REMOVED // ${track.title}');
    } catch (error) {
      if (!mounted) return;
      setState(() => _tracks = previous);
      _showMessage('REMOVE FAILED // ${_shortError(error)}');
    }
  }

  Future<void> _downloadTrack(PlaylistSong track) async {
    final String clientId = '56d30c95';
    setState(() {
      final int index = _tracks.indexWhere((PlaylistSong t) => t.entryId == track.entryId);
      if (index != -1) {
        _tracks[index] = _tracks[index].copyWith(isDownloading: true);
      }
    });

    try {
      final String? filePath = await DownloadService.downloadTrackFromJamendo(
        track.title,
        track.artist,
        clientId,
      );
      
      if (filePath != null) {
        await DbHelper.instance.updateTrackDataPath(track.entryId, filePath);
        if (!mounted) return;
        _showMessage('DOWNLOADED // ${track.title}');
        await _loadTracks();
      } else {
        _showMessage('DOWNLOAD FAILED // ${track.title}');
      }
    } catch (error) {
      if (!mounted) return;
      _showMessage('DOWNLOAD ERROR // ${_shortError(error)}');
    } finally {
      if (!mounted) return;
      setState(() {
        final int index = _tracks.indexWhere((PlaylistSong t) => t.entryId == track.entryId);
        if (index != -1) {
          _tracks[index] = _tracks[index].copyWith(isDownloading: false);
        }
      });
    }
  }

  void _playTrack(int index) {
    if (index < 0 || index >= _tracks.length) return;

    final PlaylistSong selected = _tracks[index];
    if (selected.path.isEmpty) {
      _showMessage('YANDEX TRACK // OFFLINE PLAYBACK IS NOT AVAILABLE');
      return;
    }

    final List<PlaylistSong> playable = _tracks
        .where((PlaylistSong track) => track.path.isNotEmpty)
        .toList(growable: false);
    final int playIndex = playable.indexWhere(
      (PlaylistSong track) => track.entryId == selected.entryId,
    );
    if (playIndex < 0) return;

    final List<Song> queue = List<Song>.unmodifiable(playable);
    widget.player.setQueue(queue);
    unawaited(widget.player.playAt(playIndex));

    unawaited(
      Navigator.of(context).push<void>(
        PageRouteBuilder<void>(
          transitionDuration: const Duration(milliseconds: 520),
          reverseTransitionDuration: const Duration(milliseconds: 360),
          // 🎯 ИСПРАВЛЕНО
          pageBuilder: (_, __, ___) => PlayerScreen(player: widget.player),
          transitionsBuilder: (BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
            final CurvedAnimation curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(begin: const Offset(0, 0.035), end: Offset.zero).animate(curved),
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message, style: AppType.mono(size: 10, color: context.neonColors.accentCyan)),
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
          const GlobalBackdrop(),
          SafeArea(
            child: Column(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: Row(
                    children: <Widget>[
                      TerminalIconButton(
                        icon: Icons.arrow_back,
                        tooltip: 'Back to playlists',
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
                              widget.playlist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.pixel(size: 34, height: 0.95, color: colors.textPrimary, letterSpacing: 1),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'PLAYLIST // 音楽 // ${_tracks.length.toString().padLeft(2, '0')} TRACKS',
                              style: AppType.mono(size: 8, color: colors.accentPink.withValues(alpha: 0.7), letterSpacing: 1.5),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: <Widget>[
                      Icon(Icons.folder_outlined, size: 15, color: colors.accentCyan.withValues(alpha: 0.8)),
                      const SizedBox(width: 7),
                      Text('TAP TO PLAY // SWIPE TO REMOVE', style: AppType.mono(size: 7, color: colors.textSecondary, letterSpacing: 1)),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 20), color: colors.hairline),
                Expanded(child: _buildBody(colors)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(NeonColors colors) {
    if (_isLoading) {
      return Center(child: SizedBox(width: 36, height: 36, child: CircularProgressIndicator(strokeWidth: 1.2, color: colors.accentCyan, backgroundColor: colors.accentCyan.withValues(alpha: 0.1))));
    }

    if (_error != null) {
      return _PlaylistEmpty(icon: Icons.warning_amber, title: 'PLAYLIST FAULT', message: _error!, actionLabel: '[ RETRY ]', onAction: _loadTracks);
    }

    if (_tracks.isEmpty) {
      return const _PlaylistEmpty(icon: Icons.music_off_outlined, title: 'EMPTY PLAYLIST', message: 'Add tracks to this folder from the main archive.');
    }

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      itemCount: _tracks.length,
      // 🎯 ИСПРАВЛЕНО
      separatorBuilder: (_, __) => Divider(height: 1, indent: 20, endIndent: 20, color: colors.hairline),
      itemBuilder: (BuildContext context, int index) {
        final PlaylistSong track = _tracks[index];
        final bool active = track.path.isNotEmpty && widget.player.currentSong?.id == track.id;
        return Dismissible(
          key: ValueKey<int>(track.entryId),
          direction: DismissDirection.endToStart,
          background: Container(
            color: colors.accentPink.withValues(alpha: 0.14),
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Icon(Icons.delete_outline, color: colors.accentPink, size: 22),
          ),
          onDismissed: (_) => unawaited(_removeTrack(track)),
          child: _PlaylistTrackTile(
            track: track,
            index: index,
            active: active,
            playing: active && widget.player.isPlaying,
            onTap: () => _playTrack(index),
            onRemove: () => unawaited(_removeTrack(track)),
            onDownload: () => unawaited(_downloadTrack(track)),
          ),
        );
      },
    );
  }
}

class _PlaylistTrackTile extends StatelessWidget {
  const _PlaylistTrackTile({
    required this.track,
    required this.index,
    required this.active,
    required this.playing,
    required this.onTap,
    required this.onRemove,
    this.onDownload,
  });

  final PlaylistSong track;
  final int index;
  final bool active;
  final bool playing;
  final VoidCallback onTap;
  final VoidCallback onRemove;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: colors.accentCyan.withValues(alpha: 0.06),
        highlightColor: colors.accentCyan.withValues(alpha: 0.035),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 9, 8, 9),
          child: Row(
            children: <Widget>[
              SizedBox(width: 22, child: Text((index + 1).toString().padLeft(2, '0'), style: AppType.mono(size: 9, color: active ? colors.accentCyan : colors.accentPink.withValues(alpha: 0.4), letterSpacing: 0.5))),
              const SizedBox(width: 8),
              ArtworkThumb(songId: track.id, title: track.title, artist: track.artist, size: 46, active: active),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(track.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 13, color: active ? colors.accentCyan : colors.textPrimary, letterSpacing: 0.3, shadows: active ? <Shadow>[Shadow(color: colors.accentCyan.withValues(alpha: 0.4), blurRadius: 10)] : null)),
                    const SizedBox(height: 4),
                    Text('${track.artist.toUpperCase()} // ${track.path.isEmpty ? 'STREAM / YANDEX' : active ? (playing ? 'PLAYING' : 'PAUSED') : 'IN QUEUE'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: AppType.mono(size: 8, color: active ? colors.accentPink.withValues(alpha: 0.72) : colors.textSecondary, letterSpacing: 0.8)),
                  ],
                ),
              ),
              IconButton(
                onPressed: onRemove,
                tooltip: 'Remove from playlist',
                icon: const Icon(Icons.remove_circle_outline),
                iconSize: 19,
                color: colors.accentPink.withValues(alpha: 0.65),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                visualDensity: VisualDensity.compact,
              ),
              if (onDownload != null && track.path.isEmpty && !track.isDownloading) ...<Widget>[
                TerminalButton(label: '[ DOWNLOAD ]', compact: true, filled: true, onPressed: onDownload!),
              ] else if (track.isDownloading) ...<Widget>[
                SizedBox(width: 34, height: 34, child: Center(child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: colors.accentCyan)))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaylistEmpty extends StatelessWidget {
  const _PlaylistEmpty({
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(28, 20, 28, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 42, color: colors.accentCyan.withValues(alpha: 0.8)),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: AppType.pixel(size: 34, height: 0.95, color: colors.textPrimary, letterSpacing: 1.4)),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Text(message, textAlign: TextAlign.center, style: AppType.mono(size: 9, height: 1.7, color: colors.textSecondary)),
            ),
            if (actionLabel != null && onAction != null) ...<Widget>[
              const SizedBox(height: 20),
              TerminalButton(label: actionLabel!, compact: true, filled: true, onPressed: onAction),
            ],
          ],
        ),
      ),
    );
  }
}