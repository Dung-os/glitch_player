import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../models/lyrics_document.dart';
import '../theme/app_theme.dart';

/// Immutable description of one rendered karaoke frame.
///
/// The painter repaints straight from a [ValueNotifier] holding this value, so
/// per-frame playback updates never rebuild the widget tree — only the lyric
/// layer inside its [RepaintBoundary].
@immutable
class KaraokeFrame {
  const KaraokeFrame({
    this.lineIndex = -1,
    this.text = '',
    this.progress = 0,
    this.progressChars = 0,
    this.scroll = 0,
  });

  static const KaraokeFrame idle = KaraokeFrame();

  /// Index of the active line, `-1` before the first timestamp.
  final int lineIndex;
  final String text;

  /// Linear progress through the active line, `0..1`.
  final double progress;

  /// How many characters of [text] are considered sung (fractional, so the
  /// highlight sweeps continuously instead of jumping letter by letter).
  final double progressChars;

  /// Fractional line offset that is currently centred.
  final double scroll;

  KaraokeFrame copyWith({
    int? lineIndex,
    String? text,
    double? progress,
    double? progressChars,
    double? scroll,
  }) {
    return KaraokeFrame(
      lineIndex: lineIndex ?? this.lineIndex,
      text: text ?? this.text,
      progress: progress ?? this.progress,
      progressChars: progressChars ?? this.progressChars,
      scroll: scroll ?? this.scroll,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is KaraokeFrame &&
        other.lineIndex == lineIndex &&
        other.text == text &&
        _quantise(other.progress) == _quantise(progress) &&
        _quantise(other.progressChars) == _quantise(progressChars) &&
        _quantise(other.scroll) == _quantise(scroll);
  }

  static int _quantise(double value) => (value * 1000).round();

  @override
  int get hashCode => Object.hash(
        lineIndex,
        text,
        _quantise(progress),
        _quantise(progressChars),
        _quantise(scroll),
      );
}

/// Karaoke lyric view with per-character highlight.
///
/// Plain LRC only carries one timestamp per line, so the sweep inside a line is
/// interpolated from the playback position: the sung part is painted in the
/// accent colour, the rest in the secondary text colour, and the playhead edge
/// gets a soft glow. The position itself is advanced by a [Ticker] between
/// position events and eased towards the authoritative value, which removes the
/// "stuttering letters" look that a raw `positionStream` produces.
class KaraokeLyrics extends StatefulWidget {
  const KaraokeLyrics({
    super.key,
    required this.document,
    required this.positionStream,
    required this.initialPosition,
    required this.isPlaying,
    this.duration,
    this.visibleLines = 5,
    this.textStyle,
    this.onLineTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
  });

  final LyricsDocument document;

  /// Continuous playback position (media_kit / just_audio both fit).
  final Stream<Duration> positionStream;

  /// Position at mount time, used to place the highlight before the first event.
  final Duration initialPosition;

  final bool isPlaying;

  /// Track length, used to bound the last line's estimated end.
  final Duration? duration;

  /// How many lines are visible around the active one (must be odd).
  final int visibleLines;

  final TextStyle? textStyle;

  /// Called with the line's timestamp when a line is tapped.
  final ValueChanged<Duration>? onLineTap;

  final EdgeInsets padding;

  @override
  State<KaraokeLyrics> createState() => _KaraokeLyricsState();
}

class _KaraokeLyricsState extends State<KaraokeLyrics>
    with SingleTickerProviderStateMixin {
  /// Time constant of the position/highlight easing. Small enough to stay in
  /// sync, large enough to absorb jitter in the incoming position events.
  static const double _progressTimeConstant = 0.045;

  /// Time constant of the vertical scroll animation.
  static const double _scrollTimeConstant = 0.14;

  late final ValueNotifier<KaraokeFrame> _frame =
      ValueNotifier<KaraokeFrame>(KaraokeFrame.idle);
  late final Ticker _ticker = createTicker(_onTick);

  StreamSubscription<Duration>? _positionSubscription;

  Duration _targetPosition = Duration.zero;
  Duration _displayPosition = Duration.zero;
  Duration? _lastTick;

  double _progress = 0;
  double _scroll = 0;
  double _scrollTarget = 0;
  int _activeIndex = -1;
  bool _hasPosition = false;

  @override
  void initState() {
    super.initState();
    _targetPosition = widget.initialPosition;
    _displayPosition = widget.initialPosition;
    _hasPosition = widget.initialPosition > Duration.zero;
    _activeIndex = widget.document.lineIndexAt(widget.initialPosition);
    _scroll = _activeIndex < 0 ? 0 : _activeIndex.toDouble();
    _scrollTarget = _scroll;
    _progress = _progressFor(_activeIndex, _displayPosition);

    _positionSubscription = widget.positionStream.listen(_onPosition);
    _ticker.start();
    _publish(force: true);
  }

  @override
  void didUpdateWidget(covariant KaraokeLyrics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionStream != widget.positionStream) {
      _positionSubscription?.cancel();
      _positionSubscription = widget.positionStream.listen(_onPosition);
      _hasPosition = true;
    }
    if (oldWidget.document != widget.document) {
      _activeIndex = -1;
      _progress = 0;
      _scroll = 0;
      _scrollTarget = 0;
      _publish(force: true);
    }
    if (oldWidget.isPlaying != widget.isPlaying && !widget.isPlaying) {
      _lastTick = null;
    }
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _onPosition(Duration position) {
    _targetPosition = position;
    _hasPosition = true;
    final int diff =
        (position - _displayPosition).inMilliseconds.abs();
    if (diff > 400) {
      // Big jump (seek, track start): resync hard instead of easing for a
      // noticeable moment.
      _displayPosition = position;
      _progress = _progressFor(_activeIndex, position);
    }
    if (!_ticker.isActive) {
      _lastTick = null;
      _ticker.start();
    }
  }

  double _progressFor(int index, Duration position) {
    if (index < 0 || index >= widget.document.lines.length) return 0;
    return widget.document.lines[index].progressAt(position);
  }

  void _onTick(Duration elapsed) {
    if (!mounted) return;

    final Duration? previous = _lastTick;
    _lastTick = elapsed;
    if (previous == null) {
      _publish();
      return;
    }

    final double dt =
        (elapsed - previous).inMicroseconds / Duration.microsecondsPerSecond;
    if (dt <= 0) return;

    if (widget.isPlaying && _hasPosition) {
      // Between two position events the transport keeps running, so extrapolate
      // with the frame delta…
      _displayPosition += Duration(microseconds: (dt * 1000000).round());

      // …then ease towards the authoritative position instead of snapping.
      final int drift = _targetPosition.inMicroseconds -
          _displayPosition.inMicroseconds;
      if (drift.abs() > 400000) {
        _displayPosition = _targetPosition;
      } else if (drift.abs() > 20000) {
        _displayPosition += Duration(microseconds: drift ~/ 3);
      }
    }

    final int index = widget.document.lineIndexAt(_displayPosition);
    final double target = index < 0 ? 0 : _progressFor(index, _displayPosition);

    // Exponential easing == frame interpolation with an ease-out feel.
    final double alpha = 1 - math.exp(-dt / _progressTimeConstant);
    _progress += (target - _progress) * (target > _progress ? alpha : 0.85);

    if (index != _activeIndex) {
      _activeIndex = index;
      _scrollTarget = index < 0 ? 0 : index.toDouble();
      if (index < 0) _progress = 0;
    }

    final double scrollAlpha = 1 - math.exp(-dt / _scrollTimeConstant);
    _scroll += (_scrollTarget - _scroll) * scrollAlpha;
    if ((_scrollTarget - _scroll).abs() < 0.0015) {
      _scroll = _scrollTarget;
    }
    if (widget.document.lines.length > 1) {
      final double maxScroll = (widget.document.lines.length - 1).toDouble();
      _scroll = _scroll.clamp(0, maxScroll);
    }

    _publish();

    final bool settled =
        !widget.isPlaying && (_scrollTarget - _scroll).abs() < 0.0015;
    if (settled && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _publish({bool force = false}) {
    final List<LyricsLine> lines = widget.document.lines;
    final String text = _activeIndex >= 0 && _activeIndex < lines.length
        ? lines[_activeIndex].text
        : '';
    final KaraokeFrame next = KaraokeFrame(
      lineIndex: _activeIndex,
      text: text,
      progress: _progress.clamp(0.0, 1.0),
      progressChars: (_progress.clamp(0.0, 1.0)) * text.length,
      scroll: _scroll,
    );
    if (force || next != _frame.value) {
      _frame.value = next;
    }
  }

  void _handleTap(TapUpDetails details, double centreY, double lineHeight) {
    final ValueChanged<Duration>? onLineTap = widget.onLineTap;
    if (onLineTap == null || widget.document.isEmpty) return;

    final double offset = (details.localPosition.dy - centreY) / lineHeight;
    final double position = _scroll + offset;
    final int index = position.floor().clamp(0, widget.document.lines.length - 1);
    final double distance = (position - index).abs();
    if (distance > 0.5) return;
    onLineTap(widget.document.lines[index].start);
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final TextStyle style = widget.textStyle ?? AppType.pixel(size: 19);
    final int visibleLines = widget.visibleLines.isOdd
        ? widget.visibleLines
        : widget.visibleLines + 1;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double lineHeight = _lineHeight(style, constraints.maxWidth);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: widget.onLineTap == null
              ? null
              : (TapUpDetails details) =>
                  _handleTap(details, constraints.maxHeight / 2, lineHeight),
          child: RepaintBoundary(
            child: ClipRect(
              child: CustomPaint(
                painter: _KaraokePainter(
                  frame: _frame,
                  document: widget.document,
                  textStyle: style,
                  visibleLines: visibleLines,
                  lineHeight: lineHeight,
                  padding: widget.padding,
                  sungColor: colors.accentCyan,
                  unsungColor: colors.textSecondary,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }

  double _lineHeight(TextStyle style, double maxWidth) {
    final TextPainter painter = TextPainter(
      text: TextSpan(text: 'Ag', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: maxWidth);
    return painter.height * 1.9;
  }
}

/// Paints the visible lyric window.
///
/// Repaints happen through `super(repaint: frame)` — a value change notifies the
/// painter directly, so no widget rebuild and no full-screen repaint is needed
/// ([RepaintBoundary] keeps the damage inside the lyric box).
class _KaraokePainter extends CustomPainter {
  _KaraokePainter({
    required this.frame,
    required this.document,
    required this.textStyle,
    required this.visibleLines,
    required this.lineHeight,
    required this.padding,
    required this.sungColor,
    required this.unsungColor,
  }) : super(repaint: frame);

  final ValueNotifier<KaraokeFrame> frame;
  final LyricsDocument document;
  final TextStyle textStyle;
  final int visibleLines;
  final double lineHeight;
  final EdgeInsets padding;
  final Color sungColor;
  final Color unsungColor;

  final Map<int, _LineLayout> _cache = <int, _LineLayout>{};

  @override
  void paint(Canvas canvas, Size size) {
    final KaraokeFrame current = frame.value;
    final List<LyricsLine> lines = document.lines;
    if (lines.isEmpty) return;

    final double centreY = size.height / 2;
    final double half = (visibleLines - 1) / 2;
    final int first = math.max(0, (current.scroll - half).floor());
    final int last = math.min(lines.length - 1, (current.scroll + half).ceil());
    final double maxWidth = math.max(0, size.width - padding.horizontal);

    for (int index = first; index <= last; index++) {
      final double distance = (index - current.scroll).abs();
      if (distance > half + 1) continue;

      final _LineLayout layout = _layoutFor(index, maxWidth);
      final double y = centreY + (index - current.scroll) * lineHeight;
      final double originX = padding.left + (maxWidth - layout.width) / 2;
      final double originY = y - layout.height / 2;

      // Fade lines away from the centre so the active one stays dominant.
      final double proximity = (1 - (distance / (half + 1))).clamp(0.0, 1.0);
      final bool active = index == current.lineIndex;

      final TextPainter unsung = layout.unsung(
        unsungColor.withValues(alpha: active ? 0.92 : 0.18 + proximity * 0.3),
      );
      unsung.paint(canvas, Offset(originX, originY));

      if (!active) continue;

      final double highlight = layout.xForProgress(current.progressChars);
      if (highlight <= 0) continue;

      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(
          originX,
          originY - 2,
          highlight,
          layout.height + 4,
        ),
      );
      layout.sung(sungColor).paint(canvas, Offset(originX, originY));
      canvas.restore();

      _paintPlayhead(
        canvas,
        Offset(originX + highlight, originY),
        layout.height,
      );
    }
  }

  /// Soft leading edge of the highlight: it hides the character-snapping of the
  /// clip rect and gives the sweep its "glow" look.
  void _paintPlayhead(Canvas canvas, Offset head, double height) {
    const double width = 14;
    final Paint paint = Paint()
      ..shader = LinearGradient(
        colors: <Color>[
          sungColor.withValues(alpha: 0.55),
          sungColor.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromLTWH(head.dx - width, head.dy, width, height));
    canvas.drawRect(Rect.fromLTWH(head.dx - width, head.dy, width, height), paint);
  }

  _LineLayout _layoutFor(int index, double maxWidth) {
    final _LineLayout? cached = _cache[index];
    if (cached != null && cached.maxWidth == maxWidth) return cached;
    final _LineLayout layout = _LineLayout(
      text: document.lines[index].text,
      style: textStyle,
      maxWidth: maxWidth,
    );
    _cache[index] = layout;
    return layout;
  }

  @override
  bool shouldRepaint(covariant _KaraokePainter oldDelegate) {
    return oldDelegate.frame != frame ||
        oldDelegate.document != document ||
        oldDelegate.textStyle != textStyle ||
        oldDelegate.visibleLines != visibleLines ||
        oldDelegate.lineHeight != lineHeight ||
        oldDelegate.padding != padding ||
        oldDelegate.sungColor != sungColor ||
        oldDelegate.unsungColor != unsungColor;
  }
}

/// Cached text layout of one lyric line, including per-character boxes for the
/// continuous highlight position.
class _LineLayout {
  _LineLayout({
    required this.text,
    required this.style,
    required this.maxWidth,
  }) : _base = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.left,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: maxWidth);

  final String text;
  final TextStyle style;
  final double maxWidth;

  final TextPainter _base;
  final Map<Color, TextPainter> _styled = <Color, TextPainter>{};

  double get width => _base.width;

  double get height => _base.height;

  TextPainter unsung(Color color) => _paintWith(color);

  TextPainter sung(Color color) => _paintWith(color);

  TextPainter _paintWith(Color color) {
    return _styled.putIfAbsent(
      color,
      () => TextPainter(
        text: TextSpan(text: text, style: style.copyWith(color: color)),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.left,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: maxWidth),
    );
  }

  /// X offset of the highlight, given a fractional number of sung characters.
  ///
  /// Caret offsets are proportional-font aware, and the fractional part sweeps
  /// inside the current character, so the edge moves continuously instead of
  /// stepping letter by letter.
  double xForProgress(double progressChars) {
    final int length = text.length;
    if (length == 0) return 0;
    if (progressChars <= 0) return 0;
    if (progressChars >= length) return width;

    final int whole = progressChars.floor();
    final double fraction = progressChars - whole;
    // Ease the sub-character sweep: the edge leaves the previous glyph quickly
    // and settles inside the next one, which hides position-event jitter
    // without desyncing the line-level timing (0 -> 0 and 1 -> 1).
    final double eased = Curves.easeOut.transform(fraction);
    final double start = _offsetOf(whole);
    final double end = _offsetOf(whole + 1);
    // Guard against degenerate boxes (ligatures, zero-width joiners).
    final double charWidth = (end - start).abs().clamp(0.0, width);
    return (start + charWidth * eased).clamp(0.0, width);
  }

  double _offsetOf(int character) {
    final int length = text.length;
    final int clamped = character.clamp(0, length);
    if (clamped == length) return width;
    return _base
        .getOffsetForCaret(TextPosition(offset: clamped), Rect.zero)
        .dx;
  }
}
