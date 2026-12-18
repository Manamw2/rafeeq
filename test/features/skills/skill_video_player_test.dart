import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/widgets/big_button.dart';
import 'package:rafeeq/core/widgets/step_progress_bar.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:rafeeq/features/skills/ui/skill_video_controller.dart';

import '../auth/fake_auth_repository.dart';
import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import 'fake_skills_repository.dart';

class FakeSkillVideoController extends SkillVideoController {
  FakeSkillVideoController({
    required this.source,
    this.failInitialize = false,
    this.initializeCompleter,
  });

  final SkillVideoSource source;
  final bool failInitialize;
  final Completer<void>? initializeCompleter;

  bool _isInitialized = false;
  bool _isPlaying = false;
  bool _hasError = false;
  bool _isCompleted = false;
  double _playbackSpeed = 1.0;
  Duration _position = Duration.zero;
  final Duration _duration = const Duration(seconds: 10);

  bool disposed = false;
  int playCalls = 0;
  int pauseCalls = 0;
  int seekToZeroCalls = 0;
  final List<double> speedHistory = <double>[];

  @override
  bool get isInitialized => _isInitialized;

  @override
  bool get isPlaying => _isPlaying;

  @override
  bool get hasError => _hasError;

  @override
  bool get isCompleted => _isCompleted;

  @override
  double get aspectRatio => 16 / 9;

  @override
  double get playbackSpeed => _playbackSpeed;

  @override
  Duration get position => _position;

  @override
  Duration get duration => _duration;

  @override
  Future<void> initialize() async {
    if (initializeCompleter != null) {
      await initializeCompleter!.future;
    }
    if (failInitialize) {
      _hasError = true;
      throw Exception('Video load failed');
    }
    _isInitialized = true;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    playCalls++;
    _isPlaying = true;
    _isCompleted = false;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _isPlaying = false;
    notifyListeners();
  }

  @override
  Future<void> seekTo(Duration position) async {
    _position = position;
    if (position == Duration.zero) {
      seekToZeroCalls++;
      _isCompleted = false;
    }
    notifyListeners();
  }

  @override
  Future<void> setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed;
    speedHistory.add(speed);
    notifyListeners();
  }

  void completeVideo() {
    _position = _duration;
    _isPlaying = false;
    _isCompleted = true;
    notifyListeners();
  }

  @override
  Widget buildView(BuildContext context) {
    return ColoredBox(
      color: const Color(0xFF2B7A78),
      child: Center(
        child: Text(
          'VIDEO:${source.path}',
          style: const TextStyle(color: Colors.white),
        ),
      ),
    );
  }

  @override
  Future<void> disposeController() async {
    if (disposed) return;
    disposed = true;
    super.dispose();
  }
}

class FakeScreenWakeLock implements ScreenWakeLock {
  bool isEnabled = false;
  int enableCalls = 0;
  int disableCalls = 0;

  @override
  Future<void> enable() async {
    isEnabled = true;
    enableCalls++;
  }

  @override
  Future<void> disable() async {
    isEnabled = false;
    disableCalls++;
  }
}

const Skill _twoStepSkill = Skill(
  id: 'bed',
  category: SkillCategories.independence,
  title: 'ترتيب السرير',
  thumbnail: '',
  cameraCheck: false,
  steps: <SkillStep>[
    SkillStep(
      text: 'شدّ الملاءة على السرير',
      videoUrl: 'asset:assets/videos/bed1.mp4',
      checkPrompt: '',
    ),
    SkillStep(
      text: 'ضع الوسادة في مكانها',
      videoUrl: 'https://example.com/bed2.mp4',
      checkPrompt: '',
    ),
  ],
);

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('resolveSkillVideoSource', () {
    test('uses asset source when videoUrl starts with asset:', () {
      final source = resolveSkillVideoSource('asset:assets/videos/step1.mp4');
      expect(source, isNotNull);
      expect(source!.type, SkillVideoSourceType.asset);
      expect(source.path, 'assets/videos/step1.mp4');
    });

    test('uses network source for valid URLs and null for empty/invalid', () {
      final source =
          resolveSkillVideoSource('https://example.com/videos/step2.mp4');
      expect(source, isNotNull);
      expect(source!.type, SkillVideoSourceType.network);
      expect(
        source.uri,
        Uri.parse('https://example.com/videos/step2.mp4'),
      );

      expect(resolveSkillVideoSource(''), isNull);
      expect(resolveSkillVideoSource('asset:   '), isNull);
      expect(resolveSkillVideoSource('not-a-valid-url'), isNull);
    });
  });

  group('SkillVideoPlayerPage', () {
    Future<void> openPlayerForSkill(
      WidgetTester tester, {
      required Skill skill,
      required SkillVideoControllerFactory controllerFactory,
      required FakeScreenWakeLock wakeLock,
      required Size viewportSize,
    }) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = viewportSize;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: const {
          'u1': [ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧')],
        },
      );
      final fakePin = FakeParentPinRepository();
      final fakeSkills = FakeSkillsRepository(initialSkills: <Skill>[skill]);
      addTearDown(() {
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakePin.dispose();
        fakeSkills.dispose();
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            parentPinRepositoryProvider.overrideWithValue(fakePin),
            skillsRepositoryProvider.overrideWithValue(fakeSkills),
            skillVideoControllerFactoryProvider
                .overrideWithValue(controllerFactory),
            screenWakeLockProvider.overrideWithValue(wakeLock),
          ],
          child: const RafeeqApp(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('سارة'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('المهارات'));
      await tester.pumpAndSettle();

      final skillFinder = find.text(skill.title);
      await tester.scrollUntilVisible(skillFinder, 200);
      await tester.pumpAndSettle();
      await tester.tap(skillFinder);
      await tester.pumpAndSettle();

      final startButton = find.widgetWithText(BigButton, 'ابدأ الآن');
      await tester.scrollUntilVisible(startButton, 200);
      await tester.pumpAndSettle();
      await tester.tap(startButton);
      await tester.pump();
    }

    testWidgets(
        'plays steps sequentially in portrait with 56px+ controls, wakelock, disposal, and done return',
        (tester) async {
      final created = <FakeSkillVideoController>[];
      final wakeLock = FakeScreenWakeLock();

      await openPlayerForSkill(
        tester,
        skill: _twoStepSkill,
        controllerFactory: (source) {
          final c = FakeSkillVideoController(source: source);
          created.add(c);
          return c;
        },
        wakeLock: wakeLock,
        viewportSize: const Size(412, 915),
      );
      await tester.pumpAndSettle();

      // Full-screen: bottom navigation bar is hidden.
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.text('الخطوة 1 من 2'), findsOneWidget);
      expect(find.byType(StepProgressBar), findsOneWidget);
      expect(find.text('شدّ الملاءة على السرير'), findsOneWidget);

      // Step 1 uses asset source and keeps screen awake while playing.
      expect(created.length, 1);
      final step1Controller = created[0];
      expect(step1Controller.source.type, SkillVideoSourceType.asset);
      expect(step1Controller.source.path, 'assets/videos/bed1.mp4');
      expect(step1Controller.isPlaying, isTrue);
      expect(wakeLock.isEnabled, isTrue);

      // All custom controls meet 56px+ minimum touch target.
      final playPauseBtn = find.byKey(const Key('video_play_pause_button'));
      final replayBtn = find.byKey(const Key('video_replay_button'));
      final slowBtn = find.byKey(const Key('video_slow_motion_button'));
      expect(tester.getSize(playPauseBtn).height, greaterThanOrEqualTo(56));
      expect(tester.getSize(replayBtn).height, greaterThanOrEqualTo(56));
      expect(tester.getSize(slowBtn).height, greaterThanOrEqualTo(56));

      // Pause disables wakelock; play re-enables wakelock.
      await tester.tap(playPauseBtn);
      await tester.pumpAndSettle();
      expect(step1Controller.isPlaying, isFalse);
      expect(wakeLock.isEnabled, isFalse);

      await tester.tap(playPauseBtn);
      await tester.pumpAndSettle();
      expect(step1Controller.isPlaying, isTrue);
      expect(wakeLock.isEnabled, isTrue);

      // Replay seeks to zero and plays.
      await tester.tap(replayBtn);
      await tester.pumpAndSettle();
      expect(step1Controller.seekToZeroCalls, 1);
      expect(step1Controller.isPlaying, isTrue);

      // Slow-motion toggles 0.5x -> 1.0x -> 0.5x.
      await tester.tap(slowBtn);
      await tester.pumpAndSettle();
      expect(step1Controller.playbackSpeed, 0.5);

      await tester.tap(slowBtn);
      await tester.pumpAndSettle();
      expect(step1Controller.playbackSpeed, 1.0);

      await tester.tap(slowBtn);
      await tester.pumpAndSettle();
      expect(step1Controller.playbackSpeed, 0.5);

      // Finishing step 1 disposes step 1 controller and loads step 2 (network) at 0.5x.
      step1Controller.completeVideo();
      await tester.pumpAndSettle();

      expect(step1Controller.disposed, isTrue);
      expect(created.length, 2);
      final step2Controller = created[1];
      expect(step2Controller.source.type, SkillVideoSourceType.network);
      expect(step2Controller.source.path, 'https://example.com/bed2.mp4');
      expect(step2Controller.playbackSpeed, 0.5);
      expect(find.text('الخطوة 2 من 2'), findsOneWidget);
      expect(find.text('ضع الوسادة في مكانها'), findsOneWidget);

      // Finishing final step disables wakelock and shows big "تم" button.
      step2Controller.completeVideo();
      await tester.pumpAndSettle();
      expect(wakeLock.isEnabled, isFalse);

      final doneButton = find.widgetWithText(BigButton, 'تم');
      expect(doneButton, findsOneWidget);
      expect(tester.getSize(doneButton).height, greaterThanOrEqualTo(56));

      // Tapping "تم" disposes controller and returns to SkillDetailPage.
      await tester.tap(doneButton);
      await tester.pumpAndSettle();
      expect(step2Controller.disposed, isTrue);
      expect(wakeLock.isEnabled, isFalse);
      expect(find.text('الخطوات'), findsOneWidget);
    });

    testWidgets('shows loading indicator, then calm retryable failure state',
        (tester) async {
      final firstCompleter = Completer<void>();
      final created = <FakeSkillVideoController>[];
      final wakeLock = FakeScreenWakeLock();
      var attempt = 0;

      await openPlayerForSkill(
        tester,
        skill: _twoStepSkill,
        controllerFactory: (source) {
          attempt++;
          final c = FakeSkillVideoController(
            source: source,
            failInitialize: attempt == 1,
            initializeCompleter: attempt == 1 ? firstCompleter : null,
          );
          created.add(c);
          return c;
        },
        wakeLock: wakeLock,
        viewportSize: const Size(412, 915),
      );
      await tester.pump();
      await tester.pump();

      // Loading indicator while first video initializes.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('جارٍ تحميل الفيديو...'), findsOneWidget);

      // Fail first attempt -> calm Arabic message & retry button.
      firstCompleter.complete();
      await tester.pumpAndSettle();

      expect(created.first.disposed, isTrue);
      expect(wakeLock.isEnabled, isFalse);
      expect(find.text('تعذّر تشغيل الفيديو الآن'), findsOneWidget);
      final retryBtn = find.widgetWithText(BigButton, 'إعادة المحاولة');
      expect(retryBtn, findsOneWidget);
      expect(tester.getSize(retryBtn).height, greaterThanOrEqualTo(56));

      // Tap retry -> loads and starts playing cleanly.
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();
      expect(created.length, 2);
      expect(created[1].isPlaying, isTrue);
      expect(wakeLock.isEnabled, isTrue);
    });

    testWidgets('renders cleanly in landscape without overflow',
        (tester) async {
      final created = <FakeSkillVideoController>[];
      final wakeLock = FakeScreenWakeLock();

      await openPlayerForSkill(
        tester,
        skill: _twoStepSkill,
        controllerFactory: (source) {
          final c = FakeSkillVideoController(source: source);
          created.add(c);
          return c;
        },
        wakeLock: wakeLock,
        viewportSize: const Size(844, 390),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('الخطوة 1 من 2'), findsOneWidget);
      expect(find.byKey(const Key('video_play_pause_button')), findsOneWidget);
      expect(find.byKey(const Key('video_replay_button')), findsOneWidget);
      expect(find.byKey(const Key('video_slow_motion_button')), findsOneWidget);
    });
  });
}
