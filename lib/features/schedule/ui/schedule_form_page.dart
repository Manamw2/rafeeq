import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../data/schedule_item.dart';
import '../state/schedule_providers.dart';

/// Shared calm confirmation dialog for deleting a schedule item (no red styling).
Future<bool> showDeleteScheduleItemDialog(
  BuildContext context, {
  required String title,
}) async {
  final palette = context.colors;
  final displayTitle = title.trim().isNotEmpty ? title.trim() : 'هذا النشاط';

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          side: BorderSide(color: palette.line),
        ),
        title: const Text('حذف النشاط'),
        content: Text('هل تريد حذف نشاط "$displayTitle"؟'),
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

  return confirmed == true;
}

class ScheduleFormPage extends ConsumerWidget {
  const ScheduleFormPage({
    super.key,
    this.itemId,
  });

  final String? itemId;

  bool get _isEditing => itemId != null && itemId!.isNotEmpty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;

    if (!_isEditing) {
      return const _ScheduleFormBody();
    }

    final itemAsync = ref.watch(scheduleItemByIdProvider(itemId!));
    return itemAsync.when(
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('تعديل النشاط')),
        body: Center(
          child: CircularProgressIndicator(color: palette.primary),
        ),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(title: const Text('تعديل النشاط')),
        body: SafeArea(
          child: EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل النشاط',
            subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(selectedChildScheduleStreamProvider),
          ),
        ),
      ),
      data: (item) {
        if (item == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('تعديل النشاط')),
            body: SafeArea(
              child: EmptyState(
                emoji: '🗓️',
                title: 'لم يتم العثور على النشاط',
                subtitle: 'ربما تم حذف النشاط أو تبديل ملف الطفل.',
                actionLabel: 'رجوع',
                onAction: () {
                  if (context.canPop()) {
                    context.pop();
                  }
                },
              ),
            ),
          );
        }
        return _ScheduleFormBody(initialItem: item);
      },
    );
  }
}

class _ScheduleFormBody extends ConsumerStatefulWidget {
  const _ScheduleFormBody({this.initialItem});

  final ScheduleItem? initialItem;

  @override
  ConsumerState<_ScheduleFormBody> createState() => _ScheduleFormBodyState();
}

class _ScheduleFormBodyState extends ConsumerState<_ScheduleFormBody> {
  late final TextEditingController _titleController;
  TimeOfDay? _selectedTime;
  late String _selectedIcon;
  late Set<int> _selectedDays;
  late List<String> _selectedSkillIds;
  String? _validationMessage;

  bool get _isEditing => widget.initialItem != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialItem;
    _titleController = TextEditingController(text: initial?.title ?? '');
    final parsedTime =
        initial != null ? parseScheduleTime(initial.time) : null;
    _selectedTime = parsedTime != null
        ? TimeOfDay(hour: parsedTime.$1, minute: parsedTime.$2)
        : null;
    _selectedIcon = initial != null && kScheduleIcons.contains(initial.icon)
        ? initial.icon
        : kScheduleIcons.first;
    _selectedDays = Set<int>.of(initial?.days ?? const <int>[]);
    _selectedSkillIds = List<String>.of(initial?.skillIds ?? const <String>[]);
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _clearValidation() {
    if (_validationMessage != null) {
      setState(() => _validationMessage = null);
    }
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _selectedTime ?? const TimeOfDay(hour: 9, minute: 0),
      helpText: 'اختر وقت النشاط',
      cancelText: 'إلغاء',
      confirmText: 'تأكيد',
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedTime = picked;
        _validationMessage = null;
      });
    }
  }

  void _toggleDay(int weekday) {
    setState(() {
      if (_selectedDays.contains(weekday)) {
        _selectedDays.remove(weekday);
      } else {
        _selectedDays.add(weekday);
      }
    });
  }

  void _toggleSkill(String skillId) {
    setState(() {
      if (_selectedSkillIds.contains(skillId)) {
        _selectedSkillIds.remove(skillId);
      } else {
        _selectedSkillIds.add(skillId);
      }
    });
  }

  Future<void> _submit() async {
    final title = _titleController.text.trim();
    if (title.isEmpty) {
      setState(() => _validationMessage = 'يرجى كتابة اسم النشاط.');
      return;
    }

    final selectedTime = _selectedTime;
    if (selectedTime == null) {
      setState(() => _validationMessage = 'يرجى اختيار وقت النشاط.');
      return;
    }

    setState(() => _validationMessage = null);

    final formattedTime =
        formatScheduleTime(selectedTime.hour, selectedTime.minute);
    final orderedDays = <int>[
      for (final day in kScheduleWeekdays)
        if (_selectedDays.contains(day.weekday)) day.weekday,
    ];

    // Drop references to skills that no longer exist when the skills list is loaded.
    final loadedSkills = ref.read(skillsStreamProvider).asData?.value;
    final sanitizedSkillIds = loadedSkills != null
        ? _selectedSkillIds
            .where((id) => loadedSkills.any((skill) => skill.id == id))
            .toList(growable: false)
        : List<String>.unmodifiable(_selectedSkillIds);

    final controller = ref.read(scheduleControllerProvider.notifier);
    if (_isEditing) {
      final updated = widget.initialItem!.copyWith(
        title: title,
        icon: _selectedIcon,
        time: formattedTime,
        days: orderedDays,
        skillIds: sanitizedSkillIds,
      );
      final ok = await controller.updateItem(updated);
      if (!mounted) return;
      if (ok) {
        context.pop();
      } else {
        setState(
          () => _validationMessage = 'تعذّر حفظ التعديلات الآن، حاول مرة أخرى.',
        );
      }
    } else {
      final created = await controller.addItem(
        title: title,
        icon: _selectedIcon,
        time: formattedTime,
        days: orderedDays,
        skillIds: sanitizedSkillIds,
      );
      if (!mounted) return;
      if (created != null) {
        context.pop();
      } else {
        setState(
          () => _validationMessage = 'تعذّر إضافة النشاط الآن، حاول مرة أخرى.',
        );
      }
    }
  }

  Future<void> _confirmDelete() async {
    final initial = widget.initialItem;
    if (initial == null) return;

    final confirmed = await showDeleteScheduleItemDialog(
      context,
      title: initial.title,
    );
    if (!confirmed || !mounted) return;

    final ok = await ref
        .read(scheduleControllerProvider.notifier)
        .deleteItem(initial.id);
    if (!mounted) return;
    if (ok) {
      context.pop();
    } else {
      setState(
        () => _validationMessage = 'تعذّر حذف النشاط الآن، حاول مرة أخرى.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isSaving = ref.watch(scheduleControllerProvider).isLoading;
    final skillsAsync = ref.watch(skillsStreamProvider);

    final formattedTime = _selectedTime != null
        ? formatScheduleTime(_selectedTime!.hour, _selectedTime!.minute)
        : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'تعديل النشاط' : 'نشاط جديد'),
        actions: [
          if (_isEditing)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: AppSpacing.xs),
              child: IconButton(
                tooltip: 'حذف',
                onPressed: isSaving ? null : _confirmDelete,
                icon: Icon(
                  Icons.delete_outline_rounded,
                  color: palette.ink,
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            _FieldLabel('اسم النشاط'),
            const SizedBox(height: AppSpacing.xs),
            TextFormField(
              controller: _titleController,
              enabled: !isSaving,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                hintText: 'مثال: الغداء',
              ),
              onChanged: (_) => _clearValidation(),
            ),
            const SizedBox(height: AppSpacing.md),

            _FieldLabel('الوقت'),
            const SizedBox(height: AppSpacing.xs),
            _TimePickerField(
              formattedTime: formattedTime,
              enabled: !isSaving,
              onTap: _pickTime,
            ),
            const SizedBox(height: AppSpacing.md),

            _FieldLabel('الأيقونة'),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final emoji in kScheduleIcons)
                  _IconOptionTile(
                    emoji: emoji,
                    selected: _selectedIcon == emoji,
                    onTap: isSaving
                        ? null
                        : () => setState(() => _selectedIcon = emoji),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),

            _FieldLabel('أيام التكرار'),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              _selectedDays.isEmpty
                  ? 'كل يوم (اتركها بدون اختيار للتكرار يوميًا)'
                  : formatRepeatDays(_selectedDays.toList(growable: false)),
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final day in kScheduleWeekdays)
                  _SelectableChip(
                    label: day.label,
                    selected: _selectedDays.contains(day.weekday),
                    onTap: isSaving ? null : () => _toggleDay(day.weekday),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),

            _FieldLabel('المهارات المرتبطة'),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'اختر المهارات بالترتيب الذي سيؤديه الطفل',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.xs),
            _SkillsSelectorSection(
              skillsAsync: skillsAsync,
              selectedSkillIds: _selectedSkillIds,
              enabled: !isSaving,
              onToggleSkill: _toggleSkill,
              onRetry: () => ref.invalidate(skillsStreamProvider),
            ),

            if (_validationMessage != null) ...[
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: palette.sunSoft,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
                  border: Border.all(color: palette.sun, width: 1.5),
                ),
                child: Text(
                  _validationMessage!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: palette.sunInk,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            const SizedBox(height: AppSpacing.lg),
            BigButton(
              label: isSaving ? 'جاري الحفظ...' : 'حفظ',
              onPressed: isSaving ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return Text(
      text,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: palette.mute,
            fontWeight: FontWeight.w700,
          ),
    );
  }
}

class _TimePickerField extends StatelessWidget {
  const _TimePickerField({
    required this.formattedTime,
    required this.enabled,
    required this.onTap,
  });

  final String? formattedTime;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Material(
      color: palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: formattedTime != null ? palette.primary : palette.line,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              Icon(
                Icons.schedule_rounded,
                color: formattedTime != null ? palette.primary : palette.mute,
                size: 24,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  formattedTime ?? 'اختر الوقت',
                  style: textTheme.bodyLarge?.copyWith(
                    color: formattedTime != null ? palette.ink : palette.mute,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                color: palette.mute,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IconOptionTile extends StatelessWidget {
  const _IconOptionTile({
    required this.emoji,
    required this.selected,
    required this.onTap,
  });

  final String emoji;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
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
        child: SizedBox(
          width: 58,
          height: 58,
          child: Center(
            child: Text(emoji, style: const TextStyle(fontSize: 28)),
          ),
        ),
      ),
    );
  }
}

class _SelectableChip extends StatelessWidget {
  const _SelectableChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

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

class _SkillsSelectorSection extends StatelessWidget {
  const _SkillsSelectorSection({
    required this.skillsAsync,
    required this.selectedSkillIds,
    required this.enabled,
    required this.onToggleSkill,
    required this.onRetry,
  });

  final AsyncValue<List<Skill>> skillsAsync;
  final List<String> selectedSkillIds;
  final bool enabled;
  final ValueChanged<String> onToggleSkill;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return skillsAsync.when(
      loading: () => AppCard(
        child: Row(
          children: [
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: palette.primary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Text('جارٍ تحميل المهارات...', style: textTheme.bodyMedium),
          ],
        ),
      ),
      error: (_, _) => AppCard(
        backgroundColor: palette.sunSoft,
        borderColor: palette.sun,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'تعذّر تحميل المهارات الآن.',
              style: textTheme.bodyMedium?.copyWith(
                color: palette.sunInk,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              label: 'إعادة المحاولة',
              variant: BigButtonVariant.secondary,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
      data: (skills) {
        if (skills.isEmpty) {
          return AppCard(
            child: Text(
              'لا توجد مهارات متاحة حاليًا.',
              style: textTheme.bodyMedium,
            ),
          );
        }

        final skillMap = <String, Skill>{
          for (final skill in skills) skill.id: skill,
        };
        // Compute contiguous 1-based order using only currently existing skills.
        final visibleSelectedIds = selectedSkillIds
            .where(skillMap.containsKey)
            .toList(growable: false);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final skill in skills)
                  _SkillOrderChip(
                    skill: skill,
                    orderNumber: visibleSelectedIds.indexOf(skill.id) + 1,
                    onTap: enabled ? () => onToggleSkill(skill.id) : null,
                  ),
              ],
            ),
            if (visibleSelectedIds.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              AppCard(
                padding: const EdgeInsets.all(AppSpacing.sm),
                backgroundColor: palette.soft.withValues(alpha: 0.6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الترتيب المختار:',
                      style: textTheme.labelMedium?.copyWith(
                        color: palette.ink,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    for (var i = 0; i < visibleSelectedIds.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
                        child: Text(
                          '${i + 1}. ${skillMap[visibleSelectedIds[i]]!.title}',
                          style: textTheme.bodyMedium?.copyWith(
                            color: palette.ink,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SkillOrderChip extends StatelessWidget {
  const _SkillOrderChip({
    required this.skill,
    required this.orderNumber,
    required this.onTap,
  });

  final Skill skill;

  /// `0` when unselected, `1..N` when selected.
  final int orderNumber;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isSelected = orderNumber > 0;
    final categoryInfo = skillCategoryInfoFor(skill.category);
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Material(
      color: isSelected ? palette.soft : palette.card,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: isSelected ? palette.primary : palette.line,
          width: 2,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isSelected) ...[
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: palette.primary,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    '$orderNumber',
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.onPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Text(categoryInfo.emoji, style: const TextStyle(fontSize: 18)),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text(
                  skill.title.isNotEmpty ? skill.title : 'مهارة',
                  style: textTheme.bodyMedium?.copyWith(
                    color: palette.ink,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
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
