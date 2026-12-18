import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../state/parent_pin_providers.dart';
import 'pin_keypad.dart';

/// One-time parent PIN setup screen shown before first entering child mode.
class PinSetupPage extends ConsumerStatefulWidget {
  const PinSetupPage({super.key});

  @override
  ConsumerState<PinSetupPage> createState() => _PinSetupPageState();
}

class _PinSetupPageState extends ConsumerState<PinSetupPage> {
  String _firstPin = '';
  String _currentInput = '';
  String? _hintMessage;

  bool get _isConfirming => _firstPin.isNotEmpty;

  void _onDigitPressed(String digit) {
    if (_currentInput.length >= 4) return;
    setState(() {
      _hintMessage = null;
      _currentInput += digit;
    });

    if (_currentInput.length == 4) {
      _handleComplete();
    }
  }

  void _onBackspacePressed() {
    if (_currentInput.isEmpty) return;
    setState(() {
      _currentInput = _currentInput.substring(0, _currentInput.length - 1);
    });
  }

  Future<void> _handleComplete() async {
    if (!_isConfirming) {
      setState(() {
        _firstPin = _currentInput;
        _currentInput = '';
      });
      return;
    }

    if (_currentInput != _firstPin) {
      setState(() {
        _currentInput = '';
        _hintMessage = 'الرمزان غير متطابقين، أعد إدخال الرمز للتأكيد.';
      });
      return;
    }

    final wasInChildMode = ref.read(childModeProvider);
    if (wasInChildMode) {
      final reset = await ref
          .read(parentPinControllerProvider.notifier)
          .resetPinAndExitChildMode(_firstPin);
      if (!mounted) return;

      if (reset) {
        context.go(AppRoutes.caregiverHome);
      } else {
        setState(() {
          _currentInput = '';
          _hintMessage = 'تعذّر حفظ الرمز الآن، تحقق من الاتصال وحاول مرة أخرى.';
        });
      }
      return;
    }

    final saved = await ref
        .read(parentPinControllerProvider.notifier)
        .saveNewPin(_firstPin);
    if (!mounted) return;

    if (saved) {
      final entered = await ref
          .read(childModeProvider.notifier)
          .enterChildMode();
      if (!mounted) return;
      if (entered) {
        context.go(AppRoutes.childHome);
      } else {
        context.go(AppRoutes.childPicker);
      }
    } else {
      setState(() {
        _currentInput = '';
        _hintMessage = 'تعذّر حفظ الرمز الآن، تحقق من الاتصال وحاول مرة أخرى.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isLoading = ref.watch(parentPinControllerProvider).isLoading;
    final isLockedWithoutPin =
        ref.watch(childModeProvider) && ref.watch(hasParentPinProvider) == false;

    return Scaffold(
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
                  _isConfirming ? 'تأكيد رمز المشرف' : 'إعداد رمز المشرف',
                  style: textTheme.headlineMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  _isConfirming
                      ? 'أعد إدخال الرمز نفسه للتأكيد.'
                      : 'اختر رمزًا من ٤ أرقام لحماية الخروج من وضع الطفل.',
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.lg),
                PinDots(filledCount: _currentInput.length),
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
                if (_isConfirming) ...[
                  BigButton(
                    label: 'تغيير الرمز الأول',
                    variant: BigButtonVariant.secondary,
                    onPressed: isLoading
                        ? null
                        : () => setState(() {
                              _firstPin = '';
                              _currentInput = '';
                              _hintMessage = null;
                            }),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
                if (!isLockedWithoutPin)
                  BigButton(
                    label: 'رجوع',
                    variant: BigButtonVariant.secondary,
                    onPressed: isLoading
                        ? null
                        : () => context.go(AppRoutes.caregiverHome),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
