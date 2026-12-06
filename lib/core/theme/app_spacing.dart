import 'package:flutter/widgets.dart';

/// Consistent spacing, border radii, and child-friendly tap target sizes.
abstract final class AppSpacing {
  // Spacing scale
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double pageHorizontal = 18;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;

  // Radii
  static const double radiusSm = 14;
  static const double radiusInput = 16;
  static const double radiusButton = 20;
  static const double radiusCard = 22;
  static const double radiusCategory = 24;
  static const double radiusStage = 26;
  static const double radiusPill = 999;

  // Touch targets (child-facing UI requires 56px+ controls)
  static const double minTouchTarget = 56;
  static const double buttonHeight = 58;
  static const double bottomNavHeight = 68;

  // Common paddings
  static const EdgeInsets pagePadding = EdgeInsets.fromLTRB(
    pageHorizontal,
    xs,
    pageHorizontal,
    lg,
  );
  static const EdgeInsets cardPadding = EdgeInsets.all(md);
}
