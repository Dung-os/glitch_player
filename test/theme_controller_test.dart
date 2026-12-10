import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glitch_player/services/app_settings.dart';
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
    expect(AppTheme.darkColors.accentCyan, const Color(0xFF56B8B0));
    expect(AppTheme.darkColors.accentPink, const Color(0xFFD698A8));
    expect(AppTheme.darkColors.textPrimary, const Color(0xFFE6EAF0));

    expect(AppTheme.crtColors.accentCyan, const Color(0xFF6BBF73));
    expect(AppTheme.crtColors.accentPink, const Color(0xFFB5ABA0));
    expect(AppTheme.crtColors.textPrimary, const Color(0xFFDCE2DC));

    expect(AppTheme.daycoreColors.accentCyan, const Color(0xFF4A90D9));
    expect(AppTheme.daycoreColors.accentPink, const Color(0xFFC8748E));
    expect(AppTheme.daycoreColors.textPrimary, const Color(0xFF35312C));

    expect(AppTheme.blackwallColors.accentCyan, const Color(0xFFD45562));
    expect(AppTheme.blackwallColors.accentPink, const Color(0xFF9E4650));
    expect(AppTheme.blackwallColors.textPrimary, const Color(0xFFE8C8CC));
  });

  test('all four contrast palettes define vivid neon accents and deep backgrounds', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await AppSettings.instance.setFontPreset(AppFontPreset.systemMono);
    addTearDown(() => AppSettings.instance.resetToDefaults());

    final NeonColors dark = AppTheme.colorsFor(
      AppThemeVariant.dark,
      intensity: ThemeIntensity.contrast,
    );
    expect(dark.isContrast, isTrue);
    expect(dark.accentCyan, const Color(0xFF00FFCC));
    expect(dark.accentPink, const Color(0xFFFF2E93));
    expect(dark.bgOverlay, const Color(0xFF0D0F14));
    expect(dark.textPrimary, const Color(0xFFFFFFFF));
    expect(dark.textSecondary, const Color(0xFFA5B0C2));
    expect(
      AppTheme.forVariant(
        AppThemeVariant.dark,
        intensity: ThemeIntensity.contrast,
      ).scaffoldBackgroundColor,
      const Color(0xFF050608),
    );

    final NeonColors crt = AppTheme.colorsFor(
      AppThemeVariant.crt,
      intensity: ThemeIntensity.contrast,
    );
    expect(crt.isContrast, isTrue);
    expect(crt.accentCyan, const Color(0xFF39FF14));
    expect(crt.accentPink, const Color(0xFFC0FF9E));
    expect(crt.bgOverlay, const Color(0xFF152015));
    expect(crt.textPrimary, const Color(0xFFEAFFEA));
    expect(crt.textSecondary, const Color(0xFF78B878));
    expect(
      AppTheme.forVariant(
        AppThemeVariant.crt,
        intensity: ThemeIntensity.contrast,
      ).scaffoldBackgroundColor,
      const Color(0xFF0B120B),
    );

    final NeonColors daycore = AppTheme.colorsFor(
      AppThemeVariant.daycore,
      intensity: ThemeIntensity.contrast,
    );
    expect(daycore.isContrast, isTrue);
    expect(daycore.accentCyan, const Color(0xFF0077FF));
    expect(daycore.accentPink, const Color(0xFFFF1E6E));
    expect(daycore.bgOverlay, const Color(0xFFFFFDF7));
    expect(daycore.textPrimary, const Color(0xFF141210));
    expect(daycore.textSecondary, const Color(0xFF5C554D));
    expect(
      AppTheme.forVariant(
        AppThemeVariant.daycore,
        intensity: ThemeIntensity.contrast,
      ).scaffoldBackgroundColor,
      const Color(0xFFF4EFE2),
    );

    final NeonColors blackwall = AppTheme.colorsFor(
      AppThemeVariant.blackwall,
      intensity: ThemeIntensity.contrast,
    );
    expect(blackwall.isContrast, isTrue);
    expect(blackwall.isBlackwall, isTrue);
    expect(blackwall.accentCyan, const Color(0xFFFF0033));
    expect(blackwall.accentPink, const Color(0xFFFF4D6D));
    expect(blackwall.bgOverlay, const Color(0xFF0A0002));
    expect(blackwall.textPrimary, const Color(0xFFFF3B4E));
    expect(blackwall.textSecondary, const Color(0xFFA82032));
    expect(
      AppTheme.forVariant(
        AppThemeVariant.blackwall,
        intensity: ThemeIntensity.contrast,
      ).scaffoldBackgroundColor,
      const Color(0xFF040000),
    );

    expect(
      AppTheme.colorsFor(AppThemeVariant.dark, intensity: ThemeIntensity.soft)
          .isContrast,
      isFalse,
    );
  });
}
