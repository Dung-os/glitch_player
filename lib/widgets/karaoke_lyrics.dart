import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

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

/// Karaoke lyric view with multi-line wrapping and per-character highlight.
///
/// Plain LRC only carries one timestamp per line, so the sweep inside a line is
/// interpolated from the playback position: the sung part is painted in the
/// accent colour, the rest in the secondary text colour, and the playhead edge
/// gets a soft glow. Long lines wrap across multiple centered rows without
/// clipping or overlapping neighbouring lines.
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

  /// Vertical breathing room between wrapped lyric entries.
  static const double _lineGap = 14.0;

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

  final Map<int, _LineLayout> _layoutCache = <int, _LineLayout>{};
  double _cachedMaxWidth = -1;
  TextStyle? _cachedStyle;
  LyricsDocument? _cachedDocument;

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
      _layoutCache.clear();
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
    final int diff = (position - _displayPosition).inMilliseconds.abs();
    if (diff > 400) {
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
      _displayPosition += Duration(microseconds: (dt * 1000000).round());

      final int drift =
          _targetPosition.inMicroseconds - _displayPosition.inMicroseconds;
      if (drift.abs() > 400000) {
        _displayPosition = _targetPosition;
      } else if (drift.abs() > 20000) {
        _displayPosition += Duration(microseconds: drift ~/ 3);
      }
    }

    final int index = widget.document.lineIndexAt(_displayPosition);
    final double target = index < 0 ? 0 : _progressFor(index, _displayPosition);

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

  _LineLayout _layoutFor(int index, TextStyle style, double maxWidth) {
    if (_cachedDocument != widget.document ||
        _cachedStyle != style ||
        (_cachedMaxWidth - maxWidth).abs() > 0.5) {
      _layoutCache.clear();
      _cachedDocument = widget.document;
      _cachedStyle = style;
      _cachedMaxWidth = maxWidth;
    }
    return _layoutCache.putIfAbsent(
      index,
      () => _LineLayout(
        text: widget.document.lines[index].text,
        style: style,
        maxWidth: maxWidth,
      ),
    );
  }

  void _handleTap(
    TapUpDetails details,
    double centreY,
    TextStyle style,
    double maxWidth,
  ) {
    final ValueChanged<Duration>? onLineTap = widget.onLineTap;
    if (onLineTap == null || widget.document.isEmpty) return;

    final List<LyricsLine> lines = widget.document.lines;
    final List<double> centers = _computeCenters(
      lines.length,
      style,
      maxWidth,
    );
    final double scrollY = _interpolatedCenter(centers, _scroll);
    final double targetDocY = scrollY + (details.localPosition.dy - centreY);

    int bestIndex = -1;
    double bestDist = double.infinity;
    for (int i = 0; i < lines.length; i++) {
      final _LineLayout layout = _layoutFor(i, style, maxWidth);
      final double halfH = layout.height / 2 + _lineGap / 2;
      final double dist = (targetDocY - centers[i]).abs();
      if (dist <= halfH && dist < bestDist) {
        bestDist = dist;
        bestIndex = i;
      }
    }
    if (bestIndex >= 0) {
      onLineTap(lines[bestIndex].start);
    }
  }

  List<double> _computeCenters(
    int count,
    TextStyle style,
    double maxWidth,
  ) {
    final List<double> centers = List<double>.filled(count, 0);
    double cursor = 0;
    for (int i = 0; i < count; i++) {
      final double h = _layoutFor(i, style, maxWidth).height;
      centers[i] = cursor + h / 2;
      cursor += h + _lineGap;
    }
    return centers;
  }

  static double _interpolatedCenter(List<double> centers, double scroll) {
    if (centers.isEmpty) return 0;
    if (centers.length == 1) return centers.first;
    final double clamped = scroll.clamp(0.0, (centers.length - 1).toDouble());
    final int lo = clamped.floor();
    final int hi = clamped.ceil();
    final double frac = clamped - lo;
    return centers[lo] + (centers[hi] - centers[lo]) * frac;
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
        final double maxWidth =
            math.max(0, constraints.maxWidth - widget.padding.horizontal);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: widget.onLineTap == null
              ? null
              : (TapUpDetails details) => _handleTap(
                    details,
                    constraints.maxHeight / 2,
                    style,
                    maxWidth,
                  ),
          child: RepaintBoundary(
            child: ClipRect(
              child: CustomPaint(
                painter: _KaraokePainter(
                  frame: _frame,
                  document: widget.document,
                  textStyle: style,
                  visibleLines: visibleLines,
                  lineGap: _lineGap,
                  padding: widget.padding,
                  sungColor: colors.accentCyan,
                  unsungColor: colors.textSecondary,
                  layoutProvider: (int index, double width) =>
                      _layoutFor(index, style, width),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Paints the visible wrapped lyric window.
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
    required this.lineGap,
    required this.padding,
    required this.sungColor,
    required this.unsungColor,
    required this.layoutProvider,
  }) : super(repaint: frame);

  final ValueNotifier<KaraokeFrame> frame;
  final LyricsDocument document;
  final TextStyle textStyle;
  final int visibleLines;
  final double lineGap;
  final EdgeInsets padding;
  final Color sungColor;
  final Color unsungColor;
  final _LineLayout Function(int index, double maxWidth) layoutProvider;

  @override
  void paint(Canvas canvas, Size size) {
    final KaraokeFrame current = frame.value;
    final List<LyricsLine> lines = document.lines;
    if (lines.isEmpty) return;

    final double maxWidth = math.max(0, size.width - padding.horizontal);
    if (maxWidth <= 0) return;

    final double centreY = size.height / 2;
    final double half = (visibleLines - 1) / 2;

    // Precompute actual wrapped centers so multi-line lyrics never overlap.
    final List<double> centers = List<double>.filled(lines.length, 0);
    double cursor = 0;
    for (int i = 0; i < lines.length; i++) {
      final double h = layoutProvider(i, maxWidth).height;
      centers[i] = cursor + h / 2;
      cursor += h + lineGap;
    }

    final double scrollY = _KaraokeLyricsState._interpolatedCenter(
      centers,
      current.scroll,
    );

    final int first = math.max(0, (current.scroll - half - 1).floor());
    final int last =
        math.min(lines.length - 1, (current.scroll + half + 1).ceil());

    for (int index = first; index <= last; index++) {
      final _LineLayout layout = layoutProvider(index, maxWidth);
      final double y = centreY + (centers[index] - scrollY);
      final double originY = y - layout.height / 2;
      if (originY + layout.height < -4 || originY > size.height + 4) {
        continue;
      }

      // Text is laid out at full `maxWidth` with `TextAlign.center`, so
      // `padding.left` cleanly centers every wrapped visual row.
      final double originX = padding.left;
      final double distance = (index - current.scroll).abs();
      final double proximity = (1 - (distance / (half + 1.2))).clamp(0.0, 1.0);
      final bool active = index == current.lineIndex;

      final TextPainter unsung = layout.unsung(
        unsungColor.withValues(alpha: active ? 0.92 : 0.2 + proximity * 0.34),
      );
      unsung.paint(canvas, Offset(originX, originY));

      if (!active) continue;

      final _SweepGeometry? sweep = layout.sweepFor(current.progressChars);
      if (sweep == null) continue;

      final TextPainter sung = layout.sung(sungColor);
      for (final Rect clip in sweep.clips) {
        if (clip.width <= 0 || clip.height <= 0) continue;
        canvas.save();
        canvas.clipRect(clip.shift(Offset(originX, originY)));
        sung.paint(canvas, Offset(originX, originY));
        canvas.restore();
      }

      if (sweep.playhead != null) {
        final Rect head = sweep.playhead!.shift(Offset(originX, originY));
        _paintPlayhead(canvas, head.topRight, head.height);
      }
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
    canvas.drawRect(
      Rect.fromLTWH(head.dx - width, head.dy, width, height),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _KaraokePainter oldDelegate) {
    return oldDelegate.frame != frame ||
        oldDelegate.document != document ||
        oldDelegate.textStyle != textStyle ||
        oldDelegate.visibleLines != visibleLines ||
        oldDelegate.lineGap != lineGap ||
        oldDelegate.padding != padding ||
        oldDelegate.sungColor != sungColor ||
        oldDelegate.unsungColor != unsungColor;
  }
}

@immutable
class _SweepGeometry {
  const _SweepGeometry({required this.clips, this.playhead});

  final List<Rect> clips;
  final Rect? playhead;
}

/// Cached multi-line text layout of one lyric line, including visual line
/// metrics and per-character caret geometry for smooth wrapped karaoke sweeps.
class _LineLayout {
  _LineLayout({
    required this.text,
    required this.style,
    required this.maxWidth,
  }) : _base = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          textAlign: TextAlign.center,
        )..layout(minWidth: maxWidth, maxWidth: maxWidth) {
    _metrics = _base.computeLineMetrics();
  }

  final String text;
  final TextStyle style;
  final double maxWidth;

  final TextPainter _base;
  late final List<ui.LineMetrics> _metrics;
  final Map<Color, TextPainter> _styled = <Color, TextPainter>{};

  double get width => _base.width;

  double get height => _base.height;

  int get visualLineCount => _metrics.length;

  TextPainter unsung(Color color) => _paintWith(color);

  TextPainter sung(Color color) => _paintWith(color);

  TextPainter _paintWith(Color color) {
    return _styled.putIfAbsent(
      color,
      () => TextPainter(
        text: TextSpan(text: text, style: style.copyWith(color: color)),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(minWidth: maxWidth, maxWidth: maxWidth),
    );
  }

  /// Computes per-visual-row clip rectangles so wrapped lines highlight row 1
  /// completely before sweeping smoothly across row 2, row 3, etc.
  _SweepGeometry? sweepFor(double progressChars) {
    final int length = text.length;
    if (length == 0 || progressChars <= 0 || _metrics.isEmpty) return null;

    if (progressChars >= length) {
      return _SweepGeometry(
        clips: <Rect>[Rect.fromLTWH(0, -2, width, height + 4)],
      );
    }

    final int whole = progressChars.floor().clamp(0, length - 1);
    final double fraction = (progressChars - whole).clamp(0.0, 1.0);
    final double eased = Curves.easeOut.transform(fraction);

    final Offset startCaret =
        _base.getOffsetForCaret(TextPosition(offset: whole), Rect.zero);
    final Offset nextCaret = whole + 1 < length
        ? _base.getOffsetForCaret(TextPosition(offset: whole + 1), Rect.zero)
        : _endOfLineFor(startCaret);

    final int activeRow = _rowIndexForY(startCaret.dy);
    final ui.LineMetrics rowMetric = _metrics[activeRow];
    final double rowTop = rowMetric.baseline - rowMetric.ascent;
    final double rowHeight = rowMetric.height;
    final double rowRight = rowMetric.left + rowMetric.width;

    final bool sameRow = _rowIndexForY(nextCaret.dy) == activeRow;
    final double targetEndX = sameRow ? nextCaret.dx : rowRight;
    final double charSpan = (targetEndX - startCaret.dx).clamp(0.0, width);
    final double headX = (startCaret.dx + charSpan * eased).clamp(0.0, width);

    final List<Rect> clips = <Rect>[];
    for (int row = 0; row < activeRow; row++) {
      final ui.LineMetrics m = _metrics[row];
      final double top = m.baseline - m.ascent;
      clips.add(Rect.fromLTWH(0, top - 1, width, m.height + 2));
    }

    if (headX > 0) {
      clips.add(Rect.fromLTWH(0, rowTop - 1, headX, rowHeight + 2));
    }

    final Rect? playhead = headX > 2
        ? Rect.fromLTWH(0, rowTop, headX, rowHeight)
        : null;
    return _SweepGeometry(clips: clips, playhead: playhead);
  }

  Offset _endOfLineFor(Offset caret) {
    final int row = _rowIndexForY(caret.dy);
    final ui.LineMetrics m = _metrics[row];
    return Offset(m.left + m.width, caret.dy);
  }

  int _rowIndexForY(double dy) {
    for (int i = 0; i < _metrics.length; i++) {
      final ui.LineMetrics m = _metrics[i];
      final double top = m.baseline - m.ascent;
      final double bottom = top + m.height;
      if (dy < bottom - 1 || i == _metrics.length - 1) {
        return i;
      }
    }
    return 0;
  }
}
