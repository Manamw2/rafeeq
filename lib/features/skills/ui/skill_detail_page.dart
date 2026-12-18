import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../data/skill.dart';
import '../state/skills_providers.dart';

class SkillDetailPage extends ConsumerWidget {
  const SkillDetailPage({
    super.key,
    required this.skillId,
  });

  final String skillId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final skillAsync = ref.watch(skillByIdProvider(skillId));

    final appBarTitle = skillAsync.asData?.value?.title.isNotEmpty == true
        ? skillAsync.asData!.value!.title
        : 'تفاصيل المهارة';

    return Scaffold(
      appBar: AppBar(title: Text(appBarTitle)),
      body: SafeArea(
        child: skillAsync.when(
          loading: () => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: palette.primary),
                const SizedBox(height: AppSpacing.md),
                Text('جارٍ تحميل المهارة...', style: textTheme.bodyMedium),
              ],
            ),
          ),
          error: (_, _) => EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل المهارة',
            subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(skillsStreamProvider),
          ),
          data: (skill) {
            if (skill == null) {
              return EmptyState(
                emoji: '📚',
                title: 'المهارة غير متوفرة',
                subtitle: 'لم نعثر على هذه المهارة حاليًا.',
                actionLabel: 'إعادة المحاولة',
                onAction: () => ref.invalidate(skillsStreamProvider),
              );
            }

            final categoryInfo = skillCategoryInfoFor(skill.category);

            return ListView(
              padding: AppSpacing.pagePadding,
              children: [
                _SkillPreviewStage(
                  thumbnailUrl: skill.thumbnail,
                  fallbackEmoji: categoryInfo.emoji,
                ),
                const SizedBox(height: AppSpacing.md),
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    _InfoChip(
                      label: '${categoryInfo.emoji} ${categoryInfo.title}',
                    ),
                    _InfoChip(
                      label: formatArabicStepCount(skill.steps.length),
                    ),
                    _InfoChip(
                      label: skill.cameraCheck ? 'بفحص الكاميرا' : 'فيديو فقط',
                      highlighted: skill.cameraCheck,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('الخطوات', style: textTheme.titleMedium),
                      const SizedBox(height: AppSpacing.sm),
                      if (skill.steps.isEmpty)
                        Text(
                          'لا توجد خطوات مسجّلة لهذه المهارة بعد.',
                          style: textTheme.bodyMedium,
                        )
                      else
                        for (var i = 0; i < skill.steps.length; i++) ...[
                          _StepRow(
                            number: i + 1,
                            text: skill.steps[i].text.isNotEmpty
                                ? skill.steps[i].text
                                : 'الخطوة ${i + 1}',
                          ),
                          if (i < skill.steps.length - 1)
                            const Divider(height: AppSpacing.md),
                        ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                BigButton(
                  label: 'ابدأ الآن',
                  icon: Icons.play_arrow_rounded,
                  onPressed: () => context.push(
                    skill.cameraCheck
                        ? AppRoutes.skillGuidedPath(skill.id)
                        : AppRoutes.skillPlayPath(skill.id),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SkillPreviewStage extends StatelessWidget {
  const _SkillPreviewStage({
    required this.thumbnailUrl,
    required this.fallbackEmoji,
  });

  final String thumbnailUrl;
  final String fallbackEmoji;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = context.colors;
    final gradientColors = isDark
        ? const [Color(0xFF2B4A50), Color(0xFF2F4A3A)]
        : const [Color(0xFFCFE6E2), Color(0xFFE9F3D9)];

    final fallback = Center(
      child: Text(
        fallbackEmoji,
        style: const TextStyle(fontSize: 72),
      ),
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 240),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusStage),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: gradientColors,
                ),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (thumbnailUrl.isNotEmpty)
                    Image.network(
                      thumbnailUrl,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, loadingProgress) {
                        if (loadingProgress == null) return child;
                        return fallback;
                      },
                      errorBuilder: (_, _, _) => fallback,
                    )
                  else
                    fallback,
                  PositionedDirectional(
                    bottom: AppSpacing.sm,
                    end: AppSpacing.sm,
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: palette.card,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        Icons.play_arrow_rounded,
                        color: palette.ink,
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({
    required this.label,
    this.highlighted = false,
  });

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: highlighted ? palette.sunSoft : palette.soft,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
      ),
      child: Text(
        label,
        style: textTheme.labelMedium?.copyWith(
          color: highlighted ? palette.sunInk : palette.ink,
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.number,
    required this.text,
  });

  final int number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          decoration: BoxDecoration(
            color: palette.soft,
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          ),
          alignment: Alignment.center,
          child: Text(
            '$number',
            style: textTheme.labelMedium?.copyWith(
              color: palette.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(text, style: textTheme.bodyLarge),
        ),
      ],
    );
  }
}
