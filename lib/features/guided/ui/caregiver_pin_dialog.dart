import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../../parent_pin/state/parent_pin_providers.dart';
import '../../parent_pin/ui/pin_keypad.dart';

/// Shows a calm parent PIN verification dialog for caregiver-only actions
/// inside child mode without exiting child mode.
///
/// Returns `true` when the parent PIN matches, or `false` if cancelled.
Future<bool> showCaregiverPinVerificationDialog(
  BuildContext context, {
  String subtitle = 'أدخل رمز المشرف لتأكيد هذه الخطوة.',
}) async {
  final verified = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CaregiverPinDialog(subtitle: subtitle),
  );
  return verified == true;
}

class _CaregiverPinDialog extends ConsumerStatefulWidget {
  const _CaregiverPinDialog({required this.subtitle});

  final String subtitle;

  @override
  ConsumerState<_CaregiverPinDialog> createState() =>
      _CaregiverPinDialogState();
}

class _CaregiverPinDialogState extends ConsumerState<_CaregiverPinDialog> {
  String _pin = '';
  String? _hintMessage;

  void _onDigitPressed(String digit) {
    if (_pin.length >= 4) return;
    setState(() {
      _hintMessage = null;
      _pin += digit;
    });

    if (_pin.length == 4) {
      _verify(_pin);
    }
  }

  void _onBackspacePressed() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
    });
  }

  Future<void> _verify(String enteredPin) async {
    final isValid = await ref
        .read(parentPinControllerProvider.notifier)
        .verifyPin(enteredPin);
    if (!mounted) return;

    if (isValid) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _pin = '';
        _hintMessage = 'الرمز غير مطابق، حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final isLoading = ref.watch(parentPinControllerProvider).isLoading;

    return PopScope(
      canPop: false,
      child: Dialog(
        key: const Key('caregiver_pin_dialog'),
        backgroundColor: palette.background,
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.lg,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusStage),
          side: BorderSide(color: palette.line),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🔐', style: TextStyle(fontSize: 40)),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'تأكيد المشرف',
                style: textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                widget.subtitle,
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              PinDots(filledCount: _pin.length),
              if (_hintMessage != null) ...[
                const SizedBox(height: AppSpacing.sm),
                PinFeedbackBanner(message: _hintMessage!),
              ],
              const SizedBox(height: AppSpacing.md),
              PinKeypad(
                enabled: !isLoading,
                onDigitPressed: _onDigitPressed,
                onBackspacePressed: _onBackspacePressed,
              ),
              const SizedBox(height: AppSpacing.md),
              BigButton(
                key: const Key('caregiver_pin_cancel_button'),
                label: 'إلغاء',
                variant: BigButtonVariant.secondary,
                onPressed: isLoading
                    ? null
                    : () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
