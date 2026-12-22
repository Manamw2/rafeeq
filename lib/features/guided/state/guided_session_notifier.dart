import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../skills/data/skill.dart';
import '../data/ai_check_config.dart';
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
    this.aiFallbackActive = false,
    this.caregiverFallbackMessage = '',
    this.lastResultSource,
    this.stepSources = const <int, String>{},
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

  /// True when the AI checker returned unavailable and fell back calmly to the
  /// manual caregiver panel.
  final bool aiFallbackActive;

  /// Calm Arabic message shown to the caregiver when AI fallback is active.
  final String caregiverFallbackMessage;

  /// In-memory source of the most recent step decision (`ai`, `manual`, or
  /// `skipped`). Never persisted or shown to the child.
  final String? lastResultSource;

  /// In-memory map of step index to decided source (`ai`, `manual`, `skipped`).
  final Map<int, String> stepSources;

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
    bool? aiFallbackActive,
    String? caregiverFallbackMessage,
    String? lastResultSource,
    bool clearLastResultSource = false,
    Map<int, String>? stepSources,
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
      aiFallbackActive: aiFallbackActive ?? this.aiFallbackActive,
      caregiverFallbackMessage:
          caregiverFallbackMessage ?? this.caregiverFallbackMessage,
      lastResultSource: clearLastResultSource
          ? null
          : (lastResultSource ?? this.lastResultSource),
      stepSources: stepSources ?? this.stepSources,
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
            other.cameraFallbackActive == cameraFallbackActive &&
            other.aiFallbackActive == aiFallbackActive &&
            other.caregiverFallbackMessage == caregiverFallbackMessage &&
            other.lastResultSource == lastResultSource &&
            mapEquals(other.stepSources, stepSources));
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
    aiFallbackActive,
    caregiverFallbackMessage,
    lastResultSource,
    Object.hashAllUnordered(
      stepSources.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );
}

/// Manages a single guided step session.
///
/// Depends strictly on the [StepChecker] interface so AI and manual checking
/// share the exact same phase flow, with calm fallback and supervisor skip.
class GuidedStepSessionNotifier extends Notifier<GuidedStepSessionState> {
  GuidedStepSessionNotifier(this._initialSkill);

  final Skill _initialSkill;
  int _checkEpoch = 0;
  StepCheckCancellationToken? _activeCancelToken;

  @override
  GuidedStepSessionState build() {
    ref.onDispose(() {
      _cancelInFlightCheck(cancelManualCoordinator: false);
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

  void _cancelInFlightCheck({bool cancelManualCoordinator = true}) {
    _checkEpoch++;
    final token = _activeCancelToken;
    _activeCancelToken = null;
    token?.cancel();
    if (cancelManualCoordinator) {
      ref.read(manualStepCheckCoordinatorProvider).cancelPending();
    }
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
    _cancelInFlightCheck();
    state = state.copyWith(
      phase: GuidedStepPhase.doing,
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
    );
  }

  /// Transitions from `doing` into `checking` and delegates verification to
  /// [stepCheckerProvider].
  Future<void> finishDoing({
    List<Uint8List> cameraFrames = const <Uint8List>[],
  }) async {
    final step = state.currentStep;
    if (step == null || state.phase == GuidedStepPhase.done) return;

    _cancelInFlightCheck();
    final epoch = _checkEpoch;
    final cancelToken = StepCheckCancellationToken();
    _activeCancelToken = cancelToken;

    state = state.copyWith(
      phase: GuidedStepPhase.checking,
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
    );

    final checker = ref.read(stepCheckerProvider);
    await _runCheck(
      checker: checker,
      epoch: epoch,
      cancelToken: cancelToken,
      request: StepCheckRequest(
        skillId: state.skill.id,
        stepIndex: state.currentStepIndex,
        stepText: step.text,
        checkPrompt: step.checkPrompt,
        cameraFrames: cameraFrames,
        cancellationToken: cancelToken,
      ),
    );
  }

  /// Proceeds to calm manual caregiver confirmation when camera permission is
  /// denied or camera hardware is unavailable, so progress is never blocked.
  Future<void> checkManuallyWithoutCamera() async {
    final step = state.currentStep;
    if (step == null || state.phase == GuidedStepPhase.done) return;

    _cancelInFlightCheck();
    final epoch = _checkEpoch;
    final cancelToken = StepCheckCancellationToken();
    _activeCancelToken = cancelToken;

    state = state.copyWith(
      phase: GuidedStepPhase.checking,
      hasShownPermissionPrompt: true,
      cameraFallbackActive: true,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
    );

    final checker = ref.read(manualStepCheckerProvider);
    await _runCheck(
      checker: checker,
      epoch: epoch,
      cancelToken: cancelToken,
      request: StepCheckRequest(
        skillId: state.skill.id,
        stepIndex: state.currentStepIndex,
        stepText: step.text,
        checkPrompt: step.checkPrompt,
        cameraFrames: const <Uint8List>[],
        cancellationToken: cancelToken,
      ),
    );
  }

  Future<void> _runCheck({
    required StepChecker checker,
    required int epoch,
    required StepCheckCancellationToken cancelToken,
    required StepCheckRequest request,
  }) async {
    try {
      final result = await checker.check(request);
      if (!ref.mounted || epoch != _checkEpoch || cancelToken.isCancelled) {
        return;
      }

      if (result.isUnavailable) {
        await _fallbackToManualFromAi(
          epoch: epoch,
          cancelToken: cancelToken,
          request: request,
          caregiverMessage: result.caregiverMessage,
        );
        return;
      }

      if (result.correct) {
        final updatedSources = Map<int, String>.unmodifiable(<int, String>{
          ...state.stepSources,
          state.currentStepIndex: result.source,
        });
        state = state.copyWith(
          phase: GuidedStepPhase.correct,
          lastHint: '',
          cameraFallbackActive: false,
          aiFallbackActive: false,
          caregiverFallbackMessage: '',
          lastResultSource: result.source,
          stepSources: updatedSources,
        );
      } else {
        state = state.copyWith(
          phase: GuidedStepPhase.retry,
          lastHint: result.hint.trim(),
          retryCount: state.retryCount + 1,
          cameraFallbackActive: false,
          aiFallbackActive: false,
          caregiverFallbackMessage: '',
          lastResultSource: result.source,
        );
      }
    } on StepCheckCancelledException {
      return;
    } catch (_) {
      if (!ref.mounted || epoch != _checkEpoch || cancelToken.isCancelled) {
        return;
      }
      if (checker is! ManualStepChecker) {
        await _fallbackToManualFromAi(
          epoch: epoch,
          cancelToken: cancelToken,
          request: request,
          caregiverMessage: AiStepCheckConfig.defaultFallbackMessage,
        );
        return;
      }
      state = state.copyWith(
        phase: GuidedStepPhase.retry,
        lastHint: '',
        retryCount: state.retryCount + 1,
        cameraFallbackActive: false,
        aiFallbackActive: false,
        caregiverFallbackMessage: '',
      );
    }
  }

  Future<void> _fallbackToManualFromAi({
    required int epoch,
    required StepCheckCancellationToken cancelToken,
    required StepCheckRequest request,
    required String caregiverMessage,
  }) async {
    if (!ref.mounted || epoch != _checkEpoch || cancelToken.isCancelled) {
      return;
    }

    final message = caregiverMessage.trim().isNotEmpty
        ? caregiverMessage.trim()
        : AiStepCheckConfig.defaultFallbackMessage;

    state = state.copyWith(
      phase: GuidedStepPhase.checking,
      aiFallbackActive: true,
      caregiverFallbackMessage: message,
    );

    final manualChecker = ref.read(manualStepCheckerProvider);
    await _runCheck(
      checker: manualChecker,
      epoch: epoch,
      cancelToken: cancelToken,
      request: StepCheckRequest(
        skillId: request.skillId,
        stepIndex: request.stepIndex,
        stepText: request.stepText,
        checkPrompt: request.checkPrompt,
        cameraFrames: const <Uint8List>[],
        cancellationToken: cancelToken,
      ),
    );
  }

  /// Caregiver menu action: marks the current step correct manually.
  void confirmStepManually() {
    if (state.phase == GuidedStepPhase.done || state.currentStep == null) {
      return;
    }
    _cancelInFlightCheck();

    final updatedSources = Map<int, String>.unmodifiable(<int, String>{
      ...state.stepSources,
      state.currentStepIndex: StepCheckSource.manual,
    });

    ref.read(lastAiCheckDebugProvider.notifier).record(
      AiCheckDebugRecord(
        requestedAt: DateTime.now(),
        durationMs: 0,
        model: '',
        source: StepCheckSource.manual,
        decision: 'correct',
        reason: 'caregiver_menu_confirm',
      ),
    );

    state = state.copyWith(
      phase: GuidedStepPhase.correct,
      lastHint: '',
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
      lastResultSource: StepCheckSource.manual,
      stepSources: updatedSources,
    );
  }

  /// Caregiver menu action: sends the current step to the calm retry screen.
  void retryStepManually({String? hint}) {
    if (state.phase == GuidedStepPhase.done || state.currentStep == null) {
      return;
    }
    _cancelInFlightCheck();

    final resolvedHint = (hint ?? state.currentStep?.checkPrompt ?? '').trim();

    ref.read(lastAiCheckDebugProvider.notifier).record(
      AiCheckDebugRecord(
        requestedAt: DateTime.now(),
        durationMs: 0,
        model: '',
        source: StepCheckSource.manual,
        decision: 'wrong',
        reason: 'caregiver_menu_retry',
        parsedHint: resolvedHint,
      ),
    );

    state = state.copyWith(
      phase: GuidedStepPhase.retry,
      lastHint: resolvedHint,
      retryCount: state.retryCount + 1,
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
      lastResultSource: StepCheckSource.manual,
    );
  }

  /// Supervisor skip ("تخطي الفحص"): skips camera and AI completely for the
  /// current step, cancels any in-flight request, records `source: "skipped"`
  /// in memory only, and moves to the warm `correct` phase.
  void skipCurrentStep() {
    if (state.phase == GuidedStepPhase.done || state.currentStep == null) {
      return;
    }
    _cancelInFlightCheck();

    final updatedSources = Map<int, String>.unmodifiable(<int, String>{
      ...state.stepSources,
      state.currentStepIndex: StepCheckSource.skipped,
    });

    ref.read(lastAiCheckDebugProvider.notifier).record(
      AiCheckDebugRecord(
        requestedAt: DateTime.now(),
        durationMs: 0,
        model: '',
        source: StepCheckSource.skipped,
        decision: 'correct',
        reason: 'supervisor_skipped',
      ),
    );

    state = state.copyWith(
      phase: GuidedStepPhase.correct,
      lastHint: '',
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
      lastResultSource: StepCheckSource.skipped,
      stepSources: updatedSources,
    );
  }

  /// Advances from `correct` to the next step (always starting at `watch`), or
  /// to `done` after the final step.
  void nextStep() {
    if (state.phase != GuidedStepPhase.correct) return;
    _cancelInFlightCheck();

    if (state.isLastStep) {
      state = state.copyWith(
        phase: GuidedStepPhase.done,
        lastHint: '',
        cameraFallbackActive: false,
        aiFallbackActive: false,
        caregiverFallbackMessage: '',
      );
      return;
    }

    state = state.copyWith(
      currentStepIndex: state.currentStepIndex + 1,
      phase: GuidedStepPhase.watch,
      lastHint: '',
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
    );
  }

  /// Returns from `retry` to `watch` so the child can watch the step again.
  void watchAgain() {
    if (state.phase == GuidedStepPhase.done) return;
    _cancelInFlightCheck();
    state = state.copyWith(
      phase: GuidedStepPhase.watch,
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
    );
  }

  /// Returns from `retry` straight to `doing` so the child can try again
  /// immediately (unlimited retries).
  void retryDirectly() {
    if (state.phase == GuidedStepPhase.done) return;
    _cancelInFlightCheck();
    state = state.copyWith(
      phase: GuidedStepPhase.doing,
      cameraFallbackActive: false,
      aiFallbackActive: false,
      caregiverFallbackMessage: '',
    );
  }
}

final guidedStepSessionProvider = NotifierProvider.autoDispose
    .family<GuidedStepSessionNotifier, GuidedStepSessionState, Skill>(
      GuidedStepSessionNotifier.new,
    );
