import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/app_settings.dart';
import '../services/artwork_service.dart';
import '../services/audio_player_handler.dart';
import '../services/db_helper.dart';
import '../services/download_service.dart';
import '../services/dsp_settings_controller.dart';
import '../services/library_cache_service.dart';
import '../services/notification_art_service.dart';
import '../services/overlay_service.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../widgets/atmosphere.dart';
import '../widgets/cyber_workshop_sheet.dart';
import '../widgets/dsp_studio_sheet.dart';
import '../widgets/terminal_button.dart';

/// `[ SETTINGS ]` — аудио, внешний вид, библиотека и системные параметры.
///
/// Every row writes straight to [AppSettings], so changes take effect
/// immediately and survive restarts without a separate save step.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.themeController,
    this.onIncrementalScan,
    this.onCacheCleared,
  });

  final ThemeController themeController;
  final Future<String> Function()? onIncrementalScan;
  final VoidCallback? onCacheCleared;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final AppSettings _settings = AppSettings.instance;

  int _currentTab = 0;
  Map<String, int>? _stats;
  String _downloadPath = '';
  PermissionStatus? _notificationPermission;
  bool _busy = false;

  static const List<String> _tabLabels = <String>[
    '[ АУДИО ]',
    '[ ВНЕШНИЙ ВИД ]',
    '[ БИБЛИОТЕКА ]',
    '[ СИСТЕМА ]',
  ];

  static bool get _desktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

  static bool get _isAndroid => !kIsWeb && Platform.isAndroid;

  @override
  void initState() {
    super.initState();
    _loadAbout();
  }

  Future<void> _loadAbout() async {
    final String downloadPath = await DownloadService.resolveDownloadDirectory();
    Map<String, int>? stats;
    try {
      stats = await DbHelper.instance.getStorageStats();
    } catch (_) {
      stats = null;
    }
    PermissionStatus? notificationStatus;
    if (_isAndroid) {
      try {
        notificationStatus = await Permission.notification.status;
      } catch (_) {
        notificationStatus = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _downloadPath = downloadPath;
      _stats = stats;
      _notificationPermission = notificationStatus;
    });
  }

  Future<void> _refreshNotificationPermission() async {
    if (!_isAndroid) return;
    try {
      final PermissionStatus status = await Permission.notification.status;
      if (!mounted) return;
      setState(() => _notificationPermission = status);
    } catch (_) {
      // Ignore on unsupported test hosts.
    }
  }

  Future<void> _requestNotificationPermission() async {
    await _run(() async {
      try {
        final PermissionStatus status = await Permission.notification.request();
        if (!mounted) return;
        setState(() => _notificationPermission = status);
        _toast(
          status.isGranted
              ? 'УВЕДОМЛЕНИЯ РАЗРЕШЕНЫ'
              : 'УВЕДОМЛЕНИЯ ЗАПРЕЩЕНЫ // ОТКРОЙТЕ НАСТРОЙКИ ОС',
        );
      } catch (_) {
        _toast('НЕ УДАЛОСЬ ЗАПРОСИТЬ РАЗРЕШЕНИЕ');
      }
    });
  }

  Future<void> _openOsSettings() async {
    await _run(() async {
      try {
        await openAppSettings();
      } catch (_) {
        _toast('НЕ УДАЛОСЬ ОТКРЫТЬ НАСТРОЙКИ ОС');
        return;
      }
      await _refreshNotificationPermission();
    });
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          backgroundColor: context.neonColors.bgOverlay,
          duration: const Duration(seconds: 2),
          content: Text(
            message,
            style: AppType.mono(
              size: 10.5,
              color: context.neonColors.accentCyan,
              letterSpacing: 0.8,
            ),
          ),
        ),
      );
  }

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pickDirectory() async {
    return getDirectoryPath(confirmButtonText: 'ВЫБРАТЬ');
  }

  Future<void> _chooseDownloadDirectory() async {
    await _run(() async {
      final String? directory = await _pickDirectory();
      if (directory == null) return;
      await _settings.setDownloadDirectory(directory);
      await _loadAbout();
      _toast('ПАПКА ЗАГРУЗОК ОБНОВЛЕНА');
    });
  }

  Future<void> _chooseLibraryDirectory() async {
    await _run(() async {
      final String? directory = await _pickDirectory();
      if (directory == null) return;
      await _settings.setLibraryDirectory(directory);
      _toast('ПАПКА БИБЛИОТЕКИ ОБНОВЛЕНА');
    });
  }

  Future<void> _runIncrementalScan() async {
    await _run(() async {
      final Future<String> Function()? callback = widget.onIncrementalScan;
      if (callback == null) {
        _toast('СКАНИРОВАНИЕ ЗАПУСКАЕТСЯ ИЗ ГЛАВНОГО ЭКРАНА');
        return;
      }
      final String result = await callback();
      await _loadAbout();
      _toast(result);
    });
  }

  Future<void> _resetScanCache() async {
    await _run(() async {
      await LibraryCacheService.clearAll();
      ArtworkService.clearCache();
      NotificationArtService.clearCache();
      widget.onCacheCleared?.call();
      _toast('КЭШ СКАНИРОВАНИЯ И ОБЛОЖЕК ОЧИЩЕН');
    });
  }

  Future<void> _requestOverlayPermission() async {
    await _run(() async {
      final bool granted =
          await OverlayService.checkAndRequestOverlayPermission();
      if (!mounted) return;
      setState(() {});
      _toast(granted ? 'РАЗРЕШЕНИЕ ВЫДАНО' : 'РАЗРЕШЕНИЕ НЕ ВЫДАНО');
    });
  }

  Future<void> _resetSettings() async {
    await _run(() async {
      await _settings.resetToDefaults();
      widget.themeController.restoreTheme(_settings.themeIndex);
      await _loadAbout();
      _toast('НАСТРОЙКИ СБРОШЕНЫ');
    });
  }

  void _setCrossfade(int seconds) {
    final int clamped = seconds.clamp(
      AppSettings.crossfadeMinSeconds,
      AppSettings.crossfadeMaxSeconds,
    );
    unawaited(_settings.setCrossfadeSeconds(clamped));
    unawaited(_settings.setCrossfadeEnabled(clamped > 0));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const AtmosphereBackground(showGrid: false, subtle: true),
          SafeArea(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[
                widget.themeController,
                _settings,
              ]),
              builder: (BuildContext context, Widget? _) {
                final NeonColors palette = context.neonColors;
                return Column(
                  children: <Widget>[
                    _header(palette),
                    _tabBar(palette),
                    const SizedBox(height: 12),
                    Container(
                      height: 1,
                      margin: const EdgeInsets.symmetric(horizontal: 20),
                      color: palette.hairline,
                    ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
                        children: _buildTabContent(palette),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '[ SETTINGS ]',
                  style: AppType.pixel(
                    size: 30,
                    height: 0.92,
                    color: colors.textPrimary,
                    letterSpacing: 1.2,
                    shadows: <Shadow>[
                      Shadow(
                        color: colors.accentCyan.withValues(alpha: 0.2),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _busy ? 'WRITING...' : 'SYSTEM CONFIGURATION // 設定',
                  style: AppType.mono(
                    size: 9,
                    color: colors.accentPink.withValues(alpha: 0.78),
                    letterSpacing: 1.3,
                  ),
                ),
              ],
            ),
          ),
          TerminalIconButton(
            icon: Icons.close,
            tooltip: 'Back',
            size: 36,
            iconSize: 18,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _tabBar(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List<Widget>.generate(_tabLabels.length, (int index) {
              final bool isSelected = _currentTab == index;
              return Padding(
                padding: EdgeInsets.only(
                  right: index == _tabLabels.length - 1 ? 0 : 8,
                ),
                child: GestureDetector(
                  onTap: () => setState(() => _currentTab = index),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? colors.accentCyan.withValues(alpha: 0.15)
                          : Colors.transparent,
                      border: Border.all(
                        color: isSelected ? colors.accentCyan : colors.hairline,
                      ),
                    ),
                    child: Text(
                      _tabLabels[index],
                      style: AppType.mono(
                        size: 9.5,
                        color: isSelected
                            ? colors.accentCyan
                            : colors.textSecondary,
                        letterSpacing: 1,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTabContent(NeonColors colors) {
    return switch (_currentTab) {
      0 => <Widget>[
          _crossfadeSection(colors),
          _playbackAudioSection(colors),
          _equalizerSection(colors),
        ],
      1 => <Widget>[
          _themeSection(colors),
          _workshopSection(colors),
          _opacitySection(colors),
          _fontSection(colors),
          _coverSizeSection(colors),
        ],
      2 => <Widget>[
          _libraryActionsSection(colors),
          _libraryFoldersSection(colors),
        ],
      _ => <Widget>[
          _notificationSection(colors),
          if (OverlayService.isSupported) _overlaySection(colors),
          _aboutSection(colors),
        ],
    };
  }

  // --- Shared layout primitives ---

  Widget _section({
    required NeonColors colors,
    required String title,
    required List<Widget> children,
  }) {
    final double panelAlpha = (0.48 * _settings.uiOpacity).clamp(0.16, 0.72);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                title,
                style: AppType.mono(
                  size: 10,
                  color: colors.accentCyan,
                  letterSpacing: 1.5,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(child: Container(height: 1, color: colors.hairline)),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: colors.hairline),
              color: colors.bgOverlay.withValues(alpha: panelAlpha),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row({
    required NeonColors colors,
    required String label,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
    bool last = false,
  }) {
    final Widget content = Padding(
      padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: AppType.mono(
                    size: 12,
                    height: 1.3,
                    color: colors.textPrimary,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 9.5,
                      color: colors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 10),
            trailing,
          ],
        ],
      ),
    );

    return Column(
      children: <Widget>[
        if (onTap == null)
          content
        else
          Material(
            color: Colors.transparent,
            child: InkWell(onTap: onTap, child: content),
          ),
        if (!last)
          Container(
            height: 1,
            margin: const EdgeInsets.symmetric(horizontal: 14),
            color: colors.hairline,
          ),
      ],
    );
  }

  Widget _switchRow({
    required NeonColors colors,
    required String label,
    String? subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool last = false,
  }) {
    return _row(
      colors: colors,
      label: label,
      subtitle: subtitle,
      last: last,
      onTap: () => onChanged(!value),
      trailing: Switch(
        value: value,
        activeThumbColor: colors.accentCyan,
        activeTrackColor: colors.accentCyan.withValues(alpha: 0.25),
        inactiveThumbColor: colors.textSecondary,
        inactiveTrackColor: colors.bgOverlay,
        onChanged: onChanged,
      ),
    );
  }

  Widget _chip({
    required NeonColors colors,
    required String label,
    required bool selected,
    required VoidCallback onTap,
    Color? swatch,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? colors.accentCyan.withValues(alpha: 0.16)
              : Colors.transparent,
          border: Border.all(
            color: selected ? colors.accentCyan : colors.hairline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (swatch != null) ...<Widget>[
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(
                  color: swatch,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: colors.textPrimary.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
              ),
              const SizedBox(width: 7),
            ],
            Text(
              label,
              style: AppType.mono(
                size: 10,
                color: selected ? colors.accentCyan : colors.textSecondary,
                letterSpacing: 1,
              ),
            ),
          ],
        ),
      ),
    );
  }

  SliderThemeData _sliderTheme(NeonColors colors) {
    return SliderThemeData(
      activeTrackColor: colors.accentCyan,
      inactiveTrackColor: colors.hairline,
      thumbColor: colors.accentCyan,
      overlayColor: colors.accentCyan.withValues(alpha: 0.14),
      tickMarkShape: const RoundSliderTickMarkShape(tickMarkRadius: 2),
      activeTickMarkColor: colors.onAccent,
      inactiveTickMarkColor: colors.textSecondary.withValues(alpha: 0.5),
      trackHeight: 3,
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
    );
  }

  // --- Tab 0: АУДИО ---

  Widget _crossfadeSection(NeonColors colors) {
    final int activeSeconds =
        _settings.crossfadeEnabled ? _settings.crossfadeSeconds : 0;
    final String valueLabel =
        activeSeconds == 0 ? '0 С (ВЫКЛ)' : '$activeSeconds С';

    return _section(
      colors: colors,
      title: 'CROSSFADE',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'КРОССФЕЙД: $valueLabel',
          subtitle: 'ПЛАВНЫЙ ПЕРЕХОД МЕЖДУ ТРЕКАМИ (0–10 С)',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TerminalIconButton(
                icon: Icons.remove,
                tooltip: 'Decrease crossfade',
                size: 30,
                iconSize: 16,
                onPressed: activeSeconds <= AppSettings.crossfadeMinSeconds
                    ? null
                    : () => _setCrossfade(activeSeconds - 1),
              ),
              const SizedBox(width: 6),
              TerminalIconButton(
                icon: Icons.add,
                tooltip: 'Increase crossfade',
                size: 30,
                iconSize: 16,
                onPressed: activeSeconds >= AppSettings.crossfadeMaxSeconds
                    ? null
                    : () => _setCrossfade(activeSeconds + 1),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
          child: SliderTheme(
            data: _sliderTheme(colors),
            child: Slider(
              value: activeSeconds.toDouble(),
              min: AppSettings.crossfadeMinSeconds.toDouble(),
              max: AppSettings.crossfadeMaxSeconds.toDouble(),
              divisions:
                  AppSettings.crossfadeMaxSeconds - AppSettings.crossfadeMinSeconds,
              onChanged: (double value) => _setCrossfade(value.round()),
            ),
          ),
        ),
      ],
    );
  }

  Widget _playbackAudioSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'ВОСПРОИЗВЕДЕНИЕ',
      children: <Widget>[
        _switchRow(
          colors: colors,
          label: 'GAPLESS PLAYBACK',
          subtitle: 'БЕСШОВНАЯ СКЛЕЙКА ТРЕКОВ (LIBMPV GAPLESS-AUDIO)',
          value: _settings.gaplessEnabled,
          onChanged: (bool value) =>
              unawaited(_settings.setGaplessEnabled(value)),
          last: true,
        ),
      ],
    );
  }

  Widget _equalizerSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'ЭКВАЛАЙЗЕР И DSP STUDIO',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: EqualizerPreset.values.map((EqualizerPreset preset) {
              final bool selected = _settings.equalizerPreset == preset;
              return _chip(
                colors: colors,
                label: _eqLabel(preset),
                selected: selected,
                onTap: () {
                  unawaited(_settings.setEqualizerPreset(preset));
                  final String dspId = switch (preset) {
                    EqualizerPreset.flat => 'flat',
                    EqualizerPreset.bass => 'cyber_bass',
                    EqualizerPreset.vocal => 'vocal',
                  };
                  unawaited(DspSettingsController.instance.selectProfile(dspId));
                },
              );
            }).toList(growable: false),
          ),
        ),
        _row(
          colors: colors,
          label: '10-ПОЛОСНЫЙ EQ / 8D / SPEED / REVERB',
          subtitle: 'ОТКРЫТЬ ПОЛНУЮ ШТОРКУ DSP STUDIO С ВИЗУАЛИЗАТОРОМ',
          last: true,
          trailing: TerminalButton(
            label: '[ DSP STUDIO ]',
            compact: true,
            onPressed: () {
              unawaited(
                DspStudioSheet.show(
                  context,
                  isPlayingListenable: ValueNotifier<bool>(true),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _workshopSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'КИБЕР-МАСТЕРСКАЯ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'КАСТОМИЗАЦИЯ И ЖЕСТЫ',
          subtitle: 'АДАПТИВНЫЙ АКЦЕНТ, ОБОИ ПЛЕЕРА, СТИЛЬ МИНИ-ПЛЕЕРА, ЭКСПОРТ JSON',
          last: true,
          trailing: TerminalButton(
            label: '[ ОТКРЫТЬ ]',
            compact: true,
            onPressed: () => unawaited(CyberWorkshopSheet.show(context)),
          ),
        ),
      ],
    );
  }

  // --- Tab 1: ВНЕШНИЙ ВИД ---

  Widget _themeSection(NeonColors colors) {
    final ThemeIntensity currentIntensity = _settings.themeIntensity;

    return _section(
      colors: colors,
      title: 'ТЕМА ОФОРМЛЕНИЯ',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'РЕЖИМ ТЕМЫ',
                style: AppType.mono(
                  size: 9.5,
                  color: colors.textSecondary,
                  letterSpacing: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _intensityChip(
                      colors: colors,
                      title: 'МЯГКИЕ',
                      subtitle: 'спокойные цвета',
                      selected: currentIntensity == ThemeIntensity.soft,
                      onTap: () => unawaited(
                        _settings.setThemeIntensity(ThemeIntensity.soft),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _intensityChip(
                      colors: colors,
                      title: 'КОНТРАСТНЫЕ',
                      subtitle: 'кислотный неон и блики',
                      selected: currentIntensity == ThemeIntensity.contrast,
                      onTap: () => unawaited(
                        _settings.setThemeIntensity(ThemeIntensity.contrast),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 14),
          color: colors.hairline,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppThemeVariant.values.map((AppThemeVariant variant) {
              final bool selected = widget.themeController.variant == variant;
              return _chip(
                colors: colors,
                label: _variantLabel(variant),
                swatch: _variantSwatch(variant, currentIntensity),
                selected: selected,
                onTap: () => widget.themeController.selectTheme(variant),
              );
            }).toList(growable: false),
          ),
        ),
      ],
    );
  }

  Widget _intensityChip({
    required NeonColors colors,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? colors.accentCyan.withValues(alpha: colors.isContrast ? 0.2 : 0.14)
              : colors.bgOverlay.withValues(alpha: 0.35),
          border: Border.all(
            color: selected ? colors.accentCyan : colors.hairline,
            width: selected ? 1.3 : 1,
          ),
          boxShadow: selected && colors.isContrast
              ? <BoxShadow>[
                  BoxShadow(
                    color: colors.accentCyan.withValues(alpha: 0.22),
                    blurRadius: 12,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? colors.accentCyan
                        : colors.textSecondary.withValues(alpha: 0.4),
                  ),
                ),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 10.5,
                      weight: FontWeight.w700,
                      color: selected ? colors.accentCyan : colors.textPrimary,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppType.mono(
                size: 8.5,
                color: colors.textSecondary,
                height: 1.3,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _opacitySection(NeonColors colors) {
    final int percent = (_settings.uiOpacity * 100).round();
    return _section(
      colors: colors,
      title: 'ПРОЗРАЧНОСТЬ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'ПЛОТНОСТЬ ПАНЕЛЕЙ',
          subtitle: 'ОТ 40% ДО 100% ДЛЯ КАРТОЧЕК, МИНИ-ПЛЕЕРА И ФОНА',
          trailing: Text(
            '$percent%',
            style: AppType.pixel(size: 20, color: colors.accentCyan),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 2, 12, 10),
          child: SliderTheme(
            data: _sliderTheme(colors),
            child: Slider(
              value: _settings.uiOpacity,
              min: AppSettings.uiOpacityMin,
              max: AppSettings.uiOpacityMax,
              divisions: 12,
              onChanged: (double value) =>
                  unawaited(_settings.setUiOpacity(value)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _fontSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'ШРИФТ ИНТЕРФЕЙСА',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppFontPreset.values.map((AppFontPreset preset) {
              final bool selected = _settings.fontPreset == preset;
              return _chip(
                colors: colors,
                label: _fontLabel(preset),
                selected: selected,
                onTap: () => unawaited(_settings.setFontPreset(preset)),
              );
            }).toList(growable: false),
          ),
        ),
      ],
    );
  }

  Widget _coverSizeSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'РАЗМЕР ОБЛОЖКИ В ПЛЕЕРЕ',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: CoverSizePreset.values.map((CoverSizePreset preset) {
              final bool selected = _settings.coverSize == preset;
              return _chip(
                colors: colors,
                label: _coverSizeLabel(preset),
                selected: selected,
                onTap: () => unawaited(_settings.setCoverSize(preset)),
              );
            }).toList(growable: false),
          ),
        ),
      ],
    );
  }

  // --- Tab 2: БИБЛИОТЕКА ---

  Widget _libraryActionsSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'ОБНОВЛЕНИЕ И КЭШ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'ИНКРЕМЕНТАЛЬНОЕ СКАНИРОВАНИЕ',
          subtitle: 'ОБНОВИТЬ НОВЫЕ И ИЗМЕНЁННЫЕ ТРЕКИ БЕЗ ПОЛНОГО ПЕРЕСКАНА',
          trailing: TerminalButton(
            label: '[ СКАНИРОВАТЬ ]',
            compact: true,
            onPressed: _busy ? null : _runIncrementalScan,
          ),
        ),
        _row(
          colors: colors,
          label: 'КЭШ СКАНИРОВАНИЯ И ОБЛОЖЕК',
          subtitle: 'СБРОСИТЬ КЭШ МЕДИАТЕКИ И ОБЛОЖЕК',
          trailing: TerminalButton(
            label: '[ ОЧИСТИТЬ ]',
            compact: true,
            onPressed: _busy ? null : _resetScanCache,
          ),
          last: true,
        ),
      ],
    );
  }

  Widget _libraryFoldersSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'ПАПКИ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'ПАПКА БИБЛИОТЕКИ',
          subtitle: _desktopPlatform
              ? (_settings.libraryDirectory ?? 'ПОИСК ПО УМОЛЧАНИЮ (Music)')
              : 'МЕДИАТЕКА ANDROID',
          trailing: _desktopPlatform
              ? TerminalButton(
                  label: '[ ВЫБРАТЬ ]',
                  compact: true,
                  onPressed: _busy ? null : _chooseLibraryDirectory,
                )
              : null,
        ),
        _row(
          colors: colors,
          label: 'ПАПКА ЗАГРУЗОК',
          subtitle: _downloadPath.isEmpty ? 'НЕ ОПРЕДЕЛЕНА' : _downloadPath,
          trailing: _desktopPlatform
              ? TerminalButton(
                  label: '[ ВЫБРАТЬ ]',
                  compact: true,
                  onPressed: _busy ? null : _chooseDownloadDirectory,
                )
              : null,
          last: true,
        ),
      ],
    );
  }

  // --- Tab 3: СИСТЕМА ---

  Widget _notificationSection(NeonColors colors) {
    const List<(NotificationButton, String, String)> buttons =
        <(NotificationButton, String, String)>[
      (NotificationButton.previous, 'ПРЕДЫДУЩИЙ ТРЕК', 'Кнопка «назад» в шторке'),
      (NotificationButton.next, 'СЛЕДУЮЩИЙ ТРЕК', 'Кнопка «вперёд» в шторке'),
      (NotificationButton.favorite, 'ИЗБРАННОЕ ♥', 'Кнопка лайка в шторке (как в ЯМ / Spotify)'),
      (NotificationButton.shuffle, 'ПЕРЕМЕШИВАНИЕ', 'Кнопка shuffle в шторке (без перезапуска трека)'),
      (NotificationButton.repeat, 'ПОВТОР', 'Кнопка repeat в шторке'),
    ];

    final bool sessionOk = MediaSessionDiagnostics.initialized;
    final String? sessionErr = MediaSessionDiagnostics.lastError;
    final String sessionText = sessionOk
        ? 'АКТИВНА'
        : sessionErr != null
            ? 'ОШИБКА: $sessionErr'
            : (_isAndroid ? 'НЕ ЗАПУЩЕНА' : 'DESKTOP');
    final String focusText =
        MediaSessionDiagnostics.audioFocusActive ? 'OK' : 'ОЖИДАНИЕ';
    final bool notifGranted = _notificationPermission?.isGranted == true;

    return _section(
      colors: colors,
      title: 'ШТОРКА',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: colors.bgOverlay.withValues(alpha: 0.55),
              border: Border.all(
                color: sessionOk
                    ? colors.accentCyan.withValues(alpha: 0.35)
                    : colors.accentPink.withValues(alpha: 0.45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'ДИАГНОСТИКА ШТОРКИ',
                  style: AppType.mono(
                    size: 9,
                    color: colors.accentCyan,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'МЕДИА-СЕССИЯ: $sessionText',
                        style: AppType.mono(
                          size: 10.5,
                          color: sessionOk
                              ? colors.textPrimary
                              : colors.accentPink,
                          height: 1.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        border: Border.all(
                          color: MediaSessionDiagnostics.audioFocusActive
                              ? colors.accentCyan.withValues(alpha: 0.7)
                              : colors.hairline,
                        ),
                      ),
                      child: Text(
                        'AUDIO FOCUS: $focusText',
                        style: AppType.mono(
                          size: 8.5,
                          color: MediaSessionDiagnostics.audioFocusActive
                              ? colors.accentCyan
                              : colors.textSecondary,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_isAndroid) ...<Widget>[
                  const SizedBox(height: 8),
                  Container(height: 1, color: colors.hairline),
                  const SizedBox(height: 8),
                  Text(
                    'УВЕДОМЛЕНИЯ: ${notifGranted ? 'РАЗРЕШЕНЫ' : 'ЗАПРЕЩЕНЫ'}',
                    style: AppType.mono(
                      size: 10.5,
                      color: notifGranted
                          ? colors.accentCyan
                          : colors.accentPink,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'НА HYPEROS ВКЛЮЧИТЕ УВЕДОМЛЕНИЯ И АВТОЗАПУСК В НАСТРОЙКАХ ОС',
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: <Widget>[
                      TerminalButton(
                        label: '[ РАЗРЕШИТЬ ]',
                        compact: true,
                        filled: !notifGranted,
                        onPressed:
                            _busy ? null : _requestNotificationPermission,
                      ),
                      TerminalButton(
                        label: '[ НАСТРОЙКИ ОС ]',
                        compact: true,
                        accent: colors.accentPink,
                        onPressed: _busy ? null : _openOsSettings,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
        Container(
          height: 1,
          margin: const EdgeInsets.symmetric(horizontal: 14),
          color: colors.hairline,
        ),
        for (int i = 0; i < buttons.length; i++)
          _switchRow(
            colors: colors,
            label: buttons[i].$2,
            subtitle: buttons[i].$3,
            value: _settings.notificationButtonEnabled(buttons[i].$1),
            onChanged: (bool value) => unawaited(
              _settings.setNotificationButton(buttons[i].$1, value),
            ),
            last: i == buttons.length - 1,
          ),
      ],
    );
  }

  Widget _overlaySection(NeonColors colors) {
    final OverlayStatus overlayStatus = OverlayController.instance.status.value;
    final String statusLabel = switch (overlayStatus) {
      OverlayStatus.visible => 'АКТИВЕН',
      OverlayStatus.hidden => 'РАЗРЕШЁН',
      OverlayStatus.permissionMissing => 'НЕТ РАЗРЕШЕНИЯ',
      OverlayStatus.unsupported => 'НЕДОСТУПЕН',
    };

    return _section(
      colors: colors,
      title: 'DYNAMIC ISLAND // ОВЕРЛЕЙ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'ПОВЕРХ ДРУГИХ ОКОН',
          subtitle:
              '$statusLabel // ВЕРХНИЙ DYNAMIC ISLAND ПОЯВЛЯЕТСЯ ПРИ СВОРАЧИВАНИИ И АВТОМАТИЧЕСКИ СКРЫВАЕТСЯ ПРИ ЗАКРЫТИИ ПРИЛОЖЕНИЯ.',
          trailing: TerminalButton(
            label: '[ РАЗРЕШИТЬ ]',
            compact: true,
            onPressed: _busy ? null : _requestOverlayPermission,
          ),
        ),
        _switchRow(
          colors: colors,
          label: 'КАСТОМНЫЙ ОСТРОВОК ПРИ СВОРАЧИВАНИИ',
          subtitle:
              'ВЫКЛЮЧЕН ПО УМОЛЧАНИЮ: НА HYPEROS / ANDROID 16 УЖЕ РАБОТАЕТ СИСТЕМНЫЙ ОСТРОВОК ОТ ШТОРКИ (ЧТОБЫ НЕ БЫЛО ДВУХ ОСТРОВКОВ)',
          value: _settings.overlayAutoShow,
          onChanged: (bool value) =>
              unawaited(_settings.setOverlayAutoShow(value)),
          last: true,
        ),
      ],
    );
  }

  Widget _aboutSection(NeonColors colors) {
    final Map<String, int>? stats = _stats;
    return _section(
      colors: colors,
      title: 'О ПРИЛОЖЕНИИ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'ПРОСЛУШИВАНИЙ',
          subtitle: 'ЗАПИСИ В ИСТОРИИ',
          trailing: Text(
            stats == null ? '--' : '${stats['plays']}',
            style: AppType.pixel(size: 18, color: colors.accentCyan),
          ),
        ),
        _row(
          colors: colors,
          label: 'ИЗБРАННОЕ',
          subtitle: 'ТРЕКОВ В ИЗБРАННОМ',
          trailing: Text(
            stats == null ? '--' : '${stats['favorites']}',
            style: AppType.pixel(size: 18, color: colors.accentPink),
          ),
        ),
        _row(
          colors: colors,
          label: 'ПЛЕЙЛИСТЫ',
          subtitle: 'ПЛЕЙЛИСТОВ / ТРЕКОВ В НИХ',
          trailing: Text(
            stats == null
                ? '--'
                : '${stats['playlists']} / ${stats['playlistTracks']}',
            style: AppType.pixel(size: 18, color: colors.accentCyan),
          ),
        ),
        _row(
          colors: colors,
          label: 'СБРОС НАСТРОЕК',
          subtitle: 'ВСЕ ПАРАМЕТРЫ ВЕРНУТСЯ К ЗАВОДСКИМ',
          trailing: TerminalButton(
            label: '[ RESET ]',
            compact: true,
            onPressed: _busy ? null : _resetSettings,
          ),
          last: true,
        ),
      ],
    );
  }

  static String _variantLabel(AppThemeVariant variant) {
    return switch (variant) {
      AppThemeVariant.dark => 'DARK',
      AppThemeVariant.crt => 'CRT',
      AppThemeVariant.daycore => 'DAYCORE',
      AppThemeVariant.blackwall => 'BLACKWALL',
    };
  }

  static Color _variantSwatch(
    AppThemeVariant variant,
    ThemeIntensity intensity,
  ) {
    return AppTheme.colorsFor(variant, intensity: intensity).accentCyan;
  }

  static String _eqLabel(EqualizerPreset preset) {
    return switch (preset) {
      EqualizerPreset.flat => 'FLAT',
      EqualizerPreset.bass => 'BASS',
      EqualizerPreset.vocal => 'VOCAL',
    };
  }

  static String _fontLabel(AppFontPreset preset) {
    return switch (preset) {
      AppFontPreset.shareTechMono => 'SHARE TECH',
      AppFontPreset.jetBrainsMono => 'JETBRAINS',
      AppFontPreset.firaCode => 'FIRA CODE',
      AppFontPreset.systemMono => 'SYSTEM',
    };
  }

  static String _coverSizeLabel(CoverSizePreset preset) {
    return switch (preset) {
      CoverSizePreset.compact => 'КОМПАКТ',
      CoverSizePreset.medium => 'СРЕДНЯЯ',
      CoverSizePreset.large => 'БОЛЬШАЯ',
    };
  }
}
