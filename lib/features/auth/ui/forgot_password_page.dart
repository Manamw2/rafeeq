import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../data/auth_error_mapper.dart';
import '../state/auth_providers.dart';
import 'widgets/auth_widgets.dart';

class ForgotPasswordPage extends ConsumerStatefulWidget {
  const ForgotPasswordPage({super.key});

  @override
  ConsumerState<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends ConsumerState<ForgotPasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  bool _emailSent = false;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (_emailSent) {
      setState(() => _emailSent = false);
    }

    final success = await ref
        .read(authControllerProvider.notifier)
        .sendPasswordReset(email: _emailController.text);

    if (success && mounted) {
      setState(() => _emailSent = true);
    }
  }

  void _backToLogin() {
    ref.read(authControllerProvider.notifier).clearError();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.login);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final authState = ref.watch(authControllerProvider);
    final isLoading = authState.isLoading;
    final errorMessage = authState.whenOrNull(
      error: (error, _) =>
          error is AuthFailure ? error.message : mapAuthException(error).message,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('استعادة كلمة المرور'),
        leading: IconButton(
          onPressed: isLoading ? null : _backToLogin,
          tooltip: 'رجوع',
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: AppSpacing.pagePadding,
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'أدخل بريدك الإلكتروني وسنرسل لك رابطًا لإعادة تعيين كلمة المرور.',
                  style: textTheme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.lg),
                if (errorMessage != null) ...[
                  AuthFeedbackBanner(message: errorMessage),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (_emailSent) ...[
                  const AuthFeedbackBanner(
                    message:
                        'تم إرسال رابط إعادة تعيين كلمة المرور إلى بريدك الإلكتروني.',
                    isSuccess: true,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                AuthEmailField(
                  controller: _emailController,
                  enabled: !isLoading,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: AppSpacing.md),
                BigButton(
                  label: isLoading
                      ? 'جاري إرسال الرابط...'
                      : 'إرسال رابط إعادة التعيين',
                  onPressed: isLoading ? null : _submit,
                ),
                const SizedBox(height: AppSpacing.sm),
                BigButton(
                  label: 'العودة لتسجيل الدخول',
                  variant: BigButtonVariant.secondary,
                  onPressed: isLoading ? null : _backToLogin,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
