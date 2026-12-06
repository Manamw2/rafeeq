import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/router/app_router.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';

import '../auth/fake_auth_repository.dart';
import '../children/fake_children_repository.dart';
import 'fake_parent_pin_repository.dart';

Future<void> _enterDigits(WidgetTester tester, String digits) async {
  for (final ch in digits.split('')) {
    await tester.tap(find.text(ch));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Parent PIN & Child Mode Shell', () {
    testWidgets(
      'sets PIN once hashed, enters child mode with corner lock button, and requires PIN to exit',
      (tester) async {
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: {
            'u1': const [
              ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
            ],
          },
        );
        final fakePin = FakeParentPinRepository();
        final fastHasher = PinHasher(iterations: 100);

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
            pinHasherProvider.overrideWithValue(fastHasher),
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

        // Pick child -> Caregiver Home.
        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();

        // Tap Child Mode with no PIN set yet -> opens one-time PIN setup.
        await tester.tap(find.text('وضع الطفل'));
        await tester.pumpAndSettle();
        expect(find.text('إعداد رمز المشرف'), findsOneWidget);

        // Enter first PIN -> confirmation step.
        await _enterDigits(tester, '2580');
        expect(find.text('تأكيد رمز المشرف'), findsOneWidget);

        // Mismatched confirmation shows calm message and stays on confirm step.
        await _enterDigits(tester, '9999');
        expect(
          find.text('الرمزان غير متطابقين، أعد إدخال الرمز للتأكيد.'),
          findsOneWidget,
        );

        // Matching confirmation saves hashed PIN and enters child mode shell.
        await _enterDigits(tester, '2580');
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        // Verify stored PIN is hashed (never plaintext) and verifies correctly.
        final storedHash = fakePin.hashFor('u1');
        expect(storedHash, isNotNull);
        expect(storedHash, isNot(contains('2580')));
        expect(fastHasher.verifyPin('2580', storedHash!), isTrue);

        // Lock button exists in corner and meets 56x56px minimum touch target.
        final lockButton = find.byKey(const Key('child_mode_lock_button'));
        expect(lockButton, findsOneWidget);
        final lockSize = tester.getSize(lockButton);
        expect(lockSize.width, greaterThanOrEqualTo(56));
        expect(lockSize.height, greaterThanOrEqualTo(56));

        // Direct navigation to caregiver route is blocked while in child mode.
        container.read(appRouterProvider).go(AppRoutes.caregiverHome);
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);

        // Tap corner lock button -> PIN verification screen.
        await tester.tap(lockButton);
        await tester.pumpAndSettle();
        expect(find.text('رمز المشرف'), findsOneWidget);

        // Wrong PIN stays locked with calm feedback.
        await _enterDigits(tester, '1111');
        expect(find.text('الرمز غير مطابق، حاول مرة أخرى.'), findsOneWidget);
        expect(container.read(childModeProvider), isTrue);

        // Correct PIN exits child mode to Caregiver Home.
        await _enterDigits(tester, '2580');
        expect(container.read(childModeProvider), isFalse);
        expect(find.text('جدول سارة اليوم'), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);

        // Entering child mode a second time skips PIN setup ("set it once").
        await tester.tap(find.text('وضع الطفل'));
        await tester.pumpAndSettle();
        expect(find.text('إعداد رمز المشرف'), findsNothing);
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
      },
    );
  });
}
