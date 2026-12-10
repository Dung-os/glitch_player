import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:system_alert_window/system_alert_window.dart';

import '../services/overlay_service.dart';
import '../utils/formatters.dart';

/// Root of the floating Dynamic Island.
///
/// This widget lives in a *separate Flutter engine*, started by
/// `system_alert_window` from the `overlayMain()` entry point in `lib/main.dart`.
/// It talks to the app isolate through [OverlayBridge] only — no player, no
/// database, no providers are reachable from here.
class OverlayApp extends StatelessWidget {
  const OverlayApp({
    super.key,
    this.initialSnapshot = const OverlaySnapshot(),
  });

  final OverlaySnapshot initialSnapshot;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Glitch Overlay',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: false),
      builder: (BuildContext context, Widget? child) {
        return MediaQuery.withNoTextScaling(
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: OverlayWidget(initialSnapshot: initialSnapshot),
    );
  }
}

/// Top Dynamic Island UI drawn over other apps: compact pill ↔ expanded card.
class OverlayWidget extends StatefulWidget {
  const OverlayWidget({
    super.key,
    this.initialSnapshot = const OverlaySnapshot(),
  });

  final OverlaySnapshot initialSnapshot;

  @override
  State<OverlayWidget> createState() => _OverlayWidgetState();
}

class _OverlayWidgetState extends State<OverlayWidget> {
  static const Duration _tick = Duration(milliseconds: 200);

  late OverlaySnapshot _snapshot = widget.initialSnapshot;
  StreamSubscription<Map<dynamic, dynamic>>? _messages;
  Timer? _clock;
  late Duration _position = widget.initialSnapshot.position;

  @override
  void initState() {
    super.initState();
    _messages = OverlayBridge.incoming().listen(_onMessage);
    _clock = Timer.periodic(_tick, _onClock);
  }

  @override
  void dispose() {
    _messages?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _onMessage(Map<dynamic, dynamic> event) {
    if (event['type'] != OverlayBridge.snapshotType) return;
    final OverlaySnapshot next = OverlaySnapshot.fromMap(event);
    if (!mounted) return;
    setState(() {
      _snapshot = next;
      _position = next.duration > Duration.zero && next.position > next.duration
          ? next.duration
          : next.position;
    });
  }

  /// Extrapolates the play head between app pushes so the bar does not stutter.
  void _onClock(Timer timer) {
    if (!mounted || !_snapshot.playing) return;
    final Duration next = _position + _tick;
    if (_snapshot.duration > Duration.zero && next >= _snapshot.duration) {
      if (_position != _snapshot.duration) {
        setState(() => _position = _snapshot.duration);
      }
      return;
    }
    setState(() => _position = next);
  }

  void _send(OverlayAction action) {
    OverlayBridge.sendToMain(action);
    if (action == OverlayAction.toggle) {
      setState(
        () => _snapshot = _snapshot.copyWith(playing: !_snapshot.playing),
      );
    } else if (action == OverlayAction.favorite) {
      setState(
        () => _snapshot = _snapshot.copyWith(isFavorite: !_snapshot.isFavorite),
      );
    }
  }

  Future<void> _close() async {
    OverlayBridge.sendToMain(OverlayAction.close);
    try {
      await SystemAlertWindow.closeSystemWindow(
        prefMode: SystemWindowPrefMode.OVERLAY,
      );
    } catch (_) {
      // Engine may already be detached; nothing else to do.
    }
  }

  double get _progress {
    final int total = _snapshot.duration.inMilliseconds;
    if (total <= 0) return 0;
    return (_position.inMilliseconds / total).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: _snapshot.expanded ? _buildExpandedCard() : _buildCompactPill(),
    );
  }

  Widget _buildCompactPill() {
    final Color accentCyan = Color(_snapshot.accentCyan);
    final Color accentPink = Color(_snapshot.accentPink);
    final Color bgOverlay = Color(_snapshot.bgOverlay);
    final Color textPrimary = Color(_snapshot.textPrimary);
    final bool isContrast = _snapshot.isContrast;
    final String title =
        _snapshot.title.isEmpty ? 'GL1TCH PLAYER' : _snapshot.title;

    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: OverlayService.compactWidthDp.toDouble(),
        height: OverlayService.compactHeightDp.toDouble(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _send(OverlayAction.expand),
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: bgOverlay.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: accentCyan.withValues(alpha: isContrast ? 0.85 : 0.55),
                width: isContrast ? 1.2 : 1.0,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: accentCyan.withValues(alpha: isContrast ? 0.30 : 0.16),
                  blurRadius: isContrast ? 12 : 8,
                ),
              ],
            ),
            child: Row(
              children: <Widget>[
                _Cover(
                  path: _snapshot.artworkPath,
                  size: 26,
                  radius: 13,
                  accent: accentCyan,
                  isBlackwall: _snapshot.isBlackwall,
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textPrimary,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _MiniEqualizer(
                  playing: _snapshot.playing,
                  primaryColor: accentCyan,
                  secondaryColor: accentPink,
                ),
                const SizedBox(width: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildExpandedCard() {
    final Color accentCyan = Color(_snapshot.accentCyan);
    final Color accentPink = Color(_snapshot.accentPink);
    final Color bgOverlay = Color(_snapshot.bgOverlay);
    final Color textPrimary = Color(_snapshot.textPrimary);
    final Color textSecondary = Color(_snapshot.textSecondary);
    final bool isContrast = _snapshot.isContrast;
    final String title =
        _snapshot.title.isEmpty ? 'GL1TCH PLAYER' : _snapshot.title;
    final String artist = _snapshot.artist.isEmpty ? '—' : _snapshot.artist;

    return Align(
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: OverlayService.expandedWidthDp.toDouble(),
        height: OverlayService.expandedHeightDp.toDouble(),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => _send(OverlayAction.openPlayer),
          child: Container(
          margin: const EdgeInsets.fromLTRB(4, 2, 4, 4),
          decoration: BoxDecoration(
            color: bgOverlay.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: accentCyan.withValues(alpha: isContrast ? 0.85 : 0.50),
              width: isContrast ? 1.25 : 1.0,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: accentCyan.withValues(alpha: isContrast ? 0.30 : 0.16),
                blurRadius: isContrast ? 16 : 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(19),
            child: Stack(
              children: <Widget>[
                // Bottom ambient neon glow inspired by Dynamic Island cards.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            Colors.transparent,
                            accentCyan.withValues(
                              alpha: isContrast ? 0.10 : 0.05,
                            ),
                            accentPink.withValues(
                              alpha: isContrast ? 0.24 : 0.13,
                            ),
                          ],
                          stops: const <double>[0.35, 0.72, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
                  child: Column(
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _Cover(
                            path: _snapshot.artworkPath,
                            size: 44,
                            radius: 10,
                            accent: accentCyan,
                            isBlackwall: _snapshot.isBlackwall,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: textSecondary,
                                    fontSize: 10.5,
                                    letterSpacing: 0.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          _HeaderActionButton(
                            icon: Icons.keyboard_arrow_up_rounded,
                            tooltip: 'COLLAPSE',
                            color: textSecondary,
                            borderColor: accentCyan.withValues(alpha: 0.28),
                            onPressed: () => _send(OverlayAction.collapse),
                          ),
                          const SizedBox(width: 4),
                          _HeaderActionButton(
                            icon: Icons.close_rounded,
                            tooltip: 'CLOSE',
                            color: textSecondary,
                            borderColor: accentPink.withValues(alpha: 0.28),
                            onPressed: _close,
                          ),
                        ],
                      ),
                      const Spacer(),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: <Widget>[
                          _TransportButton(
                            icon: Icons.skip_previous_rounded,
                            tooltip: 'PREV',
                            color: textPrimary,
                            accent: accentCyan,
                            isContrast: isContrast,
                            onPressed: () => _send(OverlayAction.previous),
                          ),
                          _TransportButton(
                            icon: _snapshot.playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            tooltip: _snapshot.playing ? 'PAUSE' : 'PLAY',
                            color: accentCyan,
                            accent: accentCyan,
                            prominent: true,
                            isContrast: isContrast,
                            onPressed: () => _send(OverlayAction.toggle),
                          ),
                          _TransportButton(
                            icon: Icons.skip_next_rounded,
                            tooltip: 'NEXT',
                            color: textPrimary,
                            accent: accentCyan,
                            isContrast: isContrast,
                            onPressed: () => _send(OverlayAction.next),
                          ),
                          _TransportButton(
                            icon: _snapshot.isFavorite
                                ? Icons.favorite_rounded
                                : Icons.favorite_border_rounded,
                            tooltip: 'FAVORITE',
                            color: _snapshot.isFavorite
                                ? accentPink
                                : textSecondary,
                            accent: accentPink,
                            isContrast: isContrast,
                            onPressed: () => _send(OverlayAction.favorite),
                          ),
                        ],
                      ),
                      const Spacer(),
                      _ProgressRow(
                        position: _position,
                        duration: _snapshot.duration,
                        progress: _progress,
                        accentCyan: accentCyan,
                        accentPink: accentPink,
                        textSecondary: textSecondary,
                        isContrast: isContrast,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({
    this.path,
    required this.size,
    required this.radius,
    required this.accent,
    required this.isBlackwall,
  });

  final String? path;
  final double size;
  final double radius;
  final Color accent;
  final bool isBlackwall;

  @override
  Widget build(BuildContext context) {
    final String? artwork = path;
    final bool exists = artwork != null && File(artwork).existsSync();

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.72),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
        borderRadius: BorderRadius.circular(radius),
      ),
      clipBehavior: Clip.antiAlias,
      child: exists
          ? Image.file(
              File(artwork),
              key: ValueKey<String>(artwork),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder:
                  (BuildContext context, Object error, StackTrace? stack) =>
                      _CoverGlyph(
                        accent: accent,
                        fontSize: size * 0.46,
                        isBlackwall: isBlackwall,
                      ),
            )
          : _CoverGlyph(
              accent: accent,
              fontSize: size * 0.46,
              isBlackwall: isBlackwall,
            ),
    );
  }
}

class _CoverGlyph extends StatelessWidget {
  const _CoverGlyph({
    required this.accent,
    required this.fontSize,
    required this.isBlackwall,
  });

  final Color accent;
  final double fontSize;
  final bool isBlackwall;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        isBlackwall ? '壁' : '音',
        style: TextStyle(color: accent, fontSize: fontSize, height: 1.0),
      ),
    );
  }
}

/// 4-bar equalizer visualizer shown on the right edge of the compact pill.
class _MiniEqualizer extends StatefulWidget {
  const _MiniEqualizer({
    required this.playing,
    required this.primaryColor,
    required this.secondaryColor,
  });

  final bool playing;
  final Color primaryColor;
  final Color secondaryColor;

  @override
  State<_MiniEqualizer> createState() => _MiniEqualizerState();
}

class _MiniEqualizerState extends State<_MiniEqualizer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  static const List<double> _phases = <double>[0.0, 1.4, 2.7, 4.1];
  static const List<double> _speeds = <double>[1.0, 1.35, 0.85, 1.2];

  @override
  void initState() {
    super.initState();
    if (widget.playing) {
      _controller.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant _MiniEqualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.playing && !_controller.isAnimating) {
      _controller.repeat();
    } else if (!widget.playing && _controller.isAnimating) {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (BuildContext context, Widget? child) {
        final double t = _controller.value * 2 * math.pi;
        return SizedBox(
          width: 18,
          height: 16,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List<Widget>.generate(4, (int i) {
              final double height = widget.playing
                  ? 4.0 +
                        11.0 *
                            (0.5 +
                                0.5 *
                                    math.sin(t * _speeds[i] + _phases[i]))
                  : 3.5;
              final Color barColor =
                  i.isEven ? widget.primaryColor : widget.secondaryColor;
              return Container(
                width: 3,
                height: height,
                decoration: BoxDecoration(
                  color: barColor.withValues(alpha: widget.playing ? 0.92 : 0.45),
                  borderRadius: BorderRadius.circular(1.5),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

class _HeaderActionButton extends StatelessWidget {
  const _HeaderActionButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.borderColor,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final Color borderColor;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tooltip,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color.withValues(alpha: 0.08),
            border: Border.all(color: borderColor),
          ),
          child: Icon(icon, size: 17, color: color),
        ),
      ),
    );
  }
}

class _TransportButton extends StatelessWidget {
  const _TransportButton({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.accent,
    required this.isContrast,
    required this.onPressed,
    this.prominent = false,
  });

  final IconData icon;
  final String tooltip;
  final Color color;
  final Color accent;
  final bool isContrast;
  final VoidCallback onPressed;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final double size = prominent ? 44 : 38;
    return Semantics(
      label: tooltip,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: prominent
                ? accent.withValues(alpha: isContrast ? 0.28 : 0.18)
                : accent.withValues(alpha: 0.06),
            border: Border.all(
              color: prominent
                  ? accent.withValues(alpha: isContrast ? 0.90 : 0.70)
                  : accent.withValues(alpha: 0.22),
              width: prominent ? 1.25 : 1.0,
            ),
            boxShadow: prominent
                ? <BoxShadow>[
                    BoxShadow(
                      color: accent.withValues(
                        alpha: isContrast ? 0.35 : 0.20,
                      ),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: Icon(icon, size: prominent ? 24 : 20, color: color),
        ),
      ),
    );
  }
}

class _ProgressRow extends StatelessWidget {
  const _ProgressRow({
    required this.position,
    required this.duration,
    required this.progress,
    required this.accentCyan,
    required this.accentPink,
    required this.textSecondary,
    required this.isContrast,
  });

  final Duration position;
  final Duration duration;
  final double progress;
  final Color accentCyan;
  final Color accentPink;
  final Color textSecondary;
  final bool isContrast;

  @override
  Widget build(BuildContext context) {
    final TextStyle timeStyle = TextStyle(
      color: textSecondary,
      fontSize: 9.5,
      fontWeight: FontWeight.w500,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    return SizedBox(
      height: 16,
      child: Row(
        children: <Widget>[
          Text(formatDuration(position), style: timeStyle),
          const SizedBox(width: 8),
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double width = constraints.maxWidth;
                final double fillWidth = (width * progress).clamp(0.0, width);
                const double dotSize = 7.0;
                final double dotLeft =
                    (fillWidth - dotSize / 2).clamp(0.0, math.max(0.0, width - dotSize));

                return SizedBox(
                  height: 12,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: <Widget>[
                      Container(
                        height: 3,
                        decoration: BoxDecoration(
                          color: textSecondary.withValues(alpha: 0.26),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Container(
                        width: fillWidth,
                        height: 3,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(2),
                          gradient: LinearGradient(
                            colors: <Color>[accentCyan, accentPink],
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: accentCyan.withValues(
                                alpha: isContrast ? 0.70 : 0.45,
                              ),
                              blurRadius: 6,
                            ),
                          ],
                        ),
                      ),
                      Positioned(
                        left: dotLeft,
                        child: Container(
                          width: dotSize,
                          height: dotSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accentCyan,
                            boxShadow: <BoxShadow>[
                              BoxShadow(
                                color: accentCyan.withValues(
                                  alpha: isContrast ? 0.90 : 0.65,
                                ),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 8),
          Text(formatDuration(duration), style: timeStyle),
        ],
      ),
    );
  }
}
