import 'dart:async';

import 'package:flutter/material.dart';

import '../models/lyrics_document.dart';
import '../models/song_model.dart';
import '../services/audio_player_handler.dart';
import '../services/local_lrc_service.dart';
import '../services/lyrics_service.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/terminal_button.dart';

enum _LrcEditorMode { text, tap }

class _EditableLyricLine {
  _EditableLyricLine({required this.text, this.timestamp});

  final String text;
  Duration? timestamp;
}

/// Visual Cyberdeck LRC Karaoke Editor with raw text editing and live
/// tap-to-sync timestamping.
class LrcEditorScreen extends StatefulWidget {
  const LrcEditorScreen({
    super.key,
    required this.song,
    required this.player,
    this.initialDocument,
  });

  final Song song;
  final AudioPlayerHandler player;
  final LyricsDocument? initialDocument;

  @override
  State<LrcEditorScreen> createState() => _LrcEditorScreenState();
}

class _LrcEditorScreenState extends State<LrcEditorScreen> {
  static final RegExp _leadingTimestamp =
      RegExp(r'^\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final RegExp _anyTimestamp =
      RegExp(r'\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]');
  static final RegExp _wordTag =
      RegExp(r'<\s*\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\s*>');
  static final RegExp _metaLine = RegExp(r'^\[[a-zA-Z#]+\s*:.*\]$');

  final TextEditingController _textController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();

  _LrcEditorMode _mode = _LrcEditorMode.tap;
  List<_EditableLyricLine> _lines = <_EditableLyricLine>[];
  int _activeIndex = 0;
  bool _isFetching = false;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    final LyricsDocument? initial = widget.initialDocument;
    if (initial != null && initial.isNotEmpty) {
      _lines = initial.lines
          .map(
            (LyricsLine l) =>
                _EditableLyricLine(text: l.text, timestamp: l.start),
          )
          .toList();
      _textController.text = _serializeLinesToText(_lines);
      _mode = _LrcEditorMode.tap;
    } else {
      _mode = _LrcEditorMode.text;
      unawaited(_tryLoadExistingLocalLrc());
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  Future<void> _tryLoadExistingLocalLrc() async {
    final String? raw = await LocalLrcService.loadLrc(
      artist: widget.song.artist,
      title: widget.song.title,
      audioFilePath: widget.song.path,
    );
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    if (_textController.text.trim().isNotEmpty) return;

    final LyricsDocument? parsed = LyricsDocument.parse(
      raw,
      trackDuration: widget.song.duration,
    );
    if (parsed != null && parsed.isNotEmpty) {
      setState(() {
        _lines = parsed.lines
            .map(
              (LyricsLine l) =>
                  _EditableLyricLine(text: l.text, timestamp: l.start),
            )
            .toList();
        _textController.text = _serializeLinesToText(_lines);
        _activeIndex = 0;
      });
    } else {
      setState(() {
        _textController.text = raw;
      });
    }
  }

  void _switchMode(_LrcEditorMode next) {
    if (_mode == next) return;
    if (next == _LrcEditorMode.tap) {
      _syncLinesFromRawText();
      setState(() {
        _mode = next;
        _activeIndex = _lines.isEmpty
            ? 0
            : _activeIndex.clamp(0, _lines.length - 1);
      });
    } else {
      _textController.text = _serializeLinesToText(_lines);
      setState(() => _mode = next);
    }
  }

  /// Parses raw text into [_lines], preserving previously stamped timestamps
  /// for lines whose cleaned text has not changed.
  void _syncLinesFromRawText() {
    final Map<String, List<Duration>> preservedByText = <String, List<Duration>>{};
    for (final _EditableLyricLine prev in _lines) {
      final Duration? ts = prev.timestamp;
      if (ts != null) {
        final String key = _normalizeLineKey(prev.text);
        preservedByText.putIfAbsent(key, () => <Duration>[]).add(ts);
      }
    }

    final List<_EditableLyricLine> parsed = <_EditableLyricLine>[];
    for (final String rawLine in _textController.text.split(RegExp(r'\r?\n'))) {
      String rest = rawLine.trim();
      if (rest.isEmpty) continue;
      if (_metaLine.hasMatch(rest)) continue;

      Duration? explicitStamp;
      while (true) {
        final RegExpMatch? match = _leadingTimestamp.firstMatch(rest);
        if (match == null) break;
        explicitStamp ??= Duration(
          minutes: int.parse(match.group(1)!),
          seconds: int.parse(match.group(2)!),
          milliseconds: _fractionToMillis(match.group(3)),
        );
        rest = rest.substring(match.end).trimLeft();
      }

      final String cleaned = rest
          .replaceAll(_wordTag, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (cleaned.isEmpty) continue;

      Duration? resolved = explicitStamp;
      if (resolved == null) {
        final List<Duration>? queue = preservedByText[_normalizeLineKey(cleaned)];
        if (queue != null && queue.isNotEmpty) {
          resolved = queue.removeAt(0);
        }
      }

      parsed.add(_EditableLyricLine(text: cleaned, timestamp: resolved));
    }

    _lines = parsed;
  }

  String _serializeLinesToText(List<_EditableLyricLine> lines) {
    return lines
        .map((_EditableLyricLine line) {
          final Duration? ts = line.timestamp;
          if (ts == null) return line.text;
          return '${LyricsDocument.formatTimestamp(ts)}${line.text}';
        })
        .join('\n');
  }

  void _stripTimestamps() {
    final List<String> stripped = <String>[];
    for (final String rawLine in _textController.text.split(RegExp(r'\r?\n'))) {
      final String trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      if (_metaLine.hasMatch(trimmed)) continue;
      final String clean = trimmed
          .replaceAll(_anyTimestamp, '')
          .replaceAll(_wordTag, '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (clean.isNotEmpty) {
        stripped.add(clean);
      }
    }

    setState(() {
      _textController.text = stripped.join('\n');
      _lines = stripped
          .map((String text) => _EditableLyricLine(text: text))
          .toList();
      _activeIndex = 0;
    });
    _showMessage('МЕТКИ ВРЕМЕНИ УДАЛЕНЫ');
  }

  Future<void> _fetchFromNetwork() async {
    if (_isFetching) return;
    setState(() => _isFetching = true);
    try {
      final String? fetched = await LyricsService.fetchSyncedLyrics(
        trackName: widget.song.title,
        artistName: widget.song.artist,
      );
      if (!mounted) return;
      if (fetched == null || fetched.trim().isEmpty) {
        _showMessage('ТЕКСТ В СЕТИ НЕ НАЙДЕН', isError: true);
        return;
      }

      final LyricsDocument? doc = LyricsDocument.parse(
        fetched,
        trackDuration: widget.song.duration,
      );
      setState(() {
        if (doc != null && doc.isNotEmpty) {
          _lines = doc.lines
              .map(
                (LyricsLine l) =>
                    _EditableLyricLine(text: l.text, timestamp: l.start),
              )
              .toList();
          _textController.text = _serializeLinesToText(_lines);
        } else {
          _textController.text = fetched.trim();
          _syncLinesFromRawText();
        }
        _activeIndex = 0;
      });
      _showMessage('ТЕКСТ ЗАГРУЖЕН ИЗ LRCLIB');
    } finally {
      if (mounted) setState(() => _isFetching = false);
    }
  }

  void _shiftAllStamped(Duration delta) {
    final List<int> stampedIndices = <int>[];
    final List<({Duration start, String text})> entries =
        <({Duration start, String text})>[];
    for (int i = 0; i < _lines.length; i++) {
      final Duration? ts = _lines[i].timestamp;
      if (ts != null) {
        stampedIndices.add(i);
        entries.add((start: ts, text: _lines[i].text));
      }
    }
    if (entries.isEmpty) {
      _showMessage('НЕТ РАЗМЕЧЕННЫХ СТРОК ДЛЯ СДВИГА', isError: true);
      return;
    }

    // Apply shift cleanly via LyricsDocument.shifted(delta) to preserve bounds.
    final List<LyricsLine> rawLines = <LyricsLine>[
      for (int i = 0; i < entries.length; i++)
        LyricsLine(
          start: entries[i].start,
          end: entries[i].start + const Duration(seconds: 2),
          text: entries[i].text,
        ),
    ];
    final LyricsDocument shifted = LyricsDocument(lines: rawLines).shifted(delta);

    setState(() {
      for (int i = 0; i < stampedIndices.length; i++) {
        _lines[stampedIndices[i]].timestamp = shifted.lines[i].start;
      }
      _textController.text = _serializeLinesToText(_lines);
    });
  }

  void _nudgeLine(int index, Duration delta) {
    if (index < 0 || index >= _lines.length) return;
    final Duration current = _lines[index].timestamp ?? widget.player.position;
    final Duration next = current + delta;
    setState(() {
      _lines[index].timestamp = next < Duration.zero ? Duration.zero : next;
      _textController.text = _serializeLinesToText(_lines);
    });
  }

  void _stampActiveLine() {
    if (_lines.isEmpty) {
      _showMessage('ДОБАВЬТЕ СТРОКИ ВО ВКЛАДКЕ ТЕКСТ', isError: true);
      return;
    }

    final int target = _activeIndex.clamp(0, _lines.length - 1);
    final Duration now = widget.player.position;
    final int nextIndex =
        target + 1 < _lines.length ? target + 1 : _lines.length - 1;

    setState(() {
      _lines[target].timestamp = now < Duration.zero ? Duration.zero : now;
      _activeIndex = nextIndex;
      _textController.text = _serializeLinesToText(_lines);
    });

    _scrollToLine(nextIndex);
  }

  void _scrollToLine(int index) {
    if (!_listScrollController.hasClients) return;
    const double estimatedRowHeight = 62.0;
    final double targetOffset =
        (index * estimatedRowHeight - 120.0).clamp(
          0.0,
          _listScrollController.position.maxScrollExtent,
        );
    unawaited(
      _listScrollController.animateTo(
        targetOffset,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  Future<void> _rewindThreeSeconds() async {
    final Duration next = widget.player.position - const Duration(seconds: 3);
    await widget.player.seek(next < Duration.zero ? Duration.zero : next);
  }

  Future<void> _saveAndClose() async {
    if (_isSaving) return;
    if (_mode == _LrcEditorMode.text) {
      _syncLinesFromRawText();
    }

    final List<({Duration start, String text})> entries =
        <({Duration start, String text})>[];
    for (final _EditableLyricLine line in _lines) {
      if (line.timestamp != null && line.text.trim().isNotEmpty) {
        entries.add((start: line.timestamp!, text: line.text.trim()));
      }
    }

    if (entries.isEmpty) {
      _showMessage('РАЗМЕТЬТЕ ХОТЯ БЫ ОДНУ СТРОКУ ПЕРЕД СОХРАНЕНИЕМ', isError: true);
      return;
    }

    setState(() => _isSaving = true);
    try {
      final LyricsDocument savedDoc = LyricsDocument.fromTimedEntries(
        entries,
        trackDuration: widget.song.duration,
      );
      final String lrc = savedDoc.toLrc(
        title: widget.song.title,
        artist: widget.song.artist,
      );
      await LocalLrcService.saveLrc(
        artist: widget.song.artist,
        title: widget.song.title,
        lrcContent: lrc,
      );
      if (!mounted) return;
      Navigator.of(context).pop<LyricsDocument>(savedDoc);
    } catch (error) {
      if (!mounted) return;
      _showMessage('ОШИБКА СОХРАНЕНИЯ LRC', isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showMessage(String text, {bool isError = false}) {
    if (!mounted) return;
    final NeonColors colors = context.neonColors;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: colors.bgOverlay,
          duration: const Duration(seconds: 2),
          content: Text(
            text,
            style: AppType.mono(
              size: 10,
              color: isError ? colors.accentPink : colors.accentCyan,
              letterSpacing: 0.7,
            ),
          ),
        ),
      );
  }

  static String _normalizeLineKey(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static int _fractionToMillis(String? fraction) {
    if (fraction == null || fraction.isEmpty) return 0;
    return switch (fraction.length) {
      1 => int.parse(fraction) * 100,
      2 => int.parse(fraction) * 10,
      _ => int.parse(fraction.substring(0, 3)),
    };
  }

  static String _formatClock(Duration d) {
    final String stamped = LyricsDocument.formatTimestamp(d);
    return stamped.substring(1, stamped.length - 1);
  }

  int get _stampedCount =>
      _lines.where((_EditableLyricLine l) => l.timestamp != null).length;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const AtmosphereBackground(showGrid: false, subtle: true),
          SafeArea(
            child: Column(
              children: <Widget>[
                _buildTopBar(colors),
                _buildModeSwitcher(colors),
                Container(height: 1, color: colors.hairline),
                Expanded(
                  child: _mode == _LrcEditorMode.text
                      ? _buildTextMode(colors)
                      : _buildTapMode(colors),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Row(
        children: <Widget>[
          TerminalIconButton(
            icon: Icons.arrow_back,
            tooltip: 'Назад',
            size: 36,
            iconSize: 18,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '// LRC SYNC STUDIO',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 11,
                    weight: FontWeight.w700,
                    color: colors.accentCyan,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${widget.song.artist} — ${widget.song.title}',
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
          TerminalButton(
            label: _isSaving ? '[ ... ]' : '[ СОХРАНИТЬ ]',
            compact: true,
            filled: true,
            onPressed: _isSaving ? null : _saveAndClose,
          ),
        ],
      ),
    );
  }

  Widget _buildModeSwitcher(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _buildModeTab(
              colors: colors,
              label: '[ ТЕКСТ ]',
              icon: Icons.notes,
              active: _mode == _LrcEditorMode.text,
              onTap: () => _switchMode(_LrcEditorMode.text),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _buildModeTab(
              colors: colors,
              label: '[ РАЗМЕТКА TAP ]',
              icon: Icons.touch_app_outlined,
              active: _mode == _LrcEditorMode.tap,
              onTap: () => _switchMode(_LrcEditorMode.tap),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModeTab({
    required NeonColors colors,
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.16)
              : colors.bgOverlay.withValues(alpha: 0.45),
          border: Border.all(
            color: active ? colors.accentCyan : colors.hairline,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              icon,
              size: 14,
              color: active ? colors.accentCyan : colors.textSecondary,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  style: AppType.mono(
                    size: 9.5,
                    weight: active ? FontWeight.w700 : FontWeight.w400,
                    color: active ? colors.accentCyan : colors.textSecondary,
                    letterSpacing: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTextMode(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TerminalButton(
                  label: '[ УБРАТЬ МЕТКИ ]',
                  compact: true,
                  accent: colors.accentPink,
                  onPressed: _stripTimestamps,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TerminalButton(
                  label: _isFetching
                      ? '[ ЗАГРУЗКА... ]'
                      : '[ ЗАГРУЗИТЬ ИЗ СЕТИ ]',
                  compact: true,
                  onPressed: _isFetching ? null : _fetchFromNetwork,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: colors.bgOverlay.withValues(alpha: 0.72),
                border: Border.all(color: colors.hairline),
              ),
              child: TextField(
                controller: _textController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: AppType.mono(
                  size: 12,
                  color: colors.textPrimary,
                  height: 1.45,
                ),
                decoration: InputDecoration(
                  contentPadding: const EdgeInsets.all(12),
                  border: InputBorder.none,
                  hintText:
                      'Вставьте текст песни построчно или готовый LRC.\n'
                      'При переходе в [ РАЗМЕТКА TAP ] метки неизменённых строк сохранятся.',
                  hintStyle: AppType.mono(
                    size: 11,
                    color: colors.textSecondary.withValues(alpha: 0.7),
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTapMode(NeonColors colors) {
    return Column(
      children: <Widget>[
        _buildTransportBar(colors),
        _buildOffsetRow(colors),
        Expanded(
          child: _lines.isEmpty
              ? _buildEmptyTapState(colors)
              : ListView.builder(
                  controller: _listScrollController,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  itemCount: _lines.length,
                  itemBuilder: (BuildContext context, int index) {
                    return _buildLineRow(colors, index, _lines[index]);
                  },
                ),
        ),
        _buildStampFooter(colors),
      ],
    );
  }

  Widget _buildTransportBar(NeonColors colors) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.78),
        border: Border.all(color: colors.accentCyan.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: <Widget>[
          StreamBuilder<Duration>(
            stream: widget.player.positionStream,
            initialData: widget.player.position,
            builder: (BuildContext context, AsyncSnapshot<Duration> snap) {
              final Duration pos = snap.data ?? widget.player.position;
              return Text(
                _formatClock(pos),
                style: AppType.mono(
                  size: 16,
                  weight: FontWeight.w700,
                  color: colors.accentCyan,
                  letterSpacing: 1.2,
                ).copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 10),
          Text(
            '$_stampedCount/${_lines.length}',
            style: AppType.mono(
              size: 9.5,
              color: colors.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
          const Spacer(),
          TerminalButton(
            label: '-3с',
            compact: true,
            accent: colors.accentPink,
            onPressed: _rewindThreeSeconds,
          ),
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: widget.player,
            builder: (BuildContext context, _) {
              final bool playing = widget.player.isPlaying;
              return TerminalIconButton(
                icon: playing ? Icons.pause : Icons.play_arrow,
                tooltip: playing ? 'Пауза' : 'Воспроизвести',
                active: playing,
                prominent: true,
                size: 36,
                iconSize: 20,
                onPressed: () => unawaited(widget.player.togglePlay()),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildOffsetRow(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
      child: Row(
        children: <Widget>[
          Expanded(
            child: TerminalButton(
              label: '[ -0.5с ]',
              compact: true,
              accent: colors.accentPink,
              onPressed: () =>
                  _shiftAllStamped(const Duration(milliseconds: -500)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TerminalButton(
              label: '[ -0.2с ]',
              compact: true,
              accent: colors.accentPink,
              onPressed: () =>
                  _shiftAllStamped(const Duration(milliseconds: -200)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TerminalButton(
              label: '[ +0.2с ]',
              compact: true,
              onPressed: () =>
                  _shiftAllStamped(const Duration(milliseconds: 200)),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: TerminalButton(
              label: '[ +0.5с ]',
              compact: true,
              onPressed: () =>
                  _shiftAllStamped(const Duration(milliseconds: 500)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLineRow(
    NeonColors colors,
    int index,
    _EditableLyricLine line,
  ) {
    final bool isActive = index == _activeIndex;
    final Duration? ts = line.timestamp;
    final String badge =
        ts != null ? LyricsDocument.formatTimestamp(ts) : '[ --:--.-- ]';

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        onTap: () => setState(() => _activeIndex = index),
        onLongPress: () =>
            _nudgeLine(index, const Duration(milliseconds: -100)),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: isActive
                ? colors.accentCyan.withValues(alpha: 0.14)
                : colors.bgOverlay.withValues(alpha: 0.52),
            border: Border.all(
              color: isActive
                  ? colors.accentCyan
                  : (ts != null
                        ? colors.accentCyan.withValues(alpha: 0.28)
                        : colors.hairline),
              width: isActive ? 1.4 : 1.0,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Text(
                badge,
                style: AppType.mono(
                  size: 10,
                  weight: ts != null ? FontWeight.w700 : FontWeight.w400,
                  color: ts != null ? colors.accentCyan : colors.textSecondary,
                ).copyWith(
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  line.text,
                  style: AppType.mono(
                    size: 11.5,
                    weight: isActive ? FontWeight.w700 : FontWeight.w400,
                    color: isActive
                        ? colors.textPrimary
                        : colors.textPrimary.withValues(alpha: 0.85),
                    height: 1.3,
                  ),
                ),
              ),
              if (isActive || ts != null) ...<Widget>[
                const SizedBox(width: 6),
                _buildNudgeButton(
                  colors: colors,
                  label: '-',
                  tooltip: '-0.1с',
                  onTap: () =>
                      _nudgeLine(index, const Duration(milliseconds: -100)),
                ),
                const SizedBox(width: 4),
                _buildNudgeButton(
                  colors: colors,
                  label: '+',
                  tooltip: '+0.1с',
                  onTap: () =>
                      _nudgeLine(index, const Duration(milliseconds: 100)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNudgeButton({
    required NeonColors colors,
    required String label,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        child: Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.bgOverlay,
            border: Border.all(color: colors.hairline),
          ),
          child: Text(
            label,
            style: AppType.mono(
              size: 12,
              weight: FontWeight.w700,
              color: colors.accentCyan,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyTapState(NeonColors colors) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.lyrics_outlined, size: 36, color: colors.textSecondary),
            const SizedBox(height: 10),
            Text(
              'НЕТ СТРОК ДЛЯ РАЗМЕТКИ',
              style: AppType.mono(
                size: 11,
                weight: FontWeight.w700,
                color: colors.textPrimary,
                letterSpacing: 1.1,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Вставьте текст песни во вкладке [ ТЕКСТ ] или загрузите из сети.',
              textAlign: TextAlign.center,
              style: AppType.mono(
                size: 10,
                color: colors.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            TerminalButton(
              label: '[ ПЕРЕЙТИ К ТЕКСТУ ]',
              compact: true,
              onPressed: () => _switchMode(_LrcEditorMode.text),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStampFooter(NeonColors colors) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.92),
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: DecoratedBox(
          decoration: BoxDecoration(
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colors.accentCyan.withValues(
                  alpha: colors.isContrast ? 0.42 : 0.24,
                ),
                blurRadius: 18,
                spreadRadius: 1,
              ),
            ],
          ),
          child: TextButton(
            onPressed: _stampActiveLine,
            style: TextButton.styleFrom(
              backgroundColor: colors.accentCyan,
              foregroundColor: colors.onAccent,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.zero,
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.bolt, size: 20, color: colors.onAccent),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '[ ТАП В ТАКТ // STAMP ]',
                      style: AppType.mono(
                        size: 12,
                        weight: FontWeight.w700,
                        color: colors.onAccent,
                        letterSpacing: 1.4,
                      ),
                    ),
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
