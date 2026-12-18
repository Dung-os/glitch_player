/// Minimal, dependency-free LRC document model.
///
/// `flutter_lyric` can only do word-by-word highlighting for QRC/YRC files;
/// plain LRC (everything LRCLIB returns) carries a single timestamp per line.
/// This model exposes the timing that the karaoke renderer needs so the UI can
/// interpolate inside a line itself.
library;

/// A single timed lyric line.
class LyricsLine {
  const LyricsLine({
    required this.start,
    required this.end,
    required this.text,
  });

  /// When the line becomes active.
  final Duration start;

  /// When the next line starts (last line: estimated from its length).
  final Duration end;

  /// Line content, without timestamps.
  final String text;

  Duration get duration {
    final Duration span = end - start;
    return span > Duration.zero ? span : const Duration(milliseconds: 1200);
  }

  /// How far [position] is through this line, in `0..1`.
  double progressAt(Duration position) {
    final int span = duration.inMicroseconds;
    if (span <= 0) return 0;
    final int elapsed = (position - start).inMicroseconds;
    if (elapsed <= 0) return 0;
    if (elapsed >= span) return 1;
    return elapsed / span;
  }

  @override
  String toString() => 'LyricsLine($start -> $end: $text)';
}

/// Parsed lyrics: a flat, time ordered list of [LyricsLine]s.
class LyricsDocument {
  const LyricsDocument({required this.lines});

  static const LyricsDocument empty = LyricsDocument(lines: <LyricsLine>[]);

  final List<LyricsLine> lines;

  bool get isEmpty => lines.isEmpty;

  bool get isNotEmpty => lines.isNotEmpty;

  /// Index of the line that contains [position], or `-1` before the first one.
  int lineIndexAt(Duration position) {
    if (lines.isEmpty) return -1;
    if (position < lines.first.start) return -1;

    int low = 0;
    int high = lines.length - 1;
    int result = 0;
    while (low <= high) {
      final int mid = (low + high) >> 1;
      if (lines[mid].start <= position) {
        result = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return result;
  }

  LyricsLine? lineAt(Duration position) {
    final int index = lineIndexAt(position);
    if (index < 0) return null;
    return lines[index];
  }

  /// Formats [d] as a standard LRC timestamp `[mm:ss.xx]`.
  ///
  /// Negative durations are clamped to `[00:00.00]`.
  static String formatTimestamp(Duration d) {
    final int totalMs = d.isNegative ? 0 : d.inMilliseconds;
    final int totalCentis = (totalMs + 5) ~/ 10;
    final int minutes = totalCentis ~/ 6000;
    final int seconds = (totalCentis % 6000) ~/ 100;
    final int centis = totalCentis % 100;
    final String mm = minutes.toString().padLeft(2, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    final String xx = centis.toString().padLeft(2, '0');
    return '[$mm:$ss.$xx]';
  }

  /// Returns a new [LyricsDocument] with every line shifted by [delta].
  ///
  /// Start times are clamped to `>= Duration.zero`, and each line's `end` is
  /// guaranteed to stay strictly greater than its `start`.
  LyricsDocument shifted(Duration delta) {
    if (lines.isEmpty || delta == Duration.zero) {
      return LyricsDocument(lines: List<LyricsLine>.unmodifiable(lines));
    }

    const Duration minSpan = Duration(milliseconds: 500);
    final List<LyricsLine> shiftedLines = <LyricsLine>[];
    for (final LyricsLine line in lines) {
      final Duration rawStart = line.start + delta;
      final Duration start = rawStart < Duration.zero ? Duration.zero : rawStart;
      final Duration rawEnd = line.end + delta;
      final Duration end = rawEnd > start ? rawEnd : start + minSpan;
      shiftedLines.add(
        LyricsLine(
          start: start,
          end: end,
          text: line.text,
        ),
      );
    }

    return LyricsDocument(lines: List<LyricsLine>.unmodifiable(shiftedLines));
  }

  /// Serializes this document to standard LRC text with optional `[ti:...]`
  /// and `[ar:...]` metadata headers.
  String toLrc({String? title, String? artist}) {
    final List<String> output = <String>[];
    final String? cleanTitle = title?.trim();
    if (cleanTitle != null && cleanTitle.isNotEmpty) {
      output.add('[ti:$cleanTitle]');
    }
    final String? cleanArtist = artist?.trim();
    if (cleanArtist != null && cleanArtist.isNotEmpty) {
      output.add('[ar:$cleanArtist]');
    }

    for (final LyricsLine line in lines) {
      final String text = line.text.trim();
      if (text.isEmpty) continue;
      output.add('${formatTimestamp(line.start)}$text');
    }

    return output.join('\n');
  }

  /// Builds a time-ordered [LyricsDocument] from raw timed entries.
  ///
  /// Empty lines are ignored, entries are sorted chronologically, and line end
  /// boundaries are derived identically to [parse].
  static LyricsDocument fromTimedEntries(
    List<({Duration start, String text})> entries, {
    Duration? trackDuration,
  }) {
    final List<({Duration start, String text})> cleaned =
        <({Duration start, String text})>[];
    for (final ({Duration start, String text}) entry in entries) {
      final String text = entry.text
          .replaceAll(_wordTag, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;
      final Duration start =
          entry.start < Duration.zero ? Duration.zero : entry.start;
      cleaned.add((start: start, text: text));
    }

    if (cleaned.isEmpty) return empty;

    cleaned.sort(
      (({Duration start, String text}) a, ({Duration start, String text}) b) =>
          a.start.compareTo(b.start),
    );

    final List<LyricsLine> built = <LyricsLine>[];
    for (int i = 0; i < cleaned.length; i++) {
      final ({Duration start, String text}) current = cleaned[i];
      final Duration start = current.start;
      final Duration end;
      if (i + 1 < cleaned.length) {
        final Duration nextStart = cleaned[i + 1].start;
        end = nextStart > start
            ? nextStart
            : _estimateEnd(start, current.text, trackDuration: trackDuration);
      } else {
        end = _estimateEnd(start, current.text, trackDuration: trackDuration);
      }
      built.add(LyricsLine(start: start, end: end, text: current.text));
    }

    return LyricsDocument(lines: List<LyricsLine>.unmodifiable(built));
  }

  static final RegExp _lineTime =
      RegExp(r'^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final RegExp _metaTag = RegExp(r'^\[([a-zA-Z#]+)\s*:\s*(.*)\]$');
  static final RegExp _wordTag =
      RegExp(r'<\s*\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\s*>');
  static final RegExp _offsetTag =
      RegExp(r'^\[offset\s*:\s*([+-]?\d+)\s*\]$', caseSensitive: false);

  /// Parses standard LRC, including the common variants:
  ///
  /// * several timestamps on one line (`[00:12.00][00:41.00]same text`),
  /// * `mm:ss`, `mm:ss.S`, `mm:ss.SS`, `mm:ss.SSS` fractions,
  /// * `[offset:+/-ms]` global shift,
  /// * enhanced-LRC word tags (`<00:12.50>word`), which are stripped: plain LRC
  ///   has no word timings, so the karaoke renderer derives them itself.
  ///
  /// Returns `null` when nothing timed could be extracted, so the caller can
  /// surface its "lyrics not found" state.
  static LyricsDocument? parse(String source, {Duration? trackDuration}) {
    final List<({Duration start, String text})> entries =
        <({Duration start, String text})>[];
    int offsetMs = 0;

    for (final String rawLine in source.split(RegExp(r'\r?\n'))) {
      String rest = rawLine.trim();
      if (rest.isEmpty) continue;

      final RegExpMatch? offsetMatch = _offsetTag.firstMatch(rest);
      if (offsetMatch != null) {
        offsetMs = int.tryParse(offsetMatch.group(1) ?? '') ?? 0;
        continue;
      }

      final List<Duration> stamps = <Duration>[];
      while (true) {
        final RegExpMatch? match = _lineTime.firstMatch(rest);
        if (match == null) break;
        final int minutes = int.parse(match.group(1)!);
        final int seconds = int.parse(match.group(2)!);
        final String? fraction = match.group(3);
        stamps.add(
          Duration(
            minutes: minutes,
            seconds: seconds,
            milliseconds: _fractionToMillis(fraction),
          ),
        );
        rest = rest.substring(match.end).trimLeft();
      }

      // Metadata such as [ti:], [ar:], [length:] or untimed text.
      if (stamps.isEmpty) continue;
      if (_metaTag.hasMatch(rest)) continue;

      final String text = rest
          .replaceAll(_wordTag, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;

      for (final Duration stamp in stamps) {
        entries.add((start: stamp, text: text));
      }
    }

    if (entries.isEmpty) return null;

    entries.sort(
      (({Duration start, String text}) a, ({Duration start, String text}) b) =>
          a.start.compareTo(b.start),
    );

    final Duration shift = Duration(milliseconds: offsetMs);
    final List<LyricsLine> lines = <LyricsLine>[];
    for (int i = 0; i < entries.length; i++) {
      final ({Duration start, String text}) entry = entries[i];
      final Duration start = entry.start + shift;
      final Duration end = i + 1 < entries.length
          ? entries[i + 1].start + shift
          : _estimateEnd(start, entry.text, trackDuration: trackDuration);
      lines.add(
        LyricsLine(
          start: start < Duration.zero ? Duration.zero : start,
          end: end,
          text: entry.text,
        ),
      );
    }

    return LyricsDocument(lines: List<LyricsLine>.unmodifiable(lines));
  }

  static int _fractionToMillis(String? fraction) {
    if (fraction == null || fraction.isEmpty) return 0;
    return switch (fraction.length) {
      1 => int.parse(fraction) * 100,
      2 => int.parse(fraction) * 10,
      _ => int.parse(fraction.substring(0, 3)),
    };
  }

  static Duration _estimateEnd(
    Duration start,
    String text, {
    Duration? trackDuration,
  }) {
    // ~65 characters per second is a plausible average; the estimate is only
    // used for the last line, where no successor timestamp exists.
    final int estimateMs = (text.length * 15).clamp(1200, 8000);
    final Duration estimated = start + Duration(milliseconds: estimateMs);
    if (trackDuration != null &&
        trackDuration > start &&
        estimated > trackDuration) {
      return trackDuration;
    }
    return estimated;
  }
}
