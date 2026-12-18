import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../skills/data/skill.dart';
import '../data/step_checker.dart';
import 'guided_providers.dart';

/// Phases of a guided step session, matching `rafeeq-ui.html`.
enum GuidedStepPhase {
  watch,
  doing,
  checking,
  correct,
  retry,
  done,
}

@immutable
class GuidedStepSessionState {
  const GuidedStepSessionState({
    required this.skill,
    this.currentStepIndex = 0,
    this.phase = GuidedStepPhase.watch,
    this.isSlowMotion = false,
    this.lastHint = '',
    this.retryCount = 0,
    this.hasShownPermissionPrompt = false,
    this.cameraFallbackActive = false,
  });

  final Skill skill;
  final int currentStepIndex;
  final GuidedStepPhase phase;
  final bool isSlowMotion;
  final String lastHint;

  /// Internal attempt counter for diagnostics/tests only; never shown to child.
  final int retryCount;

  /// Tracks whether the 8a camera permission screen was already shown once in
  /// this session so denied/failed cameras never trap the flow.
  final bool hasShownPermissionPrompt;

  /// True when the current check/step is proceeding via calm manual fallback
  /// because the camera permission or hardware was unavailable.
  final bool cameraFallbackActive;

  int get totalSteps => skill.steps.length;

  bool get isLastStep =>
      totalSteps == 0 || currentStepIndex >= totalSteps - 1;

  SkillStep? get currentStep {
    if (currentStepIndex < 0 || currentStepIndex >= skill.steps.length) {
      return null;
    }
    return skill.steps[currentStepIndex];
  }

  /// Number of completed steps for the progress bar, matching `rafeeq-ui.html`:
  /// increments when the current step reaches `correct`, and reaches
  /// `totalSteps` on `done`.
  int get progressCompletedSteps {
    if (totalSteps <= 0) return 0;
    if (phase == GuidedStepPhase.done) return totalSteps;
    if (phase == GuidedStepPhase.correct) {
      return (currentStepIndex + 1).clamp(0, totalSteps);
    }
    return currentStepIndex.clamp(0, totalSteps);
  }

  GuidedStepSessionState copyWith({
    Skill? skill,
    int? currentStepIndex,
    GuidedStepPhase? phase,
    bool? isSlowMotion,
    String? lastHint,
    int? retryCount,
    bool? hasShownPermissionPrompt,
    bool? cameraFallbackActive,
  }) {
    return GuidedStepSessionState(
      skill: skill ?? this.skill,
      currentStepIndex: currentStepIndex ?? this.currentStepIndex,
      phase: phase ?? this.phase,
      isSlowMotion: isSlowMotion ?? this.isSlowMotion,
      lastHint: lastHint ?? this.lastHint,
      retryCount: retryCount ?? this.retryCount,
      hasShownPermissionPrompt:
          hasShownPermissionPrompt ?? this.hasShownPermissionPrompt,
      cameraFallbackActive: cameraFallbackActive ?? this.cameraFallbackActive,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is GuidedStepSessionState &&
            other.skill == skill &&
            other.currentStepIndex == currentStepIndex &&
            other.phase == phase &&
            other.isSlowMotion == isSlowMotion &&
            other.lastHint == lastHint &&
            other.retryCount == retryCount &&
            other.hasShownPermissionPrompt == hasShownPermissionPrompt &&
            other.cameraFallbackActive == cameraFallbackActive);
  }

  @override
  int get hashCode => Object.hash(
    skill,
    currentStepIndex,
    phase,
    isSlowMotion,
    lastHint,
    retryCount,
    hasShownPermissionPrompt,
    cameraFallbackActive,
  );
}

/// Manages a single guided step session.
///
/// Depends strictly on the [StepChecker] interface so Step 9 can swap in an AI
/// checker without changing the session flow.
class GuidedStepSessionNotifier extends Notifier<GuidedStepSessionState> {
  GuidedStepSessionNotifier(this._initialSkill);

  final Skill _initialSkill;
  int _checkEpoch = 0;

  @override
  GuidedStepSessionState build() {
    ref.onDispose(() {
      _checkEpoch++;
    });

    final initialPhase = _initialSkill.steps.isEmpty
        ? GuidedStepPhase.done
        : GuidedStepPhase.watch;

    return GuidedStepSessionState(
      skill: _initialSkill,
      currentStepIndex: 0,
      phase: initialPhase,
    );
  }

  void toggleSlowMotion() {
    state = state.copyWith(isSlowMotion: !state.isSlowMotion);
  }

  void markPermissionPromptShown() {
    if (!state.hasShownPermissionPrompt) {
      state = state.copyWith(hasShownPermissionPrompt: true);
    }
  }

  /// Transitions from `watch` (or `retry`) into the `doing` phase.
  void startDoing() {
    if (state.phase == GuidedStepPhase.done) return;
    _checkEpoch++;
    state = state.copyWith(
      phase: GuidedStepPhase.doing,
      cameraFallbackActive: false,
    );
  }

  /// Transitions from `doing` into `checking` and delegates verification to
  /// [stepCheckerProvider].
  Future<void> finishDoing({Uint8List? cameraFrame}) async {
    final step = state.currentStep;
    if (step == null || state.phase == GuidedStepPhase.done) return;

    final epoch = ++_checkEpoch;
    state = state.copyWith(
      phase: GuidedStepPhase.checking,
      cameraFallbackActive: false,
    );

    final checker = ref.read(stepCheckerProvider);
    await _runCheck(
      checker: checker,
      epoch: epoch,
      request: StepCheckRequest(
        skillId: state.skill.id,
        stepIndex: state.currentStepIndex,
        stepText: step.text,
        checkPrompt: step.checkPrompt,
        cameraFrame: cameraFrame,
      ),
    );
  }

  /// Proceeds to calm manual caregiver confirmation when camera permission is
  /// denied or camera hardware is unavailable, so progress is never blocked.
  Future<void> checkManuallyWithoutCamera() async {
    final step = state.currentStep;
    if (step == null || state.phase == GuidedStepPhase.done) return;

    final epoch = ++_checkEpoch;
    state = state.copyWith(
      phase: GuidedStepPhase.checking,
      hasShownPermissionPrompt: true,
      cameraFallbackActive: true,
    );

    final checker = ref.read(manualStepCheckerProvider);
    await _runCheck(
      checker: checker,
      epoch: epoch,
      request: StepCheckRequest(
        skillId: state.skill.id,
        stepIndex: state.currentStepIndex,
        stepText: step.text,
        checkPrompt: step.checkPrompt,
        cameraFrame: null,
      ),
    );
  }

  Future<void> _runCheck({
    required StepChecker checker,
    required int epoch,
    required StepCheckRequest request,
  }) async {
    try {
      final result = await checker.check(request);
      if (!ref.mounted || epoch != _checkEpoch) {
        return;
      }

      if (result.correct) {
        state = state.copyWith(
          phase: GuidedStepPhase.correct,
          lastHint: '',
          cameraFallbackActive: false,
        );
      } else {
        state = state.copyWith(
          phase: GuidedStepPhase.retry,
          lastHint: result.hint.trim(),
          retryCount: state.retryCount + 1,
          cameraFallbackActive: false,
        );
      }
    } on StepCheckCancelledException {
      return;
    } catch (_) {
      if (!ref.mounted || epoch != _checkEpoch) {
        return;
      }
      state = state.copyWith(
        phase: GuidedStepPhase.retry,
        lastHint: '',
        retryCount: state.retryCount + 1,
        cameraFallbackActive: false,
      );
    }
  }

  /// Advances from `correct` to the next step (always starting at `watch`), or
  /// to `done` after the final step.
  void nextStep() {
    if (state.phase != GuidedStepPhase.correct) return;
    _checkEpoch++;

    if (state.isLastStep) {
      state = state.copyWith(
        phase: GuidedStepPhase.done,
        lastHint: '',
        cameraFallbackActive: false,
      );
      return;
    }

    state = state.copyWith(
      currentStepIndex: state.currentStepIndex + 1,
      phase: GuidedStepPhase.watch,
      lastHint: '',
      cameraFallbackActive: false,
    );
  }

  /// Returns from `retry` to `watch` so the child can watch the step again.
  void watchAgain() {
    if (state.phase == GuidedStepPhase.done) return;
    _checkEpoch++;
    state = state.copyWith(
      phase: GuidedStepPhase.watch,
      cameraFallbackActive: false,
    );
  }

  /// Returns from `retry` straight to `doing` so the child can try again
  /// immediately (unlimited retries).
  void retryDirectly() {
    if (state.phase == GuidedStepPhase.done) return;
    _checkEpoch++;
    state = state.copyWith(
      phase: GuidedStepPhase.doing,
      cameraFallbackActive: false,
    );
  }
}

final guidedStepSessionProvider = NotifierProvider.autoDispose
    .family<GuidedStepSessionNotifier, GuidedStepSessionState, Skill>(
      GuidedStepSessionNotifier.new,
    );
