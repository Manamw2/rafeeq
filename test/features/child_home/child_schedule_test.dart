import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/router/app_router.dart';
import 'package:rafeeq/core/widgets/big_button.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/child_home/data/completion.dart';
import 'package:rafeeq/features/child_home/state/child_schedule_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';
import 'package:rafeeq/features/guided/state/camera_providers.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/schedule/data/schedule_item.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:rafeeq/features/skills/ui/skill_video_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/fake_auth_repository.dart';
import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import '../schedule/fake_schedule_repository.dart';
import '../skills/fake_skills_repository.dart';
import '../skills/skill_video_player_test.dart';
import 'fake_completions_repository.dart';

const List<Skill> _testSkills = <Skill>[
  Skill(
    id: 'bed',
    category: SkillCategories.independence,
    title: 'ترتيب السرير',
    thumbnail: '',
    cameraCheck: true,
    steps: <SkillStep>[
      SkillStep(
        text: 'شدّ الملاءة على السرير',
        videoUrl: 'asset:assets/videos/bed_1.mp4',
        checkPrompt: '',
      ),
    ],
  ),
  Skill(
    id: 'greet',
    category: SkillCategories.social,
    title: 'إلقاء السلام',
    thumbnail: '',
    cameraCheck: false,
    steps: <SkillStep>[
      SkillStep(
        text: 'ألقِ السلام بابتسامة',
        videoUrl: 'asset:assets/videos/greet_1.mp4',
        checkPrompt: '',
      ),
    ],
  ),
];

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Completion model & repository', () {
    test('uses yyyy-MM-dd_itemId doc id, defensive fromMap, and idempotent set',
        () async {
      final now = DateTime(2026, 12, 6, 10, 15);
      final completion = Completion.forToday(now: now, itemId: 'item_1');
      expect(completion.id, '2026-12-06_item_1');
      expect(completion.date, '2026-12-06');
      expect(completion.itemId, 'item_1');

      // Defensive parsing when map is null/empty derives date & itemId from doc ID.
      final parsedFromNull = Completion.fromMap('2026-12-06_item_9', null);
      expect(parsedFromNull.date, '2026-12-06');
      expect(parsedFromNull.itemId, 'item_9');
      expect(parsedFromNull.completedAt, isNull);

      final parsedFromMap =
          Completion.fromMap(completion.id, completion.toMap());
      expect(parsedFromMap.date, '2026-12-06');
      expect(parsedFromMap.itemId, 'item_1');

      // Calling markDone repeatedly overwrites the same doc id cleanly.
      final repo = FakeCompletionsRepository(clock: () => now);
      addTearDown(repo.dispose);
      await repo.markDone('c1', 'item_1');
      await repo.markDone('c1', 'item_1');
      expect(repo.allStoredFor('c1').keys, <String>['2026-12-06_item_1']);
    });
  });

  group('ChildScheduleView & clock timer', () {
    test('computes done, NOW (latest past undone), NEXT (first future), and upcoming',
        () {
      const items = <ScheduleItem>[
        ScheduleItem(
          id: 'i1',
          title: 'الفطار',
          icon: '🍽️',
          time: '07:30',
          days: <int>[],
          skillIds: <String>[],
        ),
        ScheduleItem(
          id: 'i2',
          title: 'ترتيب السرير',
          icon: '🛏️',
          time: '09:00',
          days: <int>[],
          skillIds: <String>['bed'],
        ),
        ScheduleItem(
          id: 'i3',
          title: 'القراءة',
          icon: '📖',
          time: '11:00',
          days: <int>[],
          skillIds: <String>[],
        ),
        ScheduleItem(
          id: 'i4',
          title: 'الرياضة',
          icon: '⚽',
          time: '16:00',
          days: <int>[],
          skillIds: <String>[],
        ),
      ];

      // At 11:30 with i1 done: i2 (09:00) and i3 (11:00) have passed -> NOW = latest = i3.
      final view = ChildScheduleView.compute(
        todayItems: items,
        doneItemIds: const <String>{'i1'},
        now: DateTime(2026, 12, 6, 11, 30),
      );
      expect(view.doneItems.map((i) => i.id), <String>['i1']);
      expect(view.nowItem?.id, 'i3');
      expect(view.nextItem?.id, 'i4');
      expect(view.upcomingItems.map((i) => i.id), <String>['i4']);
      expect(view.allDone, isFalse);

      // When all items are done.
      final allDoneView = ChildScheduleView.compute(
        todayItems: items,
        doneItemIds: const <String>{'i1', 'i2', 'i3', 'i4'},
        now: DateTime(2026, 12, 6, 17, 00),
      );
      expect(allDoneView.allDone, isTrue);
      expect(allDoneView.nowItem, isNull);
      expect(allDoneView.nextItem, isNull);
    });

    testWidgets('todayTimeProvider ticks at minute and midnight and disposes timer',
        (tester) async {
      var currentTime = DateTime(2026, 12, 6, 23, 58, 30);
      final container = ProviderContainer(
        overrides: [
          clockNowProvider.overrideWithValue(() => currentTime),
        ],
      );

      final sub = container.listen(todayTimeProvider, (_, _) {});
      expect(container.read(todayDateKeyProvider), '2026-12-06');
      expect(container.read(todayWeekdayProvider), DateTime.sunday);

      // Advance across the minute boundary (23:58:30 -> 23:59:00).
      currentTime = DateTime(2026, 12, 6, 23, 59, 0);
      await tester.pump(const Duration(seconds: 31));
      expect(container.read(todayTimeProvider).minute, 59);
      expect(container.read(todayDateKeyProvider), '2026-12-06');

      // Advance across midnight (23:59:00 -> 00:00:00 next day).
      currentTime = DateTime(2026, 12, 7, 0, 0, 0);
      await tester.pump(const Duration(seconds: 61));
      expect(container.read(todayDateKeyProvider), '2026-12-07');
      expect(container.read(todayWeekdayProvider), DateTime.monday);

      // Disposing cancels timer cleanly (no pending timer assertion failure).
      sub.close();
      container.dispose();
    });
  });

  group('Child Home schedule UI & flows', () {
    Future<ProviderContainer> pumpIntoChildHome(
      WidgetTester tester, {
      required DateTime now,
      required FakeScheduleRepository fakeSchedule,
      required FakeCompletionsRepository fakeCompletions,
      required FakeSkillsRepository fakeSkills,
      FakeScreenWakeLock? wakeLock,
      bool alreadyInChildMode = false,
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: const <String, List<ChildProfile>>{
          'u1': <ChildProfile>[
            ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
          ],
        },
      );
      final hasher = PinHasher(iterations: 100);
      final fakePin = FakeParentPinRepository(
        initialHashes: <String, String>{'u1': hasher.hashPin('1234')},
      );
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
      });

      final container = ProviderContainer(
        overrides: [
          clockNowProvider.overrideWithValue(() => now),
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          parentPinRepositoryProvider.overrideWithValue(fakePin),
          pinHasherProvider.overrideWithValue(hasher),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          completionsRepositoryProvider.overrideWithValue(fakeCompletions),
          skillsRepositoryProvider.overrideWithValue(fakeSkills),
          skillVideoControllerFactoryProvider.overrideWithValue(
            (source) => FakeSkillVideoController(source: source),
          ),
          screenWakeLockProvider
              .overrideWithValue(wakeLock ?? FakeScreenWakeLock()),
          cameraServiceProvider.overrideWithValue(FakeCameraService()),
          cameraPermissionServiceProvider.overrideWithValue(
            FakeCameraPermissionService(
              currentStatus: CameraPermissionStatus.granted,
              requestResult: CameraPermissionStatus.granted,
            ),
          ),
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

      if (!alreadyInChildMode) {
        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('وضع الطفل'));
        await tester.pumpAndSettle();
      }

      return container;
    }

    testWidgets('shows friendly empty state with no error wording when today has no items',
        (tester) async {
      final now = DateTime(2026, 12, 6, 10, 0);
      final fakeSchedule = FakeScheduleRepository();
      final fakeCompletions = FakeCompletionsRepository(clock: () => now);
      final fakeSkills = FakeSkillsRepository(initialSkills: _testSkills);
      addTearDown(() {
        fakeSchedule.dispose();
        fakeCompletions.dispose();
        fakeSkills.dispose();
      });

      await pumpIntoChildHome(
        tester,
        now: now,
        fakeSchedule: fakeSchedule,
        fakeCompletions: fakeCompletions,
        fakeSkills: fakeSkills,
      );

      expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
      expect(find.byKey(const Key('child_mode_lock_button')), findsOneWidget);
      expect(find.byKey(const Key('child_home_nfc_button')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('child_home_nfc_button'))).height,
        greaterThanOrEqualTo(56),
      );
      expect(find.text('يوم هادئ اليوم'), findsOneWidget);
      expect(find.text('لا توجد أنشطة مجدولة اليوم، استمتع بوقتك!'),
          findsOneWidget);
    });

    testWidgets(
      'plays skills sequentially skipping missing skills, exits without PIN/markDone, marks done after last skill, handles no-skill خَلصت, persists across restart, and blocks caregiver routes',
      (tester) async {
        final now = DateTime(2026, 12, 6, 11, 30); // Sunday
        final fakeSchedule = FakeScheduleRepository(
          initialByChildId: const <String, List<ScheduleItem>>{
            'c1': <ScheduleItem>[
              ScheduleItem(
                id: 'breakfast',
                title: 'الفطار',
                icon: '🍽️',
                time: '07:30',
                days: <int>[],
                skillIds: <String>[],
              ),
              ScheduleItem(
                id: 'morning_skills',
                title: 'مهارات الصباح',
                icon: '🛏️',
                time: '11:00',
                days: <int>[DateTime.sunday],
                // Includes a missing skill that must be skipped silently + cameraCheck=true skill.
                skillIds: <String>['deleted_skill', 'bed', 'greet'],
              ),
              ScheduleItem(
                id: 'playtime',
                title: 'اللعب',
                icon: '⚽',
                time: '16:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
        );
        final fakeCompletions = FakeCompletionsRepository(
          clock: () => now,
          initialByChildId: <String, List<Completion>>{
            'c1': <Completion>[
              Completion.forToday(now: now, itemId: 'breakfast'),
            ],
          },
        );
        final fakeSkills = FakeSkillsRepository(initialSkills: _testSkills);
        addTearDown(() {
          fakeSchedule.dispose();
          fakeCompletions.dispose();
          fakeSkills.dispose();
        });

        final container = await pumpIntoChildHome(
          tester,
          now: now,
          fakeSchedule: fakeSchedule,
          fakeCompletions: fakeCompletions,
          fakeSkills: fakeSkills,
        );

        // NOW card shows morning_skills with a single big 56px+ "ابدأ" button.
        expect(find.byKey(const Key('child_now_card')), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const Key('child_now_card')),
            matching: find.text('مهارات الصباح'),
          ),
          findsOneWidget,
        );
        final startBtn = find.byKey(const Key('child_now_action_button'));
        expect(find.descendant(of: startBtn, matching: find.text('ابدأ')),
            findsOneWidget);
        expect(tester.getSize(startBtn).height, greaterThanOrEqualTo(56));

        // NEXT card shows playtime.
        expect(
          find.descendant(
            of: find.byKey(const Key('child_next_card')),
            matching: find.text('اللعب'),
          ),
          findsOneWidget,
        );

        // Timeline shows breakfast with gentle done checkmark.
        expect(find.byKey(const Key('timeline_done_breakfast')), findsOneWidget);

        // Child mode still blocks caregiver routes and malformed child activity paths.
        container.read(appRouterProvider).go(AppRoutes.caregiverHome);
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);

        container.read(appRouterProvider).go('/child/home/activity/a/extra');
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);

        // Tap "ابدأ" -> opens first existing skill ('bed', skipping 'deleted_skill').
        await tester.tap(startBtn);
        await tester.pumpAndSettle();
        expect(find.text('ترتيب السرير'), findsOneWidget);
        expect(find.text('شدّ الملاءة على السرير'), findsOneWidget);

        // Close button returns straight to child home WITHOUT PIN and WITHOUT calling markDone.
        await tester.tap(find.byTooltip('رجوع'));
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.text('رمز المشرف'), findsNothing);
        expect(fakeCompletions.markDoneCalls, 0);
        expect(find.byKey(const Key('timeline_done_morning_skills')),
            findsNothing);

        // Re-open -> finish skill 1 ('bed', cameraCheck=true -> guided mode with PIN) -> advances to skill 2 ('greet').
        await tester.tap(startBtn);
        await tester.pumpAndSettle();
        expect(find.text('ترتيب السرير'), findsOneWidget);
        expect(find.byKey(const Key('guided_ready_button')), findsOneWidget);

        await tester.tap(find.byKey(const Key('guided_ready_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('guided_finish_step_button')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
        await tester.pump(const Duration(milliseconds: 300));
        for (final digit in const <String>['1', '2', '3', '4']) {
          await tester.tap(
            find.descendant(
              of: find.byKey(const Key('caregiver_pin_dialog')),
              matching: find.text(digit),
            ),
          );
          await tester.pump();
        }
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('guided_next_step_button')));
        await tester.pumpAndSettle();
        expect(fakeCompletions.markDoneCalls, 0);

        final finishGuidedBtn = find.byKey(const Key('guided_done_button'));
        expect(finishGuidedBtn, findsOneWidget);
        expect(tester.getSize(finishGuidedBtn).height, greaterThanOrEqualTo(56));
        await tester.tap(finishGuidedBtn);
        await tester.pumpAndSettle();
        expect(fakeCompletions.markDoneCalls, 0);

        expect(find.text('إلقاء السلام'), findsOneWidget);
        expect(find.text('ألقِ السلام بابتسامة'), findsOneWidget);

        // Finish last skill ('greet') -> calls markDone and returns to child home.
        final finishBtn = find.widgetWithText(BigButton, 'تم');
        expect(finishBtn, findsOneWidget);
        await tester.tap(finishBtn);
        await tester.pumpAndSettle();

        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(fakeCompletions.markDoneCalls, 1);
        expect(find.byKey(const Key('timeline_done_morning_skills')),
            findsOneWidget);

        // Complete the remaining no-skill item ('playtime') via its sheet "خلصت" button.
        await tester.tap(find.byKey(const Key('child_next_card')));
        await tester.pumpAndSettle();
        final doneNoSkillBtn = find.widgetWithText(BigButton, 'خلصت');
        expect(doneNoSkillBtn, findsOneWidget);
        expect(tester.getSize(doneNoSkillBtn).height, greaterThanOrEqualTo(56));
        await tester.tap(doneNoSkillBtn);
        await tester.pumpAndSettle();

        // All items are now done -> positive-only all-done message!
        expect(find.text('أحسنت، أنهيت كل شيء اليوم'), findsOneWidget);
        expect(find.byKey(const Key('timeline_done_playtime')), findsOneWidget);

        // Simulate app restart with a fresh ProviderContainer reading the same repository:
        // stays locked in child mode directly and done items keep their checkmarks.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        await pumpIntoChildHome(
          tester,
          now: now,
          fakeSchedule: fakeSchedule,
          fakeCompletions: fakeCompletions,
          fakeSkills: fakeSkills,
          alreadyInChildMode: true,
        );
        expect(find.text('أحسنت، أنهيت كل شيء اليوم'), findsOneWidget);
        expect(find.byKey(const Key('timeline_done_breakfast')), findsOneWidget);
        expect(find.byKey(const Key('timeline_done_morning_skills')),
            findsOneWidget);
        expect(find.byKey(const Key('timeline_done_playtime')), findsOneWidget);
      },
    );

    testWidgets('NOW item with no skills shows big خلصت button and marks done directly',
        (tester) async {
      final now = DateTime(2026, 12, 6, 8, 0);
      final fakeSchedule = FakeScheduleRepository(
        initialByChildId: const <String, List<ScheduleItem>>{
          'c1': <ScheduleItem>[
            ScheduleItem(
              id: 'breakfast',
              title: 'الفطار',
              icon: '🍽️',
              time: '07:30',
              days: <int>[],
              skillIds: <String>[],
            ),
          ],
        },
      );
      final fakeCompletions = FakeCompletionsRepository(clock: () => now);
      final fakeSkills = FakeSkillsRepository(initialSkills: _testSkills);
      addTearDown(() {
        fakeSchedule.dispose();
        fakeCompletions.dispose();
        fakeSkills.dispose();
      });

      await pumpIntoChildHome(
        tester,
        now: now,
        fakeSchedule: fakeSchedule,
        fakeCompletions: fakeCompletions,
        fakeSkills: fakeSkills,
      );

      final actionBtn = find.byKey(const Key('child_now_action_button'));
      expect(find.descendant(of: actionBtn, matching: find.text('خلصت')),
          findsOneWidget);
      expect(tester.getSize(actionBtn).height, greaterThanOrEqualTo(56));

      await tester.tap(actionBtn);
      await tester.pumpAndSettle();

      expect(fakeCompletions.markDoneCalls, 1);
      expect(find.text('أحسنت، أنهيت كل شيء اليوم'), findsOneWidget);
      expect(find.byKey(const Key('timeline_done_breakfast')), findsOneWidget);
    });
  });
}
