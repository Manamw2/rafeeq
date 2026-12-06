import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../data/child_profile.dart';
import '../state/children_providers.dart';

/// Opens a calm modal bottom sheet for adding a new child or editing an existing one.
Future<ChildProfile?> showChildFormSheet(
  BuildContext context, {
  ChildProfile? initialChild,
}) {
  return showModalBottomSheet<ChildProfile>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _ChildFormSheet(initialChild: initialChild),
  );
}

class _ChildFormSheet extends ConsumerStatefulWidget {
  const _ChildFormSheet({this.initialChild});

  final ChildProfile? initialChild;

  @override
  ConsumerState<_ChildFormSheet> createState() => _ChildFormSheetState();
}

class _ChildFormSheetState extends ConsumerState<_ChildFormSheet> {
  static const int _minAge = 2;
  static const int _maxAge = 18;

  late final TextEditingController _nameController;
  late int _age;
  late String _avatar;
  String? _validationMessage;

  bool get _isEditing => widget.initialChild != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialChild;
    _nameController = TextEditingController(text: initial?.name ?? '');
    _age = (initial?.age ?? 6).clamp(_minAge, _maxAge);
    _avatar = initial?.avatar ?? kChildAvatars.first;
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _validationMessage = 'يرجى كتابة اسم الطفل أولًا.');
      return;
    }

    setState(() => _validationMessage = null);

    final controller = ref.read(childrenControllerProvider.notifier);
    if (_isEditing) {
      final updated = widget.initialChild!.copyWith(
        name: name,
        age: _age,
        avatar: _avatar,
      );
      final ok = await controller.updateChild(updated);
      if (!mounted) return;
      if (ok) {
        Navigator.of(context).pop(updated);
      } else {
        setState(
          () => _validationMessage = 'تعذّر حفظ التعديلات الآن، حاول مرة أخرى.',
        );
      }
    } else {
      final created = await controller.addChild(
        name: name,
        age: _age,
        avatar: _avatar,
      );
      if (!mounted) return;
      if (created != null) {
        Navigator.of(context).pop(created);
      } else {
        setState(
          () => _validationMessage = 'تعذّر إضافة الطفل الآن، حاول مرة أخرى.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isLoading = ref.watch(childrenControllerProvider).isLoading;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: palette.background,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusStage),
        ),
        border: Border(top: BorderSide(color: palette.line)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        AppSpacing.md,
        AppSpacing.pageHorizontal,
        bottomInset + AppSpacing.lg,
      ),
      child: SingleChildScrollView(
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
            Text(
              _isEditing ? 'تعديل ملف الطفل' : 'إضافة طفل جديد',
              style: textTheme.headlineSmall,
            ),
            const SizedBox(height: AppSpacing.md),
            Text('اسم الطفل', style: textTheme.labelMedium?.copyWith(color: palette.mute)),
            const SizedBox(height: AppSpacing.xs),
            TextFormField(
              controller: _nameController,
              enabled: !isLoading,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                hintText: 'مثال: سارة',
              ),
              onChanged: (_) {
                if (_validationMessage != null) {
                  setState(() => _validationMessage = null);
                }
              },
            ),
            const SizedBox(height: AppSpacing.md),
            Text('العمر', style: textTheme.labelMedium?.copyWith(color: palette.mute)),
            const SizedBox(height: AppSpacing.xs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: palette.card,
                borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
                border: Border.all(color: palette.line, width: 2),
              ),
              child: Row(
                children: [
                  _StepButton(
                    icon: Icons.remove_rounded,
                    tooltip: 'تقليل العمر',
                    onPressed: !isLoading && _age > _minAge
                        ? () => setState(() => _age--)
                        : null,
                  ),
                  Expanded(
                    child: Text(
                      formatArabicAge(_age),
                      style: textTheme.titleMedium,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  _StepButton(
                    icon: Icons.add_rounded,
                    tooltip: 'زيادة العمر',
                    onPressed: !isLoading && _age < _maxAge
                        ? () => setState(() => _age++)
                        : null,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'الصورة الرمزية',
              style: textTheme.labelMedium?.copyWith(color: palette.mute),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final emoji in kChildAvatars)
                  _AvatarTile(
                    emoji: emoji,
                    selected: _avatar == emoji,
                    onTap: isLoading ? null : () => setState(() => _avatar = emoji),
                  ),
              ],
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
              label: isLoading
                  ? 'جاري الحفظ...'
                  : (_isEditing ? 'حفظ التعديلات' : 'إضافة الطفل'),
              onPressed: isLoading ? null : _submit,
            ),
            const SizedBox(height: AppSpacing.xs),
            BigButton(
              label: 'إلغاء',
              variant: BigButtonVariant.secondary,
              onPressed: isLoading ? null : () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;

    return Tooltip(
      message: tooltip,
      child: Material(
        color: onPressed != null ? palette.soft : palette.soft.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            child: Icon(
              icon,
              size: 26,
              color: onPressed != null
                  ? palette.ink
                  : palette.mute.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarTile extends StatelessWidget {
  const _AvatarTile({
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
          width: 60,
          height: 60,
          child: Center(
            child: Text(emoji, style: const TextStyle(fontSize: 30)),
          ),
        ),
      ),
    );
  }
}
