import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/step_progress_bar.dart';
import '../../parent_pin/state/parent_pin_providers.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../../skills/ui/skill_video_controller.dart';
import '../data/ai_check_config.dart';
import '../data/camera_permission_service.dart';
import '../data/camera_service.dart';
import '../data/step_checker.dart';
import '../state/ai_check_settings_provider.dart';
import '../state/camera_providers.dart';
import '../state/guided_providers.dart';
import '../state/guided_session_notifier.dart';
import 'camera_frame.dart';
import 'camera_permission_page.dart';
import 'caregiver_pin_dialog.dart';

enum _DoingCameraSubState {
  idle,
  checkingPermission,
  showingPermissionPrompt,
  showingCameraUnavailable,
  live,
}

enum _CaregiverMenuAction {
  confirmStep,
  retryStep,
  skipCheck,
}

/// Full-screen guided step player for skills with `cameraCheck == true`.
///
/// Reuses `SkillVideoController` for the `watch` phase, `CameraService` +
/// `CameraFrame` + `CameraPermissionPage` for the `doing` phase, and depends
/// only on the abstract [StepChecker] interface for checking.
class GuidedStepPlayerPage extends ConsumerWidget {
  const GuidedStepPlayerPage({
    super.key,
    required this.skillId,
    this.onCompleted,
    this.onExit,
    this.completeButtonLabel,
    this.cameraPreviewOverride,
  });

  final String skillId;
  final VoidCallback? onCompleted;
  final VoidCallback? onExit;
  final String? completeButtonLabel;

  /// Optional preview widget passed to [CameraFrame] in widget tests.
  final Widget? cameraPreviewOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final skillAsync = ref.watch(skillByIdProvider(skillId));

    return skillAsync.when(
      loading: () => Scaffold(
        backgroundColor: palette.background,
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: palette.primary),
                const SizedBox(height: AppSpacing.md),
                Text('جارٍ تجهيز الخطوات...', style: textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      ),
      error: (_, _) => Scaffold(
        backgroundColor: palette.background,
        appBar: AppBar(title: const Text('الوضع الإرشادي')),
        body: SafeArea(
          child: EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل المهارة',
            subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(skillsStreamProvider),
          ),
        ),
      ),
      data: (skill) {
        if (skill == null) {
          return Scaffold(
            backgroundColor: palette.background,
            appBar: AppBar(title: const Text('الوضع الإرشادي')),
            body: SafeArea(
              child: EmptyState(
                emoji: '📚',
                title: 'المهارة غير متوفرة',
                subtitle: 'لم نعثر على هذه المهارة حاليًا.',
                actionLabel: 'تم',
                onAction: onExit ?? () => context.pop(),
              ),
            ),
          );
        }

        if (skill.steps.isEmpty) {
          return Scaffold(
            backgroundColor: palette.background,
            appBar: AppBar(
              title: Text(
                skill.title.isNotEmpty ? skill.title : 'الوضع الإرشادي',
              ),
            ),
            body: SafeArea(
              child: EmptyState(
                emoji: '🌟',
                title: 'لا توجد خطوات لهذه المهارة بعد',
                subtitle: 'يمكنك المتابعة الآن.',
                actionLabel: completeButtonLabel ?? 'تم',
                onAction: onCompleted ?? () => context.pop(),
              ),
            ),
          );
        }

        return _GuidedSkillSessionView(
          key: ValueKey<String>(skill.id),
          skill: skill,
          onCompleted: onCompleted,
          onExit: onExit,
          completeButtonLabel: completeButtonLabel,
          cameraPreviewOverride: cameraPreviewOverride,
        );
      },
    );
  }
}

class _GuidedSkillSessionView extends ConsumerStatefulWidget {
  const _GuidedSkillSessionView({
    super.key,
    required this.skill,
    this.onCompleted,
    this.onExit,
    this.completeButtonLabel,
    this.cameraPreviewOverride,
  });

  final Skill skill;
  final VoidCallback? onCompleted;
  final VoidCallback? onExit;
  final String? completeButtonLabel;
  final Widget? cameraPreviewOverride;

  @override
  ConsumerState<_GuidedSkillSessionView> createState() =>
      _GuidedSkillSessionViewState();
}

class _GuidedSkillSessionViewState
    extends ConsumerState<_GuidedSkillSessionView> {
  late final ScreenWakeLock _wakeLock;
  late final CameraLifecycleBinding _cameraLifecycle;
  late final ManualStepCheckCoordinator _manualCoordinator;

  SkillVideoController? _videoController;
  bool _videoLoading = true;
  bool _videoHasError = false;
  bool _wakeLockActive = false;
  int _videoGeneration = 0;

  _DoingCameraSubState _doingCameraState = _DoingCameraSubState.idle;
  int _cameraEpoch = 0;
  bool _confirmingPin = false;
  bool _capturingFrame = false;
  bool _openingCaregiverMenu = false;

  GuidedStepSessionNotifier get _sessionNotifier =>
      ref.read(guidedStepSessionProvider(widget.skill).notifier);

  GuidedStepSessionState get _session =>
      ref.read(guidedStepSessionProvider(widget.skill));

  @override
  void initState() {
    super.initState();
    _wakeLock = ref.read(screenWakeLockProvider);
    _manualCoordinator = ref.read(manualStepCheckCoordinatorProvider);
    _manualCoordinator.addListener(_onManualCoordinatorChanged);

    final cameraService = ref.read(cameraServiceProvider);
    _cameraLifecycle = CameraLifecycleBinding(
      cameraService: cameraService,
      shouldReopen: () =>
          mounted &&
          _session.phase == GuidedStepPhase.doing &&
          _doingCameraState == _DoingCameraSubState.live,
      onCameraOpened: () {
        if (!mounted) return;
        setState(() {
          _doingCameraState = _DoingCameraSubState.live;
        });
      },
      onCameraReleased: () {
        if (!mounted) return;
        setState(() {});
      },
      onCameraError: (_) {
        if (!mounted) return;
        if (_session.phase == GuidedStepPhase.doing) {
          unawaited(_handleCameraFailureInDoing());
        }
      },
    )..attach();

    unawaited(_enterWatchPhase(0));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeShowCaregiverConsentDialog());
    });
  }

  @override
  void dispose() {
    _videoGeneration++;
    _cameraEpoch++;
    _manualCoordinator.removeListener(_onManualCoordinatorChanged);
    _manualCoordinator.cancelPending();
    unawaited(_disposeVideoController());
    unawaited(_setWakeLock(false, force: true));
    unawaited(_cameraLifecycle.detach());
    super.dispose();
  }

  Future<void> _maybeShowCaregiverConsentDialog() async {
    if (!mounted) return;
    // Never show caregiver consent prompts in child mode.
    if (ref.read(childModeProvider)) return;
    final envConfig = ref.read(aiEnvConfigProvider);
    if (!envConfig.isConfigured) return;

    final settingsNotifier = ref.read(aiCheckSettingsProvider.notifier);
    final settings = await settingsNotifier.ensureLoaded();
    if (!mounted ||
        ref.read(childModeProvider) ||
        settings.consentAccepted ||
        settings.consentPromptedOnGuidedLaunch) {
      return;
    }

    final accepted = await showAiCheckConsentDialog(context);
    if (!mounted) return;

    if (accepted) {
      await settingsNotifier.acceptConsentAndEnable();
    } else {
      await settingsNotifier.declineConsentOnGuidedLaunch();
    }
  }

  void _onManualCoordinatorChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onSessionChanged(
    GuidedStepSessionState? previous,
    GuidedStepSessionState next,
  ) {
    final phaseChanged = previous?.phase != next.phase;
    final stepChanged = previous?.currentStepIndex != next.currentStepIndex;

    if (previous?.isSlowMotion != next.isSlowMotion) {
      final controller = _videoController;
      if (controller != null && controller.isInitialized && !_videoHasError) {
        unawaited(controller.setPlaybackSpeed(next.isSlowMotion ? 0.5 : 1.0));
      }
    }

    if (!phaseChanged && !stepChanged) return;

    // Release video whenever leaving `watch`.
    if (next.phase != GuidedStepPhase.watch) {
      _videoGeneration++;
      unawaited(_disposeVideoController());
      unawaited(_setWakeLock(false));
    }

    // Release camera whenever leaving `doing`.
    if (next.phase != GuidedStepPhase.doing) {
      _cameraEpoch++;
      _doingCameraState = _DoingCameraSubState.idle;
      unawaited(_cameraLifecycle.deactivate());
    }

    // Cancel any stale manual confirmation when leaving `checking`.
    if (previous?.phase == GuidedStepPhase.checking &&
        next.phase != GuidedStepPhase.checking) {
      _manualCoordinator.cancelPending();
    }

    if (next.phase == GuidedStepPhase.watch) {
      unawaited(_enterWatchPhase(next.currentStepIndex));
    } else if (next.phase == GuidedStepPhase.doing) {
      unawaited(_enterDoingPhase());
    }
  }

  Future<void> _setWakeLock(bool enabled, {bool force = false}) async {
    if (!force && _wakeLockActive == enabled) return;
    _wakeLockActive = enabled;
    if (enabled) {
      await _wakeLock.enable();
    } else {
      await _wakeLock.disable();
    }
  }

  void _syncWakeLock() {
    final isPlaying = _videoController != null &&
        _videoController!.isInitialized &&
        _videoController!.isPlaying &&
        !_videoHasError;
    unawaited(_setWakeLock(isPlaying));
  }

  Future<void> _disposeVideoController() async {
    final previous = _videoController;
    _videoController = null;
    if (previous != null) {
      previous.removeListener(_onVideoControllerUpdated);
      await previous.disposeController();
    }
  }

  Future<void> _enterWatchPhase(int stepIndex) async {
    if (stepIndex < 0 || stepIndex >= widget.skill.steps.length) return;
    final generation = ++_videoGeneration;

    if (mounted) {
      setState(() {
        _videoLoading = true;
        _videoHasError = false;
      });
    }

    await _setWakeLock(false);
    await _disposeVideoController();

    if (!mounted || generation != _videoGeneration) return;

    final source = resolveSkillVideoSource(widget.skill.steps[stepIndex].videoUrl);
    if (source == null) {
      setState(() {
        _videoLoading = false;
        _videoHasError = true;
      });
      return;
    }

    final factory = ref.read(skillVideoControllerFactoryProvider);
    final controller = factory(source);

    try {
      await controller.initialize();
      if (!mounted || generation != _videoGeneration) {
        await controller.disposeController();
        return;
      }

      if (controller.hasError) {
        await controller.disposeController();
        setState(() {
          _videoLoading = false;
          _videoHasError = true;
        });
        return;
      }

      _videoController = controller;
      controller.addListener(_onVideoControllerUpdated);

      await controller.setPlaybackSpeed(_session.isSlowMotion ? 0.5 : 1.0);
      await controller.play();

      if (!mounted || generation != _videoGeneration) return;

      setState(() {
        _videoLoading = false;
        _videoHasError = false;
      });
      _syncWakeLock();
    } catch (_) {
      await controller.disposeController();
      if (!mounted || generation != _videoGeneration) return;
      setState(() {
        _videoLoading = false;
        _videoHasError = true;
      });
      await _setWakeLock(false);
    }
  }

  void _onVideoControllerUpdated() {
    final controller = _videoController;
    if (!mounted || controller == null) return;

    if (controller.hasError) {
      unawaited(_setWakeLock(false));
      if (!_videoHasError) {
        setState(() {
          _videoLoading = false;
          _videoHasError = true;
        });
      }
      return;
    }

    _syncWakeLock();
    setState(() {});
  }

  Future<void> _togglePlayPause() async {
    final controller = _videoController;
    if (controller == null || !controller.isInitialized || _videoHasError) {
      return;
    }

    if (controller.isPlaying) {
      await controller.pause();
    } else {
      if (controller.isCompleted) {
        await controller.seekTo(Duration.zero);
      }
      await controller.setPlaybackSpeed(_session.isSlowMotion ? 0.5 : 1.0);
      await controller.play();
    }
    _syncWakeLock();
    if (mounted) setState(() {});
  }

  Future<void> _replayVideo() async {
    final controller = _videoController;
    if (controller == null || !controller.isInitialized || _videoHasError) {
      return;
    }

    await controller.seekTo(Duration.zero);
    await controller.setPlaybackSpeed(_session.isSlowMotion ? 0.5 : 1.0);
    await controller.play();
    _syncWakeLock();
    if (mounted) setState(() {});
  }

  Future<void> _enterDoingPhase() async {
    final epoch = ++_cameraEpoch;
    if (mounted) {
      setState(() {
        _doingCameraState = _DoingCameraSubState.checkingPermission;
      });
    }

    final permissionService = ref.read(cameraPermissionServiceProvider);
    final status = await permissionService.checkStatus();
    if (!mounted ||
        epoch != _cameraEpoch ||
        _session.phase != GuidedStepPhase.doing) {
      return;
    }

    if (status == CameraPermissionStatus.granted) {
      await _openCameraInDoing(epoch);
      return;
    }

    if (!_session.hasShownPermissionPrompt) {
      _sessionNotifier.markPermissionPromptShown();
      setState(() {
        _doingCameraState = _DoingCameraSubState.showingPermissionPrompt;
      });
      return;
    }

    await _sessionNotifier.checkManuallyWithoutCamera();
  }

  Future<void> _openCameraInDoing(int epoch) async {
    final opened = await _cameraLifecycle.activate();
    if (!mounted ||
        epoch != _cameraEpoch ||
        _session.phase != GuidedStepPhase.doing) {
      await _cameraLifecycle.deactivate();
      return;
    }

    if (opened) {
      setState(() {
        _doingCameraState = _DoingCameraSubState.live;
      });
      return;
    }

    await _handleCameraFailureInDoing();
  }

  Future<void> _handleCameraFailureInDoing() async {
    await _cameraLifecycle.deactivate();
    if (!mounted || _session.phase != GuidedStepPhase.doing) return;

    if (!_session.hasShownPermissionPrompt) {
      _sessionNotifier.markPermissionPromptShown();
      setState(() {
        _doingCameraState = _DoingCameraSubState.showingCameraUnavailable;
      });
      return;
    }

    await _sessionNotifier.checkManuallyWithoutCamera();
  }

  Future<bool> _retryOpeningCamera() async {
    final epoch = ++_cameraEpoch;
    final opened = await _cameraLifecycle.activate();
    if (!mounted ||
        epoch != _cameraEpoch ||
        _session.phase != GuidedStepPhase.doing) {
      await _cameraLifecycle.deactivate();
      return false;
    }
    if (opened) {
      setState(() {
        _doingCameraState = _DoingCameraSubState.live;
      });
      return true;
    }
    return false;
  }

  void _onPermissionGrantedInDoing() {
    final epoch = ++_cameraEpoch;
    unawaited(_openCameraInDoing(epoch));
  }

  Future<void> _finishDoingStep() async {
    if (_capturingFrame) return;
    setState(() {
      _capturingFrame = true;
    });

    final captureEpoch = ++_cameraEpoch;
    final cameraService = ref.read(cameraServiceProvider);
    final activeChecker = ref.read(stepCheckerProvider);
    final shouldCaptureFrame =
        cameraService.isOpen && activeChecker is! ManualStepChecker;

    Uint8List? capturedFrame;
    try {
      if (shouldCaptureFrame) {
        try {
          capturedFrame = await cameraService.captureJpegFrame();
        } catch (_) {
          capturedFrame = null;
        }
      }
    } finally {
      // Always release the camera right after capture (or immediately in manual mode).
      await _cameraLifecycle.deactivate();
      if (mounted) {
        setState(() {
          _capturingFrame = false;
        });
      }
    }

    if (!mounted ||
        captureEpoch != _cameraEpoch ||
        _session.phase != GuidedStepPhase.doing) {
      return;
    }

    await _sessionNotifier.finishDoing(
      cameraFrames: capturedFrame == null
          ? const <Uint8List>[]
          : <Uint8List>[capturedFrame],
    );
  }

  Future<void> _proceedWithManualFallback() async {
    _cameraEpoch++;
    await _cameraLifecycle.deactivate();
    if (!mounted) return;
    await _sessionNotifier.checkManuallyWithoutCamera();
  }

  Future<void> _handleCaregiverDecision({required bool correct}) async {
    if (_confirmingPin || !_manualCoordinator.hasPendingRequest) return;
    _confirmingPin = true;
    try {
      final isChildMode = ref.read(childModeProvider);
      if (isChildMode) {
        final verified = await showCaregiverPinVerificationDialog(
          context,
          subtitle: correct
              ? 'أدخل رمز المشرف لتأكيد أن الخطوة صحيحة.'
              : 'أدخل رمز المشرف للمحاولة مرة أخرى.',
        );
        if (!verified || !mounted) return;
      }

      final hint = correct ? '' : (_session.currentStep?.checkPrompt ?? '');
      _manualCoordinator.submitDecision(correct: correct, hint: hint);
    } finally {
      _confirmingPin = false;
    }
  }

  bool _isCaregiverMenuAvailable(GuidedStepPhase phase) {
    return phase == GuidedStepPhase.watch ||
        phase == GuidedStepPhase.doing ||
        phase == GuidedStepPhase.checking ||
        phase == GuidedStepPhase.retry;
  }

  Future<void> _openCaregiverMenu() async {
    if (_openingCaregiverMenu || !_isCaregiverMenuAvailable(_session.phase)) {
      return;
    }
    _openingCaregiverMenu = true;
    try {
      final palette = context.colors;
      final textTheme = Theme.of(context).textTheme;

      final selected = await showModalBottomSheet<_CaregiverMenuAction>(
        context: context,
        backgroundColor: palette.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppSpacing.radiusStage),
          ),
        ),
        builder: (sheetContext) {
          return SafeArea(
            child: Padding(
              key: const Key('guided_caregiver_menu_sheet'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                AppSpacing.md,
                AppSpacing.lg,
                AppSpacing.lg,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'خيارات المشرف',
                    style: textTheme.titleLarge,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  BigButton(
                    key: const Key('caregiver_menu_confirm_option'),
                    label: 'تأكيد الخطوة',
                    icon: Icons.check_circle_outline_rounded,
                    variant: BigButtonVariant.primary,
                    onPressed: () => Navigator.of(
                      sheetContext,
                    ).pop(_CaregiverMenuAction.confirmStep),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  BigButton(
                    key: const Key('caregiver_menu_retry_option'),
                    label: 'نحاول مرة أخرى',
                    icon: Icons.refresh_rounded,
                    variant: BigButtonVariant.secondary,
                    onPressed: () => Navigator.of(
                      sheetContext,
                    ).pop(_CaregiverMenuAction.retryStep),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  BigButton(
                    key: const Key('caregiver_menu_skip_option'),
                    label: 'تخطي الفحص',
                    icon: Icons.fast_forward_rounded,
                    variant: BigButtonVariant.secondary,
                    onPressed: () => Navigator.of(
                      sheetContext,
                    ).pop(_CaregiverMenuAction.skipCheck),
                  ),
                ],
              ),
            ),
          );
        },
      );

      if (selected == null || !mounted) return;

      final isChildMode = ref.read(childModeProvider);
      if (isChildMode) {
        final subtitle = switch (selected) {
          _CaregiverMenuAction.confirmStep =>
            'أدخل رمز المشرف لتأكيد أن الخطوة صحيحة.',
          _CaregiverMenuAction.retryStep =>
            'أدخل رمز المشرف للمحاولة مرة أخرى.',
          _CaregiverMenuAction.skipCheck =>
            'أدخل رمز المشرف لتخطي الفحص لهذه الخطوة.',
        };
        final verified = await showCaregiverPinVerificationDialog(
          context,
          subtitle: subtitle,
        );
        if (!verified || !mounted) return;
      } else if (selected == _CaregiverMenuAction.skipCheck) {
        final confirmed = await _confirmCaregiverSkipDialog();
        if (!confirmed || !mounted) return;
      }

      // Cancel any in-progress capture and release camera before transitioning.
      _cameraEpoch++;
      await _cameraLifecycle.deactivate();
      if (!mounted) return;

      switch (selected) {
        case _CaregiverMenuAction.confirmStep:
          _sessionNotifier.confirmStepManually();
        case _CaregiverMenuAction.retryStep:
          _sessionNotifier.retryStepManually();
        case _CaregiverMenuAction.skipCheck:
          _sessionNotifier.skipCurrentStep();
      }
    } finally {
      _openingCaregiverMenu = false;
    }
  }

  Future<bool> _confirmCaregiverSkipDialog() async {
    final palette = context.colors;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('caregiver_skip_confirm_dialog'),
          backgroundColor: palette.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            side: BorderSide(color: palette.line),
          ),
          title: const Text('تخطي الفحص'),
          content: const Text(
            'هل تريد تخطي الفحص لهذه الخطوة والانتقال لشاشة الإنجاز؟',
          ),
          actions: [
            TextButton(
              key: const Key('caregiver_skip_cancel_button'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              key: const Key('caregiver_skip_confirm_button'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: palette.primary,
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
              child: const Text('تخطي الفحص'),
            ),
          ],
        );
      },
    );
    return confirmed == true;
  }

  void _exitSession() {
    _videoGeneration++;
    _cameraEpoch++;
    _manualCoordinator.cancelPending();
    unawaited(_disposeVideoController());
    unawaited(_setWakeLock(false, force: true));
    unawaited(_cameraLifecycle.deactivate());

    final callback = widget.onExit;
    if (callback != null) {
      callback();
    } else {
      context.pop();
    }
  }

  void _completeSession() {
    _videoGeneration++;
    _cameraEpoch++;
    _manualCoordinator.cancelPending();
    unawaited(_disposeVideoController());
    unawaited(_setWakeLock(false, force: true));
    unawaited(_cameraLifecycle.deactivate());

    final callback = widget.onCompleted;
    if (callback != null) {
      callback();
    } else {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<GuidedStepSessionState>(
      guidedStepSessionProvider(widget.skill),
      _onSessionChanged,
    );

    final session = ref.watch(guidedStepSessionProvider(widget.skill));
    final palette = context.colors;

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.pageHorizontal,
            AppSpacing.sm,
            AppSpacing.pageHorizontal,
            AppSpacing.md,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(context, session),
              const SizedBox(height: AppSpacing.sm),
              StepProgressBar(
                key: const Key('guided_progress_bar'),
                currentStep: session.progressCompletedSteps,
                totalSteps: session.totalSteps,
              ),
              const SizedBox(height: AppSpacing.md),
              Expanded(
                child: switch (session.phase) {
                  GuidedStepPhase.watch => _buildWatchPhase(context, session),
                  GuidedStepPhase.doing => _buildDoingPhase(context, session),
                  GuidedStepPhase.checking =>
                    _buildCheckingPhase(context, session),
                  GuidedStepPhase.correct =>
                    _buildCorrectPhase(context, session),
                  GuidedStepPhase.retry => _buildRetryPhase(context, session),
                  GuidedStepPhase.done => _buildDonePhase(context),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, GuidedStepSessionState session) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final title =
        session.skill.title.isNotEmpty ? session.skill.title : 'الوضع الإرشادي';
    final displayStep = (session.currentStepIndex + 1).clamp(
      1,
      session.totalSteps > 0 ? session.totalSteps : 1,
    );

    return Row(
      children: [
        _GuidedCloseButton(onPressed: _exitSession),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            title,
            style: textTheme.titleLarge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Container(
          key: const Key('guided_step_counter'),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: palette.soft,
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          ),
          child: Text(
            'الخطوة $displayStep من ${session.totalSteps}',
            style: textTheme.labelMedium?.copyWith(
              color: palette.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (_isCaregiverMenuAvailable(session.phase)) ...[
          const SizedBox(width: AppSpacing.xs),
          _GuidedCaregiverMenuButton(onPressed: _openCaregiverMenu),
        ],
      ],
    );
  }

  Widget _buildWatchPhase(
    BuildContext context,
    GuidedStepSessionState session,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final step = session.currentStep;
    final stepCaption = step != null && step.text.isNotEmpty
        ? step.text
        : 'الخطوة ${session.currentStepIndex + 1}';

    final controlsEnabled =
        !_videoLoading && !_videoHasError && _videoController?.isInitialized == true;
    final isPlaying = controlsEnabled && _videoController!.isPlaying;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape =
            constraints.maxWidth > constraints.maxHeight &&
            constraints.maxWidth >= 560;

        final controls = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: _GuidedControlButton(
                    key: const Key('guided_replay_button'),
                    label: 'إعادة',
                    icon: Icons.replay_rounded,
                    onPressed: controlsEnabled ? _replayVideo : null,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: _GuidedControlButton(
                    key: const Key('guided_slow_motion_button'),
                    label: 'ببطء 0.5x',
                    icon: Icons.slow_motion_video_rounded,
                    highlighted: session.isSlowMotion,
                    onPressed: _sessionNotifier.toggleSlowMotion,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              key: const Key('guided_ready_button'),
              label: 'أنا جاهز، دوري الآن',
              icon: Icons.arrow_back_rounded,
              variant: BigButtonVariant.primary,
              onPressed: _sessionNotifier.startDoing,
            ),
          ],
        );

        if (isLandscape) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 6,
                child: _buildVideoStage(context, isPlaying: isPlaying),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 4,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        stepCaption,
                        style: textTheme.titleMedium,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      controls,
                    ],
                  ),
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: _buildVideoStage(context, isPlaying: isPlaying),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              stepCaption,
              style: textTheme.titleMedium,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: AppSpacing.md),
            controls,
          ],
        );
      },
    );
  }

  Widget _buildVideoStage(BuildContext context, {required bool isPlaying}) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    if (_videoLoading) {
      return Container(
        decoration: BoxDecoration(
          color: palette.soft,
          borderRadius: BorderRadius.circular(AppSpacing.radiusStage),
          border: Border.all(color: palette.line),
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: palette.primary),
            const SizedBox(height: AppSpacing.md),
            Text('جارٍ تحميل الفيديو...', style: textTheme.bodyLarge),
          ],
        ),
      );
    }

    if (_videoHasError ||
        _videoController == null ||
        !_videoController!.isInitialized) {
      // Calm retry state reused from 5c.
      return Container(
        key: const Key('guided_video_error_card'),
        padding: const EdgeInsets.all(AppSpacing.lg),
        decoration: BoxDecoration(
          color: palette.sunSoft,
          borderRadius: BorderRadius.circular(AppSpacing.radiusStage),
          border: Border.all(color: palette.sun, width: 1.5),
        ),
        alignment: Alignment.center,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('💛', style: TextStyle(fontSize: 44)),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'تعذّر تشغيل الفيديو الآن',
                style: textTheme.titleLarge?.copyWith(color: palette.sunInk),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
                style: textTheme.bodyMedium?.copyWith(color: palette.sunInk),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              BigButton(
                key: const Key('guided_video_retry_button'),
                label: 'إعادة المحاولة',
                icon: Icons.refresh_rounded,
                expanded: false,
                onPressed: () =>
                    unawaited(_enterWatchPhase(_session.currentStepIndex)),
              ),
            ],
          ),
        ),
      );
    }

    final controller = _videoController!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppSpacing.radiusStage),
      child: Container(
        color: const Color(0xFF1A2E33),
        alignment: Alignment.center,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Center(
              child: AspectRatio(
                aspectRatio: controller.aspectRatio,
                child: controller.buildView(context),
              ),
            ),
            PositionedDirectional(
              bottom: AppSpacing.sm,
              end: AppSpacing.sm,
              child: Material(
                color: palette.card.withValues(alpha: 0.92),
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const Key('guided_video_play_pause_button'),
                  onTap: _togglePlayPause,
                  child: SizedBox(
                    width: AppSpacing.minTouchTarget,
                    height: AppSpacing.minTouchTarget,
                    child: Icon(
                      isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: palette.ink,
                      size: 30,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDoingPhase(
    BuildContext context,
    GuidedStepSessionState session,
  ) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final step = session.currentStep;
    final stepCaption = step != null && step.text.isNotEmpty
        ? step.text
        : 'الخطوة ${session.currentStepIndex + 1}';

    if (_doingCameraState == _DoingCameraSubState.checkingPermission ||
        _doingCameraState == _DoingCameraSubState.idle) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: palette.primary),
            const SizedBox(height: AppSpacing.md),
            Text('جارٍ تجهيز الكاميرا...', style: textTheme.bodyLarge),
          ],
        ),
      );
    }

    if (_doingCameraState == _DoingCameraSubState.showingPermissionPrompt ||
        _doingCameraState == _DoingCameraSubState.showingCameraUnavailable) {
      final isUnavailable =
          _doingCameraState == _DoingCameraSubState.showingCameraUnavailable;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CameraPermissionPage(
              showAppBar: false,
              initialCameraFailed: isUnavailable,
              onCameraReady: _onPermissionGrantedInDoing,
              onRetryCamera: isUnavailable ? _retryOpeningCamera : null,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          BigButton(
            key: const Key('guided_camera_manual_fallback_button'),
            label: 'تأكيد الخطوة من المشرف (يدويًا)',
            icon: Icons.volunteer_activism_rounded,
            variant: BigButtonVariant.secondary,
            onPressed: _proceedWithManualFallback,
          ),
        ],
      );
    }

    final cameraService = ref.watch(cameraServiceProvider);
    final frame = CameraFrame(
      controller: cameraService.controller,
      isActive: cameraService.isOpen,
      previewOverride: cameraService.isOpen ? widget.cameraPreviewOverride : null,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape =
            constraints.maxWidth > constraints.maxHeight &&
            constraints.maxWidth >= 560;

        final actionPanel = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            AppCard(
              child: Text(
                stepCaption,
                style: textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              key: const Key('guided_finish_step_button'),
              label: _capturingFrame ? 'لحظة…' : 'أنهيت الخطوة',
              emoji: '✋',
              variant: BigButtonVariant.sun,
              onPressed: _capturingFrame ? null : _finishDoingStep,
            ),
          ],
        );

        if (isLandscape) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(flex: 6, child: frame),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                flex: 4,
                child: Center(
                  child: SingleChildScrollView(child: actionPanel),
                ),
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: frame),
            const SizedBox(height: AppSpacing.sm),
            actionPanel,
          ],
        );
      },
    );
  }

  Widget _buildCheckingPhase(
    BuildContext context,
    GuidedStepSessionState session,
  ) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final step = session.currentStep;
    final isChildMode = ref.watch(childModeProvider);
    final showManualPanel = _manualCoordinator.hasPendingRequest;
    final aiFallbackMessage = session.caregiverFallbackMessage.isNotEmpty
        ? session.caregiverFallbackMessage
        : AiStepCheckConfig.defaultFallbackMessage;

    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: CircularProgressIndicator(
                    strokeWidth: 7,
                    color: palette.primary,
                    backgroundColor: palette.soft,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'لحظة، نتأكد…',
                style: textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'ننظر إلى ما فعلته',
                style: textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              if (session.cameraFallbackActive) ...[
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  key: const Key('guided_camera_fallback_banner'),
                  backgroundColor: palette.sunSoft,
                  borderColor: palette.sun,
                  child: Text(
                    'الكاميرا غير متاحة الآن، ويمكن للمشرف تأكيد الخطوة يدويًا بكل هدوء.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: palette.sunInk,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              if (session.aiFallbackActive) ...[
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  key: const Key('guided_ai_fallback_banner'),
                  backgroundColor: palette.sunSoft,
                  borderColor: palette.sun,
                  child: Text(
                    aiFallbackMessage,
                    style: textTheme.bodyMedium?.copyWith(
                      color: palette.sunInk,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              if (showManualPanel) ...[
                const SizedBox(height: AppSpacing.lg),
                AppCard(
                  key: const Key('guided_manual_confirmation_panel'),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            isChildMode
                                ? Icons.lock_outline_rounded
                                : Icons.verified_user_outlined,
                            color: palette.primary,
                            size: 22,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          Text(
                            'تأكيد المشرف',
                            style: textTheme.titleMedium,
                          ),
                        ],
                      ),
                      if (step != null && step.checkPrompt.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          step.checkPrompt,
                          style: textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      if (isChildMode) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'يتطلب التأكيد رمز المشرف.',
                          style: textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.md),
                      BigButton(
                        key: const Key('guided_manual_correct_button'),
                        label: 'صحيحة',
                        icon: Icons.check_rounded,
                        variant: BigButtonVariant.primary,
                        onPressed: () =>
                            unawaited(_handleCaregiverDecision(correct: true)),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      BigButton(
                        key: const Key('guided_manual_retry_button'),
                        label: 'نحاول مرة أخرى',
                        icon: Icons.refresh_rounded,
                        variant: BigButtonVariant.secondary,
                        onPressed: () =>
                            unawaited(_handleCaregiverDecision(correct: false)),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCorrectPhase(
    BuildContext context,
    GuidedStepSessionState session,
  ) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '🌟',
                style: TextStyle(fontSize: 84),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'أحسنت!',
                style: textTheme.headlineLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'نجحت في هذه الخطوة',
                style: textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xl),
              BigButton(
                key: const Key('guided_next_step_button'),
                label: 'الخطوة التالية',
                icon: Icons.arrow_back_rounded,
                variant: BigButtonVariant.primary,
                onPressed: _sessionNotifier.nextStep,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRetryPhase(
    BuildContext context,
    GuidedStepSessionState session,
  ) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final stepHint = session.currentStep?.checkPrompt.trim() ?? '';
    final hint = session.lastHint.isNotEmpty ? session.lastHint : stepHint;

    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '💛',
                style: TextStyle(fontSize: 72),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'لنحاول مرة أخرى',
                style: textTheme.headlineMedium,
                textAlign: TextAlign.center,
              ),
              if (hint.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  key: const Key('guided_retry_hint_card'),
                  backgroundColor: palette.sunSoft,
                  borderColor: palette.sun,
                  child: Text(
                    'تلميح: $hint',
                    style: textTheme.bodyLarge?.copyWith(
                      color: palette.sunInk,
                      fontWeight: FontWeight.w600,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.lg),
              BigButton(
                key: const Key('guided_watch_again_button'),
                label: 'شاهد الخطوة',
                icon: Icons.replay_rounded,
                variant: BigButtonVariant.primary,
                onPressed: _sessionNotifier.watchAgain,
              ),
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                key: const Key('guided_try_directly_button'),
                label: 'جرّب مباشرة',
                icon: Icons.camera_front_rounded,
                variant: BigButtonVariant.secondary,
                onPressed: _sessionNotifier.retryDirectly,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDonePhase(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Center(
      child: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '🏆',
                style: TextStyle(fontSize: 92),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'أنهيت كل الخطوات!',
                style: textTheme.headlineLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'حصلت على ملصق جديد',
                style: textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.sm),
              const Text(
                '⭐⭐⭐',
                style: TextStyle(fontSize: 40),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xl),
              BigButton(
                key: const Key('guided_done_button'),
                label: widget.completeButtonLabel ?? 'تم',
                icon: Icons.check_rounded,
                variant: BigButtonVariant.primary,
                onPressed: _completeSession,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GuidedCloseButton extends StatelessWidget {
  const _GuidedCloseButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Tooltip(
      message: 'رجوع',
      child: Material(
        key: const Key('guided_close_button'),
        color: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: SizedBox(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            child: Icon(
              Icons.close_rounded,
              color: palette.ink,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }
}

class _GuidedCaregiverMenuButton extends StatelessWidget {
  const _GuidedCaregiverMenuButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Tooltip(
      message: 'خيارات المشرف',
      child: Material(
        key: const Key('guided_caregiver_menu_button'),
        color: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          borderRadius: radius,
          child: SizedBox(
            width: AppSpacing.minTouchTarget,
            height: AppSpacing.minTouchTarget,
            child: Icon(
              Icons.more_horiz_rounded,
              color: palette.mute,
              size: 26,
            ),
          ),
        ),
      ),
    );
  }
}

class _GuidedControlButton extends StatelessWidget {
  const _GuidedControlButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.highlighted = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final background = highlighted ? palette.sunSoft : palette.soft;
    final foreground = highlighted ? palette.sunInk : palette.ink;
    final borderColor = highlighted ? palette.sun : palette.line;

    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        elevation: 0,
        shadowColor: Colors.transparent,
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: background.withValues(alpha: 0.45),
        disabledForegroundColor: foreground.withValues(alpha: 0.55),
        minimumSize: const Size(0, AppSpacing.minTouchTarget),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusButton),
          side: BorderSide(color: borderColor, width: highlighted ? 1.5 : 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              label,
              style: textTheme.labelLarge?.copyWith(color: foreground),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
