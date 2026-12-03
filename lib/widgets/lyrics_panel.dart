import 'package:flutter/material.dart';
import 'package:flutter_lyric/flutter_lyric.dart';

import '../theme/app_theme.dart';

enum LyricsDisplayState { scanning, ready, notFound }

/// Semi-transparent lyric terminal powered by flutter_lyric.
class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.controller,
    required this.status,
    required this.onSeek,
  });

  final LyricController controller;
  final LyricsDisplayState status;
  final ValueChanged<Duration> onSeek;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  LyricPreset _preset(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return LyricPresets.aurora.copyWith(
      countdown: const LyricCountdown.none(),
      displayMode: LyricDisplayMode.scrollable,
      textStyle: AppType.pixel(
        size: 16,
        height: 1.15,
        letterSpacing: 0.6,
        color: colors.textSecondary,
      ),
      activeTextStyle: AppType.pixel(
        size: 23,
        height: 1.05,
        letterSpacing: 0.8,
        color: colors.accentCyan,
        shadows: <Shadow>[
          Shadow(
            color: colors.accentCyan.withValues(alpha: 0.75),
            blurRadius: 12,
          ),
          Shadow(
            color: colors.accentCyan.withValues(alpha: 0.35),
            blurRadius: 24,
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      lineSpacing: 10,
      textAlign: TextAlign.center,
      contentAlignment: LyricContentAlignment.center,
      activeAnchor: const LyricAnchor.fraction(
        0.5,
        target: LyricAnchorTarget.mainText,
      ),
      selectionAnchor: const LyricAnchor.fraction(
        0.5,
        target: LyricAnchorTarget.mainText,
      ),
      highlight: LyricHighlight.solid(colors.accentCyan),
      edgeFade: const LyricEdgeFade.pixels(top: 10, bottom: 12),
      scrollAnimation: const LyricScrollAnimation.fixed(
        duration: Duration(milliseconds: 460),
        curve: Curves.easeOutCubic,
      ),
      // Keep neighbouring rows readable; heavy distance blur made them vanish
      // against the panel.
      distanceBlur: const LyricDistanceBlur(maxSigma: 1.2, whenBrowsing: false),
      lineTransition: LyricLineTransitions.fade,
      interactive: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final ThemeData theme = Theme.of(context);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor.withValues(alpha: 0.8),
        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.16)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: theme.colorScheme.shadow.withValues(alpha: 0.45),
            blurRadius: 20,
          ),
        ],
      ),
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _LyricsTexturePainter(
                    lineColor: colors.textPrimary,
                    accentColor: colors.accentCyan,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 7, 10, 6),
              child: Column(
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 4,
                        height: 4,
                        color: widget.status == LyricsDisplayState.ready
                            ? colors.accentCyan
                            : colors.accentPink.withValues(alpha: 0.55),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'LYRIC.SYS // 同期',
                        style: AppType.mono(
                          size: 7,
                          color: colors.accentCyan.withValues(alpha: 0.72),
                          letterSpacing: 1.4,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        _statusLabel,
                        style: AppType.mono(
                          size: 7,
                          color: widget.status == LyricsDisplayState.scanning
                              ? colors.accentPink.withValues(alpha: 0.8)
                              : colors.textSecondary,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(width: 7),
                      Text(
                        'LRCLIB',
                        style: AppType.mono(
                          size: 7,
                          color: colors.accentPink.withValues(alpha: 0.38),
                          letterSpacing: 0.9,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Expanded(child: _buildBody(context)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _statusLabel {
    return switch (widget.status) {
      LyricsDisplayState.scanning => 'SEARCHING',
      LyricsDisplayState.ready => 'SYNC_ON',
      LyricsDisplayState.notFound => 'NO_DATA',
    };
  }

  Widget _buildBody(BuildContext context) {
    return switch (widget.status) {
      LyricsDisplayState.scanning => _buildScanning(context),
      LyricsDisplayState.ready => LyricView(
        controller: widget.controller,
        preset: _preset(context),
        onLineTap: (LyricLineDetails details) =>
            widget.onSeek(details.seekPosition),
      ),
      LyricsDisplayState.notFound => _buildNotFound(context),
    };
  }

  Widget _buildScanning(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const _BlinkingLabel('[ SCANNING... ]'),
          const SizedBox(height: 3),
          Text(
            'SEARCHING LRCLIB // 音楽',
            style: AppType.mono(
              size: 7,
              color: colors.accentPink.withValues(alpha: 0.42),
              letterSpacing: 1.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotFound(BuildContext context) {
    final NeonColors colors = context.neonColors;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            '[ LYRICS NOT FOUND ]',
            style: AppType.pixel(
              size: 19,
              height: 1,
              color: colors.accentPink.withValues(alpha: 0.68),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            'NO SYNC SIGNAL // ( ﾟ∀ﾟ)',
            style: AppType.mono(
              size: 7,
              color: colors.textSecondary,
              letterSpacing: 1.1,
            ),
          ),
        ],
      ),
    );
  }
}

class _BlinkingLabel extends StatefulWidget {
  const _BlinkingLabel(this.label);

  final String label;

  @override
  State<_BlinkingLabel> createState() => _BlinkingLabelState();
}

class _BlinkingLabelState extends State<_BlinkingLabel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool animationsDisabled = MediaQuery.disableAnimationsOf(context);
    if (animationsDisabled) {
      _controller.stop();
      _controller.value = 1;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Animation<double> opacity = Tween<double>(
      begin: 0.28,
      end: 1,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

    return FadeTransition(
      opacity: opacity,
      child: Text(
        widget.label,
        style: AppType.pixel(
          size: 19,
          height: 1,
          color: colors.accentCyan.withValues(alpha: 0.92),
          letterSpacing: 1.4,
          shadows: <Shadow>[
            Shadow(
              color: colors.accentCyan.withValues(alpha: 0.35),
              blurRadius: 10,
            ),
          ],
        ),
      ),
    );
  }
}

class _LyricsTexturePainter extends CustomPainter {
  const _LyricsTexturePainter({
    required this.lineColor,
    required this.accentColor,
  });

  final Color lineColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint line = Paint()
      ..color = lineColor.withValues(alpha: 0.018)
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }

    final Paint accent = Paint()
      ..color = accentColor.withValues(alpha: 0.12)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      accent,
    );

    final Paint corner = Paint()
      ..color = accentColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(
      Path()
        ..moveTo(size.width - 12, 6)
        ..lineTo(size.width - 6, 6)
        ..lineTo(size.width - 6, 12),
      corner,
    );
  }

  @override
  bool shouldRepaint(covariant _LyricsTexturePainter oldDelegate) {
    return oldDelegate.lineColor != lineColor ||
        oldDelegate.accentColor != accentColor;
  }
}
