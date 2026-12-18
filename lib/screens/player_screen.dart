import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/lyrics_document.dart';
import '../models/song_model.dart';
import '../services/app_settings.dart';
import '../services/artwork_service.dart';
import '../services/audio_player_handler.dart';
import '../services/cyber_workshop_service.dart';
import '../services/db_helper.dart';
import '../services/dsp_settings_controller.dart';
import '../services/lyrics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/ascii_drift.dart';
import '../widgets/atmosphere.dart';
import '../widgets/dsp_studio_sheet.dart';
import '../widgets/glitch_cover.dart';
import '../widgets/lyrics_panel.dart';
import '../widgets/terminal_button.dart';
import '../widgets/win95_progress_bar.dart';
import 'lrc_editor_screen.dart';
import 'queue_screen.dart';

/// "Now playing" screen: clean, spacious layout in Glitch/Cyberpunk aesthetic
/// with blurred artwork backdrop, glitching square cover, synced karaoke lyrics,
/// focused transport controls and a quick "Up Next" bar.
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
  bool _isFavorite = false;
  bool _isDisliked = false;
  int? _favoriteSongId;
  int _favoriteRequest = 0;
  Color? _adaptiveAccent;
  late final ValueNotifier<bool> _isPlayingNotifier =
      ValueNotifier<bool>(widget.player.isPlaying);

  @override
  void initState() {
    super.initState();
    widget.player.addListener(_onPlayerChanged);
    DspSettingsController.instance.addListener(_onExternalSettingsChanged);
    CyberWorkshopService.instance.addListener(_onExternalSettingsChanged);
    _syncArtwork();
    _syncLyrics();
    _syncFavorite();
  }

  @override
  void dispose() {
    _lyricsRequest++;
    _favoriteRequest++;
    widget.player.removeListener(_onPlayerChanged);
    DspSettingsController.instance.removeListener(_onExternalSettingsChanged);
    CyberWorkshopService.instance.removeListener(_onExternalSettingsChanged);
    _isPlayingNotifier.dispose();
    super.dispose();
  }

  void _onExternalSettingsChanged() {
    if (!mounted) return;
    setState(() {});
  }

  void _onPlayerChanged() {
    if (!mounted) return;
    _isPlayingNotifier.value = widget.player.isPlaying;
    _syncArtwork();
    _syncLyrics();
    _syncFavorite();
    setState(() {});
  }

  void _syncFavorite() {
    final Song? song = widget.player.currentSong;
    if (song?.id == _favoriteSongId) return;

    _favoriteSongId = song?.id;
    _isFavorite = false;
    _isDisliked = false;
    final int request = ++_favoriteRequest;
    if (song == null) return;

    unawaited(
      Future.wait<bool>(<Future<bool>>[
        DbHelper.instance.isFavorite(song),
        DbHelper.instance.isDisliked(song),
      ]).then((List<bool> flags) {
        if (!mounted || request != _favoriteRequest) return;
        setState(() {
          _isFavorite = flags[0];
          _isDisliked = flags[1];
        });
      }).catchError((_) {}),
    );
  }

  Future<void> _toggleFavorite() async {
    final Song? song = widget.player.currentSong;
    if (song == null) return;
    try {
      final bool next = await DbHelper.instance.toggleFavorite(song);
      widget.player.notifyFavoriteChanged(song, next);
      if (!mounted || widget.player.currentSong?.id != song.id) return;
      setState(() => _isFavorite = next);
    } catch (_) {
      // Ignore DB failure so transport stays responsive.
    }
  }

  Future<void> _toggleDislike() async {
    final Song? song = widget.player.currentSong;
    if (song == null) return;
    try {
      final bool next = await DbHelper.instance.toggleDislike(song);
      if (!mounted || widget.player.currentSong?.id != song.id) return;
      setState(() => _isDisliked = next);
      if (next) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 2),
            content: Text(
              'ТРЕК ИСКЛЮЧЁН ИЗ ГЛИТЧ-ВОЛНЫ',
              style: AppType.mono(size: 10.5),
            ),
          ),
        );
        if (widget.player.queue.length > 1) {
          unawaited(widget.player.next());
        }
      }
    } catch (_) {
      // Ignore DB failure so transport stays responsive.
    }
  }

  void _openDspStudio() {
    unawaited(
      DspStudioSheet.show(
        context,
        isPlayingListenable: _isPlayingNotifier,
      ),
    );
  }

  Future<void> _openLrcEditor() async {
    final Song? song = widget.player.currentSong;
    if (song == null) return;
    final LyricsDocument? updated = await Navigator.of(context).push<LyricsDocument>(
      MaterialPageRoute<LyricsDocument>(
        builder: (_) => LrcEditorScreen(
          song: song,
          player: widget.player,
          initialDocument: _lyricsDocument.isNotEmpty ? _lyricsDocument : null,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() {
      _lyricsDocument = updated;
      _lyricsStatus =
          updated.isNotEmpty ? LyricsDisplayState.ready : LyricsDisplayState.notFound;
      _isLyricsVisible = true;
    });
  }

  void _openQueue() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QueueScreen(player: widget.player),
      ),
    );
  }

  void _toggleLyrics() {
    setState(() => _isLyricsVisible = !_isLyricsVisible);
  }

  void _syncArtwork() {
    final Song? song = widget.player.currentSong;
    if (song?.id == _artworkSongId) return;

    _artworkSongId = song?.id;
    _artwork = null;
    _adaptiveAccent = null;
    _artworkLoading = song != null;
    final int request = ++_artworkRequest;
    if (song == null) return;

    unawaited(
      ArtworkService.artworkFor(song.id).then((Uint8List? bytes) async {
        if (!mounted || request != _artworkRequest) return;
        Color? extracted;
        if (bytes != null &&
            bytes.isNotEmpty &&
            CyberWorkshopService.instance.adaptiveCoverAccent) {
          extracted = await CyberWorkshopService.extractAccentFromEncodedImage(
            bytes,
          );
        }
        if (!mounted || request != _artworkRequest) return;
        setState(() {
          _artwork = bytes;
          _adaptiveAccent = extracted;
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
    final String? syncedLyrics = await LyricsService.resolveSyncedLyrics(
      trackName: song.title,
      artistName: song.artist,
      audioFilePath: song.path,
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

  Song? _resolveNextSong(AudioPlayerHandler player) {
    final List<Song> queue = player.queue;
    if (queue.isEmpty) return null;
    final int nextIndex = player.currentIndex + 1;
    if (nextIndex >= 0 && nextIndex < queue.length) {
      return queue[nextIndex];
    }
    if (queue.length > 1 && player.repeatMode == AudioRepeatMode.all) {
      return queue.first;
    }
    return null;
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
          const Positioned.fill(child: AsciiDrift(count: 5)),
          const Positioned.fill(child: ScanlineOverlay(subtle: true)),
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
    final CyberWorkshopService workshop = CyberWorkshopService.instance;
    final String? customPath = workshop.customBackdropPath;
    final bool hasCustomFile =
        customPath != null && customPath.isNotEmpty && File(customPath).existsSync();
    final Uint8List? bytes = _artwork;
    final Color accentTint =
        (workshop.adaptiveCoverAccent ? _adaptiveAccent : null) ??
            colors.accentCyan;

    if (!hasCustomFile && (bytes == null || bytes.isEmpty)) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            center: const Alignment(-0.4, -0.5),
            radius: 1.35,
            colors: <Color>[
              accentTint.withValues(
                alpha: colors.isContrast ? 0.16 : 0.09,
              ),
              colors.accentPink.withValues(
                alpha: colors.isContrast ? 0.09 : 0.04,
              ),
              background,
            ],
          ),
        ),
      );
    }

    final double blurSigma = hasCustomFile ? workshop.backdropBlurSigma : 46.0;
    final Widget rawImage = hasCustomFile
        ? Image.file(
            File(customPath),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.low,
          )
        : Image.memory(
            bytes!,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.low,
          );

    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (blurSigma > 0.5)
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: blurSigma,
                sigmaY: blurSigma,
              ),
              child: Transform.scale(scale: 1.16, child: rawImage),
            )
          else
            rawImage,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  (workshop.adaptiveCoverAccent && _adaptiveAccent != null
                          ? Color.lerp(background, accentTint, 0.22)!
                          : background)
                      .withValues(
                    alpha: (0.55 + 0.15 * AppSettings.instance.uiOpacity)
                        .clamp(0.45, 0.75),
                  ),
                  background.withValues(
                    alpha: (0.70 + 0.15 * AppSettings.instance.uiOpacity)
                        .clamp(0.60, 0.88),
                  ),
                  background.withValues(
                    alpha: (0.91 + 0.07 * AppSettings.instance.uiOpacity)
                        .clamp(0.86, 0.98),
                  ),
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
    final Song? nextSong = _resolveNextSong(player);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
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
            onOpenQueue: _openQueue,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final bool compact = constraints.maxHeight < 650;
                final bool tiny = constraints.maxHeight < 430;
                final double lyricsHeight = tiny
                    ? 84.0
                    : compact
                    ? (constraints.maxHeight * 0.19)
                          .clamp(96.0, 130.0)
                          .toDouble()
                    : (constraints.maxHeight * 0.22)
                          .clamp(136.0, 184.0)
                          .toDouble();
                final double coverScale = switch (AppSettings.instance.coverSize) {
                  CoverSizePreset.compact => 0.78,
                  CoverSizePreset.medium => 1.0,
                  CoverSizePreset.large => 1.14,
                };
                final double baseCoverLimit = compact
                    ? (_isLyricsVisible ? 220.0 : 300.0)
                    : (_isLyricsVisible ? 280.0 : 380.0);
                final double reservedChrome =
                    (_isLyricsVisible ? lyricsHeight : 0.0) +
                    (compact ? 290.0 : 330.0);
                final double maxSafeCover = math.min(
                  constraints.maxWidth,
                  math.max(96.0, constraints.maxHeight - reservedChrome),
                );
                final double coverLimit = (baseCoverLimit * coverScale)
                    .clamp(96.0, math.max(96.0, maxSafeCover))
                    .toDouble();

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
                              child: GestureDetector(
                                onHorizontalDragEnd:
                                    CyberWorkshopService.instance.swipeGesturesEnabled
                                        ? (DragEndDetails details) {
                                            final double v =
                                                details.primaryVelocity ?? 0;
                                            if (v < -220) {
                                              unawaited(player.next());
                                            } else if (v > 220) {
                                              unawaited(player.previous());
                                            }
                                          }
                                        : null,
                                onVerticalDragEnd:
                                    CyberWorkshopService.instance.swipeGesturesEnabled
                                        ? (DragEndDetails details) {
                                            final double v =
                                                details.primaryVelocity ?? 0;
                                            if (v > 320) {
                                              Navigator.of(context).maybePop();
                                            }
                                          }
                                        : null,
                                child: GlitchCover(
                                  artwork: _artwork,
                                  trigger: song.id,
                                  loading: _artworkLoading || player.isLoading,
                                ),
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      const SizedBox(height: 6),
                    SizedBox(
                      height: tiny
                          ? 6
                          : compact
                          ? 10
                          : 16,
                    ),
                    _TrackMetadataRow(
                      song: song,
                      compact: compact,
                      isFavorite: _isFavorite,
                      isDisliked: _isDisliked,
                      canToggleFavorite: player.hasTrack,
                      onToggleFavorite: () => unawaited(_toggleFavorite()),
                      onToggleDislike: () => unawaited(_toggleDislike()),
                    ),
                    SizedBox(
                      height: tiny
                          ? 6
                          : compact
                          ? 8
                          : 12,
                    ),
                    AnimatedCrossFade(
                      duration: const Duration(milliseconds: 300),
                      reverseDuration: const Duration(milliseconds: 240),
                      sizeCurve: Curves.easeInOutCubic,
                      firstCurve: Curves.easeOut,
                      secondCurve: Curves.easeIn,
                      alignment: Alignment.topCenter,
                      crossFadeState: _isLyricsVisible
                          ? CrossFadeState.showFirst
                          : CrossFadeState.showSecond,
                      firstChild: Padding(
                        padding: EdgeInsets.only(bottom: compact ? 8 : 12),
                        child: SizedBox(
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
                            onEditLyrics: () => unawaited(_openLrcEditor()),
                          ),
                        ),
                      ),
                      secondChild: const SizedBox(
                        width: double.infinity,
                        height: 0,
                      ),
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
                          ? 8
                          : compact
                          ? 10
                          : 16,
                    ),
                    _TransportRow(player: player, compact: compact),
                    SizedBox(
                      height: tiny
                          ? 8
                          : compact
                          ? 10
                          : 14,
                    ),
                    _ModePillsRow(
                      player: player,
                      compact: compact,
                      isLyricsVisible: _isLyricsVisible,
                      isDspActive: DspSettingsController.instance.hasActiveEffects,
                      onToggleLyrics: _toggleLyrics,
                      onOpenDsp: _openDspStudio,
                    ),
                    SizedBox(
                      height: tiny
                          ? 8
                          : compact
                          ? 10
                          : 14,
                    ),
                    _UpNextBar(
                      nextSong: nextSong,
                      queueLength: player.queue.length,
                      onTap: _openQueue,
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
    final double opacity = AppSettings.instance.uiOpacity;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 0.82,
          colors: <Color>[
            background.withValues(alpha: 0),
            background.withValues(alpha: (0.55 * opacity).clamp(0.2, 0.6)),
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
    required this.onOpenQueue,
  });

  final String status;
  final int index;
  final int total;
  final VoidCallback onBack;
  final VoidCallback onOpenQueue;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final String counter =
        '${index.toString().padLeft(2, '0')}/${total.toString().padLeft(2, '0')}';

    return Row(
      children: <Widget>[
        TerminalIconButton(
          icon: Icons.keyboard_arrow_down_rounded,
          tooltip: 'Back',
          size: 38,
          iconSize: 22,
          onPressed: onBack,
        ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'NOW_PLAYING',
                style: AppType.mono(
                  size: 8.5,
                  color: colors.accentPink.withValues(alpha: 0.85),
                  letterSpacing: 2.8,
                ),
              ),
              const SizedBox(height: 3),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    status,
                    style: AppType.mono(
                      size: 8.5,
                      color: status == 'ERROR'
                          ? Theme.of(context).colorScheme.error
                          : colors.accentCyan.withValues(alpha: 0.92),
                      letterSpacing: 1.6,
                    ),
                  ),
                  Text(
                    ' // $counter',
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.textSecondary,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        TerminalIconButton(
          icon: Icons.queue_music_rounded,
          tooltip: 'Up Next',
          size: 38,
          iconSize: 20,
          onPressed: onOpenQueue,
        ),
      ],
    );
  }
}

class _TrackMetadataRow extends StatelessWidget {
  const _TrackMetadataRow({
    required this.song,
    required this.compact,
    required this.isFavorite,
    required this.isDisliked,
    required this.canToggleFavorite,
    required this.onToggleFavorite,
    required this.onToggleDislike,
  });

  final Song song;
  final bool compact;
  final bool isFavorite;
  final bool isDisliked;
  final bool canToggleFavorite;
  final VoidCallback onToggleFavorite;
  final VoidCallback onToggleDislike;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;
    final String glyph = colors.isBlackwall ? '壁' : '音';

    return Row(
      children: <Widget>[
        Container(
          width: 40,
          height: 40,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.65),
            border: Border.all(
              color: colors.accentCyan.withValues(alpha: contrast ? 0.85 : 0.45),
              width: contrast ? 1.3 : 1,
            ),
            boxShadow: contrast
                ? <BoxShadow>[
                    BoxShadow(
                      color: colors.accentCyan.withValues(alpha: 0.28),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: Text(
            glyph,
            style: TextStyle(
              fontSize: 18,
              height: 1,
              color: colors.accentCyan,
              shadows: <Shadow>[
                Shadow(
                  color: colors.accentCyan.withValues(
                    alpha: contrast ? 0.75 : 0.35,
                  ),
                  blurRadius: contrast ? 10 : 6,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 240),
            switchInCurve: Curves.easeOut,
            child: Column(
              key: ValueKey<int>(song.id),
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: compact ? 16.5 : 18,
                    weight: FontWeight.w700,
                    height: 1.15,
                    color: colors.textPrimary,
                    letterSpacing: 0.4,
                    shadows: contrast
                        ? <Shadow>[
                            Shadow(
                              color: colors.accentCyan.withValues(alpha: 0.55),
                              blurRadius: 12,
                            ),
                            Shadow(
                              color: colors.accentPink.withValues(alpha: 0.35),
                              offset: const Offset(1.5, 0),
                              blurRadius: 8,
                            ),
                          ]
                        : <Shadow>[
                            Shadow(
                              color: colors.accentCyan.withValues(alpha: 0.2),
                              blurRadius: 6,
                            ),
                          ],
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 11.5,
                    height: 1.2,
                    color: colors.textSecondary,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 8),
        TerminalIconButton(
          icon: isDisliked ? Icons.heart_broken : Icons.heart_broken_outlined,
          tooltip: isDisliked ? 'Вернуть в волну' : 'Скрыть из Глитч-Волны',
          size: 38,
          iconSize: 18,
          active: isDisliked,
          activeColor: colors.accentPink,
          inactiveColor: colors.textSecondary,
          onPressed: canToggleFavorite ? onToggleDislike : null,
        ),
        const SizedBox(width: 6),
        TerminalIconButton(
          icon: isFavorite ? Icons.favorite : Icons.favorite_border,
          tooltip: isFavorite ? 'Убрать из избранного' : 'В избранное',
          size: 38,
          iconSize: 19,
          active: isFavorite,
          activeColor: colors.accentPink,
          inactiveColor: colors.textSecondary,
          onPressed: canToggleFavorite ? onToggleFavorite : null,
        ),
      ],
    );
  }
}

class _TransportRow extends StatelessWidget {
  const _TransportRow({required this.player, required this.compact});

  final AudioPlayerHandler player;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final bool playing = player.isPlaying;
    final bool loading = player.isLoading;
    final bool canSkip = player.queue.isNotEmpty && !loading;
    final bool canPlayPause = playing || (!loading && player.canPlay);

    final double sideSize = compact ? 44 : 48;
    final double sideIconSize = compact ? 24 : 26;
    final double playSize = compact ? 60 : 68;
    final double playIconSize = compact ? 32 : 36;
    final double gap = compact ? 22 : 28;

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        TerminalIconButton(
          icon: Icons.skip_previous_rounded,
          tooltip: 'Previous track',
          size: sideSize,
          iconSize: sideIconSize,
          onPressed: canSkip ? () => unawaited(player.previous()) : null,
        ),
        SizedBox(width: gap),
        TerminalIconButton(
          icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          tooltip: playing ? 'Pause' : 'Play',
          size: playSize,
          iconSize: playIconSize,
          prominent: true,
          active: playing,
          onPressed: canPlayPause
              ? () => unawaited(playing ? player.pause() : player.play())
              : null,
        ),
        SizedBox(width: gap),
        TerminalIconButton(
          icon: Icons.skip_next_rounded,
          tooltip: 'Next track',
          size: sideSize,
          iconSize: sideIconSize,
          onPressed: canSkip ? () => unawaited(player.next()) : null,
        ),
      ],
    );
  }
}

class _ModePillsRow extends StatelessWidget {
  const _ModePillsRow({
    required this.player,
    required this.compact,
    required this.isLyricsVisible,
    required this.isDspActive,
    required this.onToggleLyrics,
    required this.onOpenDsp,
  });

  final AudioPlayerHandler player;
  final bool compact;
  final bool isLyricsVisible;
  final bool isDspActive;
  final VoidCallback onToggleLyrics;
  final VoidCallback onOpenDsp;

  @override
  Widget build(BuildContext context) {
    final bool loading = player.isLoading;
    final bool canRepeat = player.queue.isNotEmpty && !loading;
    final bool canShuffle = player.queue.length > 1 && !loading;
    final String repeatLabel = player.repeatMode == AudioRepeatMode.one
        ? 'REP 1'
        : 'REPEAT';

    return Row(
      children: <Widget>[
        Expanded(
          child: _ModePill(
            icon: player.repeatMode == AudioRepeatMode.one
                ? Icons.repeat_one_rounded
                : Icons.repeat_rounded,
            label: repeatLabel,
            active: player.isRepeatEnabled,
            compact: compact,
            onTap: canRepeat ? player.cycleRepeatMode : null,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _ModePill(
            icon: isLyricsVisible ? Icons.lyrics : Icons.lyrics_outlined,
            label: 'LYRICS',
            active: isLyricsVisible,
            compact: compact,
            onTap: onToggleLyrics,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _ModePill(
            icon: Icons.tune_rounded,
            label: 'DSP',
            active: isDspActive,
            compact: compact,
            onTap: onOpenDsp,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _ModePill(
            icon: Icons.shuffle_rounded,
            label: 'SHUFFLE',
            active: player.isShuffleEnabled,
            compact: compact,
            onTap: canShuffle ? player.toggleShuffleMode : null,
          ),
        ),
      ],
    );
  }
}

class _ModePill extends StatelessWidget {
  const _ModePill({
    required this.icon,
    required this.label,
    required this.active,
    required this.compact,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool enabled = onTap != null;
    final bool contrast = colors.isContrast;

    final Color fg = !enabled
        ? colors.textSecondary.withValues(alpha: 0.35)
        : active
        ? colors.accentCyan
        : colors.textSecondary;

    final Color bg = !enabled
        ? Colors.transparent
        : active
        ? colors.accentCyan.withValues(alpha: contrast ? 0.18 : 0.12)
        : colors.bgOverlay.withValues(alpha: 0.48);

    final Color border = !enabled
        ? colors.textPrimary.withValues(alpha: 0.08)
        : active
        ? colors.accentCyan.withValues(alpha: contrast ? 0.95 : 0.85)
        : colors.hairline;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: colors.accentCyan.withValues(alpha: 0.08),
        highlightColor: colors.accentCyan.withValues(alpha: 0.04),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: compact ? 32 : 36,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: bg,
            border: Border.all(color: border, width: active ? 1.2 : 1),
            boxShadow: enabled && active && contrast
                ? <BoxShadow>[
                    BoxShadow(
                      color: colors.accentCyan.withValues(alpha: 0.24),
                      blurRadius: 12,
                    ),
                  ]
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: compact ? 14 : 15, color: fg),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: AppType.mono(
                    size: compact ? 8.5 : 9.5,
                    weight: active ? FontWeight.w700 : FontWeight.w400,
                    color: fg,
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

class _UpNextBar extends StatelessWidget {
  const _UpNextBar({
    required this.nextSong,
    required this.queueLength,
    required this.onTap,
  });

  final Song? nextSong;
  final int queueLength;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;
    final String prefix = nextSong != null ? 'NEXT // ' : 'UP NEXT // ';
    final String detail = nextSong != null
        ? nextSong!.title
        : '$queueLength TRACKS';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: colors.accentCyan.withValues(alpha: 0.08),
        highlightColor: colors.accentCyan.withValues(alpha: 0.04),
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: 0.56),
            border: Border.all(
              color: contrast
                  ? colors.accentCyan.withValues(alpha: 0.45)
                  : colors.hairline,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                Icons.playlist_play_rounded,
                size: 18,
                color: colors.accentCyan,
              ),
              const SizedBox(width: 8),
              Text(
                prefix,
                style: AppType.mono(
                  size: 9,
                  color: colors.accentCyan,
                  letterSpacing: 1.1,
                ),
              ),
              Expanded(
                child: Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 10,
                    color: colors.textPrimary,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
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
            child: TerminalIconButton(
              icon: Icons.keyboard_arrow_down_rounded,
              tooltip: 'Back',
              size: 38,
              iconSize: 22,
              onPressed: onBack,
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
