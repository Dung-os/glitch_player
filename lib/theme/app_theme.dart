import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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
  });

  final Color accentCyan;
  final Color accentPink;
  final Color bgOverlay;
  final Color textPrimary;
  final Color textSecondary;

  /// Marks the Cyberpunk "Blackwall" palette so widgets can swap in red noise,
  /// the digital-barrier background and 壁 glyphs.
  final bool isBlackwall;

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
  }) {
    return NeonColors(
      accentCyan: accentCyan ?? this.accentCyan,
      accentPink: accentPink ?? this.accentPink,
      bgOverlay: bgOverlay ?? this.bgOverlay,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      isBlackwall: isBlackwall ?? this.isBlackwall,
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

/// The two typefaces used by the app: VT323 for display, Share Tech Mono for
/// everything that should feel like a terminal.
abstract final class AppType {
  static final String pixelFamily =
      GoogleFonts.vt323().fontFamily ?? 'monospace';
  static final String monoFamily =
      GoogleFonts.shareTechMono().fontFamily ?? 'monospace';

  static TextStyle pixel({
    double size = 24,
    Color? color,
    double? height,
    double letterSpacing = 0,
    List<Shadow>? shadows,
  }) {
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
    return GoogleFonts.shareTechMono(
      fontSize: size,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
      fontWeight: weight,
      shadows: shadows,
    );
  }
}

abstract final class AppTheme {
  // 🎯 ТЕМНАЯ ТЕМА (без изменений)
  static const NeonColors darkColors = NeonColors(
    accentCyan: Color(0xFF00FFCC),
    accentPink: Color(0xFFFFB6C1),
    bgOverlay: Color(0xFF101010),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFF9A9AA3),
  );

  // 🎯 CRT ТЕМА (без изменений)
  static const NeonColors crtColors = NeonColors(
    accentCyan: Color(0xFF39FF14),
    accentPink: Color(0xFFA0A0A0),
    bgOverlay: Color(0xFF333333),
    textPrimary: Color(0xFFE0E0E0),
    textSecondary: Color(0xFFB8B8B8),
  );

  // 🎯 СВЕТЛАЯ ТЕМА (DAYCORE) - сделана мягче
  static const NeonColors daycoreColors = NeonColors(
    accentCyan: Color(0xFF4A90D9),     // Приглушенный васильковый вместо кислотного
    accentPink: Color(0xFFD66B8C),     // Пыльно-розовый вместо неона
    bgOverlay: Color(0xFFFAF5E8),      // Теплый кремовый вместо белого
    textPrimary: Color(0xFF3A3530),    // Мягкий темно-серый вместо черного
    textSecondary: Color(0xFF7A7065),  // Приглушенный серо-коричневый
  );

  // 🎯 BLACKWALL — Cyberpunk 2077: Phantom Liberty. Агрессивная красная
  // цифровая энергия, черный лёд, запретная граница.
  static const NeonColors blackwallColors = NeonColors(
    accentCyan: Color(0xFFFF0033),     // Кроваво-красный
    accentPink: Color(0xFF8A0303),     // Тёмно-бордовый
    bgOverlay: Color(0xFF050000),      // Почти чёрный с красным оттенком
    textPrimary: Color(0xFFFF4444),    // Алый
    textSecondary: Color(0xFF660000),  // Тусклый красный
    isBlackwall: true,
  );

  static const Color _darkBackground = Color(0xFF0A0A0A);
  static const Color _crtBackground = Color(0xFF2A2A2A);
  static const Color _paperBackground = Color(0xFFF2EBD9); // Более мягкий фон для бумаги
  static const Color _blackwallBackground = Color(0xFF0A0000);

  static ThemeData get dark => _build(
    background: _darkBackground,
    colors: darkColors,
    brightness: Brightness.dark,
  );

  static ThemeData get crt => _build(
    background: _crtBackground,
    colors: crtColors,
    brightness: Brightness.dark,
  );

  static ThemeData get daycore => _build(
    background: _paperBackground,
    colors: daycoreColors,
    brightness: Brightness.light,
  );

  static ThemeData get blackwall => _build(
    background: _blackwallBackground,
    colors: blackwallColors,
    brightness: Brightness.dark,
  );

  static ThemeData forVariant(AppThemeVariant variant) {
    return switch (variant) {
      AppThemeVariant.dark => dark,
      AppThemeVariant.crt => crt,
      AppThemeVariant.daycore => daycore,
      AppThemeVariant.blackwall => blackwall,
    };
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