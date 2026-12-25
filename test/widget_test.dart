import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/widgets/big_button.dart';
import 'package:rafeeq/core/widgets/step_progress_bar.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/child_home/state/child_schedule_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/auth/fake_auth_repository.dart';
import 'features/child_home/fake_completions_repository.dart';
import 'features/children/fake_children_repository.dart';
import 'features/parent_pin/fake_parent_pin_repository.dart';
import 'features/schedule/fake_schedule_repository.dart';
import 'features/skills/fake_skills_repository.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets('App defaults to RTL and navigates across caregiver and child routes',
      (WidgetTester tester) async {
    final fakeAuth = FakeAuthRepository();
    final hasher = PinHasher(iterations: 100);
    final fakeChildren = FakeChildrenRepository(
      initialByUid: {
        'uid-1': const [
          ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
        ],
      },
    );
    final fakePin = FakeParentPinRepository(
      initialHashes: {'uid-1': hasher.hashPin('1234')},
    );
    final fakeSkills = FakeSkillsRepository();
    final fakeSchedule = FakeScheduleRepository();
    final fakeCompletions = FakeCompletionsRepository();
    addTearDown(() {
      fakeAuth.dispose();
      fakeChildren.dispose();
      fakePin.dispose();
      fakeSkills.dispose();
      fakeSchedule.dispose();
      fakeCompletions.dispose();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          parentPinRepositoryProvider.overrideWithValue(fakePin),
          pinHasherProvider.overrideWithValue(hasher),
          skillsRepositoryProvider.overrideWithValue(fakeSkills),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          completionsRepositoryProvider.overrideWithValue(fakeCompletions),
        ],
        child: const RafeeqApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Starts on LoginPage in RTL directionality.
    expect(find.text('رفيق'), findsOneWidget);
    final textDirection = Directionality.of(tester.element(find.text('رفيق')));
    expect(textDirection, TextDirection.rtl);

    // BigButton meets 56px+ child-friendly minimum height.
    final loginButton = find.widgetWithText(BigButton, 'تسجيل الدخول');
    expect(loginButton, findsOneWidget);
    expect(tester.getSize(loginButton).height, greaterThanOrEqualTo(56));

    // Fill credentials and sign in -> redirects to Child Picker.
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'mama@example.com',
    );
    await tester.enterText(
      find.byType(TextFormField).at(1),
      '123456',
    );
    await tester.tap(loginButton);
    await tester.pumpAndSettle();
    expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);

    // Child Picker -> Caregiver Home (with bottom nav, StepProgressBar & NFC scan)
    await tester.tap(find.text('سارة'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(StepProgressBar), findsOneWidget);
    expect(find.text('مسح كارت NFC'), findsOneWidget);

    // Switch caregiver bottom nav tabs
    await tester.tap(find.text('المهارات'));
    await tester.pumpAndSettle();
    expect(find.text('مكتبة المهارات'), findsWidgets);

    await tester.tap(find.text('الجدول'));
    await tester.pumpAndSettle();
    expect(find.text('جدول سارة'), findsOneWidget);

    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    expect(find.text('إعدادات المشرف'), findsOneWidget);
    expect(find.text('ربط كروت NFC'), findsOneWidget);

    // Back to Caregiver Home -> Child Home inside ChildModeShell
    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('وضع الطفل'));
    await tester.pumpAndSettle();
    expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
    expect(find.byKey(const Key('child_mode_lock_button')), findsOneWidget);
    expect(find.byKey(const Key('child_home_nfc_button')), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });
}
