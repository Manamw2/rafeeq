import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';

/// Four-dot indicator showing how many PIN digits have been entered.
class PinDots extends StatelessWidget {
  const PinDots({
    super.key,
    required this.filledCount,
    this.length = 4,
  });

  final int filledCount;
  final int length;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < length; i++) ...[
            if (i > 0) const SizedBox(width: AppSpacing.sm),
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < filledCount ? palette.primary : Colors.transparent,
                border: Border.all(color: palette.primary, width: 2),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Calm 3x4 numeric keypad with 64px+ keys for parent PIN entry.
class PinKeypad extends StatelessWidget {
  const PinKeypad({
    super.key,
    required this.onDigitPressed,
    required this.onBackspacePressed,
    this.enabled = true,
  });

  final ValueChanged<String> onDigitPressed;
  final VoidCallback onBackspacePressed;
  final bool enabled;

  static const List<List<String>> _rows = <List<String>>[
    <String>['1', '2', '3'],
    <String>['4', '5', '6'],
    <String>['7', '8', '9'],
    <String>['', '0', '⌫'],
  ];

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var r = 0; r < _rows.length; r++) ...[
              if (r > 0) const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  for (var c = 0; c < _rows[r].length; c++) ...[
                    if (c > 0) const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: _buildKey(context, _rows[r][c]),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildKey(BuildContext context, String label) {
    if (label.isEmpty) {
      return const SizedBox(height: 64);
    }

    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isBackspace = label == '⌫';
    final radius = BorderRadius.circular(AppSpacing.radiusButton);

    return Material(
      color: isBackspace ? palette.soft : palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: palette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled
            ? () {
                if (isBackspace) {
                  onBackspacePressed();
                } else {
                  onDigitPressed(label);
                }
              }
            : null,
        borderRadius: radius,
        child: SizedBox(
          height: 64,
          child: Center(
            child: isBackspace
                ? Tooltip(
                    message: 'مسح رقم',
                    child: Icon(
                      Icons.backspace_outlined,
                      size: 24,
                      color: palette.ink,
                    ),
                  )
                : Text(
                    label,
                    style: textTheme.headlineMedium?.copyWith(
                      fontSize: 24,
                      color: palette.ink,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Calm warm-amber feedback banner (no harsh red) for PIN screens.
class PinFeedbackBanner extends StatelessWidget {
  const PinFeedbackBanner({
    super.key,
    required this.message,
  });

  final String message;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: palette.sunSoft,
        borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
        border: Border.all(color: palette.sun, width: 1.5),
      ),
      child: Text(
        message,
        style: textTheme.bodyMedium?.copyWith(
          color: palette.sunInk,
          fontWeight: FontWeight.w600,
        ),
        textAlign: TextAlign.center,
      ),
    );
  }
}
