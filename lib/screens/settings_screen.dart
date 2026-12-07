import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/app_settings.dart';
import '../services/db_helper.dart';
import '../services/download_service.dart';
import '../services/library_cache_service.dart';
import '../services/overlay_service.dart';
import '../theme/app_theme.dart';
import '../theme/theme_controller.dart';
import '../widgets/atmosphere.dart';
import '../widgets/terminal_button.dart';

/// `[ SETTINGS ]` — внешний вид, аудио, библиотека и кнопки шторки.
///
/// Every row writes straight to [AppSettings], so the values survive a restart
/// without a separate "save" step. Rows that only make sense on one platform
/// say so instead of pretending to work.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.themeController});

  final ThemeController themeController;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final AppSettings _settings = AppSettings.instance;

  Map<String, int>? _stats;
  String _downloadPath = '';
  bool _busy = false;

  static bool get _desktopPlatform =>
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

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
    if (!mounted) return;
    setState(() {
      _downloadPath = downloadPath;
      _stats = stats;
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
              size: 10,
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
    final String? directory = await getDirectoryPath(
      confirmButtonText: 'ВЫБРАТЬ',
    );
    return directory;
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

  Future<void> _resetScanCache() async {
    await _run(() async {
      await LibraryCacheService.clearAll();
      _toast('КЭШ СКАНИРОВАНИЯ ОЧИЩЕН');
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const AtmosphereBackground(),
          SafeArea(
            child: AnimatedBuilder(
              animation: Listenable.merge(<Listenable>[widget.themeController, _settings]),
              builder: (BuildContext context, Widget? _) {
                final NeonColors palette = context.neonColors;
                return Column(
                  children: <Widget>[
                    _header(palette),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                        children: <Widget>[
                          _themeSection(palette),
                          _audioSection(palette),
                          _librarySection(palette),
                          if (OverlayService.isSupported) _overlaySection(palette),
                          _notificationSection(palette),
                          _aboutSection(palette),
                        ],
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
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 10),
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
                        color: colors.accentCyan.withValues(alpha: 0.25),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  _busy ? 'WRITING...' : 'SYSTEM CONFIGURATION // 設定',
                  style: AppType.mono(
                    size: 8,
                    color: colors.accentPink.withValues(alpha: 0.75),
                    letterSpacing: 1.4,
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

  // --- секции ---

  Widget _section({
    required NeonColors colors,
    required String title,
    required List<Widget> children,
  }) {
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
                  size: 9,
                  color: colors.accentCyan,
                  letterSpacing: 1.6,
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
              color: colors.bgOverlay.withValues(alpha: 0.35),
            ),
            child: Column(children: children),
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
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: AppType.mono(size: 11, color: colors.textPrimary),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 8,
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
            margin: const EdgeInsets.symmetric(horizontal: 12),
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

  Widget _stepper({
    required NeonColors colors,
    required int value,
    required VoidCallback? onDecrease,
    required VoidCallback? onIncrease,
    bool last = false,
  }) {
    return _row(
      colors: colors,
      label: '$value С',
      subtitle: 'ДЛИНА ЗАТУХАНИЯ',
      last: last,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          TerminalIconButton(
            icon: Icons.remove,
            tooltip: 'Decrease',
            size: 30,
            iconSize: 16,
            onPressed: onDecrease,
          ),
          const SizedBox(width: 6),
          TerminalIconButton(
            icon: Icons.add,
            tooltip: 'Increase',
            size: 30,
            iconSize: 16,
            onPressed: onIncrease,
          ),
        ],
      ),
    );
  }

  Widget _themeSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'ВНЕШНИЙ ВИД',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: AppThemeVariant.values.map((AppThemeVariant variant) {
              final bool selected = widget.themeController.variant == variant;
              return GestureDetector(
                onTap: () => widget.themeController.selectTheme(variant),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: selected
                        ? colors.accentCyan.withValues(alpha: 0.15)
                        : Colors.transparent,
                    border: Border.all(
                      color: selected ? colors.accentCyan : colors.hairline,
                    ),
                  ),
                  child: Text(
                    _variantLabel(variant),
                    style: AppType.mono(
                      size: 9,
                      color: selected ? colors.accentCyan : colors.textSecondary,
                      letterSpacing: 1,
                    ),
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ),
      ],
    );
  }

  Widget _audioSection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'АУДИО',
      children: <Widget>[
        _switchRow(
          colors: colors,
          label: 'CROSSFADE',
          subtitle: 'ПЛАВНОЕ ЗАТУХАНИЕ В КОНЦЕ ТРЕКА',
          value: _settings.crossfadeEnabled,
          onChanged: (bool value) => unawaited(_settings.setCrossfadeEnabled(value)),
        ),
        _stepper(
          colors: colors,
          value: _settings.crossfadeSeconds,
          onDecrease: _settings.crossfadeSeconds <= AppSettings.crossfadeMinSeconds
              ? null
              : () => unawaited(
                  _settings.setCrossfadeSeconds(_settings.crossfadeSeconds - 1)),
          onIncrease: _settings.crossfadeSeconds >= AppSettings.crossfadeMaxSeconds
              ? null
              : () => unawaited(
                  _settings.setCrossfadeSeconds(_settings.crossfadeSeconds + 1)),
        ),
        _switchRow(
          colors: colors,
          label: 'GAPLESS',
          subtitle: 'СКЛЕЙКА ТРЕКОВ БЕЗ ПАУЗЫ',
          value: _settings.gaplessEnabled,
          onChanged: (bool value) => unawaited(_settings.setGaplessEnabled(value)),
          last: true,
        ),
      ],
    );
  }

  Widget _librarySection(NeonColors colors) {
    return _section(
      colors: colors,
      title: 'БИБЛИОТЕКА',
      children: <Widget>[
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
        ),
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
          label: 'КЭШ СКАНИРОВАНИЯ',
          subtitle: 'СБРОС УСКОРЯЕТ ПОВТОРНЫЙ ПОИСК ТРЕКОВ',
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
      title: 'ОВЕРЛЕЙ',
      children: <Widget>[
        _row(
          colors: colors,
          label: 'ПОВЕРХ ДРУГИХ ОКОН',
          subtitle: '$statusLabel // Xiaomi/Poco: включите АВТОЗАПУСК',
          trailing: TerminalButton(
            label: '[ РАЗРЕШИТЬ ]',
            compact: true,
            onPressed: _busy ? null : _requestOverlayPermission,
          ),
        ),
        _switchRow(
          colors: colors,
          label: 'ПОКАЗЫВАТЬ В ФОНЕ',
          subtitle: 'ОСТРОВОК ПОЯВЛЯЕТСЯ ПРИ СВЁРНУТОМ ПРИЛОЖЕНИИ',
          value: _settings.overlayAutoShow,
          onChanged: (bool value) => unawaited(_settings.setOverlayAutoShow(value)),
          last: true,
        ),
      ],
    );
  }

  Widget _notificationSection(NeonColors colors) {
    const List<(NotificationButton, String, String)> buttons =
        <(NotificationButton, String, String)>[
      (NotificationButton.previous, 'ПРЕДЫДУЩИЙ ТРЕК', 'Кнопка «назад» в шторке'),
      (NotificationButton.next, 'СЛЕДУЮЩИЙ ТРЕК', 'Кнопка «вперёд» в шторке'),
      (NotificationButton.shuffle, 'ПЕРЕМЕШИВАНИЕ', 'Кнопка shuffle в шторке'),
      (NotificationButton.repeat, 'ПОВТОР', 'Кнопка repeat в шторке'),
    ];

    return _section(
      colors: colors,
      title: 'ШТОРКА',
      children: <Widget>[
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
}
