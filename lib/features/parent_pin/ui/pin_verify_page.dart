import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../state/parent_pin_providers.dart';
import 'pin_keypad.dart';

/// Parent PIN verification screen required to leave child mode.
class PinVerifyPage extends ConsumerStatefulWidget {
  const PinVerifyPage({super.key});

  @override
  ConsumerState<PinVerifyPage> createState() => _PinVerifyPageState();
}

class _PinVerifyPageState extends ConsumerState<PinVerifyPage> {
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
    final unlocked = await ref
        .read(parentPinControllerProvider.notifier)
        .verifyAndExitChildMode(enteredPin);
    if (!mounted) return;

    if (unlocked) {
      context.go(AppRoutes.caregiverHome);
    } else {
      setState(() {
        _pin = '';
        _hintMessage = 'الرمز غير مطابق، حاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isLoading = ref.watch(parentPinControllerProvider).isLoading;

    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: AppSpacing.pagePadding,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🔐', style: TextStyle(fontSize: 48)),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'رمز المشرف',
                    style: textTheme.headlineMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'أدخل الرمز للعودة إلى وضع المشرف.',
                    style: textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  PinDots(filledCount: _pin.length),
                  if (_hintMessage != null) ...[
                    const SizedBox(height: AppSpacing.md),
                    PinFeedbackBanner(message: _hintMessage!),
                  ],
                  const SizedBox(height: AppSpacing.lg),
                  PinKeypad(
                    enabled: !isLoading,
                    onDigitPressed: _onDigitPressed,
                    onBackspacePressed: _onBackspacePressed,
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  BigButton(
                    label: 'رجوع',
                    variant: BigButtonVariant.secondary,
                    onPressed: isLoading
                        ? null
                        : () => context.go(AppRoutes.childHome),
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
