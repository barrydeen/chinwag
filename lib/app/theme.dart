import 'package:flutter/material.dart';

import '../core/models/models.dart';

/// Monochrome-first semantic color tokens for Chinwag.
@immutable
class ChinwagColors extends ThemeExtension<ChinwagColors> {
  const ChinwagColors({
    required this.scaffold,
    required this.surface,
    required this.surfaceSubtle,
    required this.ink,
    required this.inkSecondary,
    required this.inkMuted,
    required this.hairline,
    required this.accent,
    required this.accentInk,
    required this.danger,
  });

  final Color scaffold;
  final Color surface;
  final Color surfaceSubtle;
  final Color ink;
  final Color inkSecondary;
  final Color inkMuted;
  final Color hairline;
  final Color accent;
  final Color accentInk;
  final Color danger;

  static const ChinwagColors light = ChinwagColors(
    scaffold: Color(0xFFFAFAFA),
    surface: Color(0xFFFFFFFF),
    surfaceSubtle: Color(0xFFF2F2F2),
    ink: Color(0xFF141414),
    inkSecondary: Color(0xFF595959),
    inkMuted: Color(0xFF8C8C8C),
    hairline: Color(0xFFE8E8E8),
    accent: Color(0xFF141414),
    accentInk: Color(0xFFFFFFFF),
    danger: Color(0xFFB42318),
  );

  static const ChinwagColors dark = ChinwagColors(
    scaffold: Color(0xFF0D0D0D),
    surface: Color(0xFF161616),
    surfaceSubtle: Color(0xFF1F1F1F),
    ink: Color(0xFFEFEFEF),
    inkSecondary: Color(0xFFA3A3A3),
    inkMuted: Color(0xFF737373),
    hairline: Color(0xFF262626),
    accent: Color(0xFFEFEFEF),
    accentInk: Color(0xFF0D0D0D),
    danger: Color(0xFFF04438),
  );

  @override
  ChinwagColors copyWith({
    Color? scaffold,
    Color? surface,
    Color? surfaceSubtle,
    Color? ink,
    Color? inkSecondary,
    Color? inkMuted,
    Color? hairline,
    Color? accent,
    Color? accentInk,
    Color? danger,
  }) {
    return ChinwagColors(
      scaffold: scaffold ?? this.scaffold,
      surface: surface ?? this.surface,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      ink: ink ?? this.ink,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      inkMuted: inkMuted ?? this.inkMuted,
      hairline: hairline ?? this.hairline,
      accent: accent ?? this.accent,
      accentInk: accentInk ?? this.accentInk,
      danger: danger ?? this.danger,
    );
  }

  @override
  ChinwagColors lerp(ThemeExtension<ChinwagColors>? other, double t) {
    if (other is! ChinwagColors) return this;
    return ChinwagColors(
      scaffold: Color.lerp(scaffold, other.scaffold, t) ?? scaffold,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      surfaceSubtle:
          Color.lerp(surfaceSubtle, other.surfaceSubtle, t) ?? surfaceSubtle,
      ink: Color.lerp(ink, other.ink, t) ?? ink,
      inkSecondary:
          Color.lerp(inkSecondary, other.inkSecondary, t) ?? inkSecondary,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t) ?? inkMuted,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      accentInk: Color.lerp(accentInk, other.accentInk, t) ?? accentInk,
      danger: Color.lerp(danger, other.danger, t) ?? danger,
    );
  }
}

extension ChinwagThemeContext on BuildContext {
  ChinwagColors get chinwag =>
      Theme.of(this).extension<ChinwagColors>() ?? ChinwagColors.light;
}

/// Calm, monochrome-first Material 3 theme builder for Chinwag.
abstract final class ChinwagTheme {
  static ThemeMode toFlutterThemeMode(AppThemeMode mode) {
    return switch (mode) {
      AppThemeMode.system => ThemeMode.system,
      AppThemeMode.light => ThemeMode.light,
      AppThemeMode.dark => ThemeMode.dark,
    };
  }

  /// Applies tabular lining figures for live `tok/s` readouts and timers.
  static TextStyle tabularStyle(TextStyle? base) {
    return (base ?? const TextStyle()).copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );
  }

  static ThemeData light() => _build(Brightness.light, ChinwagColors.light);

  static ThemeData dark() => _build(Brightness.dark, ChinwagColors.dark);

  static ThemeData _build(Brightness brightness, ChinwagColors colors) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.accentInk,
      secondary: colors.inkSecondary,
      onSecondary: colors.surface,
      error: colors.danger,
      onError: Colors.white,
      surface: colors.surface,
      onSurface: colors.ink,
      surfaceContainerHighest: colors.surfaceSubtle,
      onSurfaceVariant: colors.inkSecondary,
      outline: colors.hairline,
      outlineVariant: colors.hairline,
    );

    final baseText = brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    final textTheme = baseText.copyWith(
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.5,
        color: colors.ink,
      ),
      titleMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.1,
        color: colors.ink,
      ),
      titleSmall: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.0,
        color: colors.inkSecondary,
      ),
      bodyLarge: TextStyle(
        fontSize: 15.5,
        height: 1.55,
        color: colors.ink,
      ),
      bodyMedium: TextStyle(
        fontSize: 14.5,
        height: 1.5,
        color: colors.ink,
      ),
      bodySmall: TextStyle(
        fontSize: 12.5,
        height: 1.4,
        color: colors.inkSecondary,
      ),
      labelMedium: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        color: colors.inkSecondary,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: colors.inkMuted,
      ),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.scaffold,
      canvasColor: colors.surface,
      textTheme: textTheme,
      dividerColor: colors.hairline,
      dividerTheme: DividerThemeData(
        color: colors.hairline,
        thickness: 0.75,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: colors.scaffold,
        foregroundColor: colors.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        shape: Border(
          bottom: BorderSide(color: colors.hairline, width: 0.75),
        ),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.hairline, width: 0.75),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: colors.ink,
        contentTextStyle: TextStyle(color: colors.accentInk, fontSize: 13.5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surface,
        hintStyle: TextStyle(color: colors.inkMuted, fontSize: 14.5),
        labelStyle: TextStyle(color: colors.inkSecondary, fontSize: 13.5),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.hairline, width: 0.75),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.hairline, width: 0.75),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colors.ink, width: 1.0),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.accentInk,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colors.ink,
          side: BorderSide(color: colors.hairline, width: 1),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colors.ink,
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.accentInk;
          }
          return colors.inkMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return colors.accent;
          }
          return colors.surfaceSubtle;
        }),
        trackOutlineColor: WidgetStateProperty.all(colors.hairline),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colors.accent;
            }
            return colors.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) {
              return colors.accentInk;
            }
            return colors.inkSecondary;
          }),
          side: WidgetStateProperty.all(
            BorderSide(color: colors.hairline, width: 0.75),
          ),
          shape: WidgetStateProperty.all(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[colors],
    );
  }
}
