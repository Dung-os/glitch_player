import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import 'terminal_button.dart';

/// Cyberdeck visual customization & gestures BottomSheet ("Кибер-мастерская").
class CyberWorkshopSheet extends StatefulWidget {
  const CyberWorkshopSheet({
    super.key,
    this.service,
    this.onPickBackdrop,
  });

  /// Service instance to read and update. Defaults to [CyberWorkshopService.instance].
  final CyberWorkshopService? service;

  /// Optional override for picking a wallpaper path (primarily for tests).
  final Future<String?> Function()? onPickBackdrop;

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => const CyberWorkshopSheet(),
    );
  }

  @override
  State<CyberWorkshopSheet> createState() => _CyberWorkshopSheetState();
}

class _CyberWorkshopSheetState extends State<CyberWorkshopSheet> {
  String? _statusMessage;
  bool _statusIsError = false;

  CyberWorkshopService get _service =>
      widget.service ?? CyberWorkshopService.instance;

  void _setStatus(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<void> _pickWallpaper() async {
    try {
      String? selectedPath;
      if (widget.onPickBackdrop != null) {
        selectedPath = await widget.onPickBackdrop!();
      } else {
        const XTypeGroup imageGroup = XTypeGroup(
          label: 'Изображения',
          extensions: <String>['png', 'jpg', 'jpeg', 'webp'],
        );
        final XFile? file = await openFile(
          acceptedTypeGroups: const <XTypeGroup>[imageGroup],
        );
        selectedPath = file?.path;
      }

      if (selectedPath == null || selectedPath.trim().isEmpty) return;
      await _service.setCustomBackdropPath(selectedPath);
      _setStatus('ОБОИ ПРИМЕНЕНЫ // ${p.basename(selectedPath)}');
    } catch (_) {
      _setStatus('НЕ УДАЛОСЬ ВЫБРАТЬ ФАЙЛ ОБОЕВ', isError: true);
    }
  }

  Future<void> _clearWallpaper() async {
    await _service.setCustomBackdropPath(null);
    _setStatus('ОБОИ СБРОШЕНЫ');
  }

  Future<void> _exportJson() async {
    try {
      final String encoded = _service.exportPresetJson();
      await Clipboard.setData(ClipboardData(text: encoded));
      _setStatus('ПРЕСЕТ СКОПИРОВАН В БУФЕР (JSON)');
    } catch (_) {
      _setStatus('ОШИБКА КОПИРОВАНИЯ В БУФЕР', isError: true);
    }
  }

  Future<void> _importJson() async {
    try {
      final ClipboardData? clip = await Clipboard.getData(Clipboard.kTextPlain);
      final String raw = clip?.text ?? '';
      if (raw.trim().isEmpty) {
        _setStatus('БУФЕР ОБМЕНА ПУСТ', isError: true);
        return;
      }
      final bool applied = await _service.importPresetJson(raw);
      if (applied) {
        _setStatus('ПРЕСЕТ ПРИМЕНЁН ИЗ БУФЕРА');
      } else {
        _setStatus('ОШИБКА: НЕКОРРЕКТНЫЙ ФОРМАТ JSON', isError: true);
      }
    } catch (_) {
      _setStatus('НЕ УДАЛОСЬ ПРОЧИТАТЬ БУФЕР', isError: true);
    }
  }

  Future<void> _resetDefaults() async {
    await _service.resetToDefaults();
    _setStatus('НАСТРОЙКИ МАСТЕРСКОЙ СБРОШЕНЫ');
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.86;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: colors.bgOverlay,
          border: Border(
            top: BorderSide(color: colors.accentCyan, width: 1.4),
            left: BorderSide(color: colors.hairline),
            right: BorderSide(color: colors.hairline),
          ),
        ),
        child: ListenableBuilder(
          listenable: _service,
          builder: (BuildContext context, _) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _buildHeader(colors),
                Container(height: 1, color: colors.hairline),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (_statusMessage != null) ...<Widget>[
                          _buildStatusBanner(colors),
                          const SizedBox(height: 12),
                        ],
                        _buildSectionTitle(colors, '// ОФОРМЛЕНИЕ И ФОН'),
                        const SizedBox(height: 8),
                        _buildToggleTile(
                          colors: colors,
                          icon: Icons.palette_outlined,
                          title: 'АДАПТИВНЫЙ АКЦЕНТ ОБЛОЖКИ',
                          subtitle:
                              'Подстраивает неон плеера под доминантный цвет обложки',
                          value: _service.adaptiveCoverAccent,
                          onChanged: (bool v) =>
                              _service.setAdaptiveCoverAccent(v),
                        ),
                        const SizedBox(height: 10),
                        _buildBackdropPicker(colors),
                        const SizedBox(height: 10),
                        _buildSegmentCard<BackgroundBlurLevel>(
                          colors: colors,
                          icon: Icons.blur_on,
                          title: 'РАЗМЫТИЕ ФОНА',
                          values: BackgroundBlurLevel.values,
                          selected: _service.backdropBlur,
                          labelOf: (BackgroundBlurLevel v) => v.label,
                          onSelected: (BackgroundBlurLevel v) =>
                              _service.setBackdropBlur(v),
                        ),
                        const SizedBox(height: 16),
                        _buildSectionTitle(colors, '// ИНТЕРФЕЙС И ЖЕСТЫ'),
                        const SizedBox(height: 8),
                        _buildSegmentCard<MiniPlayerStyle>(
                          colors: colors,
                          icon: Icons.view_stream_outlined,
                          title: 'СТИЛЬ МИНИ-ПЛЕЕРА',
                          values: MiniPlayerStyle.values,
                          selected: _service.miniPlayerStyle,
                          labelOf: (MiniPlayerStyle v) => v.label,
                          onSelected: (MiniPlayerStyle v) =>
                              _service.setMiniPlayerStyle(v),
                        ),
                        const SizedBox(height: 10),
                        _buildToggleTile(
                          colors: colors,
                          icon: Icons.swipe_outlined,
                          title: 'ЖЕСТЫ НА ОБЛОЖКЕ',
                          subtitle:
                              'Свайп влево/вправо меняет трек, вниз — закрывает экран',
                          value: _service.swipeGesturesEnabled,
                          onChanged: (bool v) =>
                              _service.setSwipeGesturesEnabled(v),
                        ),
                        const SizedBox(height: 10),
                        _buildToggleTile(
                          colors: colors,
                          icon: Icons.vertical_align_bottom,
                          title: 'СВОРАЧИВАЕМАЯ НИЖНЯЯ ПАНЕЛЬ',
                          subtitle:
                              'Скрывает панель навигации при прокрутке списков',
                          value: _service.collapsibleBottomBar,
                          onChanged: (bool v) =>
                              _service.setCollapsibleBottomBar(v),
                        ),
                        const SizedBox(height: 16),
                        _buildSectionTitle(colors, '// ПРЕСЕТЫ (JSON)'),
                        const SizedBox(height: 8),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: TerminalButton(
                                label: '[ ЭКСПОРТ JSON ]',
                                compact: true,
                                filled: false,
                                onPressed: _exportJson,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TerminalButton(
                                label: '[ ИМПОРТ JSON ]',
                                compact: true,
                                filled: false,
                                accent: colors.accentPink,
                                onPressed: _importJson,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TerminalButton(
                          label: '[ СБРОСИТЬ МАСТЕРСКУЮ ]',
                          compact: true,
                          accent: colors.textSecondary,
                          onPressed: _resetDefaults,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      child: Row(
        children: <Widget>[
          Icon(Icons.auto_fix_high, size: 18, color: colors.accentCyan),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '// КИБЕР-МАСТЕРСКАЯ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 12,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'КАСТОМИЗАЦИЯ // ЖЕСТЫ // МИНИ-ПЛЕЕР',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 8.5,
                    color: colors.textSecondary,
                    letterSpacing: 1.0,
                  ),
                ),
              ],
            ),
          ),
          TerminalIconButton(
            icon: Icons.close,
            tooltip: 'Закрыть',
            size: 32,
            iconSize: 16,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(NeonColors colors) {
    final Color accent = _statusIsError ? colors.accentPink : colors.accentCyan;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.1),
        border: Border.all(color: accent.withValues(alpha: 0.65)),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            _statusIsError ? Icons.error_outline : Icons.check_circle_outline,
            size: 14,
            color: accent,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _statusMessage!,
              style: AppType.mono(
                size: 9.5,
                color: accent,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(NeonColors colors, String text) {
    return Text(
      text,
      style: AppType.mono(
        size: 9.5,
        weight: FontWeight.w700,
        color: colors.accentCyan,
        letterSpacing: 1.4,
      ),
    );
  }

  Widget _buildToggleTile({
    required NeonColors colors,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      onTap: () => onChanged(!value),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: value
              ? colors.accentCyan.withValues(alpha: 0.08)
              : colors.bgOverlay.withValues(alpha: 0.6),
          border: Border.all(
            color: value
                ? colors.accentCyan.withValues(alpha: 0.55)
                : colors.hairline,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 18,
              color: value ? colors.accentCyan : colors.textSecondary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: AppType.mono(
                      size: 10,
                      weight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: 0.7,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppType.mono(
                      size: 9,
                      color: colors.textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: colors.onAccent,
              activeTrackColor: colors.accentCyan,
              inactiveThumbColor: colors.textSecondary,
              inactiveTrackColor: colors.hairline,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackdropPicker(NeonColors colors) {
    final String? path = _service.customBackdropPath;
    final String display = path == null ? 'НЕ ВЫБРАНО' : p.basename(path);

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.6),
        border: Border.all(
          color: path != null
              ? colors.accentCyan.withValues(alpha: 0.5)
              : colors.hairline,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.wallpaper_outlined,
                size: 18,
                color: path != null ? colors.accentCyan : colors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'ПОЛЬЗОВАТЕЛЬСКИЕ ОБОИ',
                      style: AppType.mono(
                        size: 10,
                        weight: FontWeight.w700,
                        color: colors.textPrimary,
                        letterSpacing: 0.7,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      display,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppType.mono(
                        size: 9,
                        color: path != null
                            ? colors.accentCyan
                            : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: TerminalButton(
                  label: '[ ВЫБРАТЬ ОБОИ ]',
                  compact: true,
                  onPressed: _pickWallpaper,
                ),
              ),
              const SizedBox(width: 8),
              TerminalButton(
                label: '[ ОЧИСТИТЬ ]',
                compact: true,
                accent: colors.accentPink,
                onPressed: path == null ? null : _clearWallpaper,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentCard<T>({
    required NeonColors colors,
    required IconData icon,
    required String title,
    required List<T> values,
    required T selected,
    required String Function(T) labelOf,
    required ValueChanged<T> onSelected,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.6),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 17, color: colors.accentCyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: AppType.mono(
                    size: 10,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              for (int i = 0; i < values.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: _buildSegmentOption(
                    colors: colors,
                    label: labelOf(values[i]),
                    active: values[i] == selected,
                    onTap: () => onSelected(values[i]),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSegmentOption({
    required NeonColors colors,
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.16)
              : Colors.transparent,
          border: Border.all(
            color: active ? colors.accentCyan : colors.hairline,
          ),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            style: AppType.mono(
              size: 9.5,
              weight: active ? FontWeight.w700 : FontWeight.w400,
              color: active ? colors.accentCyan : colors.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
        ),
      ),
    );
  }
}
