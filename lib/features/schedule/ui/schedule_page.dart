import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../children/state/children_providers.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../data/schedule_item.dart';
import '../state/schedule_providers.dart';
import 'schedule_form_page.dart';

class SchedulePage extends ConsumerWidget {
  const SchedulePage({super.key});

  Future<void> _deleteItem(
    BuildContext context,
    WidgetRef ref,
    ScheduleItem item,
  ) async {
    final confirmed = await showDeleteScheduleItemDialog(
      context,
      title: item.title,
    );
    if (!confirmed || !context.mounted) return;

    final deleted = await ref
        .read(scheduleControllerProvider.notifier)
        .deleteItem(item.id);
    if (!deleted && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّر حذف النشاط الآن، حاول مرة أخرى.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final selectedChildId = ref.watch(selectedChildIdProvider);
    final selectedChild = ref.watch(selectedChildProvider);
    final selectedWeekday = ref.watch(selectedScheduleWeekdayProvider);
    final itemsAsync = ref.watch(scheduleItemsForWeekdayProvider(selectedWeekday));
    final skillsList = ref.watch(skillsStreamProvider).asData?.value;
    final skillsById = <String, Skill>{
      if (skillsList != null)
        for (final skill in skillsList) skill.id: skill,
    };

    final title = selectedChild != null
        ? 'جدول ${selectedChild.name}'
        : 'الجدول';

    if (selectedChildId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          child: EmptyState(
            emoji: '👧',
            title: 'اختر طفلًا أولًا',
            subtitle: 'اختر ملف الطفل لعرض جدوله اليومي وتنظيم أنشطته.',
            actionLabel: 'اختيار طفل',
            onAction: () => context.go(AppRoutes.childPicker),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: itemsAsync.when(
          loading: () => Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: palette.primary),
                const SizedBox(height: AppSpacing.md),
                Text('جارٍ تحميل الجدول...', style: textTheme.bodyMedium),
              ],
            ),
          ),
          error: (_, _) => EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل الجدول',
            subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(selectedChildScheduleStreamProvider),
          ),
          data: (items) {
            return ListView(
              padding: AppSpacing.pagePadding,
              children: [
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: [
                    for (final day in kScheduleWeekdays)
                      _WeekdayChip(
                        label: day.label,
                        selected: day.weekday == selectedWeekday,
                        onTap: () => ref
                            .read(selectedScheduleWeekdayProvider.notifier)
                            .select(day.weekday),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                if (items.isEmpty)
                  EmptyState(
                    emoji: '🗓️',
                    title: 'لا توجد أنشطة في يوم ${weekdayArabicLabel(selectedWeekday)}',
                    subtitle: 'أضف نشاطًا جديدًا لتنظيم روتين الطفل.',
                    actionLabel: '＋ إضافة نشاط',
                    onAction: () => context.push(AppRoutes.scheduleAdd),
                  )
                else ...[
                  for (final item in items) ...[
                    _ScheduleItemCard(
                      item: item,
                      attachedSkills: <Skill>[
                        for (final skillId in item.skillIds)
                          if (skillsById.containsKey(skillId))
                            skillsById[skillId]!,
                      ],
                      onTap: () =>
                          context.push(AppRoutes.scheduleEditPath(item.id)),
                      onDelete: () => _deleteItem(context, ref, item),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  const SizedBox(height: AppSpacing.xs),
                  BigButton(
                    label: '＋ إضافة نشاط',
                    onPressed: () => context.push(AppRoutes.scheduleAdd),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _WeekdayChip extends StatelessWidget {
  const _WeekdayChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Material(
      color: selected ? palette.soft : palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: selected ? palette.primary : palette.line,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(minHeight: 50, minWidth: 52),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: textTheme.bodyMedium?.copyWith(
              color: palette.ink,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ScheduleItemCard extends StatelessWidget {
  const _ScheduleItemCard({
    required this.item,
    required this.attachedSkills,
    required this.onTap,
    required this.onDelete,
  });

  final ScheduleItem item;
  final List<Skill> attachedSkills;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final displayTitle = item.title.isNotEmpty ? item.title : 'نشاط';
    final repeatSummary = formatRepeatDays(item.days);
    final metaParts = <String>[
      if (item.time.isNotEmpty) item.time,
      repeatSummary,
    ];

    return AppCard(
      onTap: onTap,
      borderRadius: AppSpacing.radiusButton,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(item.icon, style: const TextStyle(fontSize: 34)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      metaParts.join(' · '),
                      style: textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Tooltip(
                message: 'حذف',
                child: Material(
                  color: palette.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
                    side: BorderSide(color: palette.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onDelete,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: Icon(
                        Icons.delete_outline_rounded,
                        size: 22,
                        color: palette.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (attachedSkills.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: [
                for (var i = 0; i < attachedSkills.length; i++)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: palette.soft,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                    ),
                    child: Text(
                      '${i + 1}. ${attachedSkills[i].title}',
                      style: textTheme.labelMedium?.copyWith(
                        color: palette.ink,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
