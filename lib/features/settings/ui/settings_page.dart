import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../auth/data/auth_error_mapper.dart';
import '../../auth/state/auth_providers.dart';
import '../../guided/state/ai_check_settings_provider.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  Future<void> _onToggleAiCheck(
    BuildContext context,
    WidgetRef ref,
    bool desiredEnabled,
  ) async {
    final notifier = ref.read(aiCheckSettingsProvider.notifier);
    final current = await notifier.ensureLoaded();
    if (!context.mounted) return;

    if (!desiredEnabled) {
      await notifier.setEnabled(false);
      return;
    }

    if (!current.consentAccepted) {
      final accepted = await showAiCheckConsentDialog(context);
      if (!accepted || !context.mounted) {
        return;
      }
      await notifier.acceptConsentAndEnable();
      return;
    }

    await notifier.setEnabled(true);
  }

  Future<void> _confirmAndSignOut(BuildContext context, WidgetRef ref) async {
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
          title: const Text('تسجيل الخروج'),
          content: const Text('هل تريد تسجيل الخروج من حسابك؟'),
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
              child: const Text('تسجيل الخروج'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    final success = await ref.read(authControllerProvider.notifier).signOut();
    if (!success && context.mounted) {
      final error = ref.read(authControllerProvider).error;
      final message = error is AuthFailure
          ? error.message
          : mapAuthException(error ?? '').message;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message)),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.colors;
    final isLoading = ref.watch(authControllerProvider).isLoading;
    final aiSettings = ref.watch(aiCheckSettingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('إعدادات المشرف', style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'ستتوفر هنا إدارة ملفات الأطفال وكروت NFC والصوت والمظهر.',
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppCard(
              key: const Key('settings_ai_check_card'),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xs,
              ),
              child: SwitchListTile(
                key: const Key('settings_ai_check_switch'),
                value: aiSettings.isEffectivelyEnabled,
                activeThumbColor: palette.primary,
                title: Text(
                  kAiCameraCheckSettingTitle,
                  style: textTheme.titleMedium,
                ),
                subtitle: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.xxs),
                  child: Text(
                    kAiCameraCheckPrivacyNote,
                    style: textTheme.bodySmall,
                  ),
                ),
                onChanged: (value) => _onToggleAiCheck(context, ref, value),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            BigButton(
              key: const Key('settings_nfc_cards_button'),
              label: 'ربط كروت NFC',
              emoji: '📲',
              variant: BigButtonVariant.primary,
              onPressed: () => context.push(AppRoutes.nfcCards),
            ),
            const SizedBox(height: AppSpacing.md),
            BigButton(
              label: isLoading ? 'جاري تسجيل الخروج...' : 'تسجيل الخروج',
              variant: BigButtonVariant.secondary,
              onPressed: isLoading ? null : () => _confirmAndSignOut(context, ref),
            ),
            if (kDebugMode) ...[
              const SizedBox(height: AppSpacing.md),
              BigButton(
                label: 'اختبار الإشعارات',
                variant: BigButtonVariant.primary,
                onPressed: () => context.push(AppRoutes.notificationDebug),
              ),
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                label: 'اختبار الكاميرا',
                variant: BigButtonVariant.secondary,
                onPressed: () => context.push(AppRoutes.cameraDebug),
              ),
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                key: const Key('settings_ai_debug_button'),
                label: 'تشخيص فحص الذكاء الاصطناعي',
                variant: BigButtonVariant.secondary,
                onPressed: () => context.push(AppRoutes.aiCheckDebug),
              ),
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                key: const Key('settings_nfc_debug_button'),
                label: 'اختبار NFC',
                variant: BigButtonVariant.secondary,
                onPressed: () => context.push(AppRoutes.nfcDebug),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
