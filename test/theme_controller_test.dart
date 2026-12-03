import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/theme/app_theme.dart';
import 'package:glitch_player/theme/theme_controller.dart';

void main() {
  test('theme cycle is dark -> CRT -> daycore -> blackwall -> dark', () {
    final ThemeController controller = ThemeController();

    expect(controller.variant, AppThemeVariant.dark);
    controller.cycleTheme();
    expect(controller.variant, AppThemeVariant.crt);
    controller.cycleTheme();
    expect(controller.variant, AppThemeVariant.daycore);
    controller.cycleTheme();
    expect(controller.variant, AppThemeVariant.blackwall);
    controller.cycleTheme();
    expect(controller.variant, AppThemeVariant.dark);
    expect(controller.transitionId, 4);

    controller.dispose();
  });

  test('all four palettes define the requested accents', () {
    expect(AppTheme.darkColors.accentCyan, const Color(0xFF00FFCC));
    expect(AppTheme.darkColors.accentPink, const Color(0xFFFFB6C1));
    expect(AppTheme.darkColors.textPrimary, const Color(0xFFFFFFFF));

    expect(AppTheme.crtColors.accentCyan, const Color(0xFF39FF14));
    expect(AppTheme.crtColors.accentPink, const Color(0xFFA0A0A0));
    expect(AppTheme.crtColors.textPrimary, const Color(0xFFE0E0E0));

    expect(AppTheme.daycoreColors.accentCyan, const Color(0xFF4A90D9));
    expect(AppTheme.daycoreColors.accentPink, const Color(0xFFD66B8C));
    expect(AppTheme.daycoreColors.textPrimary, const Color(0xFF3A3530));

    expect(AppTheme.blackwallColors.accentCyan, const Color(0xFFFF0033));
    expect(AppTheme.blackwallColors.accentPink, const Color(0xFF8A0303));
    expect(AppTheme.blackwallColors.textPrimary, const Color(0xFFFF4444));
  });
}
