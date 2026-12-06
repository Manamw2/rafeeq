import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/children/state/children_providers.dart';
import '../router/app_router.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Persistent calm shell for child mode with a 56px+ lock button in the corner
/// and back-navigation disabled so leaving child mode requires the parent PIN.
class ChildModeShell extends ConsumerWidget {
  const ChildModeShell({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final selectedChild = ref.watch(selectedChildProvider);
    final greeting = selectedChild != null
        ? 'مرحبًا يا ${selectedChild.name} 🌈'
        : 'مرحبًا 🌈';

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.pageHorizontal,
                  AppSpacing.md,
                  AppSpacing.pageHorizontal,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    if (selectedChild != null) ...[
                      Text(
                        selectedChild.avatar,
                        style: const TextStyle(fontSize: 32),
                      ),
                      const SizedBox(width: AppSpacing.xs),
                    ],
                    Expanded(
                      child: Text(
                        greeting,
                        style: textTheme.headlineSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    _CornerLockButton(
                      onPressed: () => context.go(AppRoutes.childUnlock),
                    ),
                  ],
                ),
              ),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

class _CornerLockButton extends StatelessWidget {
  const _CornerLockButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Semantics(
      button: true,
      label: 'خروج للمشرف',
      child: Tooltip(
        message: 'خروج للمشرف',
        child: Material(
          key: const Key('child_mode_lock_button'),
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
              child: const Center(
                child: Text('🔒', style: TextStyle(fontSize: 24)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
