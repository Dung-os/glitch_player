import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/smart_mix.dart';
import '../models/song_model.dart';
import '../services/app_settings.dart';
import '../theme/app_theme.dart';
import 'artwork_thumb.dart';
import 'terminal_button.dart';

/// Cyberdeck "Glitch Wave" discovery hub combining:
/// 1. Hero Wave Card (`// МОЯ ГЛИТЧ-ВОЛНА`) with animated dot-matrix backdrop
/// 2. Horizontal carousel (`// МОЙ ВКУС`) of auto-generated smart mixes
/// 3. Paged `// НЕДАВНЕЕ >` block (4 tracks per page, up to 4 pages)
/// 4. Mixed `// ПОХОЖЕ НА ...` row of square track cards & circular artist cards
class GlitchWaveSection extends StatefulWidget {
  const GlitchWaveSection({
    super.key,
    required this.glitchWave,
    required this.mixes,
    required this.recentTracks,
    required this.similarBundle,
    required this.onPlayMix,
    required this.onPlayTrack,
    required this.onArtistTap,
    this.onOpenAllRecent,
    this.activeSongId,
    this.isPlaying = false,
  });

  final SmartMix glitchWave;
  final List<SmartMix> mixes;
  final List<Song> recentTracks;
  final SimilarArtistsBundle similarBundle;
  final ValueChanged<SmartMix> onPlayMix;
  final void Function(Song song, List<Song> queue) onPlayTrack;
  final ValueChanged<String> onArtistTap;
  final VoidCallback? onOpenAllRecent;
  final int? activeSongId;
  final bool isPlaying;

  @override
  State<GlitchWaveSection> createState() => _GlitchWaveSectionState();
}

class _GlitchWaveSectionState extends State<GlitchWaveSection>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;
  late final PageController _recentPageController;
  int _recentPage = 0;

  static const int _recentPerPage = 4;
  static const int _maxRecentPages = 4;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 8),
    )..repeat();
    _recentPageController = PageController();
  }

  @override
  void didUpdateWidget(covariant GlitchWaveSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final int pages = _recentPageCount;
    if (pages == 0) {
      _recentPage = 0;
    } else if (_recentPage >= pages) {
      _recentPage = pages - 1;
      if (_recentPageController.hasClients) {
        _recentPageController.jumpToPage(_recentPage);
      }
    }
  }

  @override
  void dispose() {
    _waveController.dispose();
    _recentPageController.dispose();
    super.dispose();
  }

  List<Song> get _cappedRecent => widget.recentTracks
      .take(_recentPerPage * _maxRecentPages)
      .toList(growable: false);

  int get _recentPageCount {
    final int count = _cappedRecent.length;
    if (count == 0) return 0;
    return (count / _recentPerPage).ceil().clamp(1, _maxRecentPages);
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double opacity = AppSettings.instance.uiOpacity;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _buildHeroWaveCard(colors, opacity),
        ),
        if (widget.mixes.isNotEmpty) ...<Widget>[
          const SizedBox(height: 22),
          _buildMixesCarousel(colors, opacity),
        ],
        const SizedBox(height: 22),
        _buildRecentSection(colors, opacity),
        if (widget.similarBundle.isNotEmpty) ...<Widget>[
          const SizedBox(height: 22),
          _buildSimilarSection(colors, opacity),
        ],
      ],
    );
  }

  // --- 1. HERO WAVE CARD ---

  Widget _buildHeroWaveCard(NeonColors colors, double opacity) {
    final SmartMix wave = widget.glitchWave;
    final bool hasTracks = wave.isNotEmpty;
    final bool contrast = colors.isContrast;
    final String previewLine = wave.artistPreview.isNotEmpty
        ? wave.artistPreview.join(' // ').toUpperCase()
        : wave.subtitle;

    return ClipPath(
      clipper: const _CyberChamferClipper(cut: 16),
      child: CustomPaint(
        foregroundPainter: _CyberChamferBorderPainter(
          cut: 16,
          primary: colors.accentCyan.withValues(alpha: contrast ? 0.85 : 0.55),
          secondary: colors.accentPink.withValues(alpha: contrast ? 0.7 : 0.4),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: opacity),
          ),
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _waveController,
                    builder: (BuildContext context, Widget? _) {
                      return CustomPaint(
                        painter: _DotMatrixWavePainter(
                          phase: _waveController.value,
                          accentCyan: colors.accentCyan,
                          accentPink: colors.accentPink,
                          textPrimary: colors.textPrimary,
                          isContrast: contrast,
                        ),
                      );
                    },
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Container(
                                width: 6,
                                height: 6,
                                color: hasTracks
                                    ? colors.accentCyan
                                    : colors.textSecondary,
                              ),
                              const SizedBox(width: 7),
                              Flexible(
                                child: Text(
                                  '// МОЯ ГЛИТЧ-ВОЛНА',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppType.mono(
                                    size: 10,
                                    color: colors.accentCyan,
                                    letterSpacing: 1.3,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accentPink.withValues(alpha: 0.12),
                            border: Border.all(
                              color: colors.accentPink.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            '${wave.trackCount} ТР.',
                            style: AppType.mono(
                              size: 9,
                              color: colors.accentPink,
                              letterSpacing: 0.9,
                            ).copyWith(
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                'МОЙ ВКУС',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.pixel(
                                  size: 34,
                                  height: 0.92,
                                  color: colors.textPrimary,
                                  letterSpacing: 1.4,
                                  shadows: <Shadow>[
                                    Shadow(
                                      color: colors.accentCyan
                                          .withValues(alpha: contrast ? 0.55 : 0.25),
                                      blurRadius: 12,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                previewLine,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.mono(
                                  size: 10,
                                  color: colors.textSecondary,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        TerminalIconButton(
                          icon: Icons.play_arrow_sharp,
                          tooltip: 'Запустить волну',
                          prominent: true,
                          active: hasTracks,
                          size: 42,
                          iconSize: 22,
                          onPressed:
                              hasTracks ? () => widget.onPlayMix(wave) : null,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        boxShadow: hasTracks
                            ? <BoxShadow>[
                                BoxShadow(
                                  color: colors.accentCyan.withValues(
                                    alpha: contrast ? 0.35 : 0.18,
                                  ),
                                  blurRadius: contrast ? 18 : 12,
                                ),
                              ]
                            : const <BoxShadow>[],
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: TerminalButton(
                          label: hasTracks
                              ? '[ ЗАПУСТИТЬ ВОЛНУ ]'
                              : '[ БИБЛИОТЕКА ПУСТА ]',
                          filled: hasTracks,
                          onPressed:
                              hasTracks ? () => widget.onPlayMix(wave) : null,
                        ),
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

  // --- 2. HORIZONTAL MIX CAROUSEL ---

  Widget _buildMixesCarousel(NeonColors colors, double opacity) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '// МОЙ ВКУС',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 10.5,
                    color: colors.textSecondary,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
              Text(
                '${widget.mixes.length} ПОТОКА',
                style: AppType.mono(
                  size: 9,
                  color: colors.accentCyan.withValues(alpha: 0.8),
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 176,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: widget.mixes.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int index) {
              return _buildMixCard(widget.mixes[index], colors, opacity);
            },
          ),
        ),
      ],
    );
  }

  Color _mixAccent(SmartMixType type, NeonColors colors) {
    return switch (type) {
      SmartMixType.glitchWave => colors.accentCyan,
      SmartMixType.forYou => colors.accentCyan,
      SmartMixType.trackRadio => colors.accentPink,
      SmartMixType.nightVibe =>
        Color.lerp(colors.accentCyan, colors.textPrimary, 0.22)!,
      SmartMixType.forgottenHits =>
        Color.lerp(colors.accentPink, colors.accentCyan, 0.42)!,
    };
  }

  IconData _mixIcon(SmartMixType type) {
    return switch (type) {
      SmartMixType.glitchWave => Icons.waves_sharp,
      SmartMixType.forYou => Icons.auto_awesome_sharp,
      SmartMixType.trackRadio => Icons.radio_sharp,
      SmartMixType.nightVibe => Icons.nights_stay_sharp,
      SmartMixType.forgottenHits => Icons.history_sharp,
    };
  }

  Widget _buildMixCard(SmartMix mix, NeonColors colors, double opacity) {
    final Color accent = _mixAccent(mix.type, colors);
    final bool enabled = mix.isNotEmpty;
    final String preview = mix.artistPreview.isNotEmpty
        ? mix.artistPreview.join(', ')
        : mix.subtitle;

    return SizedBox(
      width: 150,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? () => widget.onPlayMix(mix) : null,
          child: ClipPath(
            clipper: const _CyberChamferClipper(cut: 12),
            child: CustomPaint(
              foregroundPainter: _CyberChamferBorderPainter(
                cut: 12,
                primary: accent.withValues(alpha: enabled ? 0.55 : 0.2),
                secondary: accent.withValues(alpha: enabled ? 0.85 : 0.2),
              ),
              child: Container(
                color: colors.bgOverlay.withValues(alpha: opacity),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    SizedBox(
                      height: 78,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          CustomPaint(
                            painter: _MixTileBackdropPainter(
                              accent: accent,
                              bg: colors.bgOverlay,
                            ),
                          ),
                          if (mix.coverSong != null)
                            Positioned(
                              right: 10,
                              top: 12,
                              child: Opacity(
                                opacity: 0.9,
                                child: ArtworkThumb(
                                  songId: mix.coverSong!.id,
                                  title: mix.coverSong!.title,
                                  artist: mix.coverSong!.artist,
                                  coverUrl: mix.coverSong!.coverUrl,
                                  size: 46,
                                  active: true,
                                ),
                              ),
                            ),
                          Positioned(
                            left: 9,
                            top: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.bgOverlay.withValues(alpha: 0.86),
                                border: Border.all(
                                  color: accent.withValues(alpha: 0.6),
                                ),
                              ),
                              child: Text(
                                mix.tag,
                                style: AppType.mono(
                                  size: 7.5,
                                  color: accent,
                                  letterSpacing: 0.7,
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            left: 9,
                            bottom: 8,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: enabled
                                    ? accent
                                    : colors.textSecondary
                                        .withValues(alpha: 0.25),
                              ),
                              child: Icon(
                                Icons.play_arrow_sharp,
                                size: 15,
                                color: colors.onAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(height: 1, color: accent.withValues(alpha: 0.25)),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              mix.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 11,
                                color: colors.textPrimary,
                                weight: FontWeight.w700,
                                letterSpacing: 0.6,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Expanded(
                              child: Text(
                                preview,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.mono(
                                  size: 9,
                                  height: 1.25,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            Row(
                              children: <Widget>[
                                Icon(
                                  _mixIcon(mix.type),
                                  size: 11,
                                  color: accent.withValues(alpha: 0.85),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '${mix.trackCount} ТР.',
                                  style: AppType.mono(
                                    size: 8.5,
                                    color: accent,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // --- 3. PAGED RECENT SECTION ---

  Widget _buildRecentSection(NeonColors colors, double opacity) {
    final List<Song> items = _cappedRecent;
    final int pageCount = _recentPageCount;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: <Widget>[
              Expanded(
                child: InkWell(
                  onTap: widget.onOpenAllRecent,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          '// НЕДАВНЕЕ',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.mono(
                            size: 10.5,
                            color: colors.textSecondary,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(width: 3),
                      Icon(
                        Icons.chevron_right_sharp,
                        size: 15,
                        color: colors.accentCyan,
                      ),
                    ],
                  ),
                ),
              ),
              if (pageCount > 1)
                Text(
                  '0${_recentPage + 1}/0$pageCount',
                  style: AppType.mono(
                    size: 9,
                    color: colors.accentPink,
                    letterSpacing: 1.0,
                  ).copyWith(
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              decoration: BoxDecoration(
                color: colors.bgOverlay.withValues(alpha: 0.65 * opacity),
                border: Border.all(color: colors.hairline),
              ),
              child: Text(
                '[ НЕТ НЕДАВНИХ ПРОСЛУШИВАНИЙ ]',
                style: AppType.mono(
                  size: 10,
                  color: colors.textSecondary,
                  letterSpacing: 0.9,
                ),
              ),
            ),
          )
        else ...<Widget>[
          SizedBox(
            height: math.min(items.length, _recentPerPage) * 58.0 + 4.0,
            child: PageView.builder(
              controller: _recentPageController,
              itemCount: pageCount,
              onPageChanged: (int page) {
                if (_recentPage != page) {
                  setState(() => _recentPage = page);
                }
              },
              itemBuilder: (BuildContext context, int pageIndex) {
                final int start = pageIndex * _recentPerPage;
                final int end = math.min(start + _recentPerPage, items.length);
                final List<Song> pageSongs = items.sublist(start, end);

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.bgOverlay.withValues(alpha: 0.72 * opacity),
                      border: Border.all(color: colors.hairline),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: List<Widget>.generate(pageSongs.length, (int i) {
                        final Song song = pageSongs[i];
                        final bool isCurrent = widget.activeSongId == song.id;
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _buildRecentRow(song, isCurrent, colors, items),
                            if (i < pageSongs.length - 1)
                              Container(height: 1, color: colors.hairline),
                          ],
                        );
                      }),
                    ),
                  ),
                );
              },
            ),
          ),
          if (pageCount > 1) ...<Widget>[
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List<Widget>.generate(pageCount, (int index) {
                final bool active = index == _recentPage;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    _recentPageController.animateToPage(
                      index,
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                    );
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: active ? 20 : 6,
                      height: 4,
                      decoration: BoxDecoration(
                        color: active ? colors.accentCyan : colors.hairline,
                        boxShadow: active
                            ? <BoxShadow>[
                                BoxShadow(
                                  color:
                                      colors.accentCyan.withValues(alpha: 0.45),
                                  blurRadius: 6,
                                ),
                              ]
                            : const <BoxShadow>[],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildRecentRow(
    Song song,
    bool isCurrent,
    NeonColors colors,
    List<Song> queue,
  ) {
    return InkWell(
      onTap: () => widget.onPlayTrack(song, queue),
      child: SizedBox(
        height: 57,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: <Widget>[
              ArtworkThumb(
                songId: song.id,
                title: song.title,
                artist: song.artist,
                coverUrl: song.coverUrl,
                size: 40,
                active: isCurrent,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      song.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 12.5,
                        color: isCurrent
                            ? colors.accentCyan
                            : colors.textPrimary,
                        weight: isCurrent ? FontWeight.w700 : FontWeight.w400,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      song.artist,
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
              if (isCurrent && widget.isPlaying) ...<Widget>[
                Icon(
                  Icons.graphic_eq_sharp,
                  size: 14,
                  color: colors.accentCyan,
                ),
                const SizedBox(width: 6),
              ],
              Text(
                song.durationLabel,
                style: AppType.mono(
                  size: 9.5,
                  color: isCurrent ? colors.accentCyan : colors.textSecondary,
                ).copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // --- 4. SIMILAR TO ARTISTS MIXED STRIP ---

  Widget _buildSimilarSection(NeonColors colors, double opacity) {
    final SimilarArtistsBundle bundle = widget.similarBundle;
    final List<_SimilarStripItem> mixedItems = _interleaveSimilarItems(bundle);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            '// ${bundle.headerTitle}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.mono(
              size: 10.5,
              color: colors.textSecondary,
              letterSpacing: 1.3,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 156,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: mixedItems.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (BuildContext context, int index) {
              final _SimilarStripItem item = mixedItems[index];
              if (item.artist != null) {
                return _buildCircularArtistCard(
                  item.artist!,
                  colors,
                  opacity,
                );
              }
              return _buildSquareTrackCard(
                item.song!,
                bundle.tracks,
                colors,
                opacity,
              );
            },
          ),
        ),
      ],
    );
  }

  List<_SimilarStripItem> _interleaveSimilarItems(SimilarArtistsBundle bundle) {
    final List<_SimilarStripItem> items = <_SimilarStripItem>[];
    int trackIdx = 0;
    int artistIdx = 0;

    while (trackIdx < bundle.tracks.length ||
        artistIdx < bundle.artists.length) {
      for (int k = 0; k < 2 && trackIdx < bundle.tracks.length; k++) {
        items.add(_SimilarStripItem.track(bundle.tracks[trackIdx++]));
      }
      if (artistIdx < bundle.artists.length) {
        items.add(_SimilarStripItem.artist(bundle.artists[artistIdx++]));
      }
    }
    return items;
  }

  Widget _buildSquareTrackCard(
    Song song,
    List<Song> queue,
    NeonColors colors,
    double opacity,
  ) {
    final bool isCurrent = widget.activeSongId == song.id;

    return SizedBox(
      width: 112,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.onPlayTrack(song, queue),
          child: Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.78 * opacity),
              border: Border.all(
                color: isCurrent ? colors.accentCyan : colors.hairline,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Stack(
                  children: <Widget>[
                    ArtworkThumb(
                      songId: song.id,
                      title: song.title,
                      artist: song.artist,
                      coverUrl: song.coverUrl,
                      size: 98,
                      active: isCurrent,
                    ),
                    Positioned(
                      right: 4,
                      bottom: 4,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        color: colors.bgOverlay.withValues(alpha: 0.85),
                        child: Text(
                          song.durationLabel,
                          style: AppType.mono(
                            size: 8,
                            color: colors.accentCyan,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 10.5,
                    color: isCurrent ? colors.accentCyan : colors.textPrimary,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 8.5,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCircularArtistCard(
    String artist,
    NeonColors colors,
    double opacity,
  ) {
    final String monogram = _artistMonogram(artist);

    return SizedBox(
      width: 102,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => widget.onArtistTap(artist),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              SizedBox(
                width: 90,
                height: 90,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    CustomPaint(
                      size: const Size(90, 90),
                      painter: _NeonArtistRingPainter(
                        accentCyan: colors.accentCyan,
                        accentPink: colors.accentPink,
                        fill: colors.bgOverlay.withValues(alpha: opacity),
                        isContrast: colors.isContrast,
                      ),
                    ),
                    Text(
                      monogram,
                      style: AppType.pixel(
                        size: 30,
                        color: colors.textPrimary,
                        letterSpacing: 1.0,
                      ),
                    ),
                    Positioned(
                      bottom: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.bgOverlay,
                          border: Border.all(
                            color: colors.accentCyan.withValues(alpha: 0.7),
                          ),
                        ),
                        child: Text(
                          'АРТИСТ',
                          style: AppType.mono(
                            size: 7,
                            color: colors.accentCyan,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                artist,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: AppType.mono(
                  size: 10,
                  color: colors.textPrimary,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '// ФИЛЬТР',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppType.mono(
                  size: 8,
                  color: colors.accentPink.withValues(alpha: 0.85),
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _artistMonogram(String artist) {
    final List<String> words = artist
        .trim()
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty)
        .toList(growable: false);
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      final String word = words.first;
      return word.substring(0, math.min(2, word.length)).toUpperCase();
    }
    return '${words[0][0]}${words[1][0]}'.toUpperCase();
  }
}

class _SimilarStripItem {
  const _SimilarStripItem.track(this.song) : artist = null;
  const _SimilarStripItem.artist(this.artist) : song = null;

  final Song? song;
  final String? artist;
}

class _DotMatrixWavePainter extends CustomPainter {
  const _DotMatrixWavePainter({
    required this.phase,
    required this.accentCyan,
    required this.accentPink,
    required this.textPrimary,
    required this.isContrast,
  });

  final double phase;
  final Color accentCyan;
  final Color accentPink;
  final Color textPrimary;
  final bool isContrast;

  @override
  void paint(Canvas canvas, Size size) {
    const double stepX = 14;
    const double stepY = 14;
    final double tau = phase * math.pi * 2;

    final Paint dotPaint = Paint()..style = PaintingStyle.fill;
    for (double x = 8; x < size.width; x += stepX) {
      final double nx = x / math.max(size.width, 1);
      final double waveY =
          size.height * (0.48 + 0.22 * math.sin(nx * math.pi * 2.4 + tau));
      for (double y = 8; y < size.height; y += stepY) {
        final double dist = (y - waveY).abs();
        final double proximity = (1.0 - (dist / 48.0)).clamp(0.0, 1.0);
        final double alpha =
            (isContrast ? 0.09 : 0.05) + proximity * (isContrast ? 0.34 : 0.2);
        dotPaint.color = Color.lerp(accentCyan, accentPink, nx)!
            .withValues(alpha: alpha);
        final double radius = 1.0 + proximity * 1.1;
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(x, y),
            width: radius * 2,
            height: radius * 2,
          ),
          dotPaint,
        );
      }
    }

    // Subtle horizontal scanlines.
    final Paint scanPaint = Paint()
      ..color = textPrimary.withValues(alpha: isContrast ? 0.04 : 0.025)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), scanPaint);
    }

    // Moving cyber scan beam.
    final double sweepX = size.width * phase;
    final Rect beamRect = Rect.fromLTWH(sweepX - 28, 0, 56, size.height);
    final Paint beamPaint = Paint()
      ..shader = LinearGradient(
        colors: <Color>[
          accentCyan.withValues(alpha: 0),
          accentCyan.withValues(alpha: isContrast ? 0.14 : 0.07),
          accentCyan.withValues(alpha: 0),
        ],
      ).createShader(beamRect);
    canvas.drawRect(beamRect, beamPaint);
  }

  @override
  bool shouldRepaint(covariant _DotMatrixWavePainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.accentCyan != accentCyan ||
      oldDelegate.accentPink != accentPink ||
      oldDelegate.isContrast != isContrast;
}

class _MixTileBackdropPainter extends CustomPainter {
  const _MixTileBackdropPainter({
    required this.accent,
    required this.bg,
  });

  final Color accent;
  final Color bg;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint gradientPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          accent.withValues(alpha: 0.16),
          bg,
        ],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, gradientPaint);

    final Paint gridPaint = Paint()
      ..color = accent.withValues(alpha: 0.12)
      ..strokeWidth = 0.7;
    for (double x = 12; x < size.width; x += 14) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), gridPaint);
    }
    for (double y = 12; y < size.height; y += 14) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MixTileBackdropPainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.bg != bg;
}

class _NeonArtistRingPainter extends CustomPainter {
  const _NeonArtistRingPainter({
    required this.accentCyan,
    required this.accentPink,
    required this.fill,
    required this.isContrast,
  });

  final Color accentCyan;
  final Color accentPink;
  final Color fill;
  final bool isContrast;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset center = Offset(size.width / 2, size.height / 2);
    final double radius = size.width / 2 - 3;

    canvas.drawCircle(
      center,
      radius - 2,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Color.lerp(fill, accentCyan, 0.16)!,
            fill,
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius)),
    );

    if (isContrast) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = accentCyan.withValues(alpha: 0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      );
    }

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = accentCyan.withValues(alpha: 0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // Secondary segmented neon arc on inner ring.
    final Paint arcPaint = Paint()
      ..color = accentPink.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final Rect innerRect = Rect.fromCircle(center: center, radius: radius - 5);
    canvas.drawArc(innerRect, -math.pi * 0.75, math.pi * 0.55, false, arcPaint);
    canvas.drawArc(innerRect, math.pi * 0.25, math.pi * 0.55, false, arcPaint);
  }

  @override
  bool shouldRepaint(covariant _NeonArtistRingPainter oldDelegate) =>
      oldDelegate.accentCyan != accentCyan ||
      oldDelegate.accentPink != accentPink ||
      oldDelegate.fill != fill ||
      oldDelegate.isContrast != isContrast;
}

class _CyberChamferClipper extends CustomClipper<Path> {
  const _CyberChamferClipper({required this.cut});

  final double cut;

  @override
  Path getClip(Size size) {
    return Path()
      ..moveTo(0, 0)
      ..lineTo(size.width - cut, 0)
      ..lineTo(size.width, cut)
      ..lineTo(size.width, size.height)
      ..lineTo(cut, size.height)
      ..lineTo(0, size.height - cut)
      ..close();
  }

  @override
  bool shouldReclip(covariant _CyberChamferClipper oldClipper) =>
      oldClipper.cut != cut;
}

class _CyberChamferBorderPainter extends CustomPainter {
  const _CyberChamferBorderPainter({
    required this.cut,
    required this.primary,
    required this.secondary,
  });

  final double cut;
  final Color primary;
  final Color secondary;

  @override
  void paint(Canvas canvas, Size size) {
    final Path outline = Path()
      ..moveTo(0.5, 0.5)
      ..lineTo(size.width - cut, 0.5)
      ..lineTo(size.width - 0.5, cut)
      ..lineTo(size.width - 0.5, size.height - 0.5)
      ..lineTo(cut, size.height - 0.5)
      ..lineTo(0.5, size.height - cut)
      ..close();

    canvas.drawPath(
      outline,
      Paint()
        ..color = primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );

    final Paint accentTick = Paint()
      ..color = secondary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;
    canvas.drawLine(
      Offset(size.width - cut, 1),
      Offset(size.width - 1, cut),
      accentTick,
    );
  }

  @override
  bool shouldRepaint(covariant _CyberChamferBorderPainter oldDelegate) =>
      oldDelegate.cut != cut ||
      oldDelegate.primary != primary ||
      oldDelegate.secondary != secondary;
}
