import 'package:flutter/material.dart';

import 'app_theme.dart';

/// Owns the active visual theme and cycles it dark -> CRT -> Daycore -> Blackwall -> dark.
class ThemeController extends ChangeNotifier {
  AppThemeVariant _variant = AppThemeVariant.dark;
  int _transitionId = 0;

  AppThemeVariant get variant => _variant;

  ThemeData get themeData => AppTheme.forVariant(_variant);

  /// Increments on every real theme change; the glitch overlay watches it.
  int get transitionId => _transitionId;

  AppThemeVariant get nextVariant {
    final int nextIndex = (_variant.index + 1) % AppThemeVariant.values.length;
    return AppThemeVariant.values[nextIndex];
  }

  void cycleTheme() {
    _variant = nextVariant;
    _transitionId++;
    notifyListeners();
  }

  void selectTheme(AppThemeVariant variant) {
    if (_variant == variant) return;
    _variant = variant;
    _transitionId++;
    notifyListeners();
  }
}
