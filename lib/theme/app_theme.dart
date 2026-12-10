import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../services/app_settings.dart';

/// Theme-aware neon palette. Read it with:
/// `Theme.of(context).extension<NeonColors>()`.
@immutable
class NeonColors extends ThemeExtension<NeonColors> {
  const NeonColors({
    required this.accentCyan,
    required this.accentPink,
    required this.bgOverlay,
    required this.textPrimary,
    required this.textSecondary,
    this.isBlackwall = false,
    this.isContrast = false,
  });

  final Color accentCyan;
  final Color accentPink;
  final Color bgOverlay;
  final Color textPrimary;
  final Color textSecondary;

  /// Marks the Cyberpunk "Blackwall" palette so widgets can swap in red noise,
  /// the digital-barrier background and 壁 glyphs.
  final bool isBlackwall;

  /// Marks vivid high-contrast neon mode (acid neon accents, crisp scanlines,
  /// dual neon glows and glares) versus the calm OLED Soft mode.
  final bool isContrast;

  Color get hairline => textPrimary.withValues(alpha: 0.12);

  Color get muted => textSecondary;

  Color get onAccent => const Color(0xFF0A0A0A);

  @override
  NeonColors copyWith({
    Color? accentCyan,
    Color? accentPink,
    Color? bgOverlay,
    Color? textPrimary,
    Color? textSecondary,
    bool? isBlackwall,
    bool? isContrast,
  }) {
    return NeonColors(
      accentCyan: accentCyan ?? this.accentCyan,
      accentPink: accentPink ?? this.accentPink,
      bgOverlay: bgOverlay ?? this.bgOverlay,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      isBlackwall: isBlackwall ?? this.isBlackwall,
      isContrast: isContrast ?? this.isContrast,
    );
  }

  @override
  NeonColors lerp(covariant ThemeExtension<NeonColors>? other, double t) {
    if (other is! NeonColors) return this;
    return NeonColors(
      accentCyan: Color.lerp(accentCyan, other.accentCyan, t)!,
      accentPink: Color.lerp(accentPink, other.accentPink, t)!,
      bgOverlay: Color.lerp(bgOverlay, other.bgOverlay, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      isBlackwall: other.isBlackwall,
      isContrast: other.isContrast,
    );
  }
}

extension NeonColorsContext on BuildContext {
  NeonColors get neonColors =>
      Theme.of(this).extension<NeonColors>() ?? AppTheme.darkColors;

  Color get appBackground => Theme.of(this).scaffoldBackgroundColor;

  bool get isDarkTheme => Theme.of(this).brightness == Brightness.dark;
}

enum AppThemeVariant { dark, crt, daycore, blackwall }

extension AppThemeVariantX on AppThemeVariant {
  String get label => switch (this) {
    AppThemeVariant.dark => 'DARK',
    AppThemeVariant.crt => 'CRT MONITOR',
    AppThemeVariant.daycore => 'DAYCORE',
    AppThemeVariant.blackwall => 'BLACKWALL',
  };
}

/// The typefaces used by the app: VT323 for display (falling back to monospace
/// when [AppFontPreset.systemMono] is active), and a user-selectable monospace
/// family for terminal UI text.
abstract final class AppType {
  static String get pixelFamily =>
      AppSettings.instance.fontPreset == AppFontPreset.systemMono
      ? 'monospace'
      : (GoogleFonts.vt323().fontFamily ?? 'monospace');

  static String get monoFamily => switch (AppSettings.instance.fontPreset) {
    AppFontPreset.shareTechMono =>
      GoogleFonts.shareTechMono().fontFamily ?? 'monospace',
    AppFontPreset.jetBrainsMono =>
      GoogleFonts.jetBrainsMono().fontFamily ?? 'monospace',
    AppFontPreset.firaCode => GoogleFonts.firaCode().fontFamily ?? 'monospace',
    AppFontPreset.systemMono => 'monospace',
  };

  static TextStyle pixel({
    double size = 24,
    Color? color,
    double? height,
    double letterSpacing = 0,
    List<Shadow>? shadows,
  }) {
    if (AppSettings.instance.fontPreset == AppFontPreset.systemMono) {
      return TextStyle(
        fontFamily: 'monospace',
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        shadows: shadows,
      );
    }
    return GoogleFonts.vt323(
      fontSize: size,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      shadows: shadows,
    );
  }

  static TextStyle mono({
    double size = 13,
    Color? color,
    double? height,
    double letterSpacing = 0,
    FontWeight weight = FontWeight.w400,
    List<Shadow>? shadows,
  }) {
    return switch (AppSettings.instance.fontPreset) {
      AppFontPreset.shareTechMono => GoogleFonts.shareTechMono(
        fontSize: size,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontWeight: weight,
        shadows: shadows,
      ),
      AppFontPreset.jetBrainsMono => GoogleFonts.jetBrainsMono(
        fontSize: size,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontWeight: weight,
        shadows: shadows,
      ),
      AppFontPreset.firaCode => GoogleFonts.firaCode(
        fontSize: size,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontWeight: weight,
        shadows: shadows,
      ),
      AppFontPreset.systemMono => TextStyle(
        fontFamily: 'monospace',
        fontSize: size,
        color: color,
        height: height,
        letterSpacing: letterSpacing,
        fontWeight: weight,
        shadows: shadows,
      ),
    };
  }
}

abstract final class AppTheme {
  // Тёмная тема — мягкий приглушённый киберпанк для OLED.
  static const NeonColors darkColors = NeonColors(
    accentCyan: Color(0xFF56B8B0),
    accentPink: Color(0xFFD698A8),
    bgOverlay: Color(0xFF14171C),
    textPrimary: Color(0xFFE6EAF0),
    textSecondary: Color(0xFF8E96A4),
  );

  // CRT тема — мягкий зелёный фосфор без кислотного пересвета.
  static const NeonColors crtColors = NeonColors(
    accentCyan: Color(0xFF6BBF73),
    accentPink: Color(0xFFB5ABA0),
    bgOverlay: Color(0xFF232826),
    textPrimary: Color(0xFFDCE2DC),
    textSecondary: Color(0xFF9AA39C),
  );

  // Светлая тема (DAYCORE) — тёплая бумага и спокойные акценты.
  static const NeonColors daycoreColors = NeonColors(
    accentCyan: Color(0xFF4A90D9),
    accentPink: Color(0xFFC8748E),
    bgOverlay: Color(0xFFF6F0E4),
    textPrimary: Color(0xFF35312C),
    textSecondary: Color(0xFF72695E),
  );

  // BLACKWALL — приглушённая бордово-алая палитра с читаемым текстом.
  static const NeonColors blackwallColors = NeonColors(
    accentCyan: Color(0xFFD45562),
    accentPink: Color(0xFF9E4650),
    bgOverlay: Color(0xFF150C0E),
    textPrimary: Color(0xFFE8C8CC),
    textSecondary: Color(0xFFA87880),
    isBlackwall: true,
  );

  // Контрастные (кислотный неон) палитры.
  static const NeonColors darkContrastColors = NeonColors(
    accentCyan: Color(0xFF00FFCC),
    accentPink: Color(0xFFFF2E93),
    bgOverlay: Color(0xFF0D0F14),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFA5B0C2),
    isContrast: true,
  );

  static const NeonColors crtContrastColors = NeonColors(
    accentCyan: Color(0xFF39FF14),
    accentPink: Color(0xFFC0FF9E),
    bgOverlay: Color(0xFF152015),
    textPrimary: Color(0xFFEAFFEA),
    textSecondary: Color(0xFF78B878),
    isContrast: true,
  );

  static const NeonColors daycoreContrastColors = NeonColors(
    accentCyan: Color(0xFF0077FF),
    accentPink: Color(0xFFFF1E6E),
    bgOverlay: Color(0xFFFFFDF7),
    textPrimary: Color(0xFF141210),
    textSecondary: Color(0xFF5C554D),
    isContrast: true,
  );

  static const NeonColors blackwallContrastColors = NeonColors(
    accentCyan: Color(0xFFFF0033),
    accentPink: Color(0xFFFF4D6D),
    bgOverlay: Color(0xFF0A0002),
    textPrimary: Color(0xFFFF3B4E),
    textSecondary: Color(0xFFA82032),
    isBlackwall: true,
    isContrast: true,
  );

  static const Color _darkBackground = Color(0xFF0E1014);
  static const Color _crtBackground = Color(0xFF1A1E1C);
  static const Color _paperBackground = Color(0xFFEDE6D6);
  static const Color _blackwallBackground = Color(0xFF0F0809);

  static const Color _darkContrastBackground = Color(0xFF050608);
  static const Color _crtContrastBackground = Color(0xFF0B120B);
  static const Color _paperContrastBackground = Color(0xFFF4EFE2);
  static const Color _blackwallContrastBackground = Color(0xFF040000);

  static NeonColors colorsFor(
    AppThemeVariant variant, {
    ThemeIntensity intensity = ThemeIntensity.soft,
  }) {
    if (intensity == ThemeIntensity.contrast) {
      return switch (variant) {
        AppThemeVariant.dark => darkContrastColors,
        AppThemeVariant.crt => crtContrastColors,
        AppThemeVariant.daycore => daycoreContrastColors,
        AppThemeVariant.blackwall => blackwallContrastColors,
      };
    }
    return switch (variant) {
      AppThemeVariant.dark => darkColors,
      AppThemeVariant.crt => crtColors,
      AppThemeVariant.daycore => daycoreColors,
      AppThemeVariant.blackwall => blackwallColors,
    };
  }

  static Color _backgroundFor(
    AppThemeVariant variant, {
    ThemeIntensity intensity = ThemeIntensity.soft,
  }) {
    if (intensity == ThemeIntensity.contrast) {
      return switch (variant) {
        AppThemeVariant.dark => _darkContrastBackground,
        AppThemeVariant.crt => _crtContrastBackground,
        AppThemeVariant.daycore => _paperContrastBackground,
        AppThemeVariant.blackwall => _blackwallContrastBackground,
      };
    }
    return switch (variant) {
      AppThemeVariant.dark => _darkBackground,
      AppThemeVariant.crt => _crtBackground,
      AppThemeVariant.daycore => _paperBackground,
      AppThemeVariant.blackwall => _blackwallBackground,
    };
  }

  static ThemeData get dark => forVariant(AppThemeVariant.dark);

  static ThemeData get crt => forVariant(AppThemeVariant.crt);

  static ThemeData get daycore => forVariant(AppThemeVariant.daycore);

  static ThemeData get blackwall => forVariant(AppThemeVariant.blackwall);

  static ThemeData forVariant(
    AppThemeVariant variant, {
    ThemeIntensity intensity = ThemeIntensity.soft,
  }) {
    return _build(
      background: _backgroundFor(variant, intensity: intensity),
      colors: colorsFor(variant, intensity: intensity),
      brightness: variant == AppThemeVariant.daycore
          ? Brightness.light
          : Brightness.dark,
    );
  }

  static ThemeData _build({
    required Color background,
    required NeonColors colors,
    required Brightness brightness,
  }) {
    final ThemeData base = ThemeData(
      brightness: brightness,
      useMaterial3: true,
    );

    final TextTheme textTheme = base.textTheme.apply(
      fontFamily: AppType.monoFamily,
      bodyColor: colors.textPrimary,
      displayColor: colors.textPrimary,
    );

    return base.copyWith(
      scaffoldBackgroundColor: background,
      canvasColor: background,
      cardColor: colors.bgOverlay,
      shadowColor: Colors.black,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: colors.accentCyan,
        onPrimary: colors.onAccent,
        secondary: colors.accentPink,
        onSecondary: colors.onAccent,
        error: colors.accentPink,
        onError: colors.onAccent,
        surface: background,
        onSurface: colors.textPrimary,
        outline: colors.textSecondary,
        shadow: Colors.black,
      ),
      textTheme: textTheme,
      iconTheme: IconThemeData(color: colors.textPrimary),
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      dividerTheme: DividerThemeData(
        color: colors.hairline,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colors.accentCyan,
        selectionColor: colors.accentCyan.withValues(alpha: 0.2),
        selectionHandleColor: colors.accentCyan,
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
    );
  }
}