import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../guided/ui/guided_step_player_page.dart';
import '../../schedule/data/schedule_item.dart';
import '../../schedule/state/schedule_providers.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../../skills/ui/skill_video_player_page.dart';
import '../state/child_schedule_providers.dart';

/// Plays all existing skills attached to a schedule activity in order inside
/// child mode without altering the immersive system UI mode.
///
/// - Back navigation stays blocked via [PopScope].
/// - The player's close button returns straight to child home without PIN and
///   without calling `markDone`.
/// - Completing the final skill calls `markDone` and returns to child home.
class ChildActivityPlayerPage extends ConsumerStatefulWidget {
  const ChildActivityPlayerPage({
    super.key,
    required this.itemId,
  });

  final String itemId;

  @override
  ConsumerState<ChildActivityPlayerPage> createState() =>
      _ChildActivityPlayerPageState();
}

class _ChildActivityPlayerPageState
    extends ConsumerState<ChildActivityPlayerPage> {
  int _currentSkillIndex = 0;
  bool _isFinishing = false;

  void _returnToChildHome() {
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.childHome);
    }
  }

  Future<void> _completeActivity(ScheduleItem item) async {
    if (_isFinishing) return;
    setState(() => _isFinishing = true);
    await ref.read(completionsControllerProvider.notifier).markDone(item.id);
    if (!mounted) return;
    _returnToChildHome();
  }

  Future<void> _onSkillCompleted(
    ScheduleItem item,
    List<Skill> validSkills,
  ) async {
    if (_isFinishing) return;
    if (_currentSkillIndex + 1 < validSkills.length) {
      setState(() {
        _currentSkillIndex++;
      });
      return;
    }
    await _completeActivity(item);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final itemAsync = ref.watch(scheduleItemByIdProvider(widget.itemId));
    final skillsAsync = ref.watch(skillsStreamProvider);

    return PopScope(
      canPop: false,
      child: _buildBody(
        context,
        palette: palette,
        textTheme: textTheme,
        itemAsync: itemAsync,
        skillsAsync: skillsAsync,
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required AppColorPalette palette,
    required TextTheme textTheme,
    required AsyncValue<ScheduleItem?> itemAsync,
    required AsyncValue<List<Skill>> skillsAsync,
  }) {
    if (itemAsync.isLoading || skillsAsync.isLoading) {
      return Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: palette.primary),
                const SizedBox(height: AppSpacing.md),
                Text('جارٍ تجهيز النشاط...', style: textTheme.bodyLarge),
              ],
            ),
          ),
        ),
      );
    }

    if (itemAsync.hasError || skillsAsync.hasError) {
      return Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: EmptyState(
            emoji: '💛',
            title: 'نحتاج لحظة لتجهيز النشاط',
            subtitle: 'اضغط للمحاولة من جديد.',
            actionLabel: 'إعادة المحاولة',
            onAction: () {
              ref.invalidate(selectedChildScheduleStreamProvider);
              ref.invalidate(skillsStreamProvider);
            },
          ),
        ),
      );
    }

    final item = itemAsync.asData?.value;
    if (item == null) {
      return Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: EmptyState(
            emoji: '🌈',
            title: 'العودة إلى يومك',
            actionLabel: 'رجوع',
            onAction: _returnToChildHome,
          ),
        ),
      );
    }

    final allSkills = skillsAsync.asData?.value ?? const <Skill>[];
    final skillsById = <String, Skill>{
      for (final skill in allSkills) skill.id: skill,
    };

    // Silently skip any skill IDs missing from the skills collection.
    final validSkills = <Skill>[
      for (final skillId in item.skillIds)
        if (skillsById.containsKey(skillId)) skillsById[skillId]!,
    ];

    if (validSkills.isEmpty) {
      return Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: Padding(
            padding: AppSpacing.pagePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: _BackHomeButton(onPressed: _returnToChildHome),
                ),
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(item.icon, style: const TextStyle(fontSize: 72)),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          item.title.isNotEmpty ? item.title : 'النشاط',
                          style: textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        BigButton(
                          label: _isFinishing ? 'لحظة...' : 'خلصت',
                          onPressed: _isFinishing
                              ? null
                              : () => _completeActivity(item),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final safeIndex = _currentSkillIndex.clamp(0, validSkills.length - 1);
    final currentSkill = validSkills[safeIndex];
    final hasNextSkill = safeIndex + 1 < validSkills.length;

    if (currentSkill.cameraCheck) {
      return GuidedStepPlayerPage(
        key: ValueKey<String>('${item.id}_${currentSkill.id}_$safeIndex'),
        skillId: currentSkill.id,
        onExit: _returnToChildHome,
        onCompleted: () => _onSkillCompleted(item, validSkills),
      );
    }

    return SkillVideoPlayerPage(
      key: ValueKey<String>('${item.id}_${currentSkill.id}_$safeIndex'),
      skillId: currentSkill.id,
      completeButtonLabel: hasNextSkill ? 'المهارة التالية' : 'تم',
      onExit: _returnToChildHome,
      onCompleted: () => _onSkillCompleted(item, validSkills),
    );
  }
}

class _BackHomeButton extends StatelessWidget {
  const _BackHomeButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Tooltip(
      message: 'رجوع',
      child: Material(
        color: palette.card,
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
            child: Icon(
              Icons.close_rounded,
              color: palette.ink,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }
}
