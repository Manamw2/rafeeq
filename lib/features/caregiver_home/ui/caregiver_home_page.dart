import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/step_progress_bar.dart';
import '../../children/state/children_providers.dart';
import '../../parent_pin/state/parent_pin_providers.dart';

class CaregiverHomePage extends ConsumerWidget {
  const CaregiverHomePage({super.key});

  Future<void> _openChildMode(BuildContext context, WidgetRef ref) async {
    try {
      final hasPin =
          await ref.read(parentPinControllerProvider.notifier).hasPin();
      if (!context.mounted) return;

      if (hasPin) {
        final entered = await ref
            .read(childModeProvider.notifier)
            .enterChildMode();
        if (!context.mounted) return;
        if (entered) {
          context.go(AppRoutes.childHome);
        } else {
          context.go(AppRoutes.childPicker);
        }
      } else {
        context.go(AppRoutes.pinSetup);
      }
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّر التحقق من رمز المشرف الآن، حاول مرة أخرى.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final selectedChild = ref.watch(selectedChildProvider);
    final summaryTitle = selectedChild != null
        ? 'جدول ${selectedChild.name} اليوم'
        : 'ملخص اليوم';

    return Scaffold(
      appBar: AppBar(
        title: const Text('الرئيسية'),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: AppSpacing.md),
            child: Tooltip(
              message: 'تبديل الطفل',
              child: Material(
                color: palette.card,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
                  side: BorderSide(color: palette.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.go(AppRoutes.childPicker),
                  child: SizedBox(
                    width: 48,
                    height: 48,
                    child: Center(
                      child: Text(
                        selectedChild?.avatar ?? '👧',
                        style: const TextStyle(fontSize: 24),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(summaryTitle, style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.sm),
                  const StepProgressBar(
                    currentStep: 2,
                    totalSteps: 5,
                    showLabel: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            BigButton(
              key: const Key('caregiver_home_nfc_scan_button'),
              label: 'مسح كارت NFC',
              emoji: '📲',
              variant: BigButtonVariant.primary,
              onPressed: () => context.push(AppRoutes.caregiverNfcScan),
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              label: 'وضع الطفل',
              emoji: '🧒',
              variant: BigButtonVariant.sun,
              onPressed: () => _openChildMode(context, ref),
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              label: 'تبديل الطفل',
              variant: BigButtonVariant.secondary,
              onPressed: () => context.go(AppRoutes.childPicker),
            ),
          ],
        ),
      ),
    );
  }
}
