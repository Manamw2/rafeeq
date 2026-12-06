import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../data/skill.dart';

/// Card representing a single skill inside the skills library list.
class SkillCard extends StatelessWidget {
  const SkillCard({
    super.key,
    required this.skill,
    required this.onTap,
  });

  final Skill skill;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final categoryInfo = skillCategoryInfoFor(skill.category);
    final displayTitle =
        skill.title.isNotEmpty ? skill.title : 'مهارة بدون عنوان';

    return AppCard(
      onTap: onTap,
      borderRadius: AppSpacing.radiusButton,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: Row(
          children: [
            _SkillThumbnail(
              thumbnailUrl: skill.thumbnail,
              fallbackEmoji: categoryInfo.emoji,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    displayTitle,
                    style: textTheme.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xxs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        formatArabicStepCount(skill.steps.length),
                        style: textTheme.bodyMedium,
                      ),
                      Text('·', style: textTheme.bodyMedium),
                      _CameraModeBadge(cameraCheck: skill.cameraCheck),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Icon(
              Icons.chevron_right_rounded,
              color: palette.mute,
              size: 26,
            ),
          ],
        ),
      ),
    );
  }
}

class _SkillThumbnail extends StatelessWidget {
  const _SkillThumbnail({
    required this.thumbnailUrl,
    required this.fallbackEmoji,
  });

  final String thumbnailUrl;
  final String fallbackEmoji;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final placeholder = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: palette.soft,
        borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
      ),
      alignment: Alignment.center,
      child: Text(
        fallbackEmoji,
        style: const TextStyle(fontSize: 30),
      ),
    );

    if (thumbnailUrl.isEmpty) {
      return placeholder;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
      child: SizedBox(
        width: 56,
        height: 56,
        child: Image.network(
          thumbnailUrl,
          fit: BoxFit.cover,
          loadingBuilder: (context, child, loadingProgress) {
            if (loadingProgress == null) return child;
            return placeholder;
          },
          errorBuilder: (_, _, _) => placeholder,
        ),
      ),
    );
  }
}

class _CameraModeBadge extends StatelessWidget {
  const _CameraModeBadge({required this.cameraCheck});

  final bool cameraCheck;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.xs + 2,
        vertical: 2,
      ),
      decoration: BoxDecoration(
        color: cameraCheck ? palette.sunSoft : palette.soft,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            cameraCheck
                ? Icons.photo_camera_outlined
                : Icons.play_circle_outline_rounded,
            size: 14,
            color: cameraCheck ? palette.sunInk : palette.ink,
          ),
          const SizedBox(width: AppSpacing.xxs),
          Text(
            cameraCheck ? 'بفحص الكاميرا' : 'فيديو فقط',
            style: textTheme.labelMedium?.copyWith(
              fontSize: 13,
              color: cameraCheck ? palette.sunInk : palette.ink,
            ),
          ),
        ],
      ),
    );
  }
}
