import 'dart:async';

import 'package:flutter/material.dart';

import '../services/app_settings.dart';
import 'app_theme.dart';

/// Owns the active visual theme and cycles it dark -> CRT -> Daycore -> Blackwall -> dark.
///
/// The chosen variant is mirrored into [AppSettings], so it survives a restart;
/// the constructor restores the stored one before the first frame.
class ThemeController extends ChangeNotifier {
  ThemeController() {
    _variant = _variantFor(AppSettings.instance.themeIndex);
    _intensity = AppSettings.instance.themeIntensity;
    AppSettings.instance.addListener(_handleSettingsChanged);
  }

  AppThemeVariant _variant = AppThemeVariant.dark;
  ThemeIntensity _intensity = ThemeIntensity.soft;
  int _transitionId = 0;

  AppThemeVariant get variant => _variant;

  ThemeData get themeData => AppTheme.forVariant(
    _variant,
    intensity: AppSettings.instance.themeIntensity,
  );

  /// Increments on every real theme change; the glitch overlay watches it.
  int get transitionId => _transitionId;

  AppThemeVariant get nextVariant {
    final int nextIndex = (_variant.index + 1) % AppThemeVariant.values.length;
    return AppThemeVariant.values[nextIndex];
  }

  void cycleTheme() {
    selectTheme(nextVariant);
  }

  void selectTheme(AppThemeVariant variant) {
    if (_variant == variant) return;
    _variant = variant;
    _transitionId++;
    notifyListeners();
    unawaited(AppSettings.instance.setThemeIndex(variant.index));
  }

  /// Applies a stored index without writing it back (used after a settings reset).
  void restoreTheme(int index) {
    final AppThemeVariant variant = _variantFor(index);
    if (_variant == variant) return;
    _variant = variant;
    _transitionId++;
    notifyListeners();
  }

  void _handleSettingsChanged() {
    // The theme or its intensity can also be changed from outside this
    // controller (settings screen, reset, shortcuts); keep both in sync
    // without a loop, since selectTheme writes the same index back and
    // setThemeIndex ignores no-ops.
    final bool intensityChanged =
        _intensity != AppSettings.instance.themeIntensity;
    _intensity = AppSettings.instance.themeIntensity;
    final AppThemeVariant next = _variantFor(AppSettings.instance.themeIndex);
    if (_variant != next) {
      restoreTheme(AppSettings.instance.themeIndex);
    } else if (intensityChanged) {
      notifyListeners();
    }
  }

  static AppThemeVariant _variantFor(int index) {
    final int count = AppThemeVariant.values.length;
    if (count == 0) return AppThemeVariant.dark;
    return AppThemeVariant.values[index % count];
  }

  @override
  void dispose() {
    AppSettings.instance.removeListener(_handleSettingsChanged);
    super.dispose();
  }
}
