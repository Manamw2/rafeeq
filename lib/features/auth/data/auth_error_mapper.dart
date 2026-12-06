import 'package:firebase_auth/firebase_auth.dart';

/// Typed authentication failure carrying a user-facing Arabic error message.
class AuthFailure implements Exception {
  const AuthFailure(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Maps [FirebaseAuthException] codes to clear Arabic messages.
String mapFirebaseAuthError(FirebaseAuthException exception) {
  return switch (exception.code) {
    'invalid-email' => 'صيغة البريد الإلكتروني غير صحيحة.',
    'user-disabled' => 'تم تعطيل هذا الحساب. يرجى التواصل مع الدعم.',
    'user-not-found' => 'لا يوجد حساب مسجّل بهذا البريد الإلكتروني.',
    'wrong-password' => 'كلمة المرور غير صحيحة.',
    'invalid-credential' ||
    'INVALID_LOGIN_CREDENTIALS' =>
      'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
    'email-already-in-use' => 'هذا البريد الإلكتروني مستخدم بالفعل.',
    'weak-password' => 'كلمة المرور ضعيفة، يجب أن تكون ٦ أحرف على الأقل.',
    'operation-not-allowed' =>
      'تسجيل الدخول بالبريد الإلكتروني غير مفعّل حاليًا.',
    'too-many-requests' =>
      'محاولات كثيرة متتالية، يرجى الانتظار قليلًا ثم المحاولة مجددًا.',
    'network-request-failed' =>
      'تعذّر الاتصال بالإنترنت، تحقق من الشبكة وحاول مجددًا.',
    'channel-error' => 'يرجى إدخال البيانات المطلوبة بشكل صحيح.',
    'requires-recent-login' =>
      'يرجى تسجيل الدخول مجددًا لإتمام هذه العملية.',
    _ => 'حدث خطأ غير متوقع، يرجى المحاولة مرة أخرى.',
  };
}

/// Converts any unexpected auth error into an Arabic [AuthFailure].
AuthFailure mapAuthException(Object error) {
  if (error is AuthFailure) {
    return error;
  }
  if (error is FirebaseAuthException) {
    return AuthFailure(mapFirebaseAuthError(error), code: error.code);
  }
  return const AuthFailure('حدث خطأ غير متوقع، يرجى المحاولة مرة أخرى.');
}
