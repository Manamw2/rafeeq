import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../data/auth_error_mapper.dart';
import '../state/auth_providers.dart';
import 'widgets/auth_widgets.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    await ref.read(authControllerProvider.notifier).signIn(
          email: _emailController.text,
          password: _passwordController.text,
        );
  }

  void _openSignUp() {
    ref.read(authControllerProvider.notifier).clearError();
    context.go(AppRoutes.signUp);
  }

  void _openForgotPassword() {
    ref.read(authControllerProvider.notifier).clearError();
    context.push(AppRoutes.forgotPassword);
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
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: AppSpacing.pagePadding,
            child: Form(
              key: _formKey,
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '🌱',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 52),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'رفيق',
                      style: textTheme.displaySmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'خطوة بخطوة نتعلّم باستقلالية',
                      style: textTheme.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (errorMessage != null) ...[
                      AuthFeedbackBanner(message: errorMessage),
                      const SizedBox(height: AppSpacing.md),
                    ],
                    AuthEmailField(
                      controller: _emailController,
                      enabled: !isLoading,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    AuthPasswordField(
                      label: 'كلمة المرور',
                      controller: _passwordController,
                      enabled: !isLoading,
                      validator: AuthValidators.loginPassword,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    BigButton(
                      label: isLoading ? 'جاري تسجيل الدخول...' : 'تسجيل الدخول',
                      onPressed: isLoading ? null : _submit,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    BigButton(
                      label: 'إنشاء حساب جديد',
                      variant: BigButtonVariant.secondary,
                      onPressed: isLoading ? null : _openSignUp,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Center(
                      child: TextButton(
                        onPressed: isLoading ? null : _openForgotPassword,
                        child: Text(
                          'نسيت كلمة المرور؟',
                          style: textTheme.bodyMedium?.copyWith(
                            color: context.colors.mute,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
