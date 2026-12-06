import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/router/app_router.dart';
import 'package:rafeeq/core/widgets/big_button.dart';
import 'package:rafeeq/features/auth/data/auth_error_mapper.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';

import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import 'fake_auth_repository.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('mapFirebaseAuthError', () {
    test('maps known Firebase Auth error codes to Arabic messages', () {
      expect(
        mapFirebaseAuthError(FirebaseAuthException(code: 'invalid-email')),
        'صيغة البريد الإلكتروني غير صحيحة.',
      );
      expect(
        mapFirebaseAuthError(FirebaseAuthException(code: 'invalid-credential')),
        'البريد الإلكتروني أو كلمة المرور غير صحيحة.',
      );
      expect(
        mapFirebaseAuthError(FirebaseAuthException(code: 'email-already-in-use')),
        'هذا البريد الإلكتروني مستخدم بالفعل.',
      );
      expect(
        mapFirebaseAuthError(FirebaseAuthException(code: 'weak-password')),
        'كلمة المرور ضعيفة، يجب أن تكون ٦ أحرف على الأقل.',
      );
      expect(
        mapFirebaseAuthError(
          FirebaseAuthException(code: 'network-request-failed'),
        ),
        'تعذّر الاتصال بالإنترنت، تحقق من الشبكة وحاول مجددًا.',
      );
      expect(
        mapFirebaseAuthError(FirebaseAuthException(code: 'unknown-code')),
        'حدث خطأ غير متوقع، يرجى المحاولة مرة أخرى.',
      );
    });
  });

  group('Auth flows & go_router redirects', () {
    testWidgets('shows Arabic error message on failed login', (tester) async {
      final fakeAuth = FakeAuthRepository()
        ..signInError = FirebaseAuthException(code: 'invalid-credential');
      final fakeChildren = FakeChildrenRepository();
      final fakePin = FakeParentPinRepository();
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byType(TextFormField).at(0),
        'parent@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'wrongpass');
      await tester.tap(find.widgetWithText(BigButton, 'تسجيل الدخول'));
      await tester.pumpAndSettle();

      expect(
        find.text('البريد الإلكتروني أو كلمة المرور غير صحيحة.'),
        findsOneWidget,
      );
      expect(find.text('رفيق'), findsOneWidget);
    });

    testWidgets('sign up validates confirmation and redirects when successful',
        (tester) async {
      final fakeAuth = FakeAuthRepository();
      final fakeChildren = FakeChildrenRepository();
      final fakePin = FakeParentPinRepository();
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(BigButton, 'إنشاء حساب جديد'));
      await tester.pumpAndSettle();

      expect(find.text('أنشئ حساب المشرف للبدء مع رفيق'), findsOneWidget);

      // Mismatched passwords show Arabic validation message.
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'newparent@example.com',
      );
      await tester.enterText(find.byType(TextFormField).at(1), '123456');
      await tester.enterText(find.byType(TextFormField).at(2), '654321');
      await tester.tap(find.widgetWithText(BigButton, 'إنشاء حساب جديد'));
      await tester.pumpAndSettle();

      expect(find.text('كلمتا المرور غير متطابقتين.'), findsOneWidget);

      // Matching passwords sign up and redirect to child picker.
      await tester.enterText(find.byType(TextFormField).at(2), '123456');
      await tester.tap(find.widgetWithText(BigButton, 'إنشاء حساب جديد'));
      await tester.pumpAndSettle();

      expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);
    });

    testWidgets('forgot password sends reset email and shows Arabic confirmation',
        (tester) async {
      final fakeAuth = FakeAuthRepository();
      final fakeChildren = FakeChildrenRepository();
      final fakePin = FakeParentPinRepository();
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('نسيت كلمة المرور؟'));
      await tester.pumpAndSettle();

      expect(find.text('استعادة كلمة المرور'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).first,
        'reset@example.com',
      );
      await tester.tap(
        find.widgetWithText(BigButton, 'إرسال رابط إعادة التعيين'),
      );
      await tester.pumpAndSettle();

      expect(fakeAuth.lastResetEmail, 'reset@example.com');
      expect(
        find.text(
          'تم إرسال رابط إعادة تعيين كلمة المرور إلى بريدك الإلكتروني.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
        'authenticated user redirects to child picker and logout requires confirmation',
        (tester) async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'parent@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: {
          'u1': const [
            ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
          ],
        },
      );
      final fakePin = FakeParentPinRepository();
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Authenticated user skips /login and lands on /children.
      expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);

      // Pick child -> Navigate to Settings.
      await tester.tap(find.text('سارة'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الإعدادات'));
      await tester.pumpAndSettle();

      // Tap logout -> cancel keeps user logged in.
      await tester.tap(find.widgetWithText(BigButton, 'تسجيل الخروج'));
      await tester.pumpAndSettle();
      expect(find.text('هل تريد تسجيل الخروج من حسابك؟'), findsOneWidget);

      await tester.tap(find.text('إلغاء'));
      await tester.pumpAndSettle();
      expect(fakeAuth.signOutCalls, 0);
      expect(find.text('إعدادات المشرف'), findsOneWidget);

      // Tap logout -> confirm signs out and redirects to /login.
      await tester.tap(find.widgetWithText(BigButton, 'تسجيل الخروج'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('تسجيل الخروج'),
        ).last,
      );
      await tester.pumpAndSettle();

      expect(fakeAuth.signOutCalls, 1);
      expect(find.text('رفيق'), findsOneWidget);
    });

    testWidgets('unauthenticated user cannot access protected routes',
        (tester) async {
      final fakeAuth = FakeAuthRepository();
      final fakeChildren = FakeChildrenRepository();
      final fakePin = FakeParentPinRepository();
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
      });

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          parentPinRepositoryProvider.overrideWithValue(fakePin),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      container.read(appRouterProvider).go(AppRoutes.settings);
      await tester.pumpAndSettle();

      expect(find.text('رفيق'), findsOneWidget);
      expect(find.text('إعدادات المشرف'), findsNothing);
    });
  });
}
