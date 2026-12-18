import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../../core/widgets/step_progress_bar.dart';
import '../data/skill.dart';
import '../state/skills_providers.dart';
import 'skill_video_controller.dart';

/// Full-screen plain video player that plays a skill's step videos in order.
class SkillVideoPlayerPage extends ConsumerWidget {
  const SkillVideoPlayerPage({
    super.key,
    required this.skillId,
    this.onCompleted,
    this.onExit,
    this.completeButtonLabel,
  });

  final String skillId;
  final VoidCallback? onCompleted;
  final VoidCallback? onExit;
  final String? completeButtonLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final skillAsync = ref.watch(skillByIdProvider(skillId));

    return skillAsync.when(
      loading: () => Scaffold(
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(color: palette.primary),
                const SizedBox(height: AppSpacing.md),
                Text('جارٍ تجهيز الفيديو...', style: textTheme.bodyMedium),
              ],
            ),
          ),
        ),
      ),
      error: (_, _) => Scaffold(
        appBar: AppBar(title: const Text('مشغّل الفيديو')),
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
            appBar: AppBar(title: const Text('مشغّل الفيديو')),
            body: SafeArea(
              child: EmptyState(
                emoji: '🎬',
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
            appBar: AppBar(
              title: Text(
                skill.title.isNotEmpty ? skill.title : 'مشغّل الفيديو',
              ),
            ),
            body: SafeArea(
              child: EmptyState(
                emoji: '🎬',
                title: 'لا توجد خطوات فيديو لهذه المهارة بعد',
                subtitle: 'يمكنك المتابعة الآن.',
                actionLabel: completeButtonLabel ?? 'تم',
                onAction: onCompleted ?? () => context.pop(),
              ),
            ),
          );
        }

        return _SkillStepsVideoPlayer(
          key: ValueKey<String>(skill.id),
          skill: skill,
          onCompleted: onCompleted,
          onExit: onExit,
          completeButtonLabel: completeButtonLabel,
        );
      },
    );
  }
}

class _SkillStepsVideoPlayer extends ConsumerStatefulWidget {
  const _SkillStepsVideoPlayer({
    super.key,
    required this.skill,
    this.onCompleted,
    this.onExit,
    this.completeButtonLabel,
  });

  final Skill skill;
  final VoidCallback? onCompleted;
  final VoidCallback? onExit;
  final String? completeButtonLabel;

  @override
  ConsumerState<_SkillStepsVideoPlayer> createState() =>
      _SkillStepsVideoPlayerState();
}

class _SkillStepsVideoPlayerState
    extends ConsumerState<_SkillStepsVideoPlayer> {
  int _currentStepIndex = 0;
  SkillVideoController? _controller;
  bool _isLoading = true;
  bool _hasLoadError = false;
  bool _isSlowMotion = false;
  bool _isAllCompleted = false;
  bool _handlingStepCompletion = false;
  bool _wakeLockActive = false;
  int _loadGeneration = 0;

  late final ScreenWakeLock _wakeLock;

  List<SkillStep> get _steps => widget.skill.steps;

  bool get _isLastStep => _currentStepIndex >= _steps.length - 1;

  SkillStep get _currentStep => _steps[_currentStepIndex];

  @override
  void initState() {
    super.initState();
    _wakeLock = ref.read(screenWakeLockProvider);
    unawaited(_loadStep(0));
  }

  @override
  void didUpdateWidget(covariant _SkillStepsVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.skill.steps != widget.skill.steps) {
      final safeIndex = _currentStepIndex.clamp(0, _steps.length - 1);
      final oldUrl = oldWidget.skill.steps.length > safeIndex
          ? oldWidget.skill.steps[safeIndex].videoUrl
          : null;
      final newUrl = _steps[safeIndex].videoUrl;
      if (safeIndex != _currentStepIndex || oldUrl != newUrl) {
        unawaited(_loadStep(safeIndex));
      }
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    unawaited(_disposeActiveController());
    unawaited(_setWakeLock(false, force: true));
    super.dispose();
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
    final isPlaying = _controller != null &&
        _controller!.isInitialized &&
        _controller!.isPlaying &&
        !_hasLoadError;
    unawaited(_setWakeLock(isPlaying));
  }

  Future<void> _disposeActiveController() async {
    final previous = _controller;
    _controller = null;
    if (previous != null) {
      previous.removeListener(_onControllerUpdated);
      await previous.disposeController();
    }
  }

  Future<void> _loadStep(int index) async {
    final generation = ++_loadGeneration;
    _handlingStepCompletion = false;

    if (mounted) {
      setState(() {
        _currentStepIndex = index;
        _isLoading = true;
        _hasLoadError = false;
        _isAllCompleted = false;
      });
    } else {
      _currentStepIndex = index;
      _isLoading = true;
      _hasLoadError = false;
      _isAllCompleted = false;
    }

    await _setWakeLock(false);
    await _disposeActiveController();

    if (!mounted || generation != _loadGeneration) return;

    final source = resolveSkillVideoSource(_steps[index].videoUrl);
    if (source == null) {
      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
      return;
    }

    final factory = ref.read(skillVideoControllerFactoryProvider);
    final controller = factory(source);

    try {
      await controller.initialize();
      if (!mounted || generation != _loadGeneration) {
        await controller.disposeController();
        return;
      }

      if (controller.hasError) {
        await controller.disposeController();
        setState(() {
          _isLoading = false;
          _hasLoadError = true;
        });
        return;
      }

      _controller = controller;
      controller.addListener(_onControllerUpdated);

      await controller.setPlaybackSpeed(_isSlowMotion ? 0.5 : 1.0);
      await controller.play();

      if (!mounted || generation != _loadGeneration) {
        return;
      }

      setState(() {
        _isLoading = false;
        _hasLoadError = false;
      });
      _syncWakeLock();
    } catch (_) {
      await controller.disposeController();
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _hasLoadError = true;
      });
      await _setWakeLock(false);
    }
  }

  void _onControllerUpdated() {
    final controller = _controller;
    if (!mounted || controller == null) return;

    if (controller.hasError) {
      unawaited(_setWakeLock(false));
      if (!_hasLoadError) {
        setState(() {
          _isLoading = false;
          _hasLoadError = true;
        });
      }
      return;
    }

    _syncWakeLock();

    if (controller.isCompleted && !_handlingStepCompletion) {
      _handlingStepCompletion = true;
      if (!_isLastStep) {
        unawaited(_loadStep(_currentStepIndex + 1));
        return;
      }
      unawaited(_setWakeLock(false));
      setState(() {
        _isAllCompleted = true;
      });
      return;
    }

    setState(() {});
  }

  Future<void> _togglePlayPause() async {
    final controller = _controller;
    if (controller == null || !controller.isInitialized || _hasLoadError) {
      return;
    }

    if (controller.isPlaying) {
      await controller.pause();
    } else {
      if (controller.isCompleted || _isAllCompleted) {
        _handlingStepCompletion = false;
        if (_isAllCompleted && mounted) {
          setState(() => _isAllCompleted = false);
        }
        await controller.seekTo(Duration.zero);
      }
      await controller.setPlaybackSpeed(_isSlowMotion ? 0.5 : 1.0);
      await controller.play();
    }
    _syncWakeLock();
    if (mounted) setState(() {});
  }

  Future<void> _replay() async {
    final controller = _controller;
    if (controller == null || !controller.isInitialized || _hasLoadError) {
      return;
    }

    _handlingStepCompletion = false;
    if (_isAllCompleted && mounted) {
      setState(() => _isAllCompleted = false);
    }
    await controller.seekTo(Duration.zero);
    await controller.setPlaybackSpeed(_isSlowMotion ? 0.5 : 1.0);
    await controller.play();
    _syncWakeLock();
    if (mounted) setState(() {});
  }

  Future<void> _toggleSlowMotion() async {
    final nextSlow = !_isSlowMotion;
    setState(() => _isSlowMotion = nextSlow);

    final controller = _controller;
    if (controller != null && controller.isInitialized && !_hasLoadError) {
      await controller.setPlaybackSpeed(nextSlow ? 0.5 : 1.0);
    }
  }

  void _nextStep() {
    if (!_isLastStep) {
      unawaited(_loadStep(_currentStepIndex + 1));
    }
  }

  void _retryCurrentStep() {
    unawaited(_loadStep(_currentStepIndex));
  }

  void _exit() {
    final callback = widget.onExit;
    if (callback != null) {
      callback();
    } else {
      context.pop();
    }
  }

  void _complete() {
    final callback = widget.onCompleted;
    if (callback != null) {
      callback();
    } else {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;

    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isLandscape =
                constraints.maxWidth > constraints.maxHeight &&
                constraints.maxWidth >= 560;

            if (isLandscape) {
              return _buildLandscapeLayout(context);
            }
            return _buildPortraitLayout(context);
          },
        ),
      ),
    );
  }

  Widget _buildPortraitLayout(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final stepCaption = _currentStep.text.isNotEmpty
        ? _currentStep.text
        : 'الخطوة ${_currentStepIndex + 1}';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        AppSpacing.sm,
        AppSpacing.pageHorizontal,
        AppSpacing.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopBar(context),
          const SizedBox(height: AppSpacing.sm),
          StepProgressBar(
            currentStep: _currentStepIndex + 1,
            totalSteps: _steps.length,
          ),
          const SizedBox(height: AppSpacing.md),
          Expanded(
            child: _buildVideoStage(context),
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
          _buildControlRow(context),
          const SizedBox(height: AppSpacing.sm),
          _buildFooterAction(context),
        ],
      ),
    );
  }

  Widget _buildLandscapeLayout(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final stepCaption = _currentStep.text.isNotEmpty
        ? _currentStep.text
        : 'الخطوة ${_currentStepIndex + 1}';

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: 6,
            child: _buildVideoStage(context),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            flex: 4,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildTopBar(context),
                  const SizedBox(height: AppSpacing.sm),
                  StepProgressBar(
                    currentStep: _currentStepIndex + 1,
                    totalSteps: _steps.length,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    stepCaption,
                    style: textTheme.titleMedium,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppSpacing.md),
                  _buildControlColumn(context),
                  const SizedBox(height: AppSpacing.sm),
                  _buildFooterAction(context),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final title =
        widget.skill.title.isNotEmpty ? widget.skill.title : 'مشغّل الفيديو';

    return Row(
      children: [
        _ClosePlayerButton(onPressed: _exit),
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
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: palette.soft,
            borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
          ),
          child: Text(
            'الخطوة ${_currentStepIndex + 1} من ${_steps.length}',
            style: textTheme.labelMedium?.copyWith(
              color: palette.ink,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVideoStage(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    if (_isLoading) {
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

    if (_hasLoadError || _controller == null || !_controller!.isInitialized) {
      return Container(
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
                label: 'إعادة المحاولة',
                icon: Icons.refresh_rounded,
                expanded: false,
                onPressed: _retryCurrentStep,
              ),
            ],
          ),
        ),
      );
    }

    final controller = _controller!;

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
            if (_isAllCompleted)
              Positioned(
                bottom: AppSpacing.md,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.xs,
                  ),
                  decoration: BoxDecoration(
                    color: palette.sunSoft,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                    border: Border.all(color: palette.sun, width: 1.5),
                  ),
                  child: Text(
                    '🌟 أحسنت! أنهيت كل الخطوات',
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.sunInk,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlRow(BuildContext context) {
    final controlsEnabled =
        !_isLoading && !_hasLoadError && _controller?.isInitialized == true;
    final isPlaying = controlsEnabled && _controller!.isPlaying;

    return Row(
      children: [
        Expanded(
          child: _PlayerControlButton(
            key: const Key('video_play_pause_button'),
            label: isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
            icon: isPlaying
                ? Icons.pause_rounded
                : Icons.play_arrow_rounded,
            highlighted: isPlaying,
            isPrimary: true,
            onPressed: controlsEnabled ? _togglePlayPause : null,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: _PlayerControlButton(
            key: const Key('video_replay_button'),
            label: 'إعادة',
            icon: Icons.replay_rounded,
            onPressed: controlsEnabled ? _replay : null,
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(
          child: _PlayerControlButton(
            key: const Key('video_slow_motion_button'),
            label: 'ببطء 0.5x',
            icon: Icons.slow_motion_video_rounded,
            highlighted: _isSlowMotion,
            onPressed: _toggleSlowMotion,
          ),
        ),
      ],
    );
  }

  Widget _buildControlColumn(BuildContext context) {
    final controlsEnabled =
        !_isLoading && !_hasLoadError && _controller?.isInitialized == true;
    final isPlaying = controlsEnabled && _controller!.isPlaying;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PlayerControlButton(
          key: const Key('video_play_pause_button'),
          label: isPlaying ? 'إيقاف مؤقت' : 'تشغيل',
          icon: isPlaying
              ? Icons.pause_rounded
              : Icons.play_arrow_rounded,
          highlighted: isPlaying,
          isPrimary: true,
          onPressed: controlsEnabled ? _togglePlayPause : null,
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: _PlayerControlButton(
                key: const Key('video_replay_button'),
                label: 'إعادة',
                icon: Icons.replay_rounded,
                onPressed: controlsEnabled ? _replay : null,
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: _PlayerControlButton(
                key: const Key('video_slow_motion_button'),
                label: 'ببطء 0.5x',
                icon: Icons.slow_motion_video_rounded,
                highlighted: _isSlowMotion,
                onPressed: _toggleSlowMotion,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFooterAction(BuildContext context) {
    if (_isLastStep || _isAllCompleted) {
      return BigButton(
        key: const Key('video_done_button'),
        label: widget.completeButtonLabel ?? 'تم',
        icon: Icons.check_rounded,
        variant: _isAllCompleted
            ? BigButtonVariant.sun
            : BigButtonVariant.primary,
        onPressed: _complete,
      );
    }

    return BigButton(
      key: const Key('video_next_step_button'),
      label: 'الخطوة التالية',
      icon: Icons.skip_next_rounded,
      variant: BigButtonVariant.secondary,
      onPressed: _nextStep,
    );
  }
}

class _ClosePlayerButton extends StatelessWidget {
  const _ClosePlayerButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Tooltip(
      message: 'رجوع',
      child: Material(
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

class _PlayerControlButton extends StatelessWidget {
  const _PlayerControlButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.highlighted = false,
    this.isPrimary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool highlighted;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    final Color background;
    final Color foreground;
    final BorderSide borderSide;

    if (isPrimary) {
      background = palette.primary;
      foreground = palette.onPrimary;
      borderSide = BorderSide.none;
    } else if (highlighted) {
      background = palette.sunSoft;
      foreground = palette.sunInk;
      borderSide = BorderSide(color: palette.sun, width: 2);
    } else {
      background = palette.soft;
      foreground = palette.ink;
      borderSide = BorderSide(color: palette.line);
    }

    return ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        elevation: 0,
        shadowColor: Colors.transparent,
        backgroundColor: background,
        foregroundColor: foreground,
        disabledBackgroundColor: background.withValues(alpha: 0.45),
        disabledForegroundColor: foreground.withValues(alpha: 0.55),
        minimumSize: const Size(
          AppSpacing.minTouchTarget,
          AppSpacing.buttonHeight,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusButton),
          side: borderSide,
        ),
        textStyle: textTheme.labelMedium?.copyWith(
          fontSize: 15,
          fontWeight: FontWeight.w800,
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22),
          const SizedBox(width: AppSpacing.xxs + 2),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
