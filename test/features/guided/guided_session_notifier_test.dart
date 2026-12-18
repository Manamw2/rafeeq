import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rafeeq/features/guided/data/step_checker.dart';
import 'package:rafeeq/features/guided/state/guided_providers.dart';
import 'package:rafeeq/features/guided/state/guided_session_notifier.dart';
import 'package:rafeeq/features/skills/data/skill.dart';

class _QueuedStepChecker implements StepChecker {
  _QueuedStepChecker(this._results);

  final List<StepCheckResult> _results;
  final List<StepCheckRequest> requests = <StepCheckRequest>[];

  @override
  Future<StepCheckResult> check(StepCheckRequest request) async {
    requests.add(request);
    return _results.removeAt(0);
  }
}

const Skill _twoStepSkill = Skill(
  id: 'bed',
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
    SkillStep(
      text: 'ضع الوسادة في مكانها',
      videoUrl: 'asset:assets/videos/bed_2.mp4',
      checkPrompt: 'هل الوسادة في مكانها؟',
    ),
  ],
);

void main() {
  test('transitions through all phases and always starts each new step at watch', () async {
    final checker = _QueuedStepChecker(<StepCheckResult>[
      const StepCheckResult(correct: true, hint: '', source: StepCheckSource.ai),
      const StepCheckResult(correct: true, hint: '', source: StepCheckSource.ai),
    ]);

    final container = ProviderContainer(
      overrides: [stepCheckerProvider.overrideWithValue(checker)],
    );
    addTearDown(container.dispose);

    final sub = container.listen(
      guidedStepSessionProvider(_twoStepSkill),
      (_, _) {},
    );
    addTearDown(sub.close);

    final notifier =
        container.read(guidedStepSessionProvider(_twoStepSkill).notifier);

    // Starts at step 0, watch phase.
    var state = container.read(guidedStepSessionProvider(_twoStepSkill));
    expect(state.currentStepIndex, 0);
    expect(state.phase, GuidedStepPhase.watch);
    expect(state.isSlowMotion, isFalse);
    expect(state.progressCompletedSteps, 0);

    // Slow motion flag toggles cleanly.
    notifier.toggleSlowMotion();
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).isSlowMotion,
      isTrue,
    );

    // watch -> doing -> checking -> correct
    notifier.startDoing();
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).phase,
      GuidedStepPhase.doing,
    );

    await notifier.finishDoing();
    state = container.read(guidedStepSessionProvider(_twoStepSkill));
    expect(state.phase, GuidedStepPhase.correct);
    expect(state.progressCompletedSteps, 1);
    expect(checker.requests.single.skillId, 'bed');
    expect(checker.requests.single.stepIndex, 0);
    expect(checker.requests.single.cameraFrame, isNull);

    // Next step ALWAYS starts at watch.
    notifier.nextStep();
    state = container.read(guidedStepSessionProvider(_twoStepSkill));
    expect(state.currentStepIndex, 1);
    expect(state.phase, GuidedStepPhase.watch);
    expect(state.isSlowMotion, isTrue);

    // Final step -> doing -> checking -> correct -> done.
    notifier.startDoing();
    await notifier.finishDoing();
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).phase,
      GuidedStepPhase.correct,
    );

    notifier.nextStep();
    state = container.read(guidedStepSessionProvider(_twoStepSkill));
    expect(state.phase, GuidedStepPhase.done);
    expect(state.progressCompletedSteps, 2);
  });

  test('supports unlimited retries via both watchAgain and retryDirectly', () async {
    final checker = _QueuedStepChecker(<StepCheckResult>[
      const StepCheckResult(
        correct: false,
        hint: 'اسحب الطرف الأيمن',
        source: StepCheckSource.manual,
      ),
      const StepCheckResult(
        correct: false,
        hint: 'افرد الملاءة بهدوء',
        source: StepCheckSource.manual,
      ),
      const StepCheckResult(
        correct: false,
        hint: 'جرّب مرة أخرى',
        source: StepCheckSource.manual,
      ),
      const StepCheckResult(
        correct: false,
        hint: 'اقترب قليلًا',
        source: StepCheckSource.manual,
      ),
      const StepCheckResult(
        correct: true,
        hint: '',
        source: StepCheckSource.manual,
      ),
    ]);

    final container = ProviderContainer(
      overrides: [stepCheckerProvider.overrideWithValue(checker)],
    );
    addTearDown(container.dispose);

    final sub = container.listen(
      guidedStepSessionProvider(_twoStepSkill),
      (_, _) {},
    );
    addTearDown(sub.close);

    final notifier =
        container.read(guidedStepSessionProvider(_twoStepSkill).notifier);

    notifier.startDoing();
    await notifier.finishDoing();
    var state = container.read(guidedStepSessionProvider(_twoStepSkill));
    expect(state.phase, GuidedStepPhase.retry);
    expect(state.lastHint, 'اسحب الطرف الأيمن');
    expect(state.retryCount, 1);

    // Retry via watchAgain.
    notifier.watchAgain();
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).phase,
      GuidedStepPhase.watch,
    );
    notifier.startDoing();
    await notifier.finishDoing();
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).retryCount,
      2,
    );

    // Retry directly multiple times without limit.
    for (var i = 0; i < 2; i++) {
      notifier.retryDirectly();
      expect(
        container.read(guidedStepSessionProvider(_twoStepSkill)).phase,
        GuidedStepPhase.doing,
      );
      await notifier.finishDoing();
      expect(
        container.read(guidedStepSessionProvider(_twoStepSkill)).phase,
        GuidedStepPhase.retry,
      );
    }
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).retryCount,
      4,
    );

    // Eventually succeeds.
    notifier.retryDirectly();
    await notifier.finishDoing();
    expect(
      container.read(guidedStepSessionProvider(_twoStepSkill)).phase,
      GuidedStepPhase.correct,
    );
  });
}
