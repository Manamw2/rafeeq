import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../data/camera_permission_service.dart';
import '../state/camera_providers.dart';

enum _PermissionScreenPhase {
  rationale,
  denied,
  cameraUnavailable,
  ready,
}

/// Calm, autism-friendly camera permission and availability screen.
///
/// Always uses reassuring Arabic wording without red or error language.
class CameraPermissionPage extends ConsumerStatefulWidget {
  const CameraPermissionPage({
    super.key,
    this.onCameraReady,
    this.onRetryCamera,
    this.showAppBar = true,
    this.initialCameraFailed = false,
    this.autoProceedIfGranted = true,
  });

  /// Called once camera permission is granted and a front camera is available.
  final VoidCallback? onCameraReady;

  /// Optional custom retry handler when the camera is missing or failed to open.
  final Future<bool> Function()? onRetryCamera;

  /// Whether to render a standalone [AppBar]. Set `false` when embedded.
  final bool showAppBar;

  /// Starts directly in the calm "camera missing or failed" state.
  final bool initialCameraFailed;

  /// Automatically checks permission status on mount and proceeds if already
  /// granted. Set `false` to always display the privacy explanation first.
  final bool autoProceedIfGranted;

  @override
  ConsumerState<CameraPermissionPage> createState() =>
      _CameraPermissionPageState();
}

class _CameraPermissionPageState extends ConsumerState<CameraPermissionPage>
    with WidgetsBindingObserver {
  static const String privacyExplanation =
      'الكاميرا تشتغل فقط وقت دورك في الخطوة، ولا نحفظ أي صور';

  late _PermissionScreenPhase _phase;
  bool _busy = false;
  bool _waitingForSettingsReturn = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _phase = widget.initialCameraFailed
        ? _PermissionScreenPhase.cameraUnavailable
        : _PermissionScreenPhase.rationale;
    if (!widget.initialCameraFailed && widget.autoProceedIfGranted) {
      unawaited(_checkInitialStatus());
    }
  }

  @override
  void didUpdateWidget(covariant CameraPermissionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialCameraFailed && !oldWidget.initialCameraFailed) {
      setState(() {
        _phase = _PermissionScreenPhase.cameraUnavailable;
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waitingForSettingsReturn) {
      _waitingForSettingsReturn = false;
      unawaited(_recheckAfterSettings());
    }
  }

  Future<void> _checkInitialStatus() async {
    final permissionService = ref.read(cameraPermissionServiceProvider);
    final status = await permissionService.checkStatus();
    if (!mounted) return;

    switch (status) {
      case CameraPermissionStatus.notDetermined:
        return;
      case CameraPermissionStatus.granted:
        await _verifyFrontCameraAndProceed();
      case CameraPermissionStatus.denied:
      case CameraPermissionStatus.permanentlyDenied:
        setState(() {
          _phase = _PermissionScreenPhase.denied;
        });
      case CameraPermissionStatus.unsupported:
        setState(() {
          _phase = _PermissionScreenPhase.cameraUnavailable;
        });
    }
  }

  Future<void> _recheckAfterSettings() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final status =
          await ref.read(cameraPermissionServiceProvider).checkStatus();
      if (!mounted) return;
      if (status == CameraPermissionStatus.granted) {
        await _verifyFrontCameraAndProceed();
      } else if (status == CameraPermissionStatus.unsupported) {
        setState(() {
          _phase = _PermissionScreenPhase.cameraUnavailable;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _requestCameraPermission() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final status =
          await ref.read(cameraPermissionServiceProvider).requestPermission();
      if (!mounted) return;

      switch (status) {
        case CameraPermissionStatus.granted:
          await _verifyFrontCameraAndProceed();
        case CameraPermissionStatus.denied:
        case CameraPermissionStatus.permanentlyDenied:
          setState(() {
            _phase = _PermissionScreenPhase.denied;
          });
        case CameraPermissionStatus.notDetermined:
          setState(() {
            _phase = _PermissionScreenPhase.rationale;
          });
        case CameraPermissionStatus.unsupported:
          setState(() {
            _phase = _PermissionScreenPhase.cameraUnavailable;
          });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = _PermissionScreenPhase.cameraUnavailable;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _verifyFrontCameraAndProceed() async {
    final cameraService = ref.read(cameraServiceProvider);
    if (!cameraService.isSupported) {
      if (mounted) {
        setState(() {
          _phase = _PermissionScreenPhase.cameraUnavailable;
        });
      }
      return;
    }

    try {
      final frontCamera = await cameraService.availableFrontCamera();
      if (!mounted) return;

      if (frontCamera == null) {
        setState(() {
          _phase = _PermissionScreenPhase.cameraUnavailable;
        });
        return;
      }

      setState(() {
        _phase = _PermissionScreenPhase.ready;
      });
      widget.onCameraReady?.call();
    } catch (_) {
      if (mounted) {
        setState(() {
          _phase = _PermissionScreenPhase.cameraUnavailable;
        });
      }
    }
  }

  Future<void> _openAppSettings() async {
    if (_busy) return;
    _waitingForSettingsReturn = true;
    await ref.read(cameraPermissionServiceProvider).openAppSettings();
  }

  Future<void> _retryCamera() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      if (widget.onRetryCamera != null) {
        final succeeded = await widget.onRetryCamera!();
        if (!mounted) return;
        if (succeeded) {
          setState(() {
            _phase = _PermissionScreenPhase.ready;
          });
        } else {
          setState(() {
            _phase = _PermissionScreenPhase.cameraUnavailable;
          });
        }
        return;
      }

      final permissionStatus =
          await ref.read(cameraPermissionServiceProvider).checkStatus();
      if (!mounted) return;
      if (permissionStatus == CameraPermissionStatus.denied ||
          permissionStatus == CameraPermissionStatus.permanentlyDenied) {
        setState(() {
          _phase = _PermissionScreenPhase.denied;
        });
        return;
      }
      if (permissionStatus == CameraPermissionStatus.notDetermined) {
        setState(() {
          _phase = _PermissionScreenPhase.rationale;
        });
        return;
      }

      await _verifyFrontCameraAndProceed();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: AppSpacing.pagePadding,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: switch (_phase) {
              _PermissionScreenPhase.rationale => _buildRationaleContent(context),
              _PermissionScreenPhase.denied => _buildDeniedContent(context),
              _PermissionScreenPhase.cameraUnavailable =>
                _buildUnavailableContent(context),
              _PermissionScreenPhase.ready => _buildReadyContent(context),
            },
          ),
        ),
      ),
    );

    if (!widget.showAppBar) {
      return content;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('الكاميرا والخصوصية')),
      body: content,
    );
  }

  Widget _buildBadge(BuildContext context, IconData icon, {bool warm = false}) {
    final palette = context.colors;
    return Container(
      width: 88,
      height: 88,
      decoration: BoxDecoration(
        color: warm ? palette.sunSoft : palette.soft,
        shape: BoxShape.circle,
      ),
      child: Icon(
        icon,
        size: 42,
        color: warm ? palette.sunInk : palette.primary,
      ),
    );
  }

  Widget _buildRationaleContent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildBadge(context, Icons.videocam_rounded),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'إذن الكاميرا',
          style: textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          backgroundColor: palette.card,
          child: Text(
            privacyExplanation,
            style: textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        BigButton(
          key: const Key('allow_camera_button'),
          label: _busy ? 'لحظة واحدة...' : 'السماح بالكاميرا',
          icon: Icons.camera_front_rounded,
          variant: BigButtonVariant.primary,
          onPressed: _busy ? null : _requestCameraPermission,
        ),
      ],
    );
  }

  Widget _buildDeniedContent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildBadge(context, Icons.settings_rounded, warm: true),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'يمكنك تفعيل الكاميرا من الإعدادات',
          style: textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          backgroundColor: palette.sunSoft,
          borderColor: palette.sun,
          child: Text(
            'نحتاج إذن الكاميرا حتى نرى خطواتك بلطف. يمكنك السماح بالكاميرا من إعدادات التطبيق في أي وقت.',
            style: textTheme.bodyLarge?.copyWith(color: palette.sunInk),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        BigButton(
          key: const Key('open_camera_settings_button'),
          label: 'فتح إعدادات التطبيق',
          icon: Icons.open_in_new_rounded,
          variant: BigButtonVariant.primary,
          onPressed: _busy ? null : _openAppSettings,
        ),
      ],
    );
  }

  Widget _buildUnavailableContent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.colors;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildBadge(context, Icons.camera_alt_outlined, warm: true),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'الكاميرا غير جاهزة الآن',
          style: textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          backgroundColor: palette.card,
          child: Text(
            'لم نتمكن من تشغيل الكاميرا الأمامية حاليًا. يمكنك المحاولة مرة أخرى بكل هدوء.',
            style: textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AppCard(
          key: const Key('caregiver_manual_note'),
          backgroundColor: palette.sunSoft,
          borderColor: palette.sun,
          child: Row(
            children: [
              Icon(Icons.volunteer_activism_rounded, color: palette.sunInk),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'يمكن للمشرف تأكيد الخطوات يدويًا في أي وقت.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: palette.sunInk,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        BigButton(
          key: const Key('retry_camera_button'),
          label: _busy ? 'جاري المحاولة...' : 'إعادة المحاولة',
          icon: Icons.refresh_rounded,
          variant: BigButtonVariant.primary,
          onPressed: _busy ? null : _retryCamera,
        ),
      ],
    );
  }

  Widget _buildReadyContent(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildBadge(context, Icons.check_circle_outline_rounded),
        const SizedBox(height: AppSpacing.lg),
        Text(
          'الكاميرا جاهزة',
          style: textTheme.headlineMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          privacyExplanation,
          style: textTheme.bodyMedium,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
