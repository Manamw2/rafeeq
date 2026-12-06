import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/empty_state.dart';
import '../data/skill.dart';
import '../state/skills_providers.dart';
import 'skill_card.dart';

class SkillsPage extends ConsumerWidget {
  const SkillsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final selectedCategory = ref.watch(selectedSkillCategoryProvider);
    final selectedCategoryInfo = skillCategoryInfoFor(selectedCategory);
    final skillsAsync = ref.watch(skillsByCategoryProvider(selectedCategory));

    return Scaffold(
      appBar: AppBar(title: const Text('مكتبة المهارات')),
      body: SafeArea(
        child: skillsAsync.when(
          loading: () => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: palette.primary),
                const SizedBox(height: AppSpacing.md),
                Text('جارٍ تحميل المهارات...', style: textTheme.bodyMedium),
              ],
            ),
          ),
          error: (_, _) => EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل المهارات',
            subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(skillsStreamProvider),
          ),
          data: (skills) {
            return ListView(
              padding: AppSpacing.pagePadding,
              children: [
                for (final category in kSkillCategories) ...[
                  _CategoryCard(
                    info: category,
                    isSelected: category.id == selectedCategory,
                    onTap: () => ref
                        .read(selectedSkillCategoryProvider.notifier)
                        .select(category.id),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Padding(
                  padding: const EdgeInsets.only(
                    top: AppSpacing.xs,
                    bottom: AppSpacing.sm,
                  ),
                  child: Text(
                    selectedCategoryInfo.title,
                    style: textTheme.titleLarge,
                  ),
                ),
                if (skills.isEmpty)
                  EmptyState(
                    emoji: selectedCategoryInfo.emoji,
                    title: 'لا توجد مهارات في هذا القسم بعد',
                    subtitle: 'ستظهر المهارات هنا فور إضافتها.',
                  )
                else
                  for (final skill in skills) ...[
                    SkillCard(
                      skill: skill,
                      onTap: () =>
                          context.push(AppRoutes.skillDetailPath(skill.id)),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.info,
    required this.isSelected,
    required this.onTap,
  });

  final SkillCategoryInfo info;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      onTap: onTap,
      backgroundColor: isSelected ? palette.soft : palette.card,
      borderColor: isSelected ? palette.primary : palette.line,
      borderWidth: 2,
      borderRadius: AppSpacing.radiusCategory,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: Row(
          children: [
            Text(info.emoji, style: const TextStyle(fontSize: 40)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                info.title,
                style: textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (isSelected)
              Icon(
                Icons.check_circle_rounded,
                color: palette.primary,
                size: 26,
              ),
          ],
        ),
      ),
    );
  }
}
