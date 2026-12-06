import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../data/child_profile.dart';
import '../state/children_providers.dart';
import 'child_form_sheet.dart';

class ChildPickerPage extends ConsumerWidget {
  const ChildPickerPage({super.key});

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ChildProfile child,
  ) async {
    final palette = context.colors;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: palette.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            side: BorderSide(color: palette.line),
          ),
          title: const Text('حذف ملف الطفل'),
          content: Text('هل تريد حذف ملف "${child.name}"؟'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: palette.primary,
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
              child: const Text('حذف'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) return;

    final deleted = await ref
        .read(childrenControllerProvider.notifier)
        .deleteChild(child.id);
    if (!deleted && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّر حذف الملف الآن، حاول مرة أخرى.'),
        ),
      );
    }
  }

  void _pickChild(BuildContext context, WidgetRef ref, ChildProfile child) {
    ref.read(selectedChildIdProvider.notifier).select(child.id);
    context.go(AppRoutes.caregiverHome);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final childrenAsync = ref.watch(childrenStreamProvider);
    final selectedChildId = ref.watch(selectedChildIdProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('من سيتعلّم اليوم؟')),
      body: SafeArea(
        child: childrenAsync.when(
          loading: () => Center(
            child: CircularProgressIndicator(color: palette.primary),
          ),
          error: (_, _) => EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل ملفات الأطفال',
            subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(childrenStreamProvider),
          ),
          data: (children) {
            if (children.isEmpty) {
              return EmptyState(
                emoji: '🌱',
                title: 'لا يوجد أطفال بعد',
                subtitle: 'أضف ملف طفلك الأول لتبدأ رحلة التعلّم مع رفيق.',
                actionLabel: '＋ إضافة طفل',
                onAction: () => showChildFormSheet(context),
              );
            }

            return ListView(
              padding: AppSpacing.pagePadding,
              children: [
                for (final child in children) ...[
                  _ChildProfileCard(
                    child: child,
                    isSelected: child.id == selectedChildId,
                    onPick: () => _pickChild(context, ref, child),
                    onEdit: () => showChildFormSheet(
                      context,
                      initialChild: child,
                    ),
                    onDelete: () => _confirmDelete(context, ref, child),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                const SizedBox(height: AppSpacing.xs),
                BigButton(
                  label: '＋ إضافة طفل',
                  variant: BigButtonVariant.secondary,
                  onPressed: () => showChildFormSheet(context),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ChildProfileCard extends StatelessWidget {
  const _ChildProfileCard({
    required this.child,
    required this.isSelected,
    required this.onPick,
    required this.onEdit,
    required this.onDelete,
  });

  final ChildProfile child;
  final bool isSelected;
  final VoidCallback onPick;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      onTap: onPick,
      backgroundColor: isSelected ? palette.soft : palette.card,
      borderColor: isSelected ? palette.primary : palette.line,
      borderWidth: 2,
      borderRadius: AppSpacing.radiusCategory,
      child: Row(
        children: [
          Text(child.avatar, style: const TextStyle(fontSize: 44)),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(child.name, style: textTheme.titleMedium),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  formatArabicAge(child.age),
                  style: textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          _CardActionButton(
            icon: Icons.edit_outlined,
            tooltip: 'تعديل',
            onPressed: onEdit,
          ),
          const SizedBox(width: AppSpacing.xs),
          _CardActionButton(
            icon: Icons.delete_outline_rounded,
            tooltip: 'حذف',
            onPressed: onDelete,
          ),
        ],
      ),
    );
  }
}

class _CardActionButton extends StatelessWidget {
  const _CardActionButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: palette.background,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: SizedBox(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            child: Icon(icon, size: 22, color: palette.ink),
          ),
        ),
      ),
    );
  }
}
