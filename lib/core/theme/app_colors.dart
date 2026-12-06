import 'package:material_ui/material_ui.dart';

/// Calm, autism-friendly color tokens derived from the Rafeeq design reference.
/// Avoids harsh reds or error tones in favor of warm amber and gentle teal.
abstract final class AppColors {
  // Light palette
  static const Color lightBackground = Color(0xFFEEF5F4);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightInk = Color(0xFF23424A);
  static const Color lightMute = Color(0xFF5F7A80);
  static const Color primary = Color(0xFF2B7A78);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color lightSoft = Color(0xFFDCECE9);
  static const Color sun = Color(0xFFF2B84B);
  static const Color lightSunSoft = Color(0xFFFDECCB);
  static const Color sunInk = Color(0xFF3A2A00);
  static const Color ok = Color(0xFF5AA77F);
  static const Color lightLine = Color(0xFFD3E3E0);

  // Dark palette
  static const Color darkBackground = Color(0xFF15262A);
  static const Color darkCard = Color(0xFF1F343A);
  static const Color darkInk = Color(0xFFE6F1EF);
  static const Color darkMute = Color(0xFF9FB8B9);
  static const Color darkSoft = Color(0xFF27434A);
  static const Color darkSunSoft = Color(0xFF4A3F25);
  static const Color darkLine = Color(0xFF34505A);
}

/// Semantic color extension exposed via `Theme.of(context).extension<AppColorPalette>()`.
@immutable
class AppColorPalette extends ThemeExtension<AppColorPalette> {
  const AppColorPalette({
    required this.background,
    required this.card,
    required this.ink,
    required this.mute,
    required this.primary,
    required this.onPrimary,
    required this.soft,
    required this.sun,
    required this.sunSoft,
    required this.sunInk,
    required this.ok,
    required this.line,
  });

  final Color background;
  final Color card;
  final Color ink;
  final Color mute;
  final Color primary;
  final Color onPrimary;
  final Color soft;
  final Color sun;
  final Color sunSoft;
  final Color sunInk;
  final Color ok;
  final Color line;

  static const AppColorPalette light = AppColorPalette(
    background: AppColors.lightBackground,
    card: AppColors.lightCard,
    ink: AppColors.lightInk,
    mute: AppColors.lightMute,
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    soft: AppColors.lightSoft,
    sun: AppColors.sun,
    sunSoft: AppColors.lightSunSoft,
    sunInk: AppColors.sunInk,
    ok: AppColors.ok,
    line: AppColors.lightLine,
  );

  static const AppColorPalette dark = AppColorPalette(
    background: AppColors.darkBackground,
    card: AppColors.darkCard,
    ink: AppColors.darkInk,
    mute: AppColors.darkMute,
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    soft: AppColors.darkSoft,
    sun: AppColors.sun,
    sunSoft: AppColors.darkSunSoft,
    sunInk: AppColors.sunInk,
    ok: AppColors.ok,
    line: AppColors.darkLine,
  );

  @override
  AppColorPalette copyWith({
    Color? background,
    Color? card,
    Color? ink,
    Color? mute,
    Color? primary,
    Color? onPrimary,
    Color? soft,
    Color? sun,
    Color? sunSoft,
    Color? sunInk,
    Color? ok,
    Color? line,
  }) {
    return AppColorPalette(
      background: background ?? this.background,
      card: card ?? this.card,
      ink: ink ?? this.ink,
      mute: mute ?? this.mute,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      soft: soft ?? this.soft,
      sun: sun ?? this.sun,
      sunSoft: sunSoft ?? this.sunSoft,
      sunInk: sunInk ?? this.sunInk,
      ok: ok ?? this.ok,
      line: line ?? this.line,
    );
  }

  @override
  AppColorPalette lerp(covariant AppColorPalette? other, double t) {
    if (other == null) return this;
    return AppColorPalette(
      background: Color.lerp(background, other.background, t)!,
      card: Color.lerp(card, other.card, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      mute: Color.lerp(mute, other.mute, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      soft: Color.lerp(soft, other.soft, t)!,
      sun: Color.lerp(sun, other.sun, t)!,
      sunSoft: Color.lerp(sunSoft, other.sunSoft, t)!,
      sunInk: Color.lerp(sunInk, other.sunInk, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      line: Color.lerp(line, other.line, t)!,
    );
  }
}

extension AppColorPaletteX on BuildContext {
  AppColorPalette get colors =>
      Theme.of(this).extension<AppColorPalette>() ?? AppColorPalette.light;
}
