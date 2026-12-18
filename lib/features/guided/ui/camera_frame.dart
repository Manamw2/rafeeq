import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';

/// Rounded, framed front-camera preview with a calm `"الكاميرا تعمل"` badge.
///
/// Mirrors the front-facing preview horizontally and adapts cleanly to both
/// portrait and landscape orientations. Preview-only (no capture or recording).
class CameraFrame extends StatelessWidget {
  const CameraFrame({
    super.key,
    this.controller,
    this.isActive = true,
    this.mirrorFrontCamera = true,
    this.previewOverride,
    this.placeholderText = 'جاري تشغيل الكاميرا...',
  });

  /// Active initialized [CameraController] to render in [CameraPreview].
  final CameraController? controller;

  /// Controls whether the `"الكاميرا تعمل"` live indicator is displayed.
  final bool isActive;

  /// Horizontally mirrors front-facing camera previews when `true`.
  final bool mirrorFrontCamera;

  /// Optional preview widget used in tests or when no native texture exists.
  final Widget? previewOverride;

  /// Calm message shown while waiting for the preview to become ready.
  final String placeholderText;

  static const Color _backdropColor = Color(0xFF1F2F33);
  static const Color _indicatorBackground = Color(0xBF15262A);
  static const Color _indicatorForeground = Color(0xFFE6F1EF);

  bool get _shouldMirror {
    if (!mirrorFrontCamera) return false;
    final ctrl = controller;
    if (ctrl == null) return true;
    return ctrl.description.lensDirection == CameraLensDirection.front;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;

    return OrientationBuilder(
      builder: (context, orientation) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isLandscape = orientation == Orientation.landscape;
            final targetAspectRatio = isLandscape ? 4 / 3 : 3 / 4;

            final double maxWidth = constraints.hasBoundedWidth
                ? constraints.maxWidth
                : (isLandscape ? 480 : 360);
            final double maxHeight = constraints.hasBoundedHeight
                ? constraints.maxHeight
                : (isLandscape ? 260 : 420);

            double width = maxWidth;
            double height = width / targetAspectRatio;
            if (height > maxHeight) {
              height = maxHeight;
              width = height * targetAspectRatio;
            }

            return Center(
              child: SizedBox(
                width: width,
                height: height,
                child: Container(
                  key: const Key('camera_frame_container'),
                  decoration: BoxDecoration(
                    color: _backdropColor,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusStage),
                    border: Border.all(color: palette.sun, width: 6),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppSpacing.radiusStage - 6,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _buildPreviewLayer(context, isLandscape: isLandscape),
                        if (isActive)
                          PositionedDirectional(
                            top: AppSpacing.sm,
                            start: AppSpacing.sm + 2,
                            child: _buildLiveIndicator(context, palette),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildPreviewLayer(
    BuildContext context, {
    required bool isLandscape,
  }) {
    final ctrl = controller;
    final Widget? rawPreview;
    double previewAspectRatio = isLandscape ? 4 / 3 : 3 / 4;

    if (previewOverride != null) {
      rawPreview = previewOverride;
    } else if (ctrl != null && ctrl.value.isInitialized) {
      final sensorRatio = ctrl.value.aspectRatio;
      if (sensorRatio.isFinite && sensorRatio > 0) {
        previewAspectRatio = isLandscape ? sensorRatio : (1 / sensorRatio);
      }
      rawPreview = CameraPreview(ctrl);
    } else {
      rawPreview = null;
    }

    if (rawPreview == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.camera_front_rounded,
                size: 48,
                color: _indicatorForeground,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                placeholderText,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: _indicatorForeground,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    final fittedPreview = FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: 100 * previewAspectRatio,
        height: 100,
        child: rawPreview,
      ),
    );

    if (!_shouldMirror) {
      return fittedPreview;
    }

    return Transform.flip(
      key: const Key('camera_frame_mirror'),
      flipX: true,
      child: fittedPreview,
    );
  }

  Widget _buildLiveIndicator(BuildContext context, AppColorPalette palette) {
    return Container(
      key: const Key('camera_live_indicator'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: _indicatorBackground,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: palette.sun,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            'الكاميرا تعمل',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: _indicatorForeground,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
