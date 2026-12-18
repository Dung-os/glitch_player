import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../services/cyber_workshop_service.dart';
import '../theme/app_theme.dart';
import 'terminal_button.dart';

/// 5-Tab Dotify-grade Cyber Visual Studio ("Кибер-мастерская").
class CyberWorkshopSheet extends StatefulWidget {
  const CyberWorkshopSheet({
    super.key,
    this.service,
    this.onPickBackdrop,
  });

  /// Service instance to read and update. Defaults to [CyberWorkshopService.instance].
  final CyberWorkshopService? service;

  /// Optional override for picking an image file path (primarily for tests).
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
  static const List<String> _tabLabels = <String>[
    '[ КАСТОМ ]',
    '[ ВИД ]',
    '[ ПЛЕЕР ]',
    '[ МИНИ ]',
    '[ ЖЕСТЫ ]',
  ];

  int _tabIndex = 0;
  String? _selectedLibraryPath;
  String? _statusMessage;
  bool _statusIsError = false;
  bool _previewPlaying = true;

  CyberWorkshopService get _service =>
      widget.service ?? CyberWorkshopService.instance;

  void _setStatus(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<String?> _pickIntoLibrary() async {
    try {
      if (widget.onPickBackdrop != null) {
        final String? raw = await widget.onPickBackdrop!();
        if (raw == null || raw.trim().isEmpty) return null;
        if (File(raw).existsSync()) {
          return await _service.importFileToLibrary(raw) ?? raw;
        }
        return raw;
      }
      return await _service.pickAndImportImage();
    } catch (_) {
      _setStatus('НЕ УДАЛОСЬ ОТКРЫТЬ ГАЛЕРЕЮ', isError: true);
      return null;
    }
  }

  Future<void> _onAddToGallery() async {
    final String? imported = await _pickIntoLibrary();
    if (imported == null) return;
    if (mounted) {
      setState(() => _selectedLibraryPath = imported);
    }
    _setStatus('ДОБАВЛЕНО В БИБЛИОТЕКУ // ${p.basename(imported)}');
  }

  Future<void> _onSlotTap(VisualSlot slot) async {
    final String? current = _service.pathForSlot(slot);
    if (current != null) {
      await _service.assignSlot(slot, null);
      _setStatus('СЛОТ ОЧИЩЕН // ${slot.label.toUpperCase()}');
      return;
    }

    final String? imported = await _pickIntoLibrary();
    if (imported == null) return;
    await _service.assignSlot(slot, imported);
    if (mounted) {
      setState(() => _selectedLibraryPath = imported);
    }
    _setStatus('${slot.label.toUpperCase()} // АКТИВНО');
  }

  Future<void> _cycleSeekbarStyle() async {
    const List<SeekbarStyle> all = SeekbarStyle.values;
    final int nextIndex = (all.indexOf(_service.seekbarStyle) + 1) % all.length;
    final SeekbarStyle next = all[nextIndex];
    await _service.setSeekbarStyle(next);
    _setStatus('ПОЛЗУНОК // ${next.label.toUpperCase()}');
  }

  Future<void> _assignSelectedToSlot(VisualSlot slot) async {
    final String? path = _selectedLibraryPath;
    if (path == null) return;
    final bool alreadyAssigned = _service.pathForSlot(slot) == path;
    await _service.assignSlot(slot, alreadyAssigned ? null : path);
    _setStatus(
      alreadyAssigned
          ? 'СНЯТО // ${slot.label.toUpperCase()}'
          : '${slot.label.toUpperCase()} // НАЗНАЧЕНО',
    );
  }

  Future<void> _removeSelectedFromLibrary() async {
    final String? path = _selectedLibraryPath;
    if (path == null) return;
    await _service.removeImageFromLibrary(path);
    if (mounted) {
      setState(() => _selectedLibraryPath = null);
    }
    _setStatus('ИЗОБРАЖЕНИЕ УДАЛЕНО ИЗ БИБЛИОТЕКИ');
  }

  Future<void> _promptSavePreset() async {
    final TextEditingController controller = TextEditingController();
    final NeonColors colors = context.neonColors;

    final String? name = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: colors.bgOverlay,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.zero,
            side: BorderSide(color: colors.accentCyan, width: 1.2),
          ),
          title: Text(
            '// СОХРАНИТЬ ПРЕСЕТ',
            style: AppType.mono(
              size: 11.5,
              weight: FontWeight.w700,
              color: colors.textPrimary,
              letterSpacing: 1.1,
            ),
          ),
          content: TextField(
            controller: controller,
            autofocus: true,
            style: AppType.mono(size: 12, color: colors.textPrimary),
            decoration: InputDecoration(
              hintText: 'Например: Night City OLED',
              hintStyle: AppType.mono(size: 11, color: colors.textSecondary),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.zero,
                borderSide: BorderSide(color: colors.hairline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.zero,
                borderSide: BorderSide(color: colors.accentCyan),
              ),
              isDense: true,
            ),
            onSubmitted: (String v) => Navigator.of(dialogContext).pop(v),
          ),
          actions: <Widget>[
            TerminalButton(
              label: '[ ОТМЕНА ]',
              compact: true,
              accent: colors.textSecondary,
              onPressed: () => Navigator.of(dialogContext).pop(),
            ),
            TerminalButton(
              label: '[ СОХРАНИТЬ ]',
              compact: true,
              filled: true,
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text),
            ),
          ],
        );
      },
    );
    controller.dispose();
    if (name == null) return;

    final WorkshopPreset saved = await _service.saveNamedPreset(name);
    _setStatus('ПРЕСЕТ СОХРАНЁН // ${saved.name.toUpperCase()}');
  }

  Future<void> _applyPreset(WorkshopPreset preset) async {
    final bool ok = await _service.applyNamedPreset(preset.id);
    _setStatus(
      ok
          ? 'ПРЕСЕТ ПРИМЕНЁН // ${preset.name.toUpperCase()}'
          : 'НЕ УДАЛОСЬ ПРИМЕНИТЬ ПРЕСЕТ',
      isError: !ok,
    );
  }

  Future<void> _deletePreset(WorkshopPreset preset) async {
    await _service.deleteNamedPreset(preset.id);
    _setStatus('ПРЕСЕТ УДАЛЁН // ${preset.name.toUpperCase()}');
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
    if (mounted) {
      setState(() => _selectedLibraryPath = null);
    }
    _setStatus('НАСТРОЙКИ МАСТЕРСКОЙ СБРОШЕНЫ');
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double maxHeight = MediaQuery.sizeOf(context).height * 0.88;

    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: colors.bgOverlay,
          border: Border(
            top: BorderSide(color: colors.accentCyan, width: 1.5),
            left: BorderSide(color: colors.hairline),
            right: BorderSide(color: colors.hairline),
          ),
        ),
        child: ListenableBuilder(
          listenable: _service,
          builder: (BuildContext context, _) {
            final String? validSelected =
                _selectedLibraryPath != null &&
                        _service.visualLibraryPaths
                            .contains(_selectedLibraryPath)
                    ? _selectedLibraryPath
                    : null;

            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _buildHeader(colors),
                _buildTabBar(colors),
                Container(height: 1, color: colors.hairline),
                Flexible(
                  child: SingleChildScrollView(
                    key: ValueKey<int>(_tabIndex),
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (_statusMessage != null) ...<Widget>[
                          _buildStatusBanner(colors),
                          const SizedBox(height: 10),
                        ],
                        switch (_tabIndex) {
                          0 => _buildCustomTab(colors, validSelected),
                          1 => _buildAppearanceTab(colors),
                          2 => _buildPlayerTab(colors),
                          3 => _buildMiniTab(colors),
                          _ => _buildGesturesTab(colors),
                        },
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
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
      child: Row(
        children: <Widget>[
          Icon(Icons.auto_fix_high, size: 17, color: colors.accentCyan),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '// КИБЕР-МАСТЕРСКАЯ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 11.5,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  'VISUAL STUDIO // ОБОИ // ПЛЕЕР // МИНИ // ЖЕСТЫ',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 8,
                    color: colors.textSecondary,
                    letterSpacing: 0.9,
                  ),
                ),
              ],
            ),
          ),
          TerminalIconButton(
            icon: Icons.close,
            tooltip: 'Закрыть',
            size: 30,
            iconSize: 15,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(NeonColors colors) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < _tabLabels.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 4),
            Expanded(
              child: InkWell(
                onTap: () => setState(() => _tabIndex = i),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 7,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _tabIndex == i
                        ? colors.accentCyan.withValues(alpha: 0.16)
                        : Colors.transparent,
                    border: Border.all(
                      color: _tabIndex == i
                          ? colors.accentCyan
                          : colors.hairline,
                      width: _tabIndex == i ? 1.2 : 1.0,
                    ),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _tabLabels[i],
                      style: AppType.mono(
                        size: 8.5,
                        weight: _tabIndex == i
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: _tabIndex == i
                            ? colors.accentCyan
                            : colors.textSecondary,
                        letterSpacing: 0.6,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 0: [ КАСТОМ ]
  // ===========================================================================

  Widget _buildCustomTab(NeonColors colors, String? selectedLibraryPath) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildActiveSlotsCard(colors),
        const SizedBox(height: 8),
        _buildVisualLibraryCard(colors, selectedLibraryPath),
        const SizedBox(height: 8),
        _buildQuickProfileCard(colors),
        const SizedBox(height: 8),
        _buildPresetsCard(colors),
      ],
    );
  }

  Widget _buildActiveSlotsCard(NeonColors colors) {
    final bool hasAppBg = _service.appBackdropPath != null;
    final bool hasPlayerBg = _service.customBackdropPath != null;
    final bool hasDefaultCover = _service.defaultCoverPath != null;

    return _buildPanelCard(
      colors: colors,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _buildSectionHeader(colors, '// АКТИВНО', trailing: '4 СЛОТА'),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSlotTile(
                  colors: colors,
                  icon: Icons.wallpaper_outlined,
                  title: 'Фон приложения',
                  status: hasAppBg ? 'АКТИВНО ✓' : 'НЕ ЗАДАНО +',
                  active: hasAppBg,
                  onTap: () => _onSlotTap(VisualSlot.appBackdrop),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildSlotTile(
                  colors: colors,
                  icon: Icons.movie_filter_outlined,
                  title: 'Фон плеера',
                  status: hasPlayerBg ? 'АКТИВНО ✓' : 'НЕ ЗАДАНО +',
                  active: hasPlayerBg,
                  onTap: () => _onSlotTap(VisualSlot.playerBackdrop),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSlotTile(
                  colors: colors,
                  icon: Icons.album_outlined,
                  title: 'Обложка по умолчанию',
                  status: hasDefaultCover ? 'АКТИВНО ✓' : 'НЕ ЗАДАНО +',
                  active: hasDefaultCover,
                  onTap: () => _onSlotTap(VisualSlot.defaultCover),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildSlotTile(
                  colors: colors,
                  icon: Icons.graphic_eq,
                  title: 'Ползунок',
                  status: _service.seekbarStyle.label.toUpperCase(),
                  active: true,
                  onTap: _cycleSeekbarStyle,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSlotTile({
    required NeonColors colors,
    required IconData icon,
    required String title,
    required String status,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.1)
              : Colors.transparent,
          border: Border.all(
            color: active
                ? colors.accentCyan.withValues(alpha: 0.65)
                : colors.hairline,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 15,
              color: active ? colors.accentCyan : colors.textSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 8.5,
                      weight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 7.5,
                      color: active ? colors.accentCyan : colors.textSecondary,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVisualLibraryCard(
    NeonColors colors,
    String? selectedLibraryPath,
  ) {
    final List<String> paths = _service.visualLibraryPaths;

    return _buildPanelCard(
      colors: colors,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSectionHeader(
                  colors,
                  '// БИБЛИОТЕКА ФОНОВ',
                  trailing: '${paths.length}',
                ),
              ),
              const SizedBox(width: 8),
              TerminalButton(
                label: '[ + ГАЛЕРЕЯ ]',
                compact: true,
                filled: true,
                onPressed: _onAddToGallery,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (paths.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairline),
              ),
              child: Text(
                'ГАЛЕРЕЯ ПУСТА // НАЖМИТЕ [ + ГАЛЕРЕЯ ] ДЛЯ ИМПОРТА ОБОЕВ И ОБЛОЖЕК',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppType.mono(
                  size: 8,
                  color: colors.textSecondary,
                  height: 1.3,
                ),
              ),
            )
          else
            SizedBox(
              height: 64,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: paths.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int index) {
                  final String path = paths[index];
                  final bool selected = path == selectedLibraryPath;
                  final List<VisualSlot> slots = _service.slotsForPath(path);
                  final bool exists = File(path).existsSync();

                  return InkWell(
                    onTap: () {
                      setState(() {
                        _selectedLibraryPath = selected ? null : path;
                      });
                    },
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: colors.bgOverlay,
                        border: Border.all(
                          color: selected
                              ? colors.accentPink
                              : (slots.isNotEmpty
                                    ? colors.accentCyan
                                    : colors.hairline),
                          width: selected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          if (exists)
                            Image.file(
                              File(path),
                              fit: BoxFit.cover,
                              cacheWidth: 160,
                              errorBuilder: (_, __, ___) => Center(
                                child: Icon(
                                  Icons.broken_image_outlined,
                                  size: 18,
                                  color: colors.textSecondary,
                                ),
                              ),
                            )
                          else
                            Center(
                              child: Icon(
                                Icons.image_not_supported_outlined,
                                size: 18,
                                color: colors.textSecondary,
                              ),
                            ),
                          if (slots.isNotEmpty)
                            Positioned(
                              top: 2,
                              left: 2,
                              right: 2,
                              child: Wrap(
                                spacing: 2,
                                runSpacing: 2,
                                children: slots.map((VisualSlot slot) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 3,
                                      vertical: 1,
                                    ),
                                    color: colors.bgOverlay.withValues(
                                      alpha: 0.86,
                                    ),
                                    child: Text(
                                      slot.badge,
                                      style: AppType.mono(
                                        size: 7,
                                        weight: FontWeight.w700,
                                        color: colors.accentCyan,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          if (selectedLibraryPath != null) ...<Widget>[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: colors.accentCyan.withValues(alpha: 0.07),
                border: Border.all(
                  color: colors.accentCyan.withValues(alpha: 0.45),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    'ВЫБРАНО // ${p.basename(selectedLibraryPath)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 8,
                      color: colors.accentCyan,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TerminalButton(
                          label: '[ ФОН ПРИЛОЖЕНИЯ ]',
                          compact: true,
                          filled: _service.appBackdropPath ==
                              selectedLibraryPath,
                          onPressed: () =>
                              _assignSelectedToSlot(VisualSlot.appBackdrop),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TerminalButton(
                          label: '[ ФОН ПЛЕЕРА ]',
                          compact: true,
                          filled: _service.customBackdropPath ==
                              selectedLibraryPath,
                          onPressed: () =>
                              _assignSelectedToSlot(VisualSlot.playerBackdrop),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TerminalButton(
                          label: '[ ОБЛОЖКА ]',
                          compact: true,
                          filled: _service.defaultCoverPath ==
                              selectedLibraryPath,
                          onPressed: () =>
                              _assignSelectedToSlot(VisualSlot.defaultCover),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: TerminalButton(
                          label: '[ УДАЛИТЬ ]',
                          compact: true,
                          accent: colors.accentPink,
                          onPressed: _removeSelectedFromLibrary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Compact quick controls in Tab 0 for instant accent & mini-bar toggling
  /// while remaining 100% backward-compatible with legacy tests.
  Widget _buildQuickProfileCard(NeonColors colors) {
    return _buildPanelCard(
      colors: colors,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          InkWell(
            onTap: () =>
                _service.setAdaptiveCoverAccent(!_service.adaptiveCoverAccent),
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.palette_outlined,
                  size: 16,
                  color: _service.adaptiveCoverAccent
                      ? colors.accentCyan
                      : colors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'АДАПТИВНЫЙ АКЦЕНТ ОБЛОЖКИ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 9.5,
                      weight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                Switch(
                  value: _service.adaptiveCoverAccent,
                  onChanged: (bool v) => _service.setAdaptiveCoverAccent(v),
                  activeThumbColor: colors.onAccent,
                  activeTrackColor: colors.accentCyan,
                  inactiveThumbColor: colors.textSecondary,
                  inactiveTrackColor: colors.hairline,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSegmentOption(
                  colors: colors,
                  label: MiniPlayerStyle.full.label,
                  active: _service.miniPlayerStyle == MiniPlayerStyle.full,
                  onTap: () =>
                      _service.setMiniPlayerStyle(MiniPlayerStyle.full),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: _buildSegmentOption(
                  colors: colors,
                  label: MiniPlayerStyle.compact.label,
                  active: _service.miniPlayerStyle == MiniPlayerStyle.compact,
                  onTap: () =>
                      _service.setMiniPlayerStyle(MiniPlayerStyle.compact),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPresetsCard(NeonColors colors) {
    final List<WorkshopPreset> presets = _service.savedPresets;

    return _buildPanelCard(
      colors: colors,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: _buildSectionHeader(
                  colors,
                  '// ПРЕСЕТЫ',
                  trailing: '${presets.length}',
                ),
              ),
              const SizedBox(width: 8),
              TerminalButton(
                label: '[ + СОХРАНИТЬ ПРЕСЕТ ]',
                compact: true,
                onPressed: _promptSavePreset,
              ),
            ],
          ),
          if (presets.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            for (final WorkshopPreset preset in presets) ...<Widget>[
              Container(
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: colors.bgOverlay.withValues(alpha: 0.7),
                  border: Border.all(color: colors.hairline),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: InkWell(
                        onTap: () => _applyPreset(preset),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              preset.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 9.5,
                                weight: FontWeight.w700,
                                color: colors.textPrimary,
                              ),
                            ),
                            Text(
                              'НАЖМИТЕ ЧТОБЫ ПРИМЕНИТЬ',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppType.mono(
                                size: 7.5,
                                color: colors.accentCyan,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    TerminalButton(
                      label: '[ ПРИМЕНИТЬ ]',
                      compact: true,
                      onPressed: () => _applyPreset(preset),
                    ),
                    const SizedBox(width: 4),
                    TerminalIconButton(
                      icon: Icons.delete_outline,
                      tooltip: 'Удалить пресет',
                      size: 28,
                      iconSize: 15,
                      inactiveColor: colors.accentPink,
                      onPressed: () => _deletePreset(preset),
                    ),
                  ],
                ),
              ),
            ],
          ],
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: TerminalButton(
                  label: '[ ЭКСПОРТ JSON ]',
                  compact: true,
                  onPressed: _exportJson,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TerminalButton(
                  label: '[ ИМПОРТ JSON ]',
                  compact: true,
                  accent: colors.accentPink,
                  onPressed: _importJson,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TerminalButton(
            label: '[ СБРОСИТЬ МАСТЕРСКУЮ ]',
            compact: true,
            accent: colors.textSecondary,
            onPressed: _resetDefaults,
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 1: [ ВИД ]
  // ===========================================================================

  Widget _buildAppearanceTab(NeonColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildPanelCard(
          colors: colors,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSectionHeader(colors, '// СТЕКЛО И ФОН'),
              const SizedBox(height: 8),
              _buildSliderRow(
                colors: colors,
                label: 'ПРОЗРАЧНОСТЬ ПАНЕЛЕЙ (%)',
                valueText: '${(_service.glassOpacity * 100).round()}%',
                value: _service.glassOpacity,
                min: 0.15,
                max: 1.0,
                onChanged: (double v) => _service.setGlassOpacity(v),
              ),
              _buildSliderRow(
                colors: colors,
                label: 'РАЗМЫТИЕ СТЕКЛА (px)',
                valueText: '${_service.glassBlur.toStringAsFixed(0)} px',
                value: _service.glassBlur,
                min: 0.0,
                max: 24.0,
                onChanged: (double v) => _service.setGlassBlur(v),
              ),
              _buildSliderRow(
                colors: colors,
                label: 'РАЗМЫТИЕ ФОНА (px)',
                valueText: '${_service.backdropBlurPx.toStringAsFixed(0)} px',
                value: _service.backdropBlurPx,
                min: 0.0,
                max: 30.0,
                onChanged: (double v) => _service.setBackdropBlurPx(v),
              ),
              _buildSliderRow(
                colors: colors,
                label: 'ЗАТЕМНЕНИЕ ФОНА (%)',
                valueText: '${(_service.backdropDim * 100).round()}%',
                value: _service.backdropDim,
                min: 0.0,
                max: 0.85,
                onChanged: (double v) => _service.setBackdropDim(v),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildSectionHeader(colors, '// ОБЛОЖКИ И МЕТАДАННЫЕ'),
        const SizedBox(height: 6),
        _buildToggleTile(
          colors: colors,
          icon: Icons.cloud_download_outlined,
          title: 'АВТО-ОБЛОЖКИ ИЗ СЕТИ (DEEZER/ITUNES)',
          subtitle: 'Автоматически подгружает HD обложки для треков без арта',
          value: _service.autoFetchOnlineCovers,
          onChanged: (bool v) => _service.setAutoFetchOnlineCovers(v),
        ),
        const SizedBox(height: 8),
        _buildToggleTile(
          colors: colors,
          icon: Icons.palette_outlined,
          title: 'АДАПТИВНЫЙ ЦВЕТ ОБЛОЖКИ',
          subtitle: 'Подстраивает неоновый акцент плеера под палитру обложки',
          value: _service.adaptiveCoverAccent,
          onChanged: (bool v) => _service.setAdaptiveCoverAccent(v),
        ),
        const SizedBox(height: 8),
        _buildToggleTile(
          colors: colors,
          icon: Icons.label_outline,
          title: 'ПОКАЗЫВАТЬ ПЛОЩАДКИ (YT/SC/DZ)',
          subtitle: 'Отображает бейджи источника на онлайн-треках и в поиске',
          value: _service.showPlatformBadges,
          onChanged: (bool v) => _service.setShowPlatformBadges(v),
        ),
      ],
    );
  }

  Widget _buildSliderRow({
    required NeonColors colors,
    required String label,
    required String valueText,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 9,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                valueText,
                style: AppType.mono(
                  size: 9.5,
                  weight: FontWeight.w700,
                  color: colors.accentCyan,
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: colors.accentCyan,
              inactiveTrackColor: colors.hairline,
              thumbColor: colors.accentPink,
              overlayColor: colors.accentCyan.withValues(alpha: 0.14),
              trackHeight: 2.5,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // TAB 2: [ ПЛЕЕР ]
  // ===========================================================================

  Widget _buildPlayerTab(NeonColors colors) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildPanelCard(
          colors: colors,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSectionHeader(colors, '// СТИЛЬ ПЛЕЕРА'),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  for (int i = 0; i < PlayerVisualStyle.values.length; i++)
                    ...<Widget>[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: _buildPlayerStyleCard(
                          colors: colors,
                          style: PlayerVisualStyle.values[i],
                          active:
                              _service.playerStyle ==
                              PlayerVisualStyle.values[i],
                          onTap: () => _service.setPlayerStyle(
                            PlayerVisualStyle.values[i],
                          ),
                        ),
                      ),
                    ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildPanelCard(
          colors: colors,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSectionHeader(colors, '// ФОН ПЛЕЕРА'),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final double cardWidth =
                      ((constraints.maxWidth - 12) / 3).clamp(72.0, 140.0);
                  return Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: PlayerBackdropMode.values.map((
                      PlayerBackdropMode mode,
                    ) {
                      final bool active = _service.playerBackdropMode == mode;
                      return SizedBox(
                        width: cardWidth,
                        child: _buildBackdropModeCard(
                          colors: colors,
                          mode: mode,
                          active: active,
                          onTap: () => _service.setPlayerBackdropMode(mode),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildPanelCard(
          colors: colors,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSectionHeader(colors, '// ПОЛЗУНОК'),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  for (int i = 0; i < SeekbarStyle.values.length; i++)
                    ...<Widget>[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: _buildSeekbarPreviewCard(
                          colors: colors,
                          style: SeekbarStyle.values[i],
                          active:
                              _service.seekbarStyle == SeekbarStyle.values[i],
                          onTap: () =>
                              _service.setSeekbarStyle(SeekbarStyle.values[i]),
                        ),
                      ),
                    ],
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPlayerStyleCard({
    required NeonColors colors,
    required PlayerVisualStyle style,
    required bool active,
    required VoidCallback onTap,
  }) {
    final Color stroke = active ? colors.accentCyan : colors.hairline;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(color: stroke, width: active ? 1.4 : 1.0),
        ),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 54,
              child: Center(
                child: switch (style) {
                  PlayerVisualStyle.standard => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          border: Border.all(color: stroke, width: 1.2),
                          color: colors.accentCyan.withValues(alpha: 0.14),
                        ),
                        child: Icon(
                          Icons.music_note,
                          size: 14,
                          color: active
                              ? colors.accentCyan
                              : colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(height: 3, width: 34, color: stroke),
                      const SizedBox(height: 3),
                      Container(height: 2, width: 22, color: colors.hairline),
                    ],
                  ),
                  PlayerVisualStyle.vinyl => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFF0E1015),
                          border: Border.all(color: stroke, width: 1.4),
                        ),
                        child: Center(
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.accentPink.withValues(alpha: 0.45),
                              border: Border.all(color: stroke, width: 0.8),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Container(height: 3, width: 32, color: stroke),
                    ],
                  ),
                  PlayerVisualStyle.largeCover => Container(
                    width: 46,
                    height: 48,
                    decoration: BoxDecoration(
                      border: Border.all(color: stroke, width: 1.2),
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          colors.accentCyan.withValues(alpha: 0.22),
                          colors.bgOverlay,
                        ],
                      ),
                    ),
                    alignment: Alignment.bottomLeft,
                    padding: const EdgeInsets.all(4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(height: 3, width: 28, color: stroke),
                        const SizedBox(height: 2),
                        Container(height: 2, width: 18, color: colors.hairline),
                      ],
                    ),
                  ),
                },
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                style.label,
                style: AppType.mono(
                  size: 8.5,
                  weight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active ? colors.accentCyan : colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackdropModeCard({
    required NeonColors colors,
    required PlayerBackdropMode mode,
    required bool active,
    required VoidCallback onTap,
  }) {
    final Color stroke = active ? colors.accentCyan : colors.hairline;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(color: stroke, width: active ? 1.3 : 1.0),
        ),
        child: Column(
          children: <Widget>[
            Container(
              height: 28,
              width: double.infinity,
              decoration: BoxDecoration(
                border: Border.all(color: colors.hairline),
                color: mode == PlayerBackdropMode.none
                    ? const Color(0xFF0A0C10)
                    : null,
                gradient: switch (mode) {
                  PlayerBackdropMode.none => null,
                  PlayerBackdropMode.tint => RadialGradient(
                    colors: <Color>[
                      colors.accentCyan.withValues(alpha: 0.35),
                      colors.bgOverlay,
                    ],
                  ),
                  PlayerBackdropMode.blended => LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      colors.accentCyan.withValues(alpha: 0.35),
                      colors.accentPink.withValues(alpha: 0.3),
                      colors.bgOverlay,
                    ],
                  ),
                  PlayerBackdropMode.artwork => LinearGradient(
                    colors: <Color>[
                      colors.accentPink.withValues(alpha: 0.25),
                      colors.accentCyan.withValues(alpha: 0.32),
                    ],
                  ),
                  PlayerBackdropMode.custom => LinearGradient(
                    colors: <Color>[
                      colors.bgOverlay,
                      colors.accentCyan.withValues(alpha: 0.2),
                    ],
                  ),
                },
              ),
              child: Center(
                child: Icon(
                  switch (mode) {
                    PlayerBackdropMode.none => Icons.block,
                    PlayerBackdropMode.tint => Icons.lens_blur,
                    PlayerBackdropMode.blended => Icons.gradient,
                    PlayerBackdropMode.artwork => Icons.album_outlined,
                    PlayerBackdropMode.custom => Icons.wallpaper_outlined,
                  },
                  size: 14,
                  color: active ? colors.accentCyan : colors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 5),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                mode.label,
                style: AppType.mono(
                  size: 8.5,
                  weight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active ? colors.accentCyan : colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSeekbarPreviewCard({
    required NeonColors colors,
    required SeekbarStyle style,
    required bool active,
    required VoidCallback onTap,
  }) {
    final Color stroke = active ? colors.accentCyan : colors.hairline;
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(color: stroke, width: active ? 1.3 : 1.0),
        ),
        child: Column(
          children: <Widget>[
            SizedBox(
              height: 24,
              child: Center(
                child: switch (style) {
                  SeekbarStyle.win95Blocks => FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '█████░░░',
                      style: AppType.mono(
                        size: 10,
                        color: active
                            ? colors.accentCyan
                            : colors.textSecondary,
                      ),
                    ),
                  ),
                  SeekbarStyle.waveform => Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      for (final double h in const <double>[
                        6,
                        14,
                        10,
                        18,
                        12,
                        16,
                        8,
                        12,
                      ])
                        Container(
                          width: 3,
                          height: h,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          color: h >= 12
                              ? (active
                                    ? colors.accentCyan
                                    : colors.textSecondary)
                              : colors.hairline,
                        ),
                    ],
                  ),
                  SeekbarStyle.neonLine => Row(
                    children: <Widget>[
                      Expanded(
                        flex: 3,
                        child: Container(
                          height: 2.5,
                          color: active
                              ? colors.accentCyan
                              : colors.textSecondary,
                        ),
                      ),
                      Transform.rotate(
                        angle: 0.785,
                        child: Container(
                          width: 7,
                          height: 7,
                          color: active
                              ? colors.accentPink
                              : colors.textPrimary,
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Container(height: 2, color: colors.hairline),
                      ),
                    ],
                  ),
                },
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                style.label,
                style: AppType.mono(
                  size: 8.5,
                  weight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active ? colors.accentCyan : colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 3: [ МИНИ ]
  // ===========================================================================

  Widget _buildMiniTab(NeonColors colors) {
    const List<MiniPlayerStyle> showcaseStyles = <MiniPlayerStyle>[
      MiniPlayerStyle.capsule,
      MiniPlayerStyle.full,
      MiniPlayerStyle.minimal,
      MiniPlayerStyle.deck,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildLiveMiniPreview(colors),
        const SizedBox(height: 10),
        _buildPanelCard(
          colors: colors,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSectionHeader(colors, '// СТИЛЬ МИНИ-ПЛЕЕРА'),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _buildMiniStyleCard(
                      colors: colors,
                      style: showcaseStyles[0],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildMiniStyleCard(
                      colors: colors,
                      style: showcaseStyles[1],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _buildMiniStyleCard(
                      colors: colors,
                      style: showcaseStyles[2],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _buildMiniStyleCard(
                      colors: colors,
                      style: showcaseStyles[3],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              _buildSegmentOption(
                colors: colors,
                label: 'КОМПАКТНЫЙ РЕЖИМ (УЗКАЯ ПОЛОСА)',
                active: _service.miniPlayerStyle == MiniPlayerStyle.compact,
                onTap: () =>
                    _service.setMiniPlayerStyle(MiniPlayerStyle.compact),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildSegmentCard<CoverShape>(
          colors: colors,
          icon: Icons.crop_square_outlined,
          title: 'ФОРМА ОБЛОЖКИ',
          values: CoverShape.values,
          selected: _service.miniCoverShape,
          labelOf: (CoverShape v) => v.label,
          onSelected: (CoverShape v) => _service.setMiniCoverShape(v),
        ),
        const SizedBox(height: 8),
        _buildSegmentCard<MiniProgressStyle>(
          colors: colors,
          icon: Icons.linear_scale,
          title: 'ПРОГРЕСС',
          values: MiniProgressStyle.values,
          selected: _service.miniProgressStyle,
          labelOf: (MiniProgressStyle v) => v.label,
          onSelected: (MiniProgressStyle v) => _service.setMiniProgressStyle(v),
        ),
        const SizedBox(height: 8),
        _buildToggleTile(
          colors: colors,
          icon: Icons.invert_colors,
          title: 'ФОН ОТ ЦВЕТА ОБЛОЖКИ',
          subtitle: 'Окрашивает подложку мини-плеера в доминантный оттенок трека',
          value: _service.miniPlayerArtTint,
          onChanged: (bool v) => _service.setMiniPlayerArtTint(v),
        ),
      ],
    );
  }

  Widget _buildLiveMiniPreview(NeonColors colors) {
    final MiniPlayerStyle style = _service.miniPlayerStyle;
    final BorderRadius barRadius = switch (style) {
      MiniPlayerStyle.capsule => BorderRadius.circular(28),
      MiniPlayerStyle.deck => BorderRadius.circular(6),
      _ => BorderRadius.zero,
    };
    final double coverSize = style == MiniPlayerStyle.compact ? 34 : 40;
    final BorderRadius coverRadius = _service.miniCoverShape.borderRadiusFor(
      coverSize,
    );
    final Color surface = _service.miniPlayerArtTint
        ? Color.lerp(colors.bgOverlay, colors.accentCyan, 0.16)!
            .withValues(alpha: _service.glassOpacity)
        : colors.bgOverlay.withValues(alpha: _service.glassOpacity);

    return _buildPanelCard(
      colors: colors,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildSectionHeader(
            colors,
            '// LIVE ПРЕВЬЮ',
            trailing: style.studioTitle.toUpperCase(),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: barRadius,
            child: Container(
              height: style == MiniPlayerStyle.compact ? 50 : 58,
              decoration: BoxDecoration(
                color: surface,
                borderRadius: barRadius,
                border: Border.all(
                  color: colors.accentCyan.withValues(alpha: 0.65),
                  width: style == MiniPlayerStyle.deck ? 1.5 : 1.0,
                ),
              ),
              child: Stack(
                children: <Widget>[
                  if (_service.miniProgressStyle ==
                      MiniProgressStyle.backgroundFill)
                    FractionallySizedBox(
                      widthFactor: 0.62,
                      heightFactor: 1.0,
                      child: ColoredBox(
                        color: colors.accentCyan.withValues(alpha: 0.14),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: coverSize,
                          height: coverSize,
                          decoration: BoxDecoration(
                            borderRadius: coverRadius,
                            gradient: LinearGradient(
                              colors: <Color>[
                                colors.accentCyan.withValues(alpha: 0.6),
                                colors.accentPink.withValues(alpha: 0.55),
                              ],
                            ),
                            border: Border.all(
                              color: colors.accentCyan.withValues(alpha: 0.8),
                            ),
                          ),
                          child: Icon(
                            Icons.graphic_eq,
                            size: 18,
                            color: colors.onAccent,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                'NIGHT CITY PULSE',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.mono(
                                  size: 10.5,
                                  weight: FontWeight.w700,
                                  color: colors.textPrimary,
                                ),
                              ),
                              Text(
                                'CYBERDECK // 02:14',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppType.mono(
                                  size: 8.5,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (style == MiniPlayerStyle.full ||
                            style == MiniPlayerStyle.deck) ...<Widget>[
                          Icon(
                            Icons.skip_previous,
                            size: 18,
                            color: colors.textSecondary,
                          ),
                          const SizedBox(width: 6),
                        ],
                        InkWell(
                          onTap: () => setState(
                            () => _previewPlaying = !_previewPlaying,
                          ),
                          child: Container(
                            width: 30,
                            height: 30,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: colors.accentCyan,
                              borderRadius: style == MiniPlayerStyle.capsule
                                  ? BorderRadius.circular(15)
                                  : BorderRadius.zero,
                            ),
                            child: Icon(
                              _previewPlaying ? Icons.pause : Icons.play_arrow,
                              size: 18,
                              color: colors.onAccent,
                            ),
                          ),
                        ),
                        if (style != MiniPlayerStyle.minimal) ...<Widget>[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.skip_next,
                            size: 18,
                            color: colors.textSecondary,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (_service.miniProgressStyle ==
                      MiniProgressStyle.bottomLine)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: SizedBox(
                        height: 2.5,
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              flex: 62,
                              child: ColoredBox(color: colors.accentCyan),
                            ),
                            Expanded(
                              flex: 38,
                              child: ColoredBox(color: colors.hairline),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMiniStyleCard({
    required NeonColors colors,
    required MiniPlayerStyle style,
  }) {
    final bool active = _service.miniPlayerStyle == style;
    final Color stroke = active ? colors.accentCyan : colors.hairline;
    final BorderRadius schematicRadius = switch (style) {
      MiniPlayerStyle.capsule => BorderRadius.circular(14),
      MiniPlayerStyle.deck => BorderRadius.circular(3),
      _ => BorderRadius.zero,
    };

    return InkWell(
      onTap: () => _service.setMiniPlayerStyle(style),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: active
              ? colors.accentCyan.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(color: stroke, width: active ? 1.4 : 1.0),
        ),
        child: Column(
          children: <Widget>[
            Container(
              height: 24,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                borderRadius: schematicRadius,
                border: Border.all(color: stroke),
                color: colors.bgOverlay.withValues(alpha: 0.8),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: active ? colors.accentCyan : colors.textSecondary,
                      shape: style == MiniPlayerStyle.capsule
                          ? BoxShape.circle
                          : BoxShape.rectangle,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Container(height: 2.5, color: stroke),
                        const SizedBox(height: 2),
                        FractionallySizedBox(
                          widthFactor: 0.65,
                          child: Container(height: 2, color: colors.hairline),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.play_arrow,
                    size: 12,
                    color: active ? colors.accentCyan : colors.textSecondary,
                  ),
                  if (style == MiniPlayerStyle.full ||
                      style == MiniPlayerStyle.deck)
                    Icon(
                      Icons.skip_next,
                      size: 11,
                      color: colors.textSecondary,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                style.studioTitle,
                style: AppType.mono(
                  size: 9,
                  weight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active ? colors.accentCyan : colors.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // TAB 4: [ ЖЕСТЫ ]
  // ===========================================================================

  Widget _buildGesturesTab(NeonColors colors) {
    const List<TrackSwipeAction> chipOrder = <TrackSwipeAction>[
      TrackSwipeAction.none,
      TrackSwipeAction.toggleFavorite,
      TrackSwipeAction.addToQueue,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _buildPanelCard(
          colors: colors,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildSectionHeader(colors, '// БИБЛИОТЕКА ТРЕКОВ'),
              const SizedBox(height: 8),
              Text(
                'СВАЙП ВЛЕВО',
                style: AppType.mono(
                  size: 8.5,
                  weight: FontWeight.w700,
                  color: colors.textSecondary,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  for (int i = 0; i < chipOrder.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: _buildSegmentOption(
                        colors: colors,
                        label: chipOrder[i].label,
                        active: _service.librarySwipeLeft == chipOrder[i],
                        onTap: () => _service.setLibrarySwipeLeft(chipOrder[i]),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'СВАЙП ВПРАВО',
                style: AppType.mono(
                  size: 8.5,
                  weight: FontWeight.w700,
                  color: colors.textSecondary,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: <Widget>[
                  for (int i = 0; i < chipOrder.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: 6),
                    Expanded(
                      child: _buildSegmentOption(
                        colors: colors,
                        label: chipOrder[i].label,
                        active: _service.librarySwipeRight == chipOrder[i],
                        onTap: () =>
                            _service.setLibrarySwipeRight(chipOrder[i]),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        _buildToggleTile(
          colors: colors,
          icon: Icons.swap_horiz,
          title: 'СВАЙП МИНИ-ПЛЕЕРА',
          subtitle: 'Горизонтальный свайп по мини-плееру переключает треки',
          value: _service.miniPlayerSwipeSkip,
          onChanged: (bool v) => _service.setMiniPlayerSwipeSkip(v),
        ),
        const SizedBox(height: 8),
        _buildToggleTile(
          colors: colors,
          icon: Icons.swipe_outlined,
          title: 'СВАЙПЫ В ПЛЕЕРЕ',
          subtitle: 'Свайп обложки меняет трек, свайп вниз закрывает плеер',
          value: _service.swipeGesturesEnabled,
          onChanged: (bool v) => _service.setSwipeGesturesEnabled(v),
        ),
        const SizedBox(height: 8),
        _buildToggleTile(
          colors: colors,
          icon: Icons.vertical_align_bottom,
          title: 'СВОРАЧИВАЕМАЯ НИЖНЯЯ ПАНЕЛЬ',
          subtitle: 'Скрывает панель навигации при прокрутке длинных списков',
          value: _service.collapsibleBottomBar,
          onChanged: (bool v) => _service.setCollapsibleBottomBar(v),
        ),
      ],
    );
  }

  // ===========================================================================
  // SHARED CYBERDECK PRIMITIVES
  // ===========================================================================

  Widget _buildStatusBanner(NeonColors colors) {
    final Color accent = _statusIsError ? colors.accentPink : colors.accentCyan;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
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
                size: 9,
                color: accent,
                letterSpacing: 0.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPanelCard({
    required NeonColors colors,
    required Widget child,
    EdgeInsetsGeometry padding = const EdgeInsets.all(10),
  }) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: colors.bgOverlay.withValues(alpha: 0.72),
        border: Border.all(color: colors.hairline),
      ),
      child: child,
    );
  }

  Widget _buildSectionHeader(
    NeonColors colors,
    String title, {
    String? trailing,
  }) {
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.mono(
              size: 9,
              weight: FontWeight.w700,
              color: colors.accentCyan,
              letterSpacing: 1.2,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing,
            style: AppType.mono(
              size: 8.5,
              color: colors.textSecondary,
              letterSpacing: 0.8,
            ),
          ),
      ],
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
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
              size: 17,
              color: value ? colors.accentCyan : colors.textSecondary,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: AppType.mono(
                      size: 9.5,
                      weight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: 0.6,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.textSecondary,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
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

  Widget _buildSegmentCard<T>({
    required NeonColors colors,
    required IconData icon,
    required String title,
    required List<T> values,
    required T selected,
    required String Function(T) labelOf,
    required ValueChanged<T> onSelected,
  }) {
    return _buildPanelCard(
      colors: colors,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(icon, size: 16, color: colors.accentCyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: AppType.mono(
                    size: 9.5,
                    weight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: 0.7,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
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
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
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
              size: 9,
              weight: active ? FontWeight.w700 : FontWeight.w400,
              color: active ? colors.accentCyan : colors.textSecondary,
              letterSpacing: 0.7,
            ),
          ),
        ),
      ),
    );
  }
}
