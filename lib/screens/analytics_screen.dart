import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import '../models/smart_mix.dart';
import '../services/app_settings.dart';
import '../services/db_helper.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/listener_level_card.dart';
import '../widgets/terminal_button.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int _selectedPeriod = 1;
  bool _isLoading = true;
  Map<String, dynamic> _stats = <String, dynamic>{};
  ListenerLevelStats? _levelStats;

  final List<Map<String, dynamic>> _periods = <Map<String, dynamic>>[
    <String, dynamic>{'label': '[ 7 DAYS ]', 'days': 7},
    <String, dynamic>{'label': '[ 30 DAYS ]', 'days': 30},
    <String, dynamic>{'label': '[ 6 MONTHS ]', 'days': 180},
    <String, dynamic>{'label': '[ 1 YEAR ]', 'days': 365},
  ];

  @override
  void initState() {
    super.initState();
    _loadStats();
  }

  Future<void> _loadStats() async {
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final int days = _periods[_selectedPeriod]['days'] as int;
      final DateTime startDate = DateTime.now().subtract(Duration(days: days));

      final Map<String, dynamic> stats =
          await DbHelper.instance.getAnalytics(startDate);
      final ListenerLevelStats levelStats =
          await DbHelper.instance.getListenerLevelStats();

      if (!mounted) return;
      setState(() {
        _stats = stats;
        _levelStats = levelStats;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  String _formatDuration(int ms) {
    if (ms == 0) return '0M';
    final Duration d = Duration(milliseconds: ms);
    if (d.inHours > 0) return '${d.inHours}H ${d.inMinutes.remainder(60)}M';
    return '${d.inMinutes}M';
  }

  List<Color> _artistPalette(NeonColors colors) {
    return <Color>[
      colors.accentCyan,
      colors.accentPink,
      Color.lerp(colors.accentCyan, const Color(0xFF8B85C1), 0.52)!,
      Color.lerp(colors.accentPink, const Color(0xFFD9A86C), 0.48)!,
      Color.lerp(colors.accentCyan, const Color(0xFF6EA892), 0.5)!,
      Color.lerp(colors.textSecondary, colors.accentCyan, 0.35)!,
    ];
  }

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
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: Row(
                    children: <Widget>[
                      TerminalIconButton(
                        icon: Icons.arrow_back,
                        tooltip: 'Back',
                        size: 38,
                        iconSize: 18,
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 12),
                      Text(
                        'ANALYTICS',
                        style: AppType.pixel(
                          size: 38,
                          height: 0.9,
                          color: colors.textPrimary,
                          letterSpacing: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: List<Widget>.generate(_periods.length, (int index) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TerminalButton(
                          label: _periods[index]['label'] as String,
                          compact: true,
                          filled: _selectedPeriod == index,
                          onPressed: () {
                            setState(() => _selectedPeriod = index);
                            _loadStats();
                          },
                        ),
                      );
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 1,
                  margin: const EdgeInsets.symmetric(horizontal: 20),
                  color: colors.hairline,
                ),
                Expanded(
                  child: _isLoading
                      ? Center(
                          child: CircularProgressIndicator(
                            color: colors.accentCyan,
                          ),
                        )
                      : _buildDashboard(colors),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDashboard(NeonColors colors) {
    final int totalMs = (_stats['totalMs'] as num?)?.toInt() ?? 0;
    final int totalPlays = (_stats['totalPlays'] as num?)?.toInt() ?? 0;
    final List<Map<String, Object?>> topTracks =
        List<Map<String, Object?>>.from(
      (_stats['topTracks'] as List<dynamic>?) ?? const <Map<String, Object?>>[],
    );
    final List<Map<String, Object?>> topArtists =
        List<Map<String, Object?>>.from(
      (_stats['topArtists'] as List<dynamic>?) ??
          const <Map<String, Object?>>[],
    );

    if (totalPlays == 0) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: <Widget>[
          if (_levelStats != null) ...<Widget>[
            ListenerLevelCard(stats: _levelStats!),
            const SizedBox(height: 24),
          ],
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Text(
                '[ NO DATA FOR THIS PERIOD ]',
                style: AppType.mono(color: colors.textSecondary),
              ),
            ),
          ),
        ],
      );
    }

    final double opacity = AppSettings.instance.uiOpacity;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        if (_levelStats != null) ...<Widget>[
          ListenerLevelCard(stats: _levelStats!),
          const SizedBox(height: 16),
        ],
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.bgOverlay.withValues(alpha: opacity),
            border: Border.all(color: colors.accentCyan.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'TOTAL LISTENING TIME',
                style: AppType.mono(size: 10, color: colors.accentPink),
              ),
              const SizedBox(height: 8),
              Text(
                _formatDuration(totalMs),
                style: AppType.pixel(size: 42, color: colors.accentCyan),
              ),
              const SizedBox(height: 4),
              Text(
                '$totalPlays PLAYS // HISTORY LOG',
                style: AppType.mono(size: 9.5, color: colors.textSecondary),
              ),
            ],
          ),
        ),
        if (topArtists.isNotEmpty) ...<Widget>[
          const SizedBox(height: 24),
          Text(
            '// TOP ARTISTS',
            style: AppType.mono(
              size: 10.5,
              color: colors.textSecondary,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 12),
          _buildTopArtistsCard(colors, topArtists, opacity),
        ],
        const SizedBox(height: 24),
        Text(
          '// TOP 5 TRACKS',
          style: AppType.mono(
            size: 10.5,
            color: colors.textSecondary,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 12),
        ...topTracks.asMap().entries.map((MapEntry<int, Map<String, Object?>> entry) {
          final int index = entry.key;
          final Map<String, Object?> track = entry.value;
          final String title = track['title'] as String? ?? 'UNKNOWN';
          final String artist = track['artist'] as String? ?? 'UNKNOWN';
          final int count = (track['play_count'] as num?)?.toInt() ?? 0;
          final int trackMs = (track['total_ms'] as num?)?.toInt() ?? 0;

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.55 * opacity),
              border: Border.all(color: colors.hairline),
            ),
            child: Row(
              children: <Widget>[
                Text(
                  '0${index + 1}',
                  style: AppType.mono(size: 12.5, color: colors.accentPink),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: AppType.mono(
                          size: 13.5,
                          height: 1.3,
                          color: colors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        artist.toUpperCase(),
                        style: AppType.mono(
                          size: 10,
                          height: 1.3,
                          color: colors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      '$count x',
                      style: AppType.mono(size: 11.5, color: colors.accentCyan),
                    ),
                    Text(
                      _formatDuration(trackMs),
                      style: AppType.mono(size: 9.5, color: colors.textSecondary),
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildTopArtistsCard(
    NeonColors colors,
    List<Map<String, Object?>> topArtists,
    double opacity,
  ) {
    final List<Color> palette = _artistPalette(colors);
    final double totalMsSum = topArtists.fold<double>(
      0,
      (double sum, Map<String, Object?> row) =>
          sum + ((row['total_ms'] as num?)?.toDouble() ?? 0),
    );
    final double totalPlaysSum = topArtists.fold<double>(
      0,
      (double sum, Map<String, Object?> row) =>
          sum + ((row['play_count'] as num?)?.toDouble() ?? 0),
    );
    final bool useMs = totalMsSum > 0;
    final double totalMetric = useMs ? totalMsSum : totalPlaysSum;

    final List<PieChartSectionData> sections =
        List<PieChartSectionData>.generate(topArtists.length, (int i) {
      final Map<String, Object?> row = topArtists[i];
      final double metric = useMs
          ? ((row['total_ms'] as num?)?.toDouble() ?? 0)
          : ((row['play_count'] as num?)?.toDouble() ?? 0);
      final double pct = totalMetric > 0 ? (metric / totalMetric) * 100 : 0;
      final Color sliceColor = palette[i % palette.length];

      return PieChartSectionData(
        value: metric > 0 ? metric : 1,
        color: sliceColor,
        radius: 52,
        title: pct >= 8 ? '${pct.round()}%' : '',
        titleStyle: AppType.mono(
          size: 10,
          weight: FontWeight.w700,
          color: colors.onAccent,
        ),
      );
    });

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.6 * opacity),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        children: <Widget>[
          SizedBox(
            height: 190,
            child: PieChart(
              PieChartData(
                centerSpaceRadius: 34,
                sectionsSpace: 2,
                startDegreeOffset: -90,
                sections: sections,
                borderData: FlBorderData(show: false),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ...topArtists.asMap().entries.map((
            MapEntry<int, Map<String, Object?>> entry,
          ) {
            final int i = entry.key;
            final Map<String, Object?> row = entry.value;
            final String artist =
                (row['artist'] as String?)?.trim().isNotEmpty == true
                    ? (row['artist'] as String).trim()
                    : 'UNKNOWN ARTIST';
            final int plays = (row['play_count'] as num?)?.toInt() ?? 0;
            final int ms = (row['total_ms'] as num?)?.toInt() ?? 0;
            final double metric = useMs ? ms.toDouble() : plays.toDouble();
            final double pct = totalMetric > 0 ? (metric / totalMetric) * 100 : 0;
            final Color sliceColor = palette[i % palette.length];

            return Padding(
              padding: EdgeInsets.only(
                bottom: i == topArtists.length - 1 ? 0 : 8,
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 10,
                    height: 10,
                    color: sliceColor,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 12.5,
                        height: 1.3,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${pct.round()}% · ${plays}x · ${_formatDuration(ms)}',
                    style: AppType.mono(
                      size: 10,
                      height: 1.3,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
