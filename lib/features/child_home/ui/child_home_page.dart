import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';

class ChildHomePage extends ConsumerWidget {
  const ChildHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: AppSpacing.pagePadding,
      children: [
        Text('الآن', style: textTheme.bodyMedium),
        const SizedBox(height: AppSpacing.xs),
        AppCard(
          backgroundColor: palette.sunSoft,
          borderColor: palette.sun,
          borderWidth: 2,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Row(
            children: [
              const Text('🌟', style: TextStyle(fontSize: 56)),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('نشاطك الحالي', style: textTheme.headlineSmall),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'جاهز لخطوة جديدة اليوم!',
                      style: textTheme.bodyLarge,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
