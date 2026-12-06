import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

enum BigButtonVariant { primary, secondary, sun }

/// Child-friendly primary action button with a minimum height of 58px (56px+).
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = BigButtonVariant.primary,
    this.icon,
    this.emoji,
    this.minHeight = AppSpacing.buttonHeight,
    this.expanded = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final BigButtonVariant variant;
  final IconData? icon;
  final String? emoji;
  final double minHeight;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final effectiveMinHeight =
        minHeight < AppSpacing.minTouchTarget ? AppSpacing.minTouchTarget : minHeight;

    final (Color background, Color foreground) = switch (variant) {
      BigButtonVariant.primary => (palette.primary, palette.onPrimary),
      BigButtonVariant.secondary => (palette.soft, palette.ink),
      BigButtonVariant.sun => (palette.sun, palette.sunInk),
    };

    final child = Row(
      mainAxisSize: expanded ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (emoji != null) ...[
          Text(emoji!, style: const TextStyle(fontSize: 20)),
          const SizedBox(width: AppSpacing.xs),
        ] else if (icon != null) ...[
          Icon(icon, size: 22, color: foreground),
          const SizedBox(width: AppSpacing.xs),
        ],
        Flexible(
          child: Text(
            label,
            textAlign: TextAlign.center,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );

    return SizedBox(
      width: expanded ? double.infinity : null,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          shadowColor: Colors.transparent,
          backgroundColor: background,
          foregroundColor: foreground,
          disabledBackgroundColor: background.withValues(alpha: 0.45),
          disabledForegroundColor: foreground.withValues(alpha: 0.6),
          minimumSize: Size(expanded ? double.infinity : 0, effectiveMinHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusButton),
          ),
          textStyle: Theme.of(context).textTheme.labelLarge,
        ),
        child: child,
      ),
    );
  }
}
