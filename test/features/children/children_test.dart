import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/widgets/big_button.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';

import '../auth/fake_auth_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import 'fake_children_repository.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Child profiles CRUD & picker', () {
    testWidgets('add, edit, pick, and delete child profiles', (tester) async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'parent_1', email: 'mama@example.com'),
      );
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

      // Empty state initially.
      expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);
      expect(find.text('لا يوجد أطفال بعد'), findsOneWidget);

      // Add a new child.
      await tester.tap(find.widgetWithText(BigButton, '＋ إضافة طفل'));
      await tester.pumpAndSettle();
      expect(find.text('إضافة طفل جديد'), findsOneWidget);

      // Empty name validation (calm, no crash).
      await tester.tap(find.widgetWithText(BigButton, 'إضافة الطفل'));
      await tester.pumpAndSettle();
      expect(find.text('يرجى كتابة اسم الطفل أولًا.'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'سارة');
      await tester.tap(find.byTooltip('زيادة العمر')); // 6 -> 7
      await tester.tap(find.text('🦋'));
      await tester.tap(find.widgetWithText(BigButton, 'إضافة الطفل'));
      await tester.pumpAndSettle();

      expect(find.text('سارة'), findsOneWidget);
      expect(find.text('7 سنوات'), findsOneWidget);
      expect(find.text('🦋'), findsOneWidget);

      // Edit the child profile.
      await tester.tap(find.byTooltip('تعديل'));
      await tester.pumpAndSettle();
      expect(find.text('تعديل ملف الطفل'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField), 'سارة أحمد');
      await tester.tap(find.widgetWithText(BigButton, 'حفظ التعديلات'));
      await tester.pumpAndSettle();

      expect(find.text('سارة أحمد'), findsOneWidget);

      // Pick the child -> goes to Caregiver Home with child name.
      await tester.tap(find.text('سارة أحمد'));
      await tester.pumpAndSettle();
      expect(find.text('جدول سارة أحمد اليوم'), findsOneWidget);

      // Go back to child picker and delete the child.
      await tester.tap(find.widgetWithText(BigButton, 'تبديل الطفل'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('حذف'));
      await tester.pumpAndSettle();
      expect(find.text('حذف ملف الطفل'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('حذف'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('لا يوجد أطفال بعد'), findsOneWidget);
    });

    test('ChildProfile serializes and deserializes cleanly', () {
      const profile = ChildProfile(
        id: 'c1',
        name: 'يوسف',
        age: 9,
        avatar: '👦',
      );
      final map = profile.toMap();
      expect(map, {'name': 'يوسف', 'age': 9, 'avatar': '👦'});
      expect(ChildProfile.fromMap('c1', map), profile);
    });
  });
}
