import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/router/app_router.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/child_home/state/child_schedule_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/data/children_repository.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/data/device_binding_storage.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';
import 'package:rafeeq/features/parent_pin/state/device_binding_provider.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/fake_auth_repository.dart';
import '../child_home/fake_completions_repository.dart';
import '../children/fake_children_repository.dart';
import '../schedule/fake_schedule_repository.dart';
import '../skills/fake_skills_repository.dart';
import 'fake_parent_pin_repository.dart';

Future<void> _enterDigits(WidgetTester tester, String digits) async {
  for (final ch in digits.split('')) {
    await tester.tap(find.text(ch));
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

class _DelayedDeviceBindingStorage implements DeviceBindingStorage {
  _DelayedDeviceBindingStorage(this.readCompleter);

  final Completer<PersistedDeviceBinding> readCompleter;

  @override
  Future<PersistedDeviceBinding> read() => readCompleter.future;

  @override
  Future<void> writeChildModeLock({
    required String uid,
    required String childId,
  }) async {}

  @override
  Future<void> clearChildModeLock({bool clearSelectedChild = false}) async {}

  @override
  Future<void> writeSelectedChildId(String? childId) async {}
}

class _HangingChildrenRepository implements ChildrenRepository {
  final StreamController<List<ChildProfile>> _controller =
      StreamController<List<ChildProfile>>.broadcast();

  @override
  Stream<List<ChildProfile>> watchChildren(String uid) => _controller.stream;

  @override
  Future<ChildProfile> addChild(
    String uid, {
    required String name,
    required int age,
    required String avatar,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> updateChild(String uid, ChildProfile child) {
    throw UnimplementedError();
  }

  @override
  Future<void> deleteChild(String uid, String childId) {
    throw UnimplementedError();
  }

  void dispose() {
    _controller.close();
  }
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Parent PIN & Child Mode Shell', () {
    testWidgets(
      'sets PIN once hashed, persists lock keys only after PIN setup, enters child mode, and clears lock on PIN exit',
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
        final fakeSchedule = FakeScheduleRepository();
        final fakeCompletions = FakeCompletionsRepository();
        final fakeSkills = FakeSkillsRepository();
        final fastHasher = PinHasher(iterations: 100);

        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
          fakeCompletions.dispose();
          fakeSkills.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            completionsRepositoryProvider.overrideWithValue(fakeCompletions),
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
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

        // Tap Child Mode with no PIN set yet -> opens one-time PIN setup and
        // does NOT write child mode lock keys yet.
        await tester.tap(find.text('وضع الطفل'));
        await tester.pumpAndSettle();
        expect(find.text('إعداد رمز المشرف'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kChildModeActiveKey), isNull);
        expect(prefs.getString(kDeviceChildIdKey), isNull);
        expect(prefs.getString(kDeviceChildUidKey), isNull);

        // Enter first PIN -> confirmation step.
        await _enterDigits(tester, '2580');
        expect(find.text('تأكيد رمز المشرف'), findsOneWidget);

        // Mismatched confirmation shows calm message and stays on confirm step.
        await _enterDigits(tester, '9999');
        expect(
          find.text('الرمزان غير متطابقين، أعد إدخال الرمز للتأكيد.'),
          findsOneWidget,
        );

        // Matching confirmation saves hashed PIN, writes lock keys, and enters child mode shell.
        await _enterDigits(tester, '2580');
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        expect(prefs.getBool(kChildModeActiveKey), isTrue);
        expect(prefs.getString(kDeviceChildIdKey), 'c1');
        expect(prefs.getString(kDeviceChildUidKey), 'u1');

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

        // Correct PIN exits child mode to Caregiver Home and clears lock keys.
        await _enterDigits(tester, '2580');
        expect(container.read(childModeProvider), isFalse);
        expect(find.text('جدول سارة اليوم'), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);
        expect(prefs.getBool(kChildModeActiveKey), isNull);
        expect(prefs.getString(kDeviceChildIdKey), isNull);
        expect(prefs.getString(kDeviceChildUidKey), isNull);
        expect(prefs.getString(kSelectedChildIdKey), 'c1');

        // Entering child mode a second time skips PIN setup ("set it once").
        await tester.tap(find.text('وضع الطفل'));
        await tester.pumpAndSettle();
        expect(find.text('إعداد رمز المشرف'), findsNothing);
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(prefs.getBool(kChildModeActiveKey), isTrue);
        expect(prefs.getString(kDeviceChildIdKey), 'c1');
        expect(prefs.getString(kDeviceChildUidKey), 'u1');
      },
    );

    testWidgets(
      'restart while in child mode opens child home directly and blocks picker, caregiver routes, and switching child',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        SharedPreferences.setMockInitialValues(<String, Object>{
          kChildModeActiveKey: true,
          kDeviceChildIdKey: 'c1',
          kDeviceChildUidKey: 'u1',
          kSelectedChildIdKey: 'c1',
        });

        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: {
            'u1': const [
              ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
              ChildProfile(id: 'c2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakePin = FakeParentPinRepository(
          initialHashes: {'u1': fastHasher.hashPin('2580')},
        );
        final fakeSchedule = FakeScheduleRepository();
        final fakeCompletions = FakeCompletionsRepository();
        final fakeSkills = FakeSkillsRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
          fakeCompletions.dispose();
          fakeSkills.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            completionsRepositoryProvider.overrideWithValue(fakeCompletions),
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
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

        expect(container.read(childModeProvider), isTrue);
        expect(container.read(selectedChildIdProvider), 'c1');
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.text('من سيتعلّم اليوم؟'), findsNothing);

        // Picker, caregiver UI, and deep links are unreachable while locked.
        final router = container.read(appRouterProvider);
        for (final blockedRoute in <String>[
          AppRoutes.childPicker,
          AppRoutes.caregiverHome,
          AppRoutes.settings,
          AppRoutes.schedule,
        ]) {
          router.go(blockedRoute);
          await tester.pumpAndSettle();
          expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        }

        // Switching selected child is ignored while locked in child mode.
        container.read(selectedChildIdProvider.notifier).select('c2');
        await tester.pumpAndSettle();
        expect(container.read(selectedChildIdProvider), 'c1');
      },
    );

    testWidgets(
      'restart after PIN exit reopens caregiver home for persisted selectedChildId and allows picker access',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: {
            'u1': const [
              ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
              ChildProfile(id: 'c2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakePin = FakeParentPinRepository(
          initialHashes: {'u1': fastHasher.hashPin('2580')},
        );
        final fakeSchedule = FakeScheduleRepository();
        final fakeCompletions = FakeCompletionsRepository();
        final fakeSkills = FakeSkillsRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
          fakeCompletions.dispose();
          fakeSkills.dispose();
        });

        // Session 1: pick child, enter child mode, then exit with PIN.
        final container1 = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            completionsRepositoryProvider.overrideWithValue(fakeCompletions),
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
            pinHasherProvider.overrideWithValue(fastHasher),
          ],
        );

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container1,
            child: const RafeeqApp(),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('وضع الطفل'));
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);

        await tester.tap(find.byKey(const Key('child_mode_lock_button')));
        await tester.pumpAndSettle();
        await _enterDigits(tester, '2580');
        expect(find.text('جدول سارة اليوم'), findsOneWidget);

        // Simulate app restart with a brand new ProviderContainer using the
        // same persisted SharedPreferences.
        await tester.pumpWidget(const SizedBox.shrink());
        container1.dispose();

        final container2 = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            completionsRepositoryProvider.overrideWithValue(fakeCompletions),
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
            pinHasherProvider.overrideWithValue(fastHasher),
          ],
        );
        addTearDown(container2.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container2,
            child: const RafeeqApp(),
          ),
        );
        await tester.pumpAndSettle();

        expect(container2.read(childModeProvider), isFalse);
        expect(container2.read(selectedChildIdProvider), 'c1');
        expect(find.text('جدول سارة اليوم'), findsOneWidget);
        expect(find.byType(NavigationBar), findsOneWidget);

        // Caregiver can still open the child picker to switch children.
        await tester.tap(find.text('تبديل الطفل'));
        await tester.pumpAndSettle();
        expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);
      },
    );

    testWidgets(
      'deleted child clears persisted child mode lock and opens child picker',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        SharedPreferences.setMockInitialValues(<String, Object>{
          kChildModeActiveKey: true,
          kDeviceChildIdKey: 'c_deleted',
          kDeviceChildUidKey: 'u1',
          kSelectedChildIdKey: 'c_deleted',
        });

        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: {
            'u1': const [
              ChildProfile(id: 'c2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakePin = FakeParentPinRepository(
          initialHashes: {'u1': fastHasher.hashPin('2580')},
        );
        final fakeSchedule = FakeScheduleRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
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

        expect(container.read(childModeProvider), isFalse);
        expect(container.read(selectedChildIdProvider), isNull);
        expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kChildModeActiveKey), isNull);
        expect(prefs.getString(kDeviceChildIdKey), isNull);
        expect(prefs.getString(kDeviceChildUidKey), isNull);
        expect(prefs.getString(kSelectedChildIdKey), isNull);
      },
    );

    testWidgets(
      'deleted selectedChildId in caregiver mode is cleared and falls back to child picker',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          kSelectedChildIdKey: 'c_deleted',
        });

        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: {
            'u1': const [
              ChildProfile(id: 'c2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakePin = FakeParentPinRepository();
        final fakeSchedule = FakeScheduleRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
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

        expect(container.read(selectedChildIdProvider), isNull);
        expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getString(kSelectedChildIdKey), isNull);
      },
    );

    testWidgets(
      'uid mismatch clears persisted child mode lock even when childId matches',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        SharedPreferences.setMockInitialValues(<String, Object>{
          kChildModeActiveKey: true,
          kDeviceChildIdKey: 'c1',
          kDeviceChildUidKey: 'other_parent',
          kSelectedChildIdKey: 'c1',
        });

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
        final fakePin = FakeParentPinRepository(
          initialHashes: {'u1': fastHasher.hashPin('2580')},
        );
        final fakeSchedule = FakeScheduleRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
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

        expect(container.read(childModeProvider), isFalse);
        expect(container.read(selectedChildIdProvider), isNull);
        expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kChildModeActiveKey), isNull);
        expect(prefs.getString(kDeviceChildIdKey), isNull);
        expect(prefs.getString(kDeviceChildUidKey), isNull);
        expect(prefs.getString(kSelectedChildIdKey), isNull);
      },
    );

    testWidgets('logout clears persisted child mode lock and selected child', (
      tester,
    ) async {
      final fastHasher = PinHasher(iterations: 100);
      SharedPreferences.setMockInitialValues(<String, Object>{
        kChildModeActiveKey: true,
        kDeviceChildIdKey: 'c1',
        kDeviceChildUidKey: 'u1',
        kSelectedChildIdKey: 'c1',
      });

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
      final fakePin = FakeParentPinRepository(
        initialHashes: {'u1': fastHasher.hashPin('2580')},
      );
      final fakeSchedule = FakeScheduleRepository();
      final fakeCompletions = FakeCompletionsRepository();
      final fakeSkills = FakeSkillsRepository();
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
        fakeSchedule.dispose();
        fakeCompletions.dispose();
        fakeSkills.dispose();
      });

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          parentPinRepositoryProvider.overrideWithValue(fakePin),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          completionsRepositoryProvider.overrideWithValue(fakeCompletions),
          skillsRepositoryProvider.overrideWithValue(fakeSkills),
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
      expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);

      await fakeAuth.signOut();
      await tester.pumpAndSettle();

      expect(container.read(childModeProvider), isFalse);
      expect(container.read(selectedChildIdProvider), isNull);
      expect(find.text('رفيق'), findsOneWidget);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kChildModeActiveKey), isNull);
      expect(prefs.getString(kDeviceChildIdKey), isNull);
      expect(prefs.getString(kDeviceChildUidKey), isNull);
      expect(prefs.getString(kSelectedChildIdKey), isNull);
    });

    testWidgets(
      'shows plain loading screen before first route is decided so child picker never flashes',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        final readCompleter = Completer<PersistedDeviceBinding>();
        final delayedStorage = _DelayedDeviceBindingStorage(readCompleter);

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
        final fakePin = FakeParentPinRepository(
          initialHashes: {'u1': fastHasher.hashPin('2580')},
        );
        final fakeSchedule = FakeScheduleRepository();
        final fakeCompletions = FakeCompletionsRepository();
        final fakeSkills = FakeSkillsRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
          fakeCompletions.dispose();
          fakeSkills.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              deviceBindingStorageProvider.overrideWithValue(delayedStorage),
              authRepositoryProvider.overrideWithValue(fakeAuth),
              childrenRepositoryProvider.overrideWithValue(fakeChildren),
              parentPinRepositoryProvider.overrideWithValue(fakePin),
              scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
              completionsRepositoryProvider.overrideWithValue(fakeCompletions),
              skillsRepositoryProvider.overrideWithValue(fakeSkills),
              pinHasherProvider.overrideWithValue(fastHasher),
            ],
            child: const RafeeqApp(),
          ),
        );
        await tester.pump();

        // While reading persisted values: plain loading screen only, no picker flash.
        expect(find.byKey(const Key('startup_loading_screen')), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(find.text('من سيتعلّم اليوم؟'), findsNothing);
        expect(find.text('مرحبًا يا سارة 🌈'), findsNothing);

        // Resolve persisted lock -> jumps straight to Child Home.
        readCompleter.complete(
          const PersistedDeviceBinding(
            childModeActive: true,
            deviceChildId: 'c1',
            deviceChildUid: 'u1',
            selectedChildId: 'c1',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('startup_loading_screen')), findsNothing);
        expect(find.text('من سيتعلّم اليوم؟'), findsNothing);
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
      },
    );

    testWidgets(
      'startup timeout continues with persisted child mode without clearing when offline',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        SharedPreferences.setMockInitialValues(<String, Object>{
          kChildModeActiveKey: true,
          kDeviceChildIdKey: 'c1',
          kDeviceChildUidKey: 'u1',
          kSelectedChildIdKey: 'c1',
        });

        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
        );
        final hangingChildren = _HangingChildrenRepository();
        final fakePin = FakeParentPinRepository(
          initialHashes: {'u1': fastHasher.hashPin('2580')},
        );
        final fakeSchedule = FakeScheduleRepository();
        final fakeCompletions = FakeCompletionsRepository();
        final fakeSkills = FakeSkillsRepository();
        addTearDown(() {
          fakeAuth.dispose();
          hangingChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
          fakeCompletions.dispose();
          fakeSkills.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authRepositoryProvider.overrideWithValue(fakeAuth),
              childrenRepositoryProvider.overrideWithValue(hangingChildren),
              parentPinRepositoryProvider.overrideWithValue(fakePin),
              scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
              completionsRepositoryProvider.overrideWithValue(fakeCompletions),
              skillsRepositoryProvider.overrideWithValue(fakeSkills),
              pinHasherProvider.overrideWithValue(fastHasher),
            ],
            child: const RafeeqApp(),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(seconds: 2));

        // Still waiting for children stream before 5s timeout.
        expect(find.byKey(const Key('startup_loading_screen')), findsOneWidget);

        // After 5s timeout: opens child mode without clearing persisted keys.
        await tester.pump(const Duration(seconds: 4));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('startup_loading_screen')), findsNothing);
        expect(find.byKey(const Key('child_mode_lock_button')), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kChildModeActiveKey), isTrue);
        expect(prefs.getString(kDeviceChildIdKey), 'c1');
        expect(prefs.getString(kDeviceChildUidKey), 'u1');
      },
    );

    testWidgets(
      'lock exists with no PIN routes to PIN setup without loop and exits child mode after setting PIN',
      (tester) async {
        final fastHasher = PinHasher(iterations: 100);
        SharedPreferences.setMockInitialValues(<String, Object>{
          kChildModeActiveKey: true,
          kDeviceChildIdKey: 'c1',
          kDeviceChildUidKey: 'u1',
          kSelectedChildIdKey: 'c1',
        });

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
        // No PIN set in Firestore!
        final fakePin = FakeParentPinRepository();
        final fakeSchedule = FakeScheduleRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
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

        // Lands cleanly on PIN setup without a redirect loop.
        expect(find.text('إعداد رمز المشرف'), findsOneWidget);

        // Setting a new PIN unbinds the device and lets the parent leave child mode.
        await _enterDigits(tester, '4321');
        await _enterDigits(tester, '4321');

        expect(container.read(childModeProvider), isFalse);
        expect(find.text('جدول سارة اليوم'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kChildModeActiveKey), isNull);
        expect(prefs.getString(kDeviceChildIdKey), isNull);
        expect(prefs.getString(kDeviceChildUidKey), isNull);
      },
    );

    testWidgets(
      'half-written lock prefs are cleaned up safely and do not lock device',
      (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{
          kChildModeActiveKey: true,
          // Missing deviceChildId and deviceChildUid (simulating crash mid-write).
        });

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
        final fakeSchedule = FakeScheduleRepository();
        addTearDown(() {
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakePin.dispose();
          fakeSchedule.dispose();
        });

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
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

        expect(container.read(childModeProvider), isFalse);
        expect(find.text('من سيتعلّم اليوم؟'), findsOneWidget);

        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool(kChildModeActiveKey), isNull);
      },
    );
  });
}
