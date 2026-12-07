import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:system_alert_window/system_alert_window.dart';

import '../services/overlay_service.dart';

const Color _accent = Color(0xFF00FFCC);
const Color _accentPink = Color(0xFFFFB6C1);
const Color _textSecondary = Color(0xFF9A9A9A);
const Color _background = Color(0xE6101010);

/// Root of the floating island.
///
/// This widget lives in a *separate Flutter engine*, started by
/// `system_alert_window` from the `overlayMain()` entry point in `lib/main.dart`.
/// It talks to the app isolate through [OverlayBridge] only — no player, no
/// database, no providers are reachable from here.
class OverlayApp extends StatelessWidget {
  const OverlayApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Glitch Overlay',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: false),
      home: const OverlayWidget(),
    );
  }
}

/// Compact transport UI drawn on top of other apps.
class OverlayWidget extends StatefulWidget {
  const OverlayWidget({super.key});

  @override
  State<OverlayWidget> createState() => _OverlayWidgetState();
}

class _OverlayWidgetState extends State<OverlayWidget> {
  static const Duration _tick = Duration(milliseconds: 200);

  OverlaySnapshot _snapshot = const OverlaySnapshot();
  StreamSubscription<Map<dynamic, dynamic>>? _messages;
  Timer? _clock;
  Duration _position = Duration.zero;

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
      _position = next.position > next.duration ? next.duration : next.position;
    });
  }

  /// Extrapolates the play head between app pushes so the bar does not stutter.
  void _onClock(Timer timer) {
    if (!mounted || !_snapshot.playing) return;
    final Duration next = _position + _tick;
    if (next >= _snapshot.duration) {
      if (_position != _snapshot.duration) setState(() => _position = _snapshot.duration);
      return;
    }
    setState(() => _position = next);
  }

  void _send(OverlayAction action) {
    OverlayBridge.sendToMain(action);
    if (action == OverlayAction.toggle) {
      setState(() => _snapshot = _snapshot.copyWith(playing: !_snapshot.playing));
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
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(8, 4, 8, 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: _background,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: _accent.withValues(alpha: 0.55)),
          boxShadow: <BoxShadow>[
            BoxShadow(color: _accent.withValues(alpha: 0.18), blurRadius: 12),
          ],
        ),
        child: Row(
          children: <Widget>[
            _Cover(path: _snapshot.artworkPath),
            const SizedBox(width: 10),
            Expanded(child: _TrackInfo(snapshot: _snapshot, progress: _progress)),
            const SizedBox(width: 6),
            _OverlayButton(
              icon: Icons.skip_previous_rounded,
              tooltip: 'PREV',
              onPressed: () => _send(OverlayAction.previous),
            ),
            _OverlayButton(
              icon: _snapshot.playing
                  ? Icons.pause_rounded
                  : Icons.play_arrow_rounded,
              tooltip: _snapshot.playing ? 'PAUSE' : 'PLAY',
              prominent: true,
              onPressed: () => _send(OverlayAction.toggle),
            ),
            _OverlayButton(
              icon: Icons.skip_next_rounded,
              tooltip: 'NEXT',
              onPressed: () => _send(OverlayAction.next),
            ),
            _OverlayButton(
              icon: Icons.close_rounded,
              tooltip: 'CLOSE',
              onPressed: _close,
            ),
          ],
        ),
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  const _Cover({this.path});

  final String? path;

  @override
  Widget build(BuildContext context) {
    final String? artwork = path;
    final bool exists = artwork != null && File(artwork).existsSync();

    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border.all(color: _accent.withValues(alpha: 0.4)),
        borderRadius: BorderRadius.circular(3),
      ),
      clipBehavior: Clip.antiAlias,
      child: exists
          ? Image.file(
              File(artwork),
              key: ValueKey<String>(artwork),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                  const _CoverGlyph(),
            )
          : const _CoverGlyph(),
    );
  }
}

class _CoverGlyph extends StatelessWidget {
  const _CoverGlyph();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Text(
        '音',
        style: TextStyle(color: _accent, fontSize: 20, height: 1.0),
      ),
    );
  }
}

class _TrackInfo extends StatelessWidget {
  const _TrackInfo({required this.snapshot, required this.progress});

  final OverlaySnapshot snapshot;
  final double progress;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          snapshot.title.isEmpty ? 'GL1TCH PLAYER' : snapshot.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _accent,
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          snapshot.artist.isEmpty ? '—' : snapshot.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: _textSecondary,
            fontSize: 10,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 3,
          child: Stack(
            children: <Widget>[
              Container(color: _textSecondary.withValues(alpha: 0.3)),
              FractionallySizedBox(
                widthFactor: progress,
                alignment: Alignment.centerLeft,
                child: Container(
                  decoration: BoxDecoration(
                    color: _accent,
                    boxShadow: <BoxShadow>[
                      BoxShadow(color: _accent.withValues(alpha: 0.6), blurRadius: 6),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OverlayButton extends StatelessWidget {
  const _OverlayButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.prominent = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final Color color = prominent ? _accentPink : _accent;
    return Semantics(
      label: tooltip,
      button: true,
      child: InkResponse(
        onTap: onPressed,
        radius: 20,
        child: Container(
          width: 32,
          height: 32,
          margin: const EdgeInsets.symmetric(horizontal: 1),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: color.withValues(alpha: prominent ? 0.7 : 0.35)),
            color: color.withValues(alpha: prominent ? 0.12 : 0.04),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
      ),
    );
  }
}
