import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/db_helper.dart';
import '../theme/app_theme.dart';
import '../widgets/atmosphere.dart';
import '../widgets/terminal_button.dart';

class AnalyticsScreen extends StatefulWidget {
  const AnalyticsScreen({super.key});

  @override
  State<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends State<AnalyticsScreen> {
  int _selectedPeriod = 1; 
  bool _isLoading = true;
  Map<String, dynamic> _stats = {};

  final List<Map<String, dynamic>> _periods = [
    {'label': '[ 7 DAYS ]', 'days': 7},
    {'label': '[ 30 DAYS ]', 'days': 30},
    {'label': '[ 6 MONTHS ]', 'days': 180},
    {'label': '[ 1 YEAR ]', 'days': 365},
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
      final days = _periods[_selectedPeriod]['days'] as int;
      final startDate = DateTime.now().subtract(Duration(days: days));
      
      final stats = await DbHelper.instance.getAnalytics(startDate);
      
      if (!mounted) return;
      setState(() {
        _stats = stats;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  String _formatDuration(int ms) {
    if (ms == 0) return '0M';
    final d = Duration(milliseconds: ms);
    if (d.inHours > 0) return '${d.inHours}H ${d.inMinutes.remainder(60)}M';
    return '${d.inMinutes}M';
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const AtmosphereBackground(),
          SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                  child: Row(
                    children: [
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
                    children: List.generate(_periods.length, (index) {
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: TerminalButton(
                          label: _periods[index]['label'],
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
                Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 20), color: colors.hairline),
                
                Expanded(
                  child: _isLoading
                      ? Center(child: CircularProgressIndicator(color: colors.accentCyan))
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
    final int totalMs = _stats['totalMs'] ?? 0;
    final int totalPlays = _stats['totalPlays'] ?? 0;
    final List<Map<String, Object?>> topTracks = List<Map<String, Object?>>.from(_stats['topTracks'] ?? []);

    if (totalPlays == 0) {
      return Center(
        child: Text('[ NO DATA FOR THIS PERIOD ]', style: AppType.mono(color: colors.textSecondary)),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.bgOverlay,
            border: Border.all(color: colors.accentCyan.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('TOTAL LISTENING TIME', style: AppType.mono(size: 9, color: colors.accentPink)),
              const SizedBox(height: 8),
              Text(_formatDuration(totalMs), style: AppType.pixel(size: 42, color: colors.accentCyan)),
              const SizedBox(height: 4),
              Text('$totalPlays PLAYS // HISTORY LOG', style: AppType.mono(size: 8, color: colors.textSecondary)),
            ],
          ),
        ),
        const SizedBox(height: 24),

        Text('// TOP 5 TRACKS', style: AppType.mono(size: 10, color: colors.textSecondary, letterSpacing: 1.2)),
        const SizedBox(height: 12),
        ...topTracks.asMap().entries.map((entry) {
          final index = entry.key;
          final track = entry.value;
          final title = track['title'] as String? ?? 'UNKNOWN';
          final artist = track['artist'] as String? ?? 'UNKNOWN';
          final count = track['play_count'] as int? ?? 0;
          final trackMs = (track['total_ms'] as num?)?.toInt() ?? 0;

          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.5),
              border: Border.all(color: colors.hairline),
            ),
            child: Row(
              children: [
                Text('0${index + 1}', style: AppType.mono(size: 12, color: colors.accentPink)),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: AppType.mono(size: 12, color: colors.textPrimary), maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(artist.toUpperCase(), style: AppType.mono(size: 8, color: colors.textSecondary), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$count x', style: AppType.mono(size: 11, color: colors.accentCyan)),
                    Text(_formatDuration(trackMs), style: AppType.mono(size: 8, color: colors.textSecondary)),
                  ],
                )
              ],
            ),
          );
        }),
      ],
    );
  }
}