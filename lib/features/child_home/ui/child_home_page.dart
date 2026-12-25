import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../schedule/data/schedule_item.dart';
import '../../schedule/state/schedule_providers.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../state/child_schedule_providers.dart';

class ChildHomePage extends ConsumerWidget {
  const ChildHomePage({super.key});

  /// Returns `true` when [item] has at least one skill that exists in the
  /// skills collection (or while skills are still loading for an item with
  /// attached skill IDs). Missing skills are skipped silently.
  bool _hasPlayableSkills(
    ScheduleItem item,
    AsyncValue<List<Skill>> skillsAsync,
  ) {
    if (item.skillIds.isEmpty) return false;
    final skills = skillsAsync.asData?.value;
    if (skills == null) {
      // Wait for ChildActivityPlayerPage to resolve while skills load.
      return !skillsAsync.hasError;
    }
    final existingIds = <String>{for (final skill in skills) skill.id};
    return item.skillIds.any(existingIds.contains);
  }

  Future<void> _markItemDone(WidgetRef ref, ScheduleItem item) async {
    await ref.read(completionsControllerProvider.notifier).markDone(item.id);
  }

  void _openItem(
    BuildContext context,
    WidgetRef ref,
    ScheduleItem item, {
    required bool isDone,
    required AsyncValue<List<Skill>> skillsAsync,
  }) {
    if (_hasPlayableSkills(item, skillsAsync)) {
      context.push(AppRoutes.childActivityPlayPath(item.id));
      return;
    }
    if (isDone) return;

    _showCompleteItemSheet(context, ref, item);
  }

  Future<void> _showCompleteItemSheet(
    BuildContext context,
    WidgetRef ref,
    ScheduleItem item,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final palette = sheetContext.colors;
        final textTheme = Theme.of(sheetContext).textTheme;

        return Container(
          decoration: BoxDecoration(
            color: palette.background,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppSpacing.radiusStage),
            ),
            border: Border(top: BorderSide(color: palette.line)),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.pageHorizontal,
            AppSpacing.md,
            AppSpacing.pageHorizontal,
            AppSpacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: palette.line,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Center(
                child: Text(item.icon, style: const TextStyle(fontSize: 64)),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                item.title.isNotEmpty ? item.title : 'النشاط',
                style: textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              if (item.time.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  item.time,
                  style: textTheme.bodyLarge?.copyWith(color: palette.mute),
                  textAlign: TextAlign.center,
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              BigButton(
                label: 'خلصت',
                icon: Icons.check_rounded,
                onPressed: () async {
                  Navigator.of(sheetContext).pop();
                  await _markItemDone(ref, item);
                },
              ),
              const SizedBox(height: AppSpacing.xs),
              BigButton(
                label: 'رجوع',
                variant: BigButtonVariant.secondary,
                onPressed: () => Navigator.of(sheetContext).pop(),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final scheduleAsync = ref.watch(childScheduleViewProvider);
    final skillsAsync = ref.watch(skillsStreamProvider);
    final isMarkingDone = ref.watch(completionsControllerProvider).isLoading;

    return Column(
      children: [
        Expanded(
          child: scheduleAsync.when(
            loading: () => Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: palette.primary),
                  const SizedBox(height: AppSpacing.md),
                  Text('جارٍ تجهيز يومك...', style: textTheme.bodyLarge),
                ],
              ),
            ),
            error: (_, _) => EmptyState(
              emoji: '💛',
              title: 'نحتاج لحظة لتجهيز يومك',
              subtitle: 'اضغط للمحاولة من جديد.',
              actionLabel: 'إعادة المحاولة',
              onAction: () {
                ref.invalidate(selectedChildScheduleStreamProvider);
                ref.invalidate(todayCompletionsStreamProvider);
              },
            ),
            data: (view) {
              if (view.isEmpty) {
                return const EmptyState(
                  emoji: '🌈',
                  title: 'يوم هادئ اليوم',
                  subtitle: 'لا توجد أنشطة مجدولة اليوم، استمتع بوقتك!',
                );
              }

              final nowItem = view.nowItem;
              final nextItem = view.nextItem;

              return ListView(
                padding: AppSpacing.pagePadding,
                children: [
                  if (view.allDone) ...[
                    const _AllDoneCard(),
                    const SizedBox(height: AppSpacing.md),
                  ] else if (nowItem != null) ...[
                    Text('الآن', style: textTheme.bodyMedium),
                    const SizedBox(height: AppSpacing.xs),
                    _NowActivityCard(
                      item: nowItem,
                      hasSkills: _hasPlayableSkills(nowItem, skillsAsync),
                      isBusy: isMarkingDone,
                      onAction: () {
                        if (_hasPlayableSkills(nowItem, skillsAsync)) {
                          context.push(
                            AppRoutes.childActivityPlayPath(nowItem.id),
                          );
                        } else {
                          _markItemDone(ref, nowItem);
                        }
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  if (!view.allDone && nextItem != null) ...[
                    Text('بعد ذلك', style: textTheme.bodyMedium),
                    const SizedBox(height: AppSpacing.xs),
                    _NextActivityCard(
                      item: nextItem,
                      onTap: () => _openItem(
                        context,
                        ref,
                        nextItem,
                        isDone: false,
                        skillsAsync: skillsAsync,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                  ],
                  Text('يومي', style: textTheme.bodyMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Container(
                    margin: const EdgeInsetsDirectional.only(
                      start: AppSpacing.xs,
                    ),
                    padding: const EdgeInsetsDirectional.only(
                      start: AppSpacing.md,
                    ),
                    decoration: BoxDecoration(
                      border: BorderDirectional(
                        start: BorderSide(color: palette.line, width: 3),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final item in view.allTodayItems) ...[
                          _TimelineActivityItem(
                            item: item,
                            isDone: view.isDone(item.id),
                            isNow: nowItem?.id == item.id,
                            onTap: () => _openItem(
                              context,
                              ref,
                              item,
                              isDone: view.isDone(item.id),
                              skillsAsync: skillsAsync,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.pageHorizontal,
            AppSpacing.xs,
            AppSpacing.pageHorizontal,
            AppSpacing.md,
          ),
          child: BigButton(
            key: const Key('child_home_nfc_button'),
            label: 'كارت',
            emoji: '📲',
            variant: BigButtonVariant.primary,
            onPressed: () => context.push(AppRoutes.childNfcScan),
          ),
        ),
      ],
    );
  }
}

class _AllDoneCard extends StatelessWidget {
  const _AllDoneCard();

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      backgroundColor: palette.sunSoft,
      borderColor: palette.sun,
      borderWidth: 2,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          const Text('🌟', style: TextStyle(fontSize: 64)),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'أحسنت، أنهيت كل شيء اليوم',
            style: textTheme.headlineSmall?.copyWith(color: palette.sunInk),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _NowActivityCard extends StatelessWidget {
  const _NowActivityCard({
    required this.item,
    required this.hasSkills,
    required this.isBusy,
    required this.onAction,
  });

  final ScheduleItem item;
  final bool hasSkills;
  final bool isBusy;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final displayTitle = item.title.isNotEmpty ? item.title : 'نشاطك الحالي';

    return AppCard(
      key: const Key('child_now_card'),
      backgroundColor: palette.sunSoft,
      borderColor: palette.sun,
      borderWidth: 3,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(item.icon, style: const TextStyle(fontSize: 60)),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayTitle,
                      style: textTheme.headlineSmall?.copyWith(
                        color: palette.sunInk,
                      ),
                    ),
                    if (item.time.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        item.time,
                        style: textTheme.titleMedium?.copyWith(
                          color: palette.sunInk,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          BigButton(
            key: const Key('child_now_action_button'),
            label: hasSkills ? 'ابدأ' : 'خلصت',
            icon: hasSkills ? Icons.play_arrow_rounded : Icons.check_rounded,
            minHeight: 62,
            onPressed: isBusy ? null : onAction,
          ),
        ],
      ),
    );
  }
}

class _NextActivityCard extends StatelessWidget {
  const _NextActivityCard({
    required this.item,
    required this.onTap,
  });

  final ScheduleItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final displayTitle = item.title.isNotEmpty ? item.title : 'النشاط التالي';

    return Opacity(
      opacity: 0.9,
      child: AppCard(
        key: const Key('child_next_card'),
        onTap: onTap,
        borderRadius: AppSpacing.radiusButton,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          child: Row(
            children: [
              Text(item.icon, style: const TextStyle(fontSize: 36)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      displayTitle,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (item.time.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(item.time, style: textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TimelineActivityItem extends StatelessWidget {
  const _TimelineActivityItem({
    required this.item,
    required this.isDone,
    required this.isNow,
    required this.onTap,
  });

  final ScheduleItem item;
  final bool isDone;
  final bool isNow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final displayTitle = item.title.isNotEmpty ? item.title : 'نشاط';

    final opacity = isDone
        ? 0.62
        : isNow
            ? 1.0
            : 0.8;

    return Opacity(
      opacity: opacity,
      child: AppCard(
        key: Key('timeline_item_${item.id}'),
        onTap: onTap,
        backgroundColor: isNow ? palette.sunSoft : palette.card,
        borderColor: isNow ? palette.sun : palette.line,
        borderWidth: isNow ? 2.5 : 1,
        borderRadius: AppSpacing.radiusButton,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: AppSpacing.minTouchTarget,
          ),
          child: Row(
            children: [
              Text(item.icon, style: const TextStyle(fontSize: 32)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      displayTitle,
                      style: textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (item.time.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.xxs),
                      Text(item.time, style: textTheme.bodyMedium),
                    ],
                  ],
                ),
              ),
              if (isDone)
                Icon(
                  Icons.check_circle_rounded,
                  key: Key('timeline_done_${item.id}'),
                  color: palette.ok,
                  size: 28,
                )
              else if (isNow)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: palette.sun,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  ),
                  child: Text(
                    'الآن',
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.sunInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
