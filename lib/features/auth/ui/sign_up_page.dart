import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../data/auth_error_mapper.dart';
import '../state/auth_providers.dart';
import 'widgets/auth_widgets.dart';

class SignUpPage extends ConsumerStatefulWidget {
  const SignUpPage({super.key});

  @override
  ConsumerState<SignUpPage> createState() => _SignUpPageState();
}

class _SignUpPageState extends ConsumerState<SignUpPage> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    await ref.read(authControllerProvider.notifier).signUp(
          email: _emailController.text,
          password: _passwordController.text,
        );
  }

  void _backToLogin() {
    ref.read(authControllerProvider.notifier).clearError();
    context.go(AppRoutes.login);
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
        title: const Text('إنشاء حساب جديد'),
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
            child: AutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'أنشئ حساب المشرف للبدء مع رفيق',
                    style: textTheme.bodyMedium,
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
                    textInputAction: TextInputAction.next,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: AuthValidators.signUpPassword,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  AuthPasswordField(
                    label: 'تأكيد كلمة المرور',
                    controller: _confirmPasswordController,
                    enabled: !isLoading,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: (value) => AuthValidators.confirmPassword(
                      value,
                      _passwordController.text,
                    ),
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BigButton(
                    label: isLoading ? 'جاري إنشاء الحساب...' : 'إنشاء حساب جديد',
                    onPressed: isLoading ? null : _submit,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  BigButton(
                    label: 'لديك حساب بالفعل؟ تسجيل الدخول',
                    variant: BigButtonVariant.secondary,
                    onPressed: isLoading ? null : _backToLogin,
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
