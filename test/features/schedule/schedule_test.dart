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
import 'package:rafeeq/features/schedule/data/schedule_item.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';

import '../auth/fake_auth_repository.dart';
import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import '../skills/fake_skills_repository.dart';
import 'fake_schedule_repository.dart';

const List<Skill> _sampleSkills = <Skill>[
  Skill(
    id: 'bed',
    category: SkillCategories.independence,
    title: 'ترتيب السرير',
    thumbnail: '',
    cameraCheck: true,
    steps: <SkillStep>[],
  ),
  Skill(
    id: 'greet',
    category: SkillCategories.social,
    title: 'إلقاء السلام',
    thumbnail: '',
    cameraCheck: false,
    steps: <SkillStep>[],
  ),
];

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('ScheduleItem model', () {
    test('serializes and deserializes with exact PROJECT.md field names', () {
      const item = ScheduleItem(
        id: 's1',
        title: 'ترتيب السرير',
        icon: '🛏️',
        time: '07:30',
        days: <int>[DateTime.sunday, DateTime.tuesday],
        skillIds: <String>['bed', 'greet'],
      );

      final map = item.toMap();
      expect(map, <String, dynamic>{
        'title': 'ترتيب السرير',
        'icon': '🛏️',
        'time': '07:30',
        'days': <int>[DateTime.sunday, DateTime.tuesday],
        'skillIds': <String>['bed', 'greet'],
      });
      expect(ScheduleItem.fromMap('s1', map), item);
    });

    test('defensively handles null, missing, and malformed fields', () {
      final fromNull = ScheduleItem.fromMap('empty', null);
      expect(fromNull.id, 'empty');
      expect(fromNull.title, '');
      expect(fromNull.icon, kScheduleIcons.first);
      expect(fromNull.time, '');
      expect(fromNull.days, isEmpty);
      expect(fromNull.skillIds, isEmpty);

      final malformed = ScheduleItem.fromMap('bad', <String, dynamic>{
        'title': 42,
        'icon': '',
        'time': '25:99',
        'days': <dynamic>[0, 8, '1', 1, 7.0, 3.5, null, 'abc'],
        'skillIds': <dynamic>[null, '', '  ', 'bed', 'bed', 99, 'greet'],
      });
      expect(malformed.title, '');
      expect(malformed.icon, kScheduleIcons.first);
      expect(malformed.time, '');
      expect(malformed.days, <int>[DateTime.monday, DateTime.sunday]);
      expect(malformed.skillIds, <String>['bed', 'greet']);

      final paddedTime = ScheduleItem.fromMap('pad', <String, dynamic>{
        'title': 'الفطار',
        'icon': '🍽️',
        'time': '7:05',
        'days': 'not-a-list',
        'skillIds': 123,
      });
      expect(paddedTime.time, '07:05');
      expect(paddedTime.days, isEmpty);
      expect(paddedTime.skillIds, isEmpty);
    });

    test('weekday matching and chronological sorting work as specified', () {
      const daily = ScheduleItem(
        id: '1',
        title: 'الفطار',
        icon: '🍽️',
        time: '07:30',
        days: <int>[],
        skillIds: <String>[],
      );
      const sundayOnly = ScheduleItem(
        id: '2',
        title: 'نشاط الأحد',
        icon: '⚽',
        time: '16:00',
        days: <int>[DateTime.sunday],
        skillIds: <String>[],
      );
      const morning = ScheduleItem(
        id: '3',
        title: 'الاستيقاظ',
        icon: '🛏️',
        time: '06:45',
        days: <int>[DateTime.monday],
        skillIds: <String>[],
      );

      for (var d = DateTime.monday; d <= DateTime.sunday; d++) {
        expect(daily.appliesToWeekday(d), isTrue);
      }
      expect(sundayOnly.appliesToWeekday(DateTime.sunday), isTrue);
      expect(sundayOnly.appliesToWeekday(DateTime.monday), isFalse);

      final sorted = <ScheduleItem>[sundayOnly, daily, morning]
        ..sort(ScheduleItem.compareByTime);
      expect(sorted.map((i) => i.id), <String>['3', '1', '2']);
    });
  });

  group('Schedule providers', () {
    test('sorts selected child items, filters by weekday, and switches child',
        () async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
      );
      final fakeSchedule = FakeScheduleRepository(
        initialByChildId: const <String, List<ScheduleItem>>{
          'c1': <ScheduleItem>[
            ScheduleItem(
              id: 'late',
              title: 'كرة قدم',
              icon: '⚽',
              time: '16:00',
              days: <int>[DateTime.sunday],
              skillIds: <String>[],
            ),
            ScheduleItem(
              id: 'early',
              title: 'الفطار',
              icon: '🍽️',
              time: '07:30',
              days: <int>[],
              skillIds: <String>[],
            ),
          ],
          'c2': <ScheduleItem>[
            ScheduleItem(
              id: 'youssef_1',
              title: 'قراءة قصة',
              icon: '📖',
              time: '18:00',
              days: <int>[DateTime.saturday],
              skillIds: <String>[],
            ),
          ],
        },
      );
      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
        ],
      );
      addTearDown(() {
        fakeAuth.dispose();
        fakeSchedule.dispose();
        container.dispose();
      });

      final authSub = container.listen(authStateChangesProvider, (_, _) {});
      final schedSub =
          container.listen(selectedChildScheduleStreamProvider, (_, _) {});
      addTearDown(() {
        authSub.close();
        schedSub.close();
      });

      await container.read(authStateChangesProvider.future);
      container.read(selectedChildIdProvider.notifier).select('c1');

      final c1Items =
          await container.read(selectedChildScheduleStreamProvider.future);
      expect(c1Items.map((i) => i.id), <String>['early', 'late']);

      final sundayItems = container
          .read(scheduleItemsForWeekdayProvider(DateTime.sunday))
          .asData
          ?.value;
      expect(sundayItems?.map((i) => i.id), <String>['early', 'late']);

      final mondayItems = container
          .read(scheduleItemsForWeekdayProvider(DateTime.monday))
          .asData
          ?.value;
      expect(mondayItems?.map((i) => i.id), <String>['early']);

      // Switch to second child.
      container.read(selectedChildIdProvider.notifier).select('c2');
      final c2Items =
          await container.read(selectedChildScheduleStreamProvider.future);
      expect(c2Items.map((i) => i.id), <String>['youssef_1']);
    });
  });

  group('Caregiver schedule UI', () {
    Future<void> pumpToScheduleTab(
      WidgetTester tester, {
      required FakeScheduleRepository fakeSchedule,
      required FakeSkillsRepository fakeSkills,
      List<ChildProfile> children = const <ChildProfile>[
        ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
        ChildProfile(id: 'c2', name: 'يوسف', age: 9, avatar: '👦'),
      ],
      String pickChildName = 'سارة',
    }) async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: <String, List<ChildProfile>>{'u1': children},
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
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(pickChildName));
      await tester.pumpAndSettle();

      await tester.tap(find.text('الجدول'));
      await tester.pump();
    }

    testWidgets('shows loading state while schedule stream is pending',
        (tester) async {
      final fakeSchedule = FakeScheduleRepository(stayLoading: true);
      final fakeSkills = FakeSkillsRepository(initialSkills: _sampleSkills);
      addTearDown(() {
        fakeSchedule.dispose();
        fakeSkills.dispose();
      });

      await pumpToScheduleTab(
        tester,
        fakeSchedule: fakeSchedule,
        fakeSkills: fakeSkills,
      );
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('جارٍ تحميل الجدول...'), findsOneWidget);
    });

    testWidgets('shows error state with retry button and recovers',
        (tester) async {
      final fakeSchedule = FakeScheduleRepository(
        initialByChildId: const <String, List<ScheduleItem>>{
          'c1': <ScheduleItem>[
            ScheduleItem(
              id: 'i1',
              title: 'الفطار',
              icon: '🍽️',
              time: '07:30',
              days: <int>[],
              skillIds: <String>[],
            ),
          ],
        },
        errorOnWatch: Exception('offline'),
      );
      final fakeSkills = FakeSkillsRepository(initialSkills: _sampleSkills);
      addTearDown(() {
        fakeSchedule.dispose();
        fakeSkills.dispose();
      });

      await pumpToScheduleTab(
        tester,
        fakeSchedule: fakeSchedule,
        fakeSkills: fakeSkills,
      );
      await tester.pumpAndSettle();

      expect(find.text('تعذّر تحميل الجدول'), findsOneWidget);
      expect(find.widgetWithText(BigButton, 'إعادة المحاولة'), findsOneWidget);

      fakeSchedule.errorOnWatch = null;
      await tester.tap(find.widgetWithText(BigButton, 'إعادة المحاولة'));
      await tester.pumpAndSettle();

      expect(find.text('الفطار'), findsOneWidget);
    });

    testWidgets(
      'add with validation & ordered skills, edit, delete with dialog, weekday filter, and switch child',
      (tester) async {
        final fakeSchedule = FakeScheduleRepository(
          initialByChildId: const <String, List<ScheduleItem>>{
            'c2': <ScheduleItem>[
              ScheduleItem(
                id: 'y1',
                title: 'رسم وتلوين',
                icon: '🎨',
                time: '15:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
        );
        final fakeSkills = FakeSkillsRepository(initialSkills: _sampleSkills);
        addTearDown(() {
          fakeSchedule.dispose();
          fakeSkills.dispose();
        });

        await pumpToScheduleTab(
          tester,
          fakeSchedule: fakeSchedule,
          fakeSkills: fakeSkills,
        );
        await tester.pumpAndSettle();

        expect(find.text('جدول سارة'), findsOneWidget);
        // All 7 weekday chips are visible.
        for (final day in kScheduleWeekdays) {
          expect(find.text(day.label), findsOneWidget);
        }

        Future<void> scrollTo(Finder finder, {double delta = 200}) async {
          final listScrollable = find
              .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable),
              )
              .first;
          await tester.scrollUntilVisible(
            finder,
            delta,
            scrollable: listScrollable,
          );
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
        }

        // Empty state initially -> tap "＋ إضافة نشاط".
        final addButton = find.widgetWithText(BigButton, '＋ إضافة نشاط');
        await scrollTo(addButton);
        await tester.tap(addButton);
        await tester.pumpAndSettle();
        expect(find.text('نشاط جديد'), findsOneWidget);

        // Title required validation.
        final saveButton = find.widgetWithText(BigButton, 'حفظ');
        await scrollTo(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(find.text('يرجى كتابة اسم النشاط.'), findsOneWidget);

        // Enter title, still missing time -> time required validation.
        final titleField = find.byType(TextFormField);
        await scrollTo(titleField, delta: -200);
        await tester.enterText(titleField, 'وقت الصباح');
        await scrollTo(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(find.text('يرجى اختيار وقت النشاط.'), findsOneWidget);

        // Pick time via showTimePicker (accept default 09:00).
        final timeField = find.text('اختر الوقت');
        await scrollTo(timeField, delta: -200);
        await tester.tap(timeField);
        await tester.pumpAndSettle();
        await tester.tap(find.text('تأكيد'));
        await tester.pumpAndSettle();
        expect(find.text('09:00'), findsOneWidget);

        // Pick icon and repeat day (الأحد only).
        final bedIcon = find.text('🛏️');
        await scrollTo(bedIcon);
        await tester.tap(bedIcon);
        await tester.pumpAndSettle();
        final sundayChip = find.text('الأحد');
        await scrollTo(sundayChip);
        await tester.tap(sundayChip);
        await tester.pumpAndSettle();

        // Tap skills in specific order: greet first (1), bed second (2).
        final greetChip = find.text('إلقاء السلام');
        await scrollTo(greetChip);
        await tester.tap(greetChip);
        await tester.pumpAndSettle();
        final bedChip = find.text('ترتيب السرير');
        await scrollTo(bedChip);
        await tester.tap(bedChip);
        await tester.pumpAndSettle();

        expect(find.text('1. إلقاء السلام'), findsOneWidget);
        expect(find.text('2. ترتيب السرير'), findsOneWidget);

        // Save item.
        await scrollTo(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();

        // Stored skill order matches tap order.
        final saved = fakeSchedule.itemsFor('c1').single;
        expect(saved.title, 'وقت الصباح');
        expect(saved.time, '09:00');
        expect(saved.icon, '🛏️');
        expect(saved.days, <int>[DateTime.sunday]);
        expect(saved.skillIds, <String>['greet', 'bed']);

        // Select Sunday -> item is visible with ordered skills.
        await scrollTo(find.text('الأحد'), delta: -200);
        await tester.tap(find.text('الأحد'));
        await tester.pumpAndSettle();
        expect(find.text('وقت الصباح'), findsOneWidget);
        expect(find.text('1. إلقاء السلام'), findsOneWidget);
        expect(find.text('2. ترتيب السرير'), findsOneWidget);

        // Select Monday -> item does not appear (Sunday-only).
        await tester.tap(find.text('الإثنين'));
        await tester.pumpAndSettle();
        expect(find.text('وقت الصباح'), findsNothing);

        // Switch back to Sunday and tap item to edit.
        await tester.tap(find.text('الأحد'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('وقت الصباح'));
        await tester.pumpAndSettle();
        expect(find.text('تعديل النشاط'), findsOneWidget);

        await tester.enterText(find.byType(TextFormField), 'روتين الصباح');
        await scrollTo(saveButton);
        await tester.tap(saveButton);
        await tester.pumpAndSettle();
        expect(find.text('روتين الصباح'), findsOneWidget);

        // Delete flow: cancel keeps item, confirm removes item.
        await tester.tap(find.byTooltip('حذف'));
        await tester.pumpAndSettle();
        expect(find.text('حذف النشاط'), findsOneWidget);

        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('إلغاء'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('روتين الصباح'), findsOneWidget);

        await tester.tap(find.byTooltip('حذف'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text('حذف'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('روتين الصباح'), findsNothing);

        // Switch child via Home -> ChildPicker -> يوسف, then back to Schedule tab.
        await tester.tap(find.text('الرئيسية'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(BigButton, 'تبديل الطفل'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('يوسف'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('الجدول'));
        await tester.pumpAndSettle();

        expect(find.text('جدول يوسف'), findsOneWidget);
        expect(find.text('رسم وتلوين'), findsOneWidget);
      },
    );

    testWidgets(
      'renders item gracefully without crashing when a referenced skill is deleted',
      (tester) async {
        final fakeSchedule = FakeScheduleRepository(
          initialByChildId: const <String, List<ScheduleItem>>{
            'c1': <ScheduleItem>[
              ScheduleItem(
                id: 'i1',
                title: 'الصباح',
                icon: '🛏️',
                time: '08:00',
                days: <int>[],
                skillIds: <String>['deleted_skill', 'bed'],
              ),
            ],
          },
        );
        final fakeSkills = FakeSkillsRepository(initialSkills: _sampleSkills);
        addTearDown(() {
          fakeSchedule.dispose();
          fakeSkills.dispose();
        });

        await pumpToScheduleTab(
          tester,
          fakeSchedule: fakeSchedule,
          fakeSkills: fakeSkills,
        );
        await tester.pumpAndSettle();

        expect(find.text('الصباح'), findsOneWidget);
        expect(find.text('1. ترتيب السرير'), findsOneWidget);

        // Delete the remaining skill dynamically while viewing the screen.
        fakeSkills.emitSkills(const <Skill>[]);
        await tester.pumpAndSettle();

        expect(find.text('الصباح'), findsOneWidget);
        expect(find.text('1. ترتيب السرير'), findsNothing);
      },
    );
  });
}
