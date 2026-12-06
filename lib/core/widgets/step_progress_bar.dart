import 'package:material_ui/material_ui.dart';

import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Smoothly animated step progress bar that fills naturally in RTL.
class StepProgressBar extends StatelessWidget {
  const StepProgressBar({
    super.key,
    required this.currentStep,
    required this.totalSteps,
    this.showLabel = false,
    this.height = 12,
    this.fillColor,
    this.trackColor,
  });

  final int currentStep;
  final int totalSteps;
  final bool showLabel;
  final double height;
  final Color? fillColor;
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final safeTotal = totalSteps <= 0 ? 1 : totalSteps;
    final clampedStep = currentStep.clamp(0, safeTotal);
    final progress = clampedStep / safeTotal;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showLabel) ...[
          Text(
            'الخطوة $clampedStep من $safeTotal',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: palette.mute,
                ),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          child: Container(
            height: height,
            color: trackColor ?? palette.soft,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: progress),
              duration: const Duration(milliseconds: 450),
              curve: Curves.easeOutCubic,
              builder: (context, value, _) {
                return Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: value,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: fillColor ?? palette.primary,
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusPill,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
