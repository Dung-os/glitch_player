import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/lyrics_document.dart';
import '../models/song_model.dart';
import '../services/artwork_service.dart';
import '../services/audio_player_handler.dart';
import '../services/lyrics_service.dart';
import '../services/overlay_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ascii_drift.dart';
import '../widgets/atmosphere.dart';
import '../widgets/glitch_cover.dart';
import '../widgets/lyrics_panel.dart';
import '../widgets/terminal_button.dart';
import '../widgets/win95_progress_bar.dart';

/// "Now playing" screen: blurred artwork, a glitching cover, CRT noise and a
/// deliberately obsolete playback panel.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.player});

  final AudioPlayerHandler player;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  Uint8List? _artwork;
  int? _artworkSongId;
  bool _artworkLoading = false;
  int _artworkRequest = 0;

  LyricsDocument _lyricsDocument = LyricsDocument.empty;
  LyricsDisplayState _lyricsStatus = LyricsDisplayState.scanning;
  int? _lyricsSongId;
  int _lyricsRequest = 0;
  bool _isLyricsVisible = false;
  bool _overlayVisible = false;

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerChanged);
    OverlayController.instance.status.addListener(_onOverlayStatusChanged);
    _overlayVisible = OverlayController.instance.isVisible;
    _syncArtwork();
    _syncLyrics();
  }

  @override
  void dispose() {
    _lyricsRequest++;
    widget.player.removeListener(_onPlayerChanged);
    OverlayController.instance.status.removeListener(_onOverlayStatusChanged);
    super.dispose();
  }

  void _onOverlayStatusChanged() {
    if (!mounted) return;
    final bool visible = OverlayController.instance.isVisible;
    if (visible == _overlayVisible) return;
    setState(() => _overlayVisible = visible);
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    _syncArtwork();
    _syncLyrics();
    setState(() {});
  }

  void _toggleLyrics() {
    setState(() => _isLyricsVisible = !_isLyricsVisible);
  }

  void _syncArtwork() {
    final Song? song = widget.player.currentSong;
    if (song?.id == _artworkSongId) return;

    _artworkSongId = song?.id;
    _artwork = null;
    _artworkLoading = song != null;
    final int request = ++_artworkRequest;
    if (song == null) return;

    unawaited(
      ArtworkService.artworkFor(song.id).then((Uint8List? bytes) {
        if (!mounted || request != _artworkRequest) return;
        setState(() {
          _artwork = bytes;
          _artworkLoading = false;
        });
      }),
    );
  }

  void _syncLyrics() {
    final Song? song = widget.player.currentSong;
    if (song?.id == _lyricsSongId) return;

    _lyricsSongId = song?.id;
    final int request = ++_lyricsRequest;
    _lyricsDocument = LyricsDocument.empty;

    if (song == null) {
      _lyricsStatus = LyricsDisplayState.notFound;
      return;
    }

    _lyricsStatus = LyricsDisplayState.scanning;
    unawaited(_loadLyrics(song, request));
  }

  Future<void> _loadLyrics(Song song, int request) async {
    final String? syncedLyrics = await LyricsService.fetchSyncedLyrics(
      trackName: song.title,
      artistName: song.artist,
    );

    if (!mounted || request != _lyricsRequest) return;

    if (syncedLyrics == null) {
      setState(() => _lyricsStatus = LyricsDisplayState.notFound);
      return;
    }

    // Plain LRC: one timestamp per line. The per-character sweep is produced by
    // the karaoke widget from the playback position.
    final LyricsDocument? document = LyricsDocument.parse(
      syncedLyrics,
      trackDuration: song.duration,
    );

    if (!mounted || request != _lyricsRequest) return;

    if (document == null || document.isEmpty) {
      setState(() => _lyricsStatus = LyricsDisplayState.notFound);
      return;
    }

    setState(() {
      _lyricsDocument = document;
      _lyricsStatus = LyricsDisplayState.ready;
    });
  }

  Future<void> _toggleOverlay() async {
    final bool shown = await OverlayController.instance.toggle();
    if (!mounted || shown) return;
    final OverlayStatus status = OverlayController.instance.status.value;
    _showNotice(
      status == OverlayStatus.unsupported
          ? 'Оверлей доступен только на Android'
          : OverlayService.hyperOsPermissionHint,
    );
  }

  void _showNotice(String message) {
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: context.neonColors.onAccent,
        duration: const Duration(seconds: 6),
        content: Text(
          message,
          style: AppType.mono(size: 9, color: context.neonColors.accentCyan),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AudioPlayerHandler player = widget.player;
    final Song? song = player.currentSong;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _buildBackdrop(),
          const Positioned.fill(child: _BackdropOverlay()),
          const Positioned.fill(child: AsciiDrift(count: 9)),
          const Positioned.fill(child: ScanlineOverlay()),
          SafeArea(
            child: song == null
                ? _EmptyPlayer(onBack: () => Navigator.of(context).maybePop())
                : _buildPlayer(player, song),
          ),
        ],
      ),
    );
  }

  Widget _buildBackdrop() {
    final NeonColors colors = context.neonColors;
    final Color background = Theme.of(context).scaffoldBackgroundColor;
    final Uint8List? bytes = _artwork;

    if (bytes == null || bytes.isEmpty) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.4, -0.5),
            radius: 1.35,
            colors: <Color>[
              colors.accentCyan.withValues(alpha: 0.08),
              colors.accentPink.withValues(alpha: 0.04),
              background,
            ],
          ),
        ),
      );
    }

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 46, sigmaY: 46),
            child: Transform.scale(
              scale: 1.18,
              child: Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                filterQuality: FilterQuality.low,
              ),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  background.withValues(alpha: 0.65),
                  background.withValues(alpha: 0.8),
                  background.withValues(alpha: 0.97),
                ],
                stops: const <double>[0, 0.55, 1],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlayer(AudioPlayerHandler player, Song song) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
      child: Column(
        children: <Widget>[
          _PlayerHeader(
            status: player.error != null
                ? 'ERROR'
                : player.isLoading
                ? 'BUFFERING...'
                : player.isPlaying
                ? 'PLAYING'
                : 'PAUSED',
            index: player.currentIndex + 1,
            total: player.queue.length,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final bool compact = constraints.maxHeight < 650;
                final bool tiny = constraints.maxHeight < 430;
                final double lyricsHeight = tiny
                    ? 88.0
                    : compact
                    ? (constraints.maxHeight * 0.2)
                          .clamp(104.0, 136.0)
                          .toDouble()
                    : (constraints.maxHeight * 0.23)
                          .clamp(145.0, 190.0)
                          .toDouble();
                final double coverLimit = compact
                    ? (_isLyricsVisible ? 260.0 : 330.0)
                    : (_isLyricsVisible ? 320.0 : 420.0);

                final Widget content = Column(
                  mainAxisSize: tiny ? MainAxisSize.min : MainAxisSize.max,
                  children: <Widget>[
                    if (!tiny)
                      Expanded(
                        child: Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: coverLimit,
                              maxHeight: coverLimit,
                            ),
                            child: AspectRatio(
                              aspectRatio: 1,
                              child: GlitchCover(
                                artwork: _artwork,
                                trigger: song.id,
                                loading: _artworkLoading || player.isLoading,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 2),
                    SizedBox(
                      height: tiny
                          ? 4
                          : compact
                          ? 8
                          : 14,
                    ),
                    _TrackMetadata(song: song, compact: compact),
                    SizedBox(
                      height: tiny
                          ? 6
                          : compact
                          ? 8
                          : 12,
                    ),
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 320),
                      reverseDuration: const Duration(milliseconds: 260),
                      sizeCurve: Curves.easeInOutCubic,
                      firstCurve: Curves.easeOut,
                      secondCurve: Curves.easeIn,
                      alignment: Alignment.topCenter,
                      crossFadeState: _isLyricsVisible
                          ? CrossFadeState.showFirst
                          : CrossFadeState.showSecond,
                      firstChild: SizedBox(
                        width: double.infinity,
                        height: lyricsHeight,
                        child: LyricsPanel(
                          document: _lyricsDocument,
                          positionStream: player.positionStream,
                          initialPosition: player.position,
                          isPlaying: player.isPlaying,
                          duration: player.duration,
                          status: _lyricsStatus,
                          onSeek: (Duration position) =>
                              unawaited(player.seek(position)),
                        ),
                      ),
                      secondChild: const SizedBox(
                        width: double.infinity,
                        height: 0,
                      ),
                    ),
                    SizedBox(
                      height: tiny
                          ? 6
                          : compact
                          ? 8
                          : 12,
                    ),
                    StreamBuilder<Duration>(
                      stream: player.positionStream,
                      initialData: player.position,
                      builder:
                          (
                            BuildContext context,
                            AsyncSnapshot<Duration> snapshot,
                          ) {
                            final Duration position =
                                snapshot.data ?? Duration.zero;
                            return Win95ProgressBar(
                              position: position,
                              duration: player.duration,
                              enabled: player.hasTrack,
                              onSeek: (double fraction) {
                                final int total =
                                    player.duration.inMilliseconds;
                                if (total <= 0) return;
                                unawaited(
                                  player.seek(
                                    Duration(
                                      milliseconds: (total * fraction).round(),
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                    ),
                    if (player.error != null) ...<Widget>[
                      const SizedBox(height: 6),
                      SizedBox(
                        height: 12,
                        width: double.infinity,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            '!! ${player.error}',
                            maxLines: 1,
                            style: AppType.mono(
                              size: 8,
                              color: Theme.of(context).colorScheme.error,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      ),
                    ],
                    SizedBox(
                      height: tiny
                          ? 4
                          : compact
                          ? 6
                          : 8,
                    ),
                    _Controls(
                      player: player,
                      compact: compact,
                      isLyricsVisible: _isLyricsVisible,
                      onToggleLyrics: _toggleLyrics,
                      isOverlayVisible: _overlayVisible,
                      onToggleOverlay: _toggleOverlay,
                    ),
                  ],
                );

                if (tiny) {
                  return SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: content,
                  );
                }
                return content;
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BackdropOverlay extends StatelessWidget {
  const _BackdropOverlay();

  @override
  Widget build(BuildContext context) {
    final Color background = Theme.of(context).scaffoldBackgroundColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 0.82,
          colors: <Color>[
            background.withValues(alpha: 0),
            background.withValues(alpha: 0.55),
          ],
        ),
      ),
    );
  }
}

class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({
    required this.status,
    required this.index,
    required this.total,
    required this.onBack,
  });

  final String status;
  final int index;
  final int total;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        TextButton(
          onPressed: onBack,
          style: TextButton.styleFrom(
            foregroundColor: context.neonColors.accentPink.withValues(
              alpha: 0.85,
            ),
            padding: EdgeInsets.zero,
            minimumSize: const Size(54, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            alignment: Alignment.centerLeft,
          ),
          child: Text(
            '[ ESC ]',
            style: AppType.mono(
              size: 9,
              color: context.neonColors.accentPink.withValues(alpha: 0.85),
              letterSpacing: 0.8,
            ),
          ),
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'NOW_PLAYING',
                style: AppType.mono(
                  size: 8,
                  color: context.neonColors.accentPink.withValues(alpha: 0.75),
                  letterSpacing: 3,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                status,
                style: AppType.mono(
                  size: 8,
                  color: status == 'ERROR'
                      ? Theme.of(context).colorScheme.error
                      : context.neonColors.accentCyan.withValues(alpha: 0.9),
                  letterSpacing: 2,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          width: 54,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '${index.toString().padLeft(2, '0')}/${total.toString().padLeft(2, '0')}',
                style: AppType.mono(
                  size: 9,
                  color: context.neonColors.accentCyan.withValues(alpha: 0.85),
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                'LOCAL',
                style: AppType.mono(
                  size: 7,
                  color: context.neonColors.textSecondary,
                  letterSpacing: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TrackMetadata extends StatelessWidget {
  const _TrackMetadata({required this.song, required this.compact});

  final Song song;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              switchInCurve: Curves.easeOut,
              child: Text(
                song.title,
                key: ValueKey<int>(song.id),
                maxLines: 1,
                textAlign: TextAlign.center,
                style: AppType.pixel(
                  size: compact ? 50 : 64,
                  height: 0.9,
                  letterSpacing: 1.4,
                  color: context.neonColors.textPrimary,
                  shadows: <Shadow>[
                    Shadow(
                      color: context.neonColors.accentCyan.withValues(
                        alpha: 0.35,
                      ),
                      offset: const Offset(2.5, 0),
                      blurRadius: 8,
                    ),
                    Shadow(
                      color: context.neonColors.accentPink.withValues(
                        alpha: 0.28,
                      ),
                      offset: const Offset(-2, 0),
                      blurRadius: 6,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        SizedBox(height: compact ? 5 : 8),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: Text(
                song.artist.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.mono(
                  size: compact ? 9 : 11,
                  color: context.neonColors.accentPink.withValues(alpha: 0.86),
                  letterSpacing: compact ? 1.5 : 2.2,
                ),
              ),
            ),
            Container(
              width: 1,
              height: 12,
              margin: EdgeInsets.symmetric(horizontal: compact ? 10 : 14),
              color: context.neonColors.accentCyan.withValues(alpha: 0.35),
            ),
            Text(
              '音楽',
              style: TextStyle(
                fontSize: compact ? 13 : 17,
                height: 1,
                letterSpacing: compact ? 2 : 4,
                color: context.neonColors.accentCyan.withValues(alpha: 0.9),
                shadows: <Shadow>[
                  Shadow(
                    color: context.neonColors.accentCyan.withValues(
                      alpha: 0.35,
                    ),
                    blurRadius: 9,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (!compact) ...<Widget>[
          const SizedBox(height: 5),
          Text(
            'ALBUM // ${song.album.toUpperCase()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.mono(
              size: 8,
              color: context.neonColors.textSecondary,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.player,
    required this.compact,
    required this.isLyricsVisible,
    required this.onToggleLyrics,
    required this.isOverlayVisible,
    required this.onToggleOverlay,
  });

  final AudioPlayerHandler player;
  final bool compact;
  final bool isLyricsVisible;
  final VoidCallback onToggleLyrics;
  final bool isOverlayVisible;
  final VoidCallback onToggleOverlay;

  @override
  Widget build(BuildContext context) {
    final bool playing = player.isPlaying;
    final bool loading = player.isLoading;
    final bool canSkip = player.queue.isNotEmpty && !loading;
    final bool canShuffle = player.queue.length > 1 && !loading;
    final bool canRepeat = player.queue.isNotEmpty && !loading;
    final bool canPlayPause = playing || (!loading && player.canPlay);

    final double secondarySize = compact ? 34 : 38;
    final double secondaryIconSize = compact ? 17 : 19;
    final double sideSize = compact ? 44 : 48;
    final double sideIconSize = compact ? 23 : 26;
    final double playSize = compact ? 58 : 64;
    final double playIconSize = compact ? 29 : 34;
    final double modeGap = compact ? 10 : 14;
    final double transportGap = compact ? 18 : 24;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            TerminalIconButton(
              icon: Icons.shuffle,
              tooltip: player.isShuffleEnabled ? 'Shuffle: on' : 'Shuffle: off',
              size: secondarySize,
              iconSize: secondaryIconSize,
              active: player.isShuffleEnabled,
              onPressed: canShuffle ? player.toggleShuffleMode : null,
            ),
            SizedBox(width: modeGap),
            TerminalIconButton(
              icon: player.repeatMode == AudioRepeatMode.one
                  ? Icons.repeat_one
                  : Icons.repeat,
              tooltip: switch (player.repeatMode) {
                AudioRepeatMode.off => 'Repeat: off',
                AudioRepeatMode.all => 'Repeat: all',
                AudioRepeatMode.one => 'Repeat: one',
              },
              size: secondarySize,
              iconSize: secondaryIconSize,
              active: player.isRepeatEnabled,
              onPressed: canRepeat ? player.cycleRepeatMode : null,
            ),
            SizedBox(width: modeGap),
            TerminalIconButton(
              icon: isLyricsVisible ? Icons.lyrics : Icons.lyrics_outlined,
              tooltip: isLyricsVisible ? 'Hide lyrics' : 'Show lyrics',
              size: secondarySize,
              iconSize: secondaryIconSize,
              active: isLyricsVisible,
              onPressed: onToggleLyrics,
            ),
            // The floating island only exists on Android; HyperOS may still
            // refuse it, in which case the button reports the required settings.
            if (OverlayService.isSupported) ...<Widget>[
              SizedBox(width: modeGap),
              TerminalIconButton(
                icon: isOverlayVisible
                    ? Icons.picture_in_picture_alt
                    : Icons.picture_in_picture_alt_outlined,
                tooltip: isOverlayVisible ? 'Hide overlay' : 'Show overlay',
                size: secondarySize,
                iconSize: secondaryIconSize,
                active: isOverlayVisible,
                onPressed: onToggleOverlay,
              ),
            ],
          ],
        ),
        SizedBox(height: compact ? 8 : 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            TerminalIconButton(
              icon: Icons.skip_previous,
              tooltip: 'Previous track',
              size: sideSize,
              iconSize: sideIconSize,
              onPressed: canSkip ? () => unawaited(player.previous()) : null,
            ),
            SizedBox(width: transportGap),
            TerminalIconButton(
              icon: playing ? Icons.pause : Icons.play_arrow,
              tooltip: playing ? 'Pause' : 'Play',
              size: playSize,
              iconSize: playIconSize,
              prominent: true,
              active: playing,
              onPressed: canPlayPause
                  ? () => unawaited(playing ? player.pause() : player.play())
                  : null,
            ),
            SizedBox(width: transportGap),
            TerminalIconButton(
              icon: Icons.skip_next,
              tooltip: 'Next track',
              size: sideSize,
              iconSize: sideIconSize,
              onPressed: canSkip ? () => unawaited(player.next()) : null,
            ),
          ],
        ),
      ],
    );
  }
}

class _EmptyPlayer extends StatelessWidget {
  const _EmptyPlayer({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: <Widget>[
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: onBack,
              style: TextButton.styleFrom(
                foregroundColor: context.neonColors.accentPink,
                padding: EdgeInsets.zero,
                alignment: Alignment.centerLeft,
              ),
              child: Text(
                '[ ESC ]',
                style: AppType.mono(
                  size: 9,
                  color: context.neonColors.accentPink,
                  letterSpacing: 0.8,
                ),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '( ﾟ∀ﾟ)',
                    style: AppType.mono(
                      size: 24,
                      color: context.neonColors.accentCyan.withValues(
                        alpha: 0.8,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'NO SIGNAL',
                    style: AppType.pixel(
                      size: 48,
                      color: context.neonColors.textPrimary,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'A TRACK MUST BE SELECTED // 音楽',
                    style: AppType.mono(
                      size: 9,
                      color: context.neonColors.textSecondary,
                      letterSpacing: 1.8,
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
}
