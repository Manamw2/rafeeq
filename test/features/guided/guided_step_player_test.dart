import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/child_home/state/child_schedule_providers.dart';
import 'package:rafeeq/features/child_home/ui/child_activity_player_page.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/guided/data/ai_check_config.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';
import 'package:rafeeq/features/guided/data/step_checker.dart';
import 'package:rafeeq/features/guided/state/ai_check_settings_provider.dart';
import 'package:rafeeq/features/guided/state/camera_providers.dart';
import 'package:rafeeq/features/guided/state/guided_providers.dart';
import 'package:rafeeq/features/guided/state/guided_session_notifier.dart';
import 'package:rafeeq/features/guided/ui/guided_step_player_page.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/schedule/data/schedule_item.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:rafeeq/features/skills/ui/skill_video_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/fake_auth_repository.dart';
import '../child_home/fake_completions_repository.dart';
import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import '../schedule/fake_schedule_repository.dart';
import '../skills/fake_skills_repository.dart';
import '../skills/skill_video_player_test.dart';

const Skill _guidedSkill = Skill(
  id: 'bed',
  category: SkillCategories.independence,
  title: 'ترتيب السرير',
  thumbnail: '',
  cameraCheck: true,
  steps: <SkillStep>[
    SkillStep(
      text: 'شدّ الملاءة على السرير',
      videoUrl: 'asset:assets/videos/bed_1.mp4',
      checkPrompt: 'هل الملاءة مشدودة جيدًا؟',
    ),
    SkillStep(
      text: 'ضع الوسادة في مكانها',
      videoUrl: 'asset:assets/videos/bed_2.mp4',
      checkPrompt: 'هل الوسادة في مكانها؟',
    ),
  ],
);

class _FakeAiStepChecker implements StepChecker {
  _FakeAiStepChecker({List<StepCheckResult>? results})
    : _results = results ?? <StepCheckResult>[];

  final List<StepCheckResult> _results;
  final List<StepCheckRequest> requests = <StepCheckRequest>[];
  Completer<StepCheckResult>? pendingCompleter;

  @override
  Future<StepCheckResult> check(StepCheckRequest request) {
    requests.add(request);
    if (_results.isNotEmpty) {
      return Future<StepCheckResult>.value(_results.removeAt(0));
    }
    final completer = Completer<StepCheckResult>();
    pendingCompleter = completer;
    return completer.future;
  }
}

Future<void> _enterPinDigits(
  WidgetTester tester,
  String digits, {
  bool expectDismissed = true,
}) async {
  for (final digit in digits.split('')) {
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('caregiver_pin_dialog')),
        matching: find.text(digit),
      ),
    );
    await tester.pump();
  }
  if (expectDismissed) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

Future<void> _openCaregiverMenuAndPick(
  WidgetTester tester,
  Key optionKey,
) async {
  await tester.tap(find.byKey(const Key('guided_caregiver_menu_button')));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  expect(find.byKey(const Key('guided_caregiver_menu_sheet')), findsOneWidget);
  await tester.tap(find.byKey(optionKey));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  Future<({
    ProviderContainer container,
    FakeCameraService camera,
    FakeCameraPermissionService permission,
    List<FakeSkillVideoController> createdVideos,
    FakeScreenWakeLock wakeLock,
  })> pumpGuidedPlayer(
    WidgetTester tester, {
    required bool inChildMode,
    CameraPermissionStatus initialPermission = CameraPermissionStatus.granted,
    CameraPermissionStatus? requestPermissionResult,
    bool hasFrontCamera = true,
    bool failFirstVideoLoad = false,
    StepChecker? checkerOverride,
    AiEnvConfig envConfigOverride = const AiEnvConfig(apiKey: '', model: ''),
    VoidCallback? onCompleted,
    VoidCallback? onExit,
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
    final fakeSkills = FakeSkillsRepository(
      initialSkills: const <Skill>[_guidedSkill],
    );
    final fakeCamera = FakeCameraService(
      frontCamera: hasFrontCamera ? FakeCameraService.defaultFrontCamera : null,
    );
    final fakePermission = FakeCameraPermissionService(
      currentStatus: initialPermission,
      requestResult: requestPermissionResult ?? initialPermission,
    );
    final createdVideos = <FakeSkillVideoController>[];
    final wakeLock = FakeScreenWakeLock();
    var videoAttempt = 0;

    addTearDown(() {
      fakeAuth.dispose();
      fakeChildren.dispose();
      fakePin.dispose();
      fakeSkills.dispose();
    });

    final container = ProviderContainer(
      overrides: [
        authRepositoryProvider.overrideWithValue(fakeAuth),
        childrenRepositoryProvider.overrideWithValue(fakeChildren),
        parentPinRepositoryProvider.overrideWithValue(fakePin),
        pinHasherProvider.overrideWithValue(hasher),
        skillsRepositoryProvider.overrideWithValue(fakeSkills),
        cameraServiceProvider.overrideWithValue(fakeCamera),
        cameraPermissionServiceProvider.overrideWithValue(fakePermission),
        screenWakeLockProvider.overrideWithValue(wakeLock),
        aiEnvConfigProvider.overrideWithValue(envConfigOverride),
        connectivityHintServiceProvider.overrideWithValue(
          FakeConnectivityHintService(online: true),
        ),
        if (checkerOverride != null)
          stepCheckerProvider.overrideWithValue(checkerOverride),
        skillVideoControllerFactoryProvider.overrideWithValue((source) {
          videoAttempt++;
          final ctrl = FakeSkillVideoController(
            source: source,
            failInitialize: failFirstVideoLoad && videoAttempt == 1,
          );
          createdVideos.add(ctrl);
          return ctrl;
        }),
      ],
    );
    addTearDown(container.dispose);

    container.read(selectedChildIdProvider.notifier).select('c1');
    if (inChildMode) {
      final entered =
          await container.read(childModeProvider.notifier).enterChildMode();
      expect(entered, isTrue);
    }

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: GuidedStepPlayerPage(
              skillId: _guidedSkill.id,
              onCompleted: onCompleted,
              onExit: onExit,
              cameraPreviewOverride: const ColoredBox(color: Color(0xFF2B7A78)),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    return (
      container: container,
      camera: fakeCamera,
      permission: fakePermission,
      createdVideos: createdVideos,
      wakeLock: wakeLock,
    );
  }

  testWidgets(
    'caregiver mode walks all phases without PIN, releases camera & video on phase changes, and calls onCompleted only after done',
    (tester) async {
      var completedCalls = 0;
      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        onCompleted: () => completedCalls++,
      );

      // Step 1 watch: video is playing, camera is NOT open.
      expect(find.text('ترتيب السرير'), findsOneWidget);
      expect(find.text('الخطوة 1 من 2'), findsOneWidget);
      expect(find.text('شدّ الملاءة على السرير'), findsOneWidget);
      expect(env.camera.isOpen, isFalse);
      expect(env.createdVideos.length, 1);
      expect(env.createdVideos.first.disposed, isFalse);

      // Slow motion toggle updates playback speed.
      await tester.tap(find.byKey(const Key('guided_slow_motion_button')));
      await tester.pumpAndSettle();
      expect(env.createdVideos.first.playbackSpeed, 0.5);

      // Move to doing -> video disposed, camera opens.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      expect(env.createdVideos.first.disposed, isTrue);
      expect(env.camera.isOpen, isTrue);
      expect(find.text('الكاميرا تعمل'), findsOneWidget);
      expect(find.text('أنهيت الخطوة'), findsOneWidget);

      // Tap "أنهيت الخطوة" -> checking phase, camera released, caregiver panel shown.
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      expect(env.camera.isOpen, isFalse);
      expect(find.text('لحظة، نتأكد…'), findsOneWidget);
      expect(
        find.byKey(const Key('guided_manual_confirmation_panel')),
        findsOneWidget,
      );

      // Caregiver mode: tapping "صحيحة" needs NO PIN -> correct phase.
      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsNothing);
      expect(find.text('أحسنت!'), findsOneWidget);
      expect(completedCalls, 0);

      // Advance to Step 2 -> starts at watch phase with camera still closed.
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();
      expect(find.text('الخطوة 2 من 2'), findsOneWidget);
      expect(find.text('ضع الوسادة في مكانها'), findsOneWidget);
      expect(env.camera.isOpen, isFalse);
      expect(env.createdVideos.length, 2);
      expect(completedCalls, 0);

      // Finish Step 2 -> correct -> done -> "تم" calls onCompleted.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      expect(env.camera.isOpen, isTrue);

      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      expect(env.camera.isOpen, isFalse);

      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pumpAndSettle();
      expect(completedCalls, 0);

      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();
      expect(find.text('أنهيت كل الخطوات!'), findsOneWidget);
      expect(completedCalls, 0);

      await tester.tap(find.byKey(const Key('guided_done_button')));
      await tester.pumpAndSettle();
      expect(completedCalls, 1);
      expect(env.camera.isOpen, isFalse);
    },
  );

  testWidgets(
    'child mode requires parent PIN for both correct and retry without leaving child mode, and supports unlimited retries',
    (tester) async {
      final env = await pumpGuidedPlayer(tester, inChildMode: true);
      expect(env.container.read(childModeProvider), isTrue);

      // Step 1 -> doing -> checking.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();

      // Tapping "نحاول مرة أخرى" requires PIN.
      await tester.tap(find.byKey(const Key('guided_manual_retry_button')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsOneWidget);

      // Wrong PIN keeps dialog open with calm feedback.
      await _enterPinDigits(tester, '9999', expectDismissed: false);
      expect(find.text('الرمز غير مطابق، حاول مرة أخرى.'), findsOneWidget);
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsOneWidget);

      // Cancel returns to checking without leaving child mode.
      await tester.ensureVisible(
        find.byKey(const Key('caregiver_pin_cancel_button')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('caregiver_pin_cancel_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsNothing);
      expect(find.text('لحظة، نتأكد…'), findsOneWidget);
      expect(env.container.read(childModeProvider), isTrue);

      // Confirm retry with valid PIN -> retry phase with hint, still in child mode.
      await tester.tap(find.byKey(const Key('guided_manual_retry_button')));
      await tester.pump(const Duration(milliseconds: 300));
      await _enterPinDigits(tester, '1234');
      expect(find.text('لنحاول مرة أخرى'), findsOneWidget);
      expect(find.byKey(const Key('guided_retry_hint_card')), findsOneWidget);
      expect(find.textContaining('هل الملاءة مشدودة جيدًا؟'), findsOneWidget);
      expect(env.container.read(childModeProvider), isTrue);

      // Retry via "شاهد الخطوة" -> back to watch.
      await tester.tap(find.byKey(const Key('guided_watch_again_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('guided_ready_button')), findsOneWidget);
      expect(env.camera.isOpen, isFalse);

      // Try again -> retry -> "جرّب مباشرة" -> directly back to doing.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('guided_manual_retry_button')));
      await tester.pump(const Duration(milliseconds: 300));
      await _enterPinDigits(tester, '1234');
      expect(find.text('لنحاول مرة أخرى'), findsOneWidget);

      await tester.tap(find.byKey(const Key('guided_try_directly_button')));
      await tester.pumpAndSettle();
      expect(env.camera.isOpen, isTrue);
      expect(find.byKey(const Key('guided_finish_step_button')), findsOneWidget);

      // Tapping "صحيحة" requires PIN and keeps child mode active.
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsOneWidget);
      await _enterPinDigits(tester, '1234');

      expect(find.text('أحسنت!'), findsOneWidget);
      expect(env.container.read(childModeProvider), isTrue);
    },
  );

  testWidgets(
    'camera denied goes through 8a permission page once then falls back to PIN-protected manual confirmation without blocking progress',
    (tester) async {
      var completedCalls = 0;
      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: true,
        initialPermission: CameraPermissionStatus.notDetermined,
        requestPermissionResult: CameraPermissionStatus.denied,
        onCompleted: () => completedCalls++,
      );

      // Step 1: entering doing shows the 8a permission page once.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      expect(
        find.text('الكاميرا تشتغل فقط وقت دورك في الخطوة، ولا نحفظ أي صور'),
        findsOneWidget,
      );

      // Denying permission shows settings button + caregiver manual fallback.
      await tester.tap(find.byKey(const Key('allow_camera_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('open_camera_settings_button')), findsOneWidget);
      expect(
        find.byKey(const Key('guided_camera_manual_fallback_button')),
        findsOneWidget,
      );

      // Proceed with manual fallback -> calm banner + PIN-protected confirmation.
      await tester.tap(
        find.byKey(const Key('guided_camera_manual_fallback_button')),
      );
      await tester.pump();
      expect(find.byKey(const Key('guided_camera_fallback_banner')), findsOneWidget);
      expect(
        find.byKey(const Key('guided_manual_confirmation_panel')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pump(const Duration(milliseconds: 300));
      await _enterPinDigits(tester, '1234');
      expect(find.text('أحسنت!'), findsOneWidget);

      // Step 2: permission page is NOT shown a second time; goes straight to manual fallback.
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pump();
      expect(find.byKey(const Key('open_camera_settings_button')), findsNothing);
      expect(find.byKey(const Key('guided_camera_fallback_banner')), findsOneWidget);
      expect(
        find.byKey(const Key('guided_manual_confirmation_panel')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pump(const Duration(milliseconds: 300));
      await _enterPinDigits(tester, '1234');
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_done_button')));
      await tester.pumpAndSettle();

      expect(completedCalls, 1);
      expect(env.permission.requestPermissionCalls, 1);
    },
  );

  testWidgets(
    'video error reuses calm 5c retry UI and close button releases controllers without calling onCompleted',
    (tester) async {
      var exitCalls = 0;
      var completedCalls = 0;
      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: true,
        failFirstVideoLoad: true,
        onExit: () => exitCalls++,
        onCompleted: () => completedCalls++,
      );

      // Calm 5c video retry state.
      expect(find.byKey(const Key('guided_video_error_card')), findsOneWidget);
      expect(find.text('تعذّر تشغيل الفيديو الآن'), findsOneWidget);

      await tester.tap(find.byKey(const Key('guided_video_retry_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('guided_video_error_card')), findsNothing);

      // Enter doing so camera is open, then tap close button.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      expect(env.camera.isOpen, isTrue);

      await tester.tap(find.byKey(const Key('guided_close_button')));
      await tester.pumpAndSettle();

      expect(exitCalls, 1);
      expect(completedCalls, 0);
      expect(env.camera.isOpen, isFalse);
      expect(env.createdVideos.every((v) => v.disposed), isTrue);
      expect(env.container.read(childModeProvider), isTrue);
    },
  );

  testWidgets(
    'AI flow captures frame before releasing camera and handles wrong, unavailable fallback, and correct transitions',
    (tester) async {
      final aiChecker = _FakeAiStepChecker(
        results: <StepCheckResult>[
          const StepCheckResult(
            correct: false,
            hint: 'لا تقلق، افرد الملاءة بهدوء',
            source: StepCheckSource.ai,
            confidence: 0.85,
          ),
          const StepCheckResult.unavailable(),
          const StepCheckResult(
            correct: true,
            hint: '',
            source: StepCheckSource.ai,
            confidence: 0.94,
          ),
        ],
      );

      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        checkerOverride: aiChecker,
      );

      // Attempt 1: wrong -> retry phase with AI hint.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      expect(env.camera.isOpen, isTrue);

      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pumpAndSettle();

      expect(env.camera.captureCalls, 1);
      expect(env.camera.isOpen, isFalse);
      expect(aiChecker.requests.first.cameraFrames, hasLength(1));
      expect(find.text('لنحاول مرة أخرى'), findsOneWidget);
      expect(find.textContaining('لا تقلق، افرد الملاءة بهدوء'), findsOneWidget);

      // Attempt 2: unavailable -> manual caregiver panel with calm fallback message.
      await tester.tap(find.byKey(const Key('guided_try_directly_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      await tester.pump();

      expect(env.camera.captureCalls, 2);
      expect(env.camera.isOpen, isFalse);
      expect(find.byKey(const Key('guided_ai_fallback_banner')), findsOneWidget);
      expect(find.text('نحتاج مساعدة من المشرف'), findsOneWidget);
      expect(
        find.byKey(const Key('guided_manual_confirmation_panel')),
        findsOneWidget,
      );

      // Caregiver confirms step 1 manually -> correct -> step 2.
      await tester.tap(find.byKey(const Key('guided_manual_correct_button')));
      await tester.pumpAndSettle();
      expect(find.text('أحسنت!'), findsOneWidget);
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();

      // Attempt 3 (Step 2): AI correct -> warm success screen with no hint.
      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pumpAndSettle();

      expect(env.camera.captureCalls, 3);
      expect(env.camera.isOpen, isFalse);
      expect(find.text('أحسنت!'), findsOneWidget);
    },
  );

  testWidgets(
    'supervisor skip from watch never opens camera, needs no PIN in caregiver mode (confirmation dialog only), and hides word skip from child',
    (tester) async {
      final aiChecker = _FakeAiStepChecker();
      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        checkerOverride: aiChecker,
      );

      // Starts in watch; camera has never been opened.
      expect(env.camera.openCalls, 0);
      expect(env.camera.captureCalls, 0);

      // Open caregiver menu and tap "تخطي الفحص".
      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_skip_option'),
      );

      // Caregiver mode: confirmation dialog shown, NO PIN dialog.
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsNothing);
      expect(
        find.byKey(const Key('caregiver_skip_confirm_dialog')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const Key('caregiver_skip_confirm_button')));
      await tester.pumpAndSettle();

      // Normal warm success screen, never shows the word skip, camera never opened.
      expect(find.text('أحسنت!'), findsOneWidget);
      expect(find.textContaining('تخطي'), findsNothing);
      expect(env.camera.openCalls, 0);
      expect(env.camera.captureCalls, 0);
      expect(aiChecker.requests, isEmpty);

      final session = env.container.read(
        guidedStepSessionProvider(_guidedSkill),
      );
      expect(session.stepSources[0], StepCheckSource.skipped);
    },
  );

  testWidgets(
    'supervisor skip from doing releases camera without capturing or sending a frame',
    (tester) async {
      final aiChecker = _FakeAiStepChecker();
      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        checkerOverride: aiChecker,
      );

      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      expect(env.camera.isOpen, isTrue);

      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_skip_option'),
      );
      await tester.tap(find.byKey(const Key('caregiver_skip_confirm_button')));
      await tester.pumpAndSettle();

      expect(env.camera.isOpen, isFalse);
      expect(env.camera.captureCalls, 0);
      expect(aiChecker.requests, isEmpty);
      expect(find.text('أحسنت!'), findsOneWidget);
    },
  );

  testWidgets(
    'supervisor skip with a pending AI request cancels it and ignores late AI answer',
    (tester) async {
      final aiChecker = _FakeAiStepChecker();
      await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        checkerOverride: aiChecker,
      );

      await tester.tap(find.byKey(const Key('guided_ready_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('guided_finish_step_button')));
      await tester.pump();
      await tester.pump();

      expect(find.text('لحظة، نتأكد…'), findsOneWidget);
      expect(aiChecker.requests, hasLength(1));
      final cancelToken = aiChecker.requests.single.cancellationToken!;
      expect(cancelToken.isCancelled, isFalse);

      // Skip while AI request is in flight.
      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_skip_option'),
      );
      await tester.tap(find.byKey(const Key('caregiver_skip_confirm_button')));
      await tester.pumpAndSettle();

      expect(cancelToken.isCancelled, isTrue);
      expect(find.text('أحسنت!'), findsOneWidget);

      // Late AI answer arrives with wrong=false -> must be ignored.
      aiChecker.pendingCompleter!.complete(
        const StepCheckResult(
          correct: false,
          hint: 'لا يجب أن يظهر',
          source: StepCheckSource.ai,
          confidence: 0.9,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('أحسنت!'), findsOneWidget);
      expect(find.text('لنحاول مرة أخرى'), findsNothing);
    },
  );

  testWidgets(
    'child mode requires parent PIN for all caregiver menu options without leaving child mode, and skip works with AI off and camera permission denied',
    (tester) async {
      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: true,
        initialPermission: CameraPermissionStatus.denied,
      );

      // Option 1: "نحاول مرة أخرى" requires PIN in child mode.
      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_retry_option'),
      );
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsOneWidget);
      await _enterPinDigits(tester, '1234');
      expect(find.text('لنحاول مرة أخرى'), findsOneWidget);
      expect(env.container.read(childModeProvider), isTrue);

      // Option 2: "تأكيد الخطوة" requires PIN in child mode.
      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_confirm_option'),
      );
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsOneWidget);
      await _enterPinDigits(tester, '1234');
      expect(find.text('أحسنت!'), findsOneWidget);
      expect(env.container.read(childModeProvider), isTrue);

      // Move to step 2 -> Option 3: "تخطي الفحص" works with AI off & camera denied after PIN.
      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();
      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_skip_option'),
      );
      expect(find.byKey(const Key('caregiver_pin_dialog')), findsOneWidget);
      await _enterPinDigits(tester, '1234');

      expect(find.text('أحسنت!'), findsOneWidget);
      expect(env.container.read(childModeProvider), isTrue);
      expect(env.camera.openCalls, 0);
    },
  );

  testWidgets(
    'skipping the last step counts as done and calls markDone through ChildActivityPlayerPage',
    (tester) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(412, 915);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const oneStepSkill = Skill(
        id: 'bed_one',
        category: SkillCategories.independence,
        title: 'ترتيب السرير',
        thumbnail: '',
        cameraCheck: true,
        steps: <SkillStep>[
          SkillStep(
            text: 'شدّ الملاءة على السرير',
            videoUrl: 'asset:assets/videos/bed_1.mp4',
            checkPrompt: 'هل الملاءة مشدودة؟',
          ),
        ],
      );
      const item = ScheduleItem(
        id: 'item_bed',
        title: 'وقت النوم',
        icon: '🛏️',
        time: '20:00',
        days: <int>[],
        skillIds: <String>['bed_one'],
      );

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
      final fakeSkills = FakeSkillsRepository(
        initialSkills: const <Skill>[oneStepSkill],
      );
      final fakeSchedule = FakeScheduleRepository(
        initialByChildId: const <String, List<ScheduleItem>>{
          'c1': <ScheduleItem>[item],
        },
      );
      final fakeCompletions = FakeCompletionsRepository();
      final fakeCamera = FakeCameraService();
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.denied,
      );
      final wakeLock = FakeScreenWakeLock();

      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
        fakeSkills.dispose();
        fakeSchedule.dispose();
        fakeCompletions.dispose();
      });

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          parentPinRepositoryProvider.overrideWithValue(fakePin),
          pinHasherProvider.overrideWithValue(hasher),
          skillsRepositoryProvider.overrideWithValue(fakeSkills),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          completionsRepositoryProvider.overrideWithValue(fakeCompletions),
          cameraServiceProvider.overrideWithValue(fakeCamera),
          cameraPermissionServiceProvider.overrideWithValue(fakePermission),
          screenWakeLockProvider.overrideWithValue(wakeLock),
          aiEnvConfigProvider.overrideWithValue(
            const AiEnvConfig(apiKey: '', model: ''),
          ),
          skillVideoControllerFactoryProvider.overrideWithValue(
            (source) => FakeSkillVideoController(source: source),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(selectedChildIdProvider.notifier).select('c1');
      await container.read(childModeProvider.notifier).enterChildMode();

      final router = GoRouter(
        initialLocation: '/child/home/activity/item_bed',
        routes: [
          GoRoute(
            path: '/child/home',
            builder: (context, state) => const Scaffold(
              body: Center(child: Text('child_home_placeholder')),
            ),
          ),
          GoRoute(
            path: '/child/home/activity/:itemId',
            builder: (context, state) => Directionality(
              textDirection: TextDirection.rtl,
              child: ChildActivityPlayerPage(
                itemId: state.pathParameters['itemId'] ?? '',
              ),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.light,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Skip the only (last) step via caregiver menu + PIN.
      await _openCaregiverMenuAndPick(
        tester,
        const Key('caregiver_menu_skip_option'),
      );
      await _enterPinDigits(tester, '1234');
      expect(find.text('أحسنت!'), findsOneWidget);

      await tester.tap(find.byKey(const Key('guided_next_step_button')));
      await tester.pumpAndSettle();
      expect(find.text('أنهيت كل الخطوات!'), findsOneWidget);

      await tester.tap(find.byKey(const Key('guided_done_button')));
      await tester.pumpAndSettle();

      expect(fakeCompletions.markDoneCalls, 1);
      expect(
        fakeCompletions.todayCompletionsFor('c1').map((c) => c.itemId),
        contains('item_bed'),
      );
    },
  );

  testWidgets(
    'never shows AI consent dialog in child mode',
    (tester) async {
      const configuredEnv = AiEnvConfig(
        apiKey: 'configured-key',
        model: 'gemini-3.5-flash-lite',
      );

      await pumpGuidedPlayer(
        tester,
        inChildMode: true,
        envConfigOverride: configuredEnv,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsNothing);
    },
  );

  testWidgets(
    'shows one-time consent dialog on first caregiver guided skill launch and not again after accepting',
    (tester) async {
      const configuredEnv = AiEnvConfig(
        apiKey: 'configured-key',
        model: 'gemini-3.5-flash-lite',
      );

      final env = await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        envConfigOverride: configuredEnv,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsOneWidget);
      expect(find.textContaining(kAiCameraCheckPrivacyNote), findsOneWidget);

      await tester.tap(find.byKey(const Key('ai_consent_accept_button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsNothing);
      expect(
        env.container.read(aiCheckSettingsProvider).isEffectivelyEnabled,
        isTrue,
      );

      // Launching a second guided session does NOT re-show the consent dialog.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await pumpGuidedPlayer(
        tester,
        inChildMode: false,
        envConfigOverride: configuredEnv,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsNothing);
    },
  );
}
