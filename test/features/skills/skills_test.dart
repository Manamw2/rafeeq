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
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';
import 'package:rafeeq/features/guided/state/camera_providers.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:rafeeq/features/skills/ui/skill_video_controller.dart';

import '../auth/fake_auth_repository.dart';
import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import 'fake_skills_repository.dart';
import 'skill_video_player_test.dart';

const List<Skill> _sampleSkills = <Skill>[
  Skill(
    id: 'bed',
    category: SkillCategories.independence,
    title: 'ترتيب السرير',
    thumbnail: '',
    cameraCheck: true,
    steps: <SkillStep>[
      SkillStep(
        text: 'شدّ الملاءة على السرير',
        videoUrl: 'https://example.com/bed1.mp4',
        checkPrompt: 'هل الملاءة مشدودة؟',
      ),
      SkillStep(
        text: 'ضع الوسادة في مكانها',
        videoUrl: 'https://example.com/bed2.mp4',
        checkPrompt: 'هل الوسادة في مكانها؟',
      ),
    ],
  ),
  Skill(
    id: 'greet',
    category: SkillCategories.social,
    title: 'إلقاء السلام عند دخول الفصل',
    thumbnail: '',
    cameraCheck: false,
    steps: <SkillStep>[
      SkillStep(
        text: 'ادخل الفصل بهدوء',
        videoUrl: 'https://example.com/greet1.mp4',
        checkPrompt: '',
      ),
      SkillStep(
        text: 'ألقِ السلام بابتسامة',
        videoUrl: 'https://example.com/greet2.mp4',
        checkPrompt: '',
      ),
      SkillStep(
        text: 'اجلس في مقعدك',
        videoUrl: 'https://example.com/greet3.mp4',
        checkPrompt: '',
      ),
    ],
  ),
];

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('Skill & SkillStep models', () {
    test('serializes and deserializes with exact PROJECT.md field names', () {
      const skill = Skill(
        id: 'wood',
        category: SkillCategories.vocational,
        title: 'صندوق خشب',
        thumbnail: 'https://example.com/wood.png',
        cameraCheck: true,
        steps: <SkillStep>[
          SkillStep(
            text: 'افرد الألواح على الطاولة',
            videoUrl: 'https://example.com/step1.mp4',
            checkPrompt: 'هل الألواح على الطاولة؟',
          ),
        ],
      );

      final map = skill.toMap();
      expect(map, <String, dynamic>{
        'category': 'vocational',
        'title': 'صندوق خشب',
        'thumbnail': 'https://example.com/wood.png',
        'cameraCheck': true,
        'steps': <Map<String, dynamic>>[
          <String, dynamic>{
            'text': 'افرد الألواح على الطاولة',
            'videoUrl': 'https://example.com/step1.mp4',
            'checkPrompt': 'هل الألواح على الطاولة؟',
          },
        ],
      });
      expect(Skill.fromMap('wood', map), skill);
    });

    test('defensively handles null, missing, and wrong-typed fields', () {
      final fromNull = Skill.fromMap('empty_null', null);
      expect(fromNull.id, 'empty_null');
      expect(fromNull.category, '');
      expect(fromNull.title, '');
      expect(fromNull.thumbnail, '');
      expect(fromNull.cameraCheck, isFalse);
      expect(fromNull.steps, isEmpty);

      final malformed = Skill.fromMap('bad_data', <String, dynamic>{
        'category': 123,
        'title': null,
        'thumbnail': true,
        'cameraCheck': 'yes',
        'steps': <dynamic>[
          null,
          'not-a-map',
          <dynamic, dynamic>{
            'text': null,
            'videoUrl': 42,
            'checkPrompt': null,
          },
        ],
      });
      expect(malformed.category, '');
      expect(malformed.title, '');
      expect(malformed.thumbnail, '');
      expect(malformed.cameraCheck, isFalse);
      expect(malformed.steps, const <SkillStep>[
        SkillStep(text: '', videoUrl: '', checkPrompt: ''),
      ]);

      final nonListSteps = Skill.fromMap('bad_steps', <String, dynamic>{
        'steps': 'oops',
      });
      expect(nonListSteps.steps, isEmpty);
    });

    test('formats Arabic step counts naturally', () {
      expect(formatArabicStepCount(0), 'بدون خطوات');
      expect(formatArabicStepCount(1), 'خطوة واحدة');
      expect(formatArabicStepCount(2), 'خطوتان');
      expect(formatArabicStepCount(4), '4 خطوات');
      expect(formatArabicStepCount(12), '12 خطوة');
    });
  });

  group('Skills providers', () {
    test('filters skills by category and finds a skill by id', () async {
      final fakeSkills = FakeSkillsRepository(initialSkills: _sampleSkills);
      final container = ProviderContainer(
        overrides: [
          skillsRepositoryProvider.overrideWithValue(fakeSkills),
        ],
      );
      addTearDown(() {
        fakeSkills.dispose();
        container.dispose();
      });

      final subscription = container.listen(skillsStreamProvider, (_, _) {});
      addTearDown(subscription.close);

      final all = await container.read(skillsStreamProvider.future);
      expect(all.length, 2);

      final independence =
          container.read(skillsByCategoryProvider(SkillCategories.independence));
      expect(independence.asData?.value.map((s) => s.id), ['bed']);

      final vocational =
          container.read(skillsByCategoryProvider(SkillCategories.vocational));
      expect(vocational.asData?.value, isEmpty);

      expect(container.read(skillByIdProvider('greet')).asData?.value?.title,
          'إلقاء السلام عند دخول الفصل');
      expect(container.read(skillByIdProvider('missing')).asData?.value, isNull);
    });
  });

  group('Skills library & detail UI', () {
    Future<void> pumpToSkillsTab(
      WidgetTester tester,
      FakeSkillsRepository fakeSkills,
    ) async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: const {
          'u1': [ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧')],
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
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
            skillVideoControllerFactoryProvider.overrideWithValue(
              (source) => FakeSkillVideoController(source: source),
            ),
            screenWakeLockProvider.overrideWithValue(FakeScreenWakeLock()),
            cameraServiceProvider.overrideWithValue(FakeCameraService()),
            cameraPermissionServiceProvider.overrideWithValue(
              FakeCameraPermissionService(
                currentStatus: CameraPermissionStatus.granted,
                requestResult: CameraPermissionStatus.granted,
              ),
            ),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('سارة'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('المهارات'));
      await tester.pump();
    }

    testWidgets('shows loading state while skills stream is pending',
        (tester) async {
      final fakeSkills = FakeSkillsRepository(stayLoading: true);
      addTearDown(fakeSkills.dispose);

      await pumpToSkillsTab(tester, fakeSkills);
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('جارٍ تحميل المهارات...'), findsOneWidget);
    });

    testWidgets('shows error state with Arabic retry button and recovers',
        (tester) async {
      final fakeSkills = FakeSkillsRepository(
        initialSkills: _sampleSkills,
        errorOnWatch: Exception('offline'),
      );
      addTearDown(fakeSkills.dispose);

      await pumpToSkillsTab(tester, fakeSkills);
      await tester.pumpAndSettle();

      expect(find.text('تعذّر تحميل المهارات'), findsOneWidget);
      expect(find.widgetWithText(BigButton, 'إعادة المحاولة'), findsOneWidget);

      // Clear error and retry.
      fakeSkills.errorOnWatch = null;
      await tester.tap(find.widgetWithText(BigButton, 'إعادة المحاولة'));
      await tester.pumpAndSettle();

      expect(find.text('ترتيب السرير'), findsOneWidget);
    });

    testWidgets(
        'switches categories, shows empty state, opens detail and plain player',
        (tester) async {
      final fakeSkills = FakeSkillsRepository(initialSkills: _sampleSkills);
      addTearDown(fakeSkills.dispose);

      await pumpToSkillsTab(tester, fakeSkills);
      await tester.pumpAndSettle();

      // Three category cards are rendered.
      expect(find.text('مهارات الاستقلالية'), findsWidgets);
      expect(find.text('المهارات الاجتماعية'), findsOneWidget);
      expect(find.text('التأهيل المهني'), findsOneWidget);

      // Default category (independence) shows its skill with step count & camera mode.
      expect(find.text('ترتيب السرير'), findsOneWidget);
      expect(find.text('خطوتان'), findsOneWidget);
      expect(find.text('بفحص الكاميرا'), findsOneWidget);

      // Switch to social category -> shows social skill.
      await tester.tap(find.text('المهارات الاجتماعية'));
      await tester.pumpAndSettle();
      expect(find.text('إلقاء السلام عند دخول الفصل'), findsOneWidget);
      expect(find.text('3 خطوات'), findsOneWidget);
      expect(find.text('فيديو فقط'), findsOneWidget);

      // Switch to vocational category -> empty state.
      await tester.tap(find.text('التأهيل المهني'));
      await tester.pumpAndSettle();
      expect(find.text('لا توجد مهارات في هذا القسم بعد'), findsOneWidget);

      // Switch back to independence and open skill detail.
      await tester.tap(find.text('مهارات الاستقلالية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ترتيب السرير'));
      await tester.pumpAndSettle();

      // Detail screen shows title, numbered steps, and "ابدأ الآن" button (56px+).
      expect(find.text('ترتيب السرير'), findsOneWidget);
      expect(find.text('الخطوات'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('شدّ الملاءة على السرير'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('ضع الوسادة في مكانها'), findsOneWidget);

      final startButton = find.widgetWithText(BigButton, 'ابدأ الآن');
      await tester.scrollUntilVisible(startButton, 200);
      await tester.pumpAndSettle();
      expect(startButton, findsOneWidget);
      expect(tester.getSize(startButton).height, greaterThanOrEqualTo(56));

      // Tapping "ابدأ الآن" on cameraCheck=true opens guided mode (caregiver mode, no PIN needed).
      await tester.tap(startButton);
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('الخطوة 1 من 2'), findsOneWidget);
      expect(find.byKey(const Key('guided_ready_button')), findsOneWidget);

      // Complete step 1 in guided mode.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();

      // Step 2 starts at watch phase.
      expect(find.text('الخطوة 2 من 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();

      // Done screen -> tap "تم" returns to skill detail.
      await tester.tap(find.byKey(const Key('guided_done_button')));
      await tester.pumpAndSettle();
      expect(find.text('الخطوات'), findsOneWidget);

      // Navigate back and verify cameraCheck=false still uses the plain player.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('المهارات الاجتماعية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إلقاء السلام عند دخول الفصل'));
      await tester.pumpAndSettle();
      final plainStartButton = find.widgetWithText(BigButton, 'ابدأ الآن');
      await tester.scrollUntilVisible(plainStartButton, 200);
      await tester.pumpAndSettle();
      await tester.tap(plainStartButton);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('video_next_step_button')), findsOneWidget);
      expect(find.text('الخطوة 1 من 3'), findsOneWidget);
    });
  });
}
