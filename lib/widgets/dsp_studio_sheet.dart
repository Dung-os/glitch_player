import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../models/dsp_profile.dart';
import '../services/dsp_filter_builder.dart';
import '../services/dsp_settings_controller.dart';
import '../theme/app_theme.dart';
import 'glitch_spectrum_visualizer.dart';
import 'terminal_button.dart';

/// Cyberdeck DSP Studio modal sheet: 60fps glitch spectrum, speed/pitch lock,
/// 10-band equalizer with custom profiles, 8D/16D spatial audio, and reverb.
class DspStudioSheet extends StatefulWidget {
  const DspStudioSheet({
    super.key,
    required this.isPlayingListenable,
    this.controller,
  });

  final ValueListenable<bool> isPlayingListenable;
  final DspSettingsController? controller;

  /// Presents DSP Studio in a scrollable modal cyberdeck bottom sheet.
  static Future<void> show(
    BuildContext context, {
    required ValueListenable<bool> isPlayingListenable,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.72),
      builder: (BuildContext sheetContext) {
        final double maxHeight = MediaQuery.sizeOf(sheetContext).height * 0.90;
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: DspStudioSheet(isPlayingListenable: isPlayingListenable),
        );
      },
    );
  }

  @override
  State<DspStudioSheet> createState() => _DspStudioSheetState();
}

class _DspStudioSheetState extends State<DspStudioSheet> {
  DspSettingsController get _controller =>
      widget.controller ?? DspSettingsController.instance;

  Future<void> _openSaveProfileDialog() async {
    final String? name = await showDialog<String>(
      context: context,
      barrierColor: Theme.of(context).colorScheme.shadow.withValues(alpha: 0.65),
      builder: (BuildContext dialogContext) =>
          _SaveDspProfileDialog(bands: _controller.bands),
    );
    if (!mounted || name == null || name.trim().isEmpty) return;
    await _controller.saveCustomProfile(name);
  }

  String _formatDb(double db) {
    if (db.abs() < 0.05) return '0';
    final String sign = db > 0 ? '+' : '';
    return '$sign${db.toStringAsFixed(1)}';
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    return ListenableBuilder(
      listenable: _controller,
      builder: (BuildContext context, _) {
        final DspSettingsController dsp = _controller;
        final double effectOpacity = dsp.enabled ? 1.0 : 0.45;

        return Material(
          color: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              color: colors.bgOverlay,
              border: Border(
                top: BorderSide(
                  color: colors.accentCyan.withValues(
                    alpha: contrast ? 0.9 : 0.55,
                  ),
                  width: 1.5,
                ),
                left: BorderSide(
                  color: colors.accentCyan.withValues(
                    alpha: contrast ? 0.45 : 0.22,
                  ),
                ),
                right: BorderSide(
                  color: colors.accentCyan.withValues(
                    alpha: contrast ? 0.45 : 0.22,
                  ),
                ),
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: colors.accentCyan.withValues(
                    alpha: contrast ? 0.22 : 0.10,
                  ),
                  blurRadius: 28,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _buildTopScanlineAccent(colors),
                _buildHeader(colors, dsp),
                Divider(height: 1, color: colors.hairline),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _buildSpectrumSection(colors, dsp),
                        const SizedBox(height: 14),
                        _buildSpeedPitchSection(colors, dsp),
                        const SizedBox(height: 14),
                        AnimatedOpacity(
                          opacity: effectOpacity,
                          duration: const Duration(milliseconds: 180),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              _buildEqualizerSection(colors, dsp),
                              const SizedBox(height: 14),
                              _buildSpatialSection(colors, dsp),
                              const SizedBox(height: 14),
                              _buildReverbSection(colors, dsp),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.hairline),
                _buildBottomCta(colors),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopScanlineAccent(NeonColors colors) {
    return Container(
      height: 3,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            colors.accentCyan,
            colors.accentPink,
            colors.accentCyan.withValues(alpha: 0.35),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(NeonColors colors, DspSettingsController dsp) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Row(
        children: <Widget>[
          Container(
            width: 3,
            height: 20,
            color: dsp.enabled ? colors.accentCyan : colors.textSecondary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '// DSP STUDIO',
                  style: AppType.pixel(
                    size: 24,
                    height: 0.95,
                    color: colors.textPrimary,
                    letterSpacing: 1.4,
                    shadows: colors.isContrast
                        ? <Shadow>[
                            Shadow(
                              color: colors.accentCyan.withValues(alpha: 0.55),
                              blurRadius: 10,
                            ),
                          ]
                        : null,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          _MasterPowerToggle(
            enabled: dsp.enabled,
            onToggle: () => dsp.setEnabled(!dsp.enabled),
          ),
          const SizedBox(width: 6),
          TerminalButton(
            label: '[ RESET ]',
            compact: true,
            accent: colors.accentPink,
            onPressed: dsp.resetAll,
          ),
        ],
      ),
    );
  }

  Widget _buildSpectrumSection(NeonColors colors, DspSettingsController dsp) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.isPlayingListenable,
      builder: (BuildContext context, bool isPlaying, _) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 5,
                  height: 5,
                  color: isPlaying
                      ? colors.accentCyan
                      : colors.textSecondary.withValues(alpha: 0.5),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    isPlaying ? 'SPECTRUM // 60FPS LIVE' : 'SPECTRUM // IDLE',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.accentCyan.withValues(alpha: 0.85),
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                Text(
                  dsp.enabled
                      ? (dsp.hasActiveEffects ? 'DSP ACTIVE' : 'DSP FLAT')
                      : 'BYPASS',
                  style: AppType.mono(
                    size: 8.5,
                    color: dsp.enabled
                        ? colors.accentPink.withValues(alpha: 0.9)
                        : colors.textSecondary,
                    letterSpacing: 1.0,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            GlitchSpectrumVisualizer(
              isPlaying: isPlaying,
              bands: dsp.bands,
              playbackSpeed: dsp.playbackSpeed,
              enabled: dsp.enabled,
            ),
          ],
        );
      },
    );
  }

  Widget _buildSpeedPitchSection(NeonColors colors, DspSettingsController dsp) {
    final SpeedPreset activePreset = dsp.currentSpeedPreset;

    return _CyberSectionBox(
      title: 'СКОРОСТЬ / PITCH',
      trailing:
          '${dsp.playbackSpeed.toStringAsFixed(2)}x · ${dsp.preservePitch ? 'PITCH LOCK' : 'RESAMPLE'}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: SpeedPreset.values.map((SpeedPreset preset) {
                final bool selected = activePreset == preset;
                final bool isAccentPink =
                    preset == SpeedPreset.nightcore ||
                    preset == SpeedPreset.custom;
                return Padding(
                  padding: EdgeInsets.only(
                    right: preset == SpeedPreset.values.last ? 0 : 6,
                  ),
                  child: _CyberChip(
                    label: preset.label,
                    selected: selected,
                    accent: isAccentPink
                        ? colors.accentPink
                        : colors.accentCyan,
                    onTap: () => dsp.applySpeedPreset(preset),
                  ),
                );
              }).toList(growable: false),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Text(
                '0.50x',
                style: AppType.mono(
                  size: 8.5,
                  color: colors.textSecondary,
                  letterSpacing: 0.6,
                ),
              ),
              Expanded(
                child: _buildHorizontalSlider(
                  colors: colors,
                  value: dsp.playbackSpeed,
                  min: DspFilterBuilder.minSpeed,
                  max: DspFilterBuilder.maxSpeed,
                  accent: colors.accentCyan,
                  semanticLabel: 'Скорость воспроизведения',
                  onChanged: (double value) => dsp.setPlaybackSpeed(value),
                ),
              ),
              Text(
                '2.00x',
                style: AppType.mono(
                  size: 8.5,
                  color: colors.textSecondary,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          InkWell(
            onTap: () => dsp.setPreservePitch(!dsp.preservePitch),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: colors.bgOverlay,
                border: Border.all(
                  color: dsp.preservePitch
                      ? colors.accentCyan.withValues(alpha: 0.5)
                      : colors.hairline,
                ),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'PITCH LOCK',
                          style: AppType.mono(
                            size: 10,
                            color: colors.textPrimary,
                            letterSpacing: 1.1,
                            weight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          dsp.preservePitch
                              ? 'СОХРАНЯТЬ ТОНАЛЬНОСТЬ'
                              : 'СВОБОДНАЯ ТОНАЛЬНОСТЬ (VINYL)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.mono(
                            size: 8,
                            color: colors.textSecondary,
                            letterSpacing: 0.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: dsp.preservePitch
                          ? colors.accentCyan.withValues(alpha: 0.16)
                          : Colors.transparent,
                      border: Border.all(
                        color: dsp.preservePitch
                            ? colors.accentCyan
                            : colors.textSecondary.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      dsp.preservePitch ? 'ON' : 'OFF',
                      style: AppType.mono(
                        size: 9,
                        color: dsp.preservePitch
                            ? colors.accentCyan
                            : colors.textSecondary,
                        letterSpacing: 1.0,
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

  Widget _buildEqualizerSection(NeonColors colors, DspSettingsController dsp) {
    final DspProfile? active = dsp.activeProfile;
    final String activeName = active?.name ?? 'CUSTOM';

    return _CyberSectionBox(
      title: '10-ПОЛОСНЫЙ EQ',
      trailing: activeName,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _CyberChip(
                    label: '[ + ]',
                    selected: false,
                    accent: colors.accentPink,
                    onTap: _openSaveProfileDialog,
                  ),
                ),
                ...DspProfile.builtInPresets.map((DspProfile preset) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _CyberChip(
                      label: preset.name,
                      selected: dsp.activeProfileId == preset.id,
                      accent: colors.accentCyan,
                      onTap: () => dsp.selectProfile(preset.id),
                    ),
                  );
                }),
                ...dsp.customProfiles.map((DspProfile profile) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: _CyberChip(
                      label: profile.name,
                      selected: dsp.activeProfileId == profile.id,
                      accent: colors.accentPink,
                      onTap: () => dsp.selectProfile(profile.id),
                      onLongPress: () => dsp.deleteCustomProfile(profile.id),
                      onDelete: () => dsp.deleteCustomProfile(profile.id),
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            decoration: BoxDecoration(
              color: colors.bgOverlay,
              border: Border.all(color: colors.hairline),
            ),
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints constraints) {
                final double bandWidth = math.max(
                  38.0,
                  constraints.maxWidth / kDspBandCount,
                );
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: List<Widget>.generate(kDspBandCount, (int index) {
                      final double gain = dsp.bands[index];
                      return _EqBandSliderColumn(
                        width: bandWidth,
                        frequencyLabel: kDspBandLabels[index],
                        gainDb: gain,
                        formattedDb: _formatDb(gain),
                        colors: colors,
                        onChanged: (double value) =>
                            dsp.setBandGain(index, value),
                        onResetBand: () => dsp.setBandGain(index, 0.0),
                      );
                    }),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpatialSection(NeonColors colors, DspSettingsController dsp) {
    final String status = switch (dsp.spatialMode) {
      SpatialMode.normal => 'STEREO',
      SpatialMode.spatial8d => '8D PULSATOR',
      SpatialMode.spatial16d => '16D PULSATOR',
    };

    return _CyberSectionBox(
      title: 'ПРОСТРАНСТВО',
      trailing: status,
      child: Row(
        children: SpatialMode.values.map((SpatialMode mode) {
          final bool selected = dsp.spatialMode == mode;
          return Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                right: mode == SpatialMode.values.last ? 0 : 6,
              ),
              child: _CyberChip(
                label: mode.label,
                selected: selected,
                expand: true,
                accent: mode == SpatialMode.spatial16d
                    ? colors.accentPink
                    : colors.accentCyan,
                onTap: () => dsp.setSpatialMode(mode),
              ),
            ),
          );
        }).toList(growable: false),
      ),
    );
  }

  Widget _buildReverbSection(NeonColors colors, DspSettingsController dsp) {
    final int percent = (dsp.reverbAmount * 100).round();

    return _CyberSectionBox(
      title: 'РЕВЕРБ',
      trailing: '$percent%',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _buildHorizontalSlider(
            colors: colors,
            value: dsp.reverbAmount,
            min: 0.0,
            max: 1.0,
            accent: colors.accentPink,
            semanticLabel: 'Реверберация',
            onChanged: (double value) => dsp.setReverbAmount(value),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(
                '0% DRY',
                style: AppType.mono(
                  size: 8,
                  color: colors.textSecondary,
                  letterSpacing: 0.7,
                ),
              ),
              Text(
                '50% ROOM',
                style: AppType.mono(
                  size: 8,
                  color: colors.textSecondary,
                  letterSpacing: 0.7,
                ),
              ),
              Text(
                '100% HALL',
                style: AppType.mono(
                  size: 8,
                  color: colors.textSecondary,
                  letterSpacing: 0.7,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildHorizontalSlider({
    required NeonColors colors,
    required double value,
    required double min,
    required double max,
    required Color accent,
    required String semanticLabel,
    required ValueChanged<double> onChanged,
  }) {
    return Semantics(
      label: semanticLabel,
      child: SliderTheme(
        data: SliderThemeData(
          trackHeight: 3,
          activeTrackColor: accent,
          inactiveTrackColor: colors.textPrimary.withValues(alpha: 0.14),
          thumbColor: colors.textPrimary,
          overlayColor: accent.withValues(alpha: 0.16),
          thumbShape: const _CyberSliderThumbShape(width: 8, height: 16),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          trackShape: const RectangularSliderTrackShape(),
        ),
        child: Slider(
          value: value.clamp(min, max).toDouble(),
          min: min,
          max: max,
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildBottomCta(NeonColors colors) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: SizedBox(
          width: double.infinity,
          child: TerminalButton(
            label: '[ ★ ЗАПОМНИТЬ ПРОФИЛЬ ]',
            filled: true,
            accent: colors.accentCyan,
            onPressed: _openSaveProfileDialog,
          ),
        ),
      ),
    );
  }
}

class _MasterPowerToggle extends StatelessWidget {
  const _MasterPowerToggle({required this.enabled, required this.onToggle});

  final bool enabled;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final Color accent = enabled ? colors.accentCyan : colors.textSecondary;

    return Tooltip(
      message: enabled ? 'Отключить DSP' : 'Включить DSP',
      child: InkWell(
        key: const ValueKey<String>('dsp_master_toggle'),
        onTap: onToggle,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          decoration: BoxDecoration(
            color: enabled
                ? colors.accentCyan.withValues(
                    alpha: colors.isContrast ? 0.22 : 0.12,
                  )
                : Colors.transparent,
            border: Border.all(
              color: accent.withValues(alpha: enabled ? 0.9 : 0.35),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 6,
                height: 6,
                color: accent,
              ),
              const SizedBox(width: 6),
              Text(
                enabled ? 'ON' : 'OFF',
                style: AppType.mono(
                  size: 9,
                  color: accent,
                  letterSpacing: 1.1,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CyberSectionBox extends StatelessWidget {
  const _CyberSectionBox({
    required this.title,
    required this.trailing,
    required this.child,
  });

  final String title;
  final String trailing;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
      decoration: BoxDecoration(
        color: colors.textPrimary.withValues(alpha: 0.025),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '// $title',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.mono(
                    size: 9.5,
                    color: colors.accentCyan,
                    letterSpacing: 1.2,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  trailing,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: AppType.mono(
                    size: 8.5,
                    color: colors.accentPink.withValues(alpha: 0.9),
                    letterSpacing: 0.8,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _CyberChip extends StatelessWidget {
  const _CyberChip({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
    this.onLongPress,
    this.onDelete,
    this.expand = false,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDelete;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final bool contrast = colors.isContrast;

    final Color bg = selected
        ? accent.withValues(alpha: contrast ? 0.24 : 0.14)
        : colors.bgOverlay;
    final Color border = selected
        ? accent.withValues(alpha: 0.92)
        : colors.textPrimary.withValues(alpha: 0.16);
    final Color fg = selected ? accent : colors.textPrimary.withValues(alpha: 0.82);

    final Widget textWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: AppType.mono(
        size: 9.5,
        color: fg,
        letterSpacing: 0.9,
        weight: selected ? FontWeight.w700 : FontWeight.w400,
      ),
    );

    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        height: 30,
        padding: EdgeInsets.only(
          left: 10,
          right: onDelete != null ? 4 : 10,
        ),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: border),
          boxShadow: selected && contrast
              ? <BoxShadow>[
                  BoxShadow(
                    color: accent.withValues(alpha: 0.25),
                    blurRadius: 10,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            if (expand)
              Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: textWidget),
              )
            else
              textWidget,
            if (onDelete != null) ...<Widget>[
              const SizedBox(width: 4),
              Tooltip(
                message: 'Удалить профиль $label',
                child: InkWell(
                  onTap: onDelete,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    child: Text(
                      '×',
                      style: AppType.mono(
                        size: 12,
                        height: 1.0,
                        color: colors.accentPink,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EqBandSliderColumn extends StatelessWidget {
  const _EqBandSliderColumn({
    required this.width,
    required this.frequencyLabel,
    required this.gainDb,
    required this.formattedDb,
    required this.colors,
    required this.onChanged,
    required this.onResetBand,
  });

  final double width;
  final String frequencyLabel;
  final double gainDb;
  final String formattedDb;
  final NeonColors colors;
  final ValueChanged<double> onChanged;
  final VoidCallback onResetBand;

  @override
  Widget build(BuildContext context) {
    final Color dbColor = gainDb >= 0.05
        ? colors.accentCyan
        : gainDb <= -0.05
        ? colors.accentPink
        : colors.textSecondary;

    final Color activeTrack = gainDb < -0.05
        ? colors.accentPink
        : colors.accentCyan;

    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          GestureDetector(
            onDoubleTap: onResetBand,
            child: SizedBox(
              height: 18,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formattedDb,
                    style: AppType.mono(
                      size: 8.5,
                      color: dbColor,
                      letterSpacing: 0.3,
                      weight: gainDb.abs() >= 0.05
                          ? FontWeight.w600
                          : FontWeight.w400,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 122,
            width: width,
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                // 0 dB center notch reference.
                Positioned(
                  left: 5,
                  right: 5,
                  child: Container(
                    height: 1,
                    color: colors.textPrimary.withValues(alpha: 0.14),
                  ),
                ),
                RotatedBox(
                  quarterTurns: 3,
                  child: SizedBox(
                    width: 122,
                    height: width,
                    child: SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 2.5,
                        activeTrackColor: activeTrack,
                        inactiveTrackColor: colors.textPrimary.withValues(
                          alpha: 0.13,
                        ),
                        thumbColor: colors.textPrimary,
                        overlayColor: activeTrack.withValues(alpha: 0.14),
                        thumbShape: const _CyberSliderThumbShape(
                          width: 6,
                          height: 14,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 11,
                        ),
                        trackShape: const RectangularSliderTrackShape(),
                      ),
                      child: Slider(
                        value: gainDb
                            .clamp(kDspMinGainDb, kDspMaxGainDb)
                            .toDouble(),
                        min: kDspMinGainDb,
                        max: kDspMaxGainDb,
                        onChanged: onChanged,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          SizedBox(
            height: 16,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  frequencyLabel,
                  style: AppType.mono(
                    size: 8.5,
                    color: colors.textSecondary,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CyberSliderThumbShape extends SliderComponentShape {
  const _CyberSliderThumbShape({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => Size(width, height);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final Canvas canvas = context.canvas;
    final Rect rect = Rect.fromCenter(
      center: center,
      width: width,
      height: height,
    );
    final Color fill = sliderTheme.thumbColor ?? Colors.white;
    final Color border = sliderTheme.activeTrackColor ?? Colors.cyanAccent;

    canvas.drawRect(rect, Paint()..color = fill);
    canvas.drawRect(
      rect,
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }
}

class _SaveDspProfileDialog extends StatefulWidget {
  const _SaveDspProfileDialog({required this.bands});

  final List<double> bands;

  @override
  State<_SaveDspProfileDialog> createState() => _SaveDspProfileDialogState();
}

class _SaveDspProfileDialogState extends State<_SaveDspProfileDialog> {
  final TextEditingController _nameController = TextEditingController();
  bool _showError = false;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    final NeonColors colors = context.neonColors;
    final double width = math.min(400, MediaQuery.sizeOf(context).width - 40);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgOverlay,
            border: Border.all(color: colors.accentCyan.withValues(alpha: 0.48)),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colors.accentCyan.withValues(alpha: 0.14),
                blurRadius: 24,
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    '[ ЗАПОМНИТЬ ПРОФИЛЬ ]',
                    style: AppType.pixel(
                      size: 24,
                      height: 0.95,
                      color: colors.textPrimary,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '10-BAND EQ PRESET // CUSTOM',
                    style: AppType.mono(
                      size: 8.5,
                      color: colors.accentPink.withValues(alpha: 0.8),
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const ValueKey<String>('dsp_profile_name_field'),
                    controller: _nameController,
                    autofocus: true,
                    maxLength: 32,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _submit(),
                    style: AppType.mono(size: 13, color: colors.textPrimary),
                    cursorColor: colors.accentCyan,
                    decoration: InputDecoration(
                      hintText: 'PROFILE_NAME',
                      hintStyle: AppType.mono(
                        size: 11,
                        color: colors.textSecondary.withValues(alpha: 0.6),
                        letterSpacing: 1,
                      ),
                      counterStyle: AppType.mono(
                        size: 8,
                        color: colors.textSecondary,
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 11,
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.zero,
                        borderSide: BorderSide(color: colors.hairline),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.zero,
                        borderSide: BorderSide(
                          color: colors.accentCyan,
                          width: 1.2,
                        ),
                      ),
                    ),
                  ),
                  if (_showError) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      '[ ВВЕДИТЕ НАЗВАНИЕ ]',
                      style: AppType.mono(
                        size: 8.5,
                        color: colors.accentPink,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: TextButton.styleFrom(
                          foregroundColor: colors.textSecondary,
                        ),
                        child: Text(
                          '[ ОТМЕНА ]',
                          style: AppType.mono(size: 9, letterSpacing: 0.8),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TerminalButton(
                        label: '[ СОХРАНИТЬ ]',
                        compact: true,
                        filled: true,
                        onPressed: _submit,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
