import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../data/camera_service.dart';
import '../state/camera_providers.dart';
import 'camera_frame.dart';
import 'camera_permission_page.dart';

enum _CameraDebugMode {
  permission,
  preview,
  failed,
}

/// Temporary kDebugMode-only screen to test camera permission flow, front
/// camera preview, and app lifecycle release/reopen behavior.
class CameraDebugPage extends ConsumerStatefulWidget {
  const CameraDebugPage({
    super.key,
    this.previewOverride,
  });

  /// Optional preview widget passed to [CameraFrame] for widget tests.
  final Widget? previewOverride;

  @override
  ConsumerState<CameraDebugPage> createState() => _CameraDebugPageState();
}

class _CameraDebugPageState extends ConsumerState<CameraDebugPage> {
  late final CameraLifecycleBinding _lifecycleBinding;

  _CameraDebugMode _mode = _CameraDebugMode.permission;
  bool _opening = false;
  String _statusLabel = 'بانتظار التحقق من إذن الكاميرا';

  @override
  void initState() {
    super.initState();
    final cameraService = ref.read(cameraServiceProvider);
    _lifecycleBinding = CameraLifecycleBinding(
      cameraService: cameraService,
      shouldReopen: () => mounted && _mode == _CameraDebugMode.preview,
      onCameraOpened: () {
        if (!mounted) return;
        setState(() {
          _opening = false;
          _mode = _CameraDebugMode.preview;
          _statusLabel = 'الكاميرا الأمامية تعمل (معاينة فقط)';
        });
      },
      onCameraReleased: () {
        if (!mounted) return;
        setState(() {
          _opening = false;
          _statusLabel = 'تم تحرير الكاميرا مؤقتًا';
        });
      },
      onCameraError: (_) {
        if (!mounted) return;
        setState(() {
          _opening = false;
          _mode = _CameraDebugMode.failed;
          _statusLabel = 'تعذر تشغيل الكاميرا الأمامية';
        });
      },
    )..attach();
  }

  @override
  void dispose() {
    unawaited(_lifecycleBinding.detach());
    super.dispose();
  }

  Future<bool> _openPreview() async {
    if (!mounted) return false;
    setState(() {
      _opening = true;
      _mode = _CameraDebugMode.preview;
      _statusLabel = 'جاري تشغيل الكاميرا الأمامية...';
    });

    final opened = await _lifecycleBinding.activate();
    if (!mounted) return false;

    if (!opened) {
      setState(() {
        _opening = false;
        _mode = _CameraDebugMode.failed;
        _statusLabel = 'تعذر تشغيل الكاميرا الأمامية';
      });
    }
    return opened;
  }

  Future<void> _releaseCamera() async {
    await _lifecycleBinding.deactivate();
  }

  Future<void> _showPermissionFlow() async {
    await _lifecycleBinding.deactivate();
    if (!mounted) return;
    setState(() {
      _mode = _CameraDebugMode.permission;
      _statusLabel = 'عرض شاشة إذن الكاميرا والخصوصية';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cameraService = ref.watch(cameraServiceProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('اختبار الكاميرا')),
      body: switch (_mode) {
        _CameraDebugMode.permission => CameraPermissionPage(
          showAppBar: false,
          autoProceedIfGranted: false,
          onCameraReady: () {
            unawaited(_openPreview());
          },
        ),
        _CameraDebugMode.failed => CameraPermissionPage(
          showAppBar: false,
          initialCameraFailed: true,
          onRetryCamera: _openPreview,
        ),
        _CameraDebugMode.preview => _buildPreviewBody(context, cameraService),
      },
    );
  }

  Widget _buildPreviewBody(BuildContext context, CameraService cameraService) {
    final textTheme = Theme.of(context).textTheme;
    final isOpen = cameraService.isOpen;

    return SafeArea(
      child: OrientationBuilder(
        builder: (context, orientation) {
          final isLandscape = orientation == Orientation.landscape;
          final frame = CameraFrame(
            controller: cameraService.controller,
            isActive: isOpen,
            previewOverride: isOpen ? widget.previewOverride : null,
            placeholderText: _opening
                ? 'جاري تشغيل الكاميرا...'
                : 'الكاميرا متوقفة مؤقتًا',
          );

          final controls = Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('حالة الكاميرا', style: textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(_statusLabel, style: textTheme.bodyMedium),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'الحالة: ${isOpen ? 'مفتوحة' : 'مغلقة'}',
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                key: const Key('debug_toggle_camera_button'),
                label: isOpen ? 'إيقاف الكاميرا' : 'إعادة فتح الكاميرا',
                variant: isOpen
                    ? BigButtonVariant.secondary
                    : BigButtonVariant.primary,
                onPressed: _opening
                    ? null
                    : () {
                        if (isOpen) {
                          unawaited(_releaseCamera());
                        } else {
                          unawaited(_openPreview());
                        }
                      },
              ),
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                key: const Key('debug_show_permission_button'),
                label: 'شاشة الإذن والخصوصية',
                variant: BigButtonVariant.secondary,
                onPressed: () => unawaited(_showPermissionFlow()),
              ),
            ],
          );

          if (isLandscape) {
            return Padding(
              padding: AppSpacing.pagePadding,
              child: Row(
                children: [
                  Expanded(flex: 3, child: frame),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    flex: 2,
                    child: SingleChildScrollView(child: controls),
                  ),
                ],
              ),
            );
          }

          return ListView(
            padding: AppSpacing.pagePadding,
            children: [
              SizedBox(height: 360, child: frame),
              const SizedBox(height: AppSpacing.md),
              controls,
            ],
          );
        },
      ),
    );
  }
}
