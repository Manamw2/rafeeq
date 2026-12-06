import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

import 'app_colors.dart';
import 'app_spacing.dart';

/// Builds the light and dark Material themes for Rafeeq using the Cairo font
/// and calm, accessible styling.
abstract final class AppTheme {
  static ThemeData get light => _build(
        brightness: Brightness.light,
        palette: AppColorPalette.light,
      );

  static ThemeData get dark => _build(
        brightness: Brightness.dark,
        palette: AppColorPalette.dark,
      );

  static ThemeData _build({
    required Brightness brightness,
    required AppColorPalette palette,
  }) {
    final baseTextTheme = GoogleFonts.cairoTextTheme(
      brightness == Brightness.light
          ? ThemeData.light().textTheme
          : ThemeData.dark().textTheme,
    );

    final textTheme = baseTextTheme
        .copyWith(
          displaySmall: baseTextTheme.displaySmall?.copyWith(
            fontSize: 34,
            fontWeight: FontWeight.w800,
            height: 1.3,
          ),
          headlineMedium: baseTextTheme.headlineMedium?.copyWith(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            height: 1.35,
          ),
          headlineSmall: baseTextTheme.headlineSmall?.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            height: 1.35,
          ),
          titleLarge: baseTextTheme.titleLarge?.copyWith(
            fontSize: 20,
            fontWeight: FontWeight.w800,
            height: 1.4,
          ),
          titleMedium: baseTextTheme.titleMedium?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.4,
          ),
          bodyLarge: baseTextTheme.bodyLarge?.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w400,
            height: 1.5,
          ),
          bodyMedium: baseTextTheme.bodyMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w400,
            height: 1.5,
            color: palette.mute,
          ),
          labelLarge: baseTextTheme.labelLarge?.copyWith(
            fontSize: 18,
            fontWeight: FontWeight.w800,
            height: 1.3,
          ),
          labelMedium: baseTextTheme.labelMedium?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.3,
          ),
        )
        .apply(
          bodyColor: palette.ink,
          displayColor: palette.ink,
        );

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: palette.primary,
      onPrimary: palette.onPrimary,
      primaryContainer: palette.soft,
      onPrimaryContainer: palette.ink,
      secondary: palette.sun,
      onSecondary: palette.sunInk,
      secondaryContainer: palette.sunSoft,
      onSecondaryContainer: palette.sunInk,
      tertiary: palette.ok,
      onTertiary: Colors.white,
      // Warm amber instead of harsh red to preserve positive-only child UI.
      error: palette.sun,
      onError: palette.sunInk,
      surface: palette.card,
      onSurface: palette.ink,
      onSurfaceVariant: palette.mute,
      outline: palette.line,
      outlineVariant: palette.line,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.background,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[palette],
      appBarTheme: AppBarTheme(
        backgroundColor: palette.background,
        foregroundColor: palette.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: textTheme.headlineSmall?.copyWith(color: palette.ink),
      ),
      dividerTheme: DividerThemeData(
        color: palette.line,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.md,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          borderSide: BorderSide(color: palette.line, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          borderSide: BorderSide(color: palette.line, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
          borderSide: BorderSide(color: palette.primary, width: 2),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: AppSpacing.bottomNavHeight,
        backgroundColor: palette.card,
        surfaceTintColor: Colors.transparent,
        indicatorColor: palette.soft,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            fontSize: 13,
            fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            color: isSelected ? palette.primary : palette.mute,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 26,
            color: isSelected ? palette.primary : palette.mute,
          );
        }),
      ),
    );
  }
}
