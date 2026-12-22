import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;

import 'ai_check_config.dart';

/// Exception thrown when a camera hardware or initialization operation fails.
class CameraServiceException implements Exception {
  const CameraServiceException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() =>
      cause == null
          ? 'CameraServiceException($message)'
          : 'CameraServiceException($message: $cause)';
}

/// Returns whether the current platform supports live mobile camera previews.
bool isCameraPlatformSupported({
  bool? isWebOverride,
  TargetPlatform? platformOverride,
}) {
  final isWeb = isWebOverride ?? kIsWeb;
  if (isWeb) return false;
  final platform = platformOverride ?? defaultTargetPlatform;
  return platform == TargetPlatform.android || platform == TargetPlatform.iOS;
}

/// Pure image processing function safe to run inside [Isolate.run].
///
/// Decodes [rawBytes], applies EXIF orientation, proportionally downscales so
/// the longest side is at most [maxLongestSide] pixels, and re-encodes as JPEG.
/// Returns `null` if [rawBytes] cannot be decoded. Never logs bytes.
Uint8List? encodeDownscaledJpegFrame(
  Uint8List rawBytes, {
  int maxLongestSide = AiStepCheckConfig.maxFrameLongestSide,
  int jpegQuality = AiStepCheckConfig.jpegQuality,
}) {
  if (rawBytes.isEmpty) return null;

  final decoded = img.decodeImage(rawBytes);
  if (decoded == null) return null;

  final oriented = img.bakeOrientation(decoded);
  final longest = math.max(oriented.width, oriented.height);

  final img.Image target;
  if (longest > maxLongestSide && maxLongestSide > 0) {
    final scale = maxLongestSide / longest;
    final targetWidth = math.max(1, (oriented.width * scale).round());
    final targetHeight = math.max(1, (oriented.height * scale).round());
    target = img.copyResize(
      oriented,
      width: targetWidth,
      height: targetHeight,
      interpolation: img.Interpolation.linear,
    );
  } else {
    target = oriented;
  }

  final encoded = img.encodeJpg(target, quality: jpegQuality.clamp(1, 100));
  return Uint8List.fromList(encoded);
}

/// Runs JPEG decode, EXIF orientation, proportional downscale, and JPEG
/// re-encode off the main UI isolate using [Isolate.run].
Future<Uint8List?> downscaleJpegInIsolate(
  Uint8List rawBytes, {
  int maxLongestSide = AiStepCheckConfig.maxFrameLongestSide,
  int jpegQuality = AiStepCheckConfig.jpegQuality,
}) {
  if (kIsWeb) {
    return Future<Uint8List?>.value(
      encodeDownscaledJpegFrame(
        rawBytes,
        maxLongestSide: maxLongestSide,
        jpegQuality: jpegQuality,
      ),
    );
  }
  return Isolate.run<Uint8List?>(
    () => encodeDownscaledJpegFrame(
      rawBytes,
      maxLongestSide: maxLongestSide,
      jpegQuality: jpegQuality,
    ),
  );
}

/// Front-camera service abstraction for preview and single-frame JPEG capture.
///
/// Never records audio or video, never writes to gallery, never persists frames,
/// and never logs frame bytes or base64.
abstract class CameraService {
  /// Whether this service supports camera hardware on the current platform.
  bool get isSupported;

  /// Currently open preview [CameraController], if initialized and active.
  CameraController? get controller;

  /// Whether a front camera session is currently open.
  bool get isOpen;

  /// Finds an available front-facing camera, or returns `null` if none exists.
  Future<CameraDescription?> availableFrontCamera();

  /// Opens and initializes a front camera controller with audio disabled.
  ///
  /// Returns `null` if the platform is unsupported, no front camera exists, or
  /// the open operation was superseded by [release]. Throws
  /// [CameraServiceException] if opening/initializing the camera fails.
  Future<CameraController?> openFrontCamera();

  /// Captures a single frame from the currently open preview controller,
  /// deletes any temporary capture file immediately (even on error), downscales
  /// the image off the main thread so the longest side is around
  /// [maxLongestSide] pixels, and returns the JPEG bytes in memory.
  ///
  /// Returns `null` if the camera is not open or capture/encoding fails.
  Future<Uint8List?> captureJpegFrame({
    int maxLongestSide = AiStepCheckConfig.maxFrameLongestSide,
    int jpegQuality = AiStepCheckConfig.jpegQuality,
  });

  /// Releases the active camera controller, if any.
  ///
  /// Strictly idempotent and safe to call multiple times or concurrently.
  Future<void> release();
}

/// Creates the platform-appropriate [CameraService], falling back to
/// [NoOpCameraService] on unsupported platforms (such as Web or desktop).
CameraService createPlatformCameraService({
  bool? isWebOverride,
  TargetPlatform? platformOverride,
}) {
  if (!isCameraPlatformSupported(
    isWebOverride: isWebOverride,
    platformOverride: platformOverride,
  )) {
    return NoOpCameraService();
  }
  return PlatformCameraService();
}

typedef AvailableCamerasLoader = Future<List<CameraDescription>> Function();
typedef CameraControllerFactory = CameraController Function(
  CameraDescription description,
);
typedef CameraPictureTaker = Future<XFile?> Function(
  CameraController? controller,
);
typedef TempFileBytesReader = Future<Uint8List> Function(XFile file);

/// Real mobile implementation of [CameraService] backed by `package:camera`.
class PlatformCameraService implements CameraService {
  PlatformCameraService({
    AvailableCamerasLoader? availableCamerasLoader,
    CameraControllerFactory? controllerFactory,
    this.pictureTaker,
    TempFileBytesReader? tempFileBytesReader,
    this.isWebOverride,
    this.platformOverride,
  }) : _availableCamerasLoader = availableCamerasLoader ?? availableCameras,
       _controllerFactory = controllerFactory ?? _defaultControllerFactory,
       _tempFileBytesReader = tempFileBytesReader ?? _defaultTempFileBytesReader;

  static CameraController _defaultControllerFactory(
    CameraDescription description,
  ) {
    return CameraController(
      description,
      ResolutionPreset.medium,
      enableAudio: false,
    );
  }

  static Future<Uint8List> _defaultTempFileBytesReader(XFile file) {
    return file.readAsBytes();
  }

  final AvailableCamerasLoader _availableCamerasLoader;
  final CameraControllerFactory _controllerFactory;
  final CameraPictureTaker? pictureTaker;
  final TempFileBytesReader _tempFileBytesReader;
  final bool? isWebOverride;
  final TargetPlatform? platformOverride;

  CameraController? _controller;
  int _operationToken = 0;

  @override
  bool get isSupported => isCameraPlatformSupported(
    isWebOverride: isWebOverride,
    platformOverride: platformOverride,
  );

  @override
  CameraController? get controller => _controller;

  @override
  bool get isOpen => _controller?.value.isInitialized ?? false;

  @override
  Future<CameraDescription?> availableFrontCamera() async {
    if (!isSupported) return null;
    try {
      final cameras = await _availableCamerasLoader();
      for (final camera in cameras) {
        if (camera.lensDirection == CameraLensDirection.front) {
          return camera;
        }
      }
      return null;
    } catch (error) {
      throw CameraServiceException('Unable to query front camera', error);
    }
  }

  @override
  Future<CameraController?> openFrontCamera() async {
    if (!isSupported) return null;

    await release();
    final token = ++_operationToken;

    final frontCamera = await availableFrontCamera();
    if (frontCamera == null || token != _operationToken) {
      return null;
    }

    final nextController = _controllerFactory(frontCamera);
    try {
      await nextController.initialize();
    } catch (error) {
      await _disposeQuietly(nextController);
      if (token != _operationToken) {
        return null;
      }
      throw CameraServiceException('Unable to initialize front camera', error);
    }

    if (token != _operationToken) {
      await _disposeQuietly(nextController);
      return null;
    }

    _controller = nextController;
    return nextController;
  }

  @override
  Future<Uint8List?> captureJpegFrame({
    int maxLongestSide = AiStepCheckConfig.maxFrameLongestSide,
    int jpegQuality = AiStepCheckConfig.jpegQuality,
  }) async {
    if (!isSupported) return null;

    final current = _controller;
    if (pictureTaker == null &&
        (current == null || !current.value.isInitialized)) {
      return null;
    }

    XFile? capturedFile;
    Uint8List? rawBytes;
    try {
      if (pictureTaker != null) {
        capturedFile = await pictureTaker!(current);
      } else {
        capturedFile = await current!.takePicture();
      }
      if (capturedFile == null) {
        return null;
      }
      rawBytes = await _tempFileBytesReader(capturedFile);
    } catch (_) {
      return null;
    } finally {
      final path = capturedFile?.path;
      if (path != null && path.isNotEmpty) {
        await _deleteTempFileQuietly(path);
      }
    }

    if (rawBytes.isEmpty) {
      return null;
    }

    try {
      return await downscaleJpegInIsolate(
        rawBytes,
        maxLongestSide: maxLongestSide,
        jpegQuality: jpegQuality,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> release() async {
    _operationToken++;
    final current = _controller;
    _controller = null;
    if (current == null) return;
    await _disposeQuietly(current);
  }

  Future<void> _disposeQuietly(CameraController controller) async {
    try {
      await controller.dispose();
    } catch (_) {
      // Ignore disposal errors so release remains idempotent and safe.
    }
  }

  Future<void> _deleteTempFileQuietly(String path) async {
    if (kIsWeb) return;
    try {
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Best-effort temp cleanup; never crash the child flow.
    }
  }
}

/// Safe no-op [CameraService] for unsupported platforms (Web, desktop, etc.).
class NoOpCameraService implements CameraService {
  @override
  bool get isSupported => false;

  @override
  CameraController? get controller => null;

  @override
  bool get isOpen => false;

  @override
  Future<CameraDescription?> availableFrontCamera() async => null;

  @override
  Future<CameraController?> openFrontCamera() async => null;

  @override
  Future<Uint8List?> captureJpegFrame({
    int maxLongestSide = AiStepCheckConfig.maxFrameLongestSide,
    int jpegQuality = AiStepCheckConfig.jpegQuality,
  }) async => null;

  @override
  Future<void> release() async {}
}

/// Configurable fake [CameraService] for unit and widget tests.
class FakeCameraService implements CameraService {
  FakeCameraService({
    this.supported = true,
    this.frontCamera = defaultFrontCamera,
    this.openError,
    this.availableError,
    this.captureError,
    this.fakeController,
    Uint8List? fakeCapturedFrame,
    this.returnNullOnCapture = false,
    this.onOpen,
    this.onRelease,
    this.onCapture,
  }) : fakeCapturedFrame = fakeCapturedFrame ?? defaultFakeJpegBytes;

  static const CameraDescription defaultFrontCamera = CameraDescription(
    name: 'fake_front_camera',
    lensDirection: CameraLensDirection.front,
    sensorOrientation: 270,
  );

  static final Uint8List defaultFakeJpegBytes = Uint8List.fromList(<int>[
    0xFF,
    0xD8,
    0xFF,
    0xD9,
  ]);

  bool supported;
  CameraDescription? frontCamera;
  Object? openError;
  Object? availableError;
  Object? captureError;
  CameraController? fakeController;
  Uint8List? fakeCapturedFrame;
  bool returnNullOnCapture;
  Future<void> Function()? onOpen;
  Future<void> Function()? onRelease;
  Future<Uint8List?> Function()? onCapture;

  bool _isOpen = false;
  int _operationToken = 0;

  int availableFrontCameraCalls = 0;
  int openCalls = 0;
  int releaseCalls = 0;
  int actualReleaseCount = 0;
  int captureCalls = 0;

  @override
  bool get isSupported => supported;

  @override
  CameraController? get controller => _isOpen ? fakeController : null;

  @override
  bool get isOpen => _isOpen;

  @override
  Future<CameraDescription?> availableFrontCamera() async {
    availableFrontCameraCalls++;
    if (!supported) return null;
    if (availableError != null) {
      throw availableError!;
    }
    return frontCamera;
  }

  @override
  Future<CameraController?> openFrontCamera() async {
    openCalls++;
    if (!supported) return null;

    if (_isOpen) {
      await release();
    }

    final token = ++_operationToken;
    if (onOpen != null) {
      await onOpen!();
    }
    if (token != _operationToken) {
      return null;
    }

    final camera = await availableFrontCamera();
    if (camera == null || token != _operationToken) {
      return null;
    }

    if (openError != null) {
      throw openError!;
    }

    _isOpen = true;
    return fakeController;
  }

  @override
  Future<Uint8List?> captureJpegFrame({
    int maxLongestSide = AiStepCheckConfig.maxFrameLongestSide,
    int jpegQuality = AiStepCheckConfig.jpegQuality,
  }) async {
    captureCalls++;
    if (!supported || !_isOpen) return null;
    if (onCapture != null) {
      return onCapture!();
    }
    if (captureError != null) {
      throw captureError!;
    }
    if (returnNullOnCapture) {
      return null;
    }
    return fakeCapturedFrame;
  }

  @override
  Future<void> release() async {
    releaseCalls++;
    _operationToken++;
    if (!_isOpen) return;
    _isOpen = false;
    actualReleaseCount++;
    if (onRelease != null) {
      await onRelease!();
    }
  }
}

/// Manages front-camera lifecycle tied to a mounted camera screen.
///
/// Releases the camera on `inactive`, `paused`, `hidden`, and `detached` app
/// lifecycle states, and reopens it on `resumed` only while the screen remains
/// attached and active.
class CameraLifecycleBinding with WidgetsBindingObserver {
  CameraLifecycleBinding({
    required this.cameraService,
    this.shouldReopen,
    this.onCameraOpened,
    this.onCameraReleased,
    this.onCameraError,
  });

  final CameraService cameraService;
  final bool Function()? shouldReopen;
  final VoidCallback? onCameraOpened;
  final VoidCallback? onCameraReleased;
  final void Function(Object error)? onCameraError;

  bool _isAttached = false;
  bool _keepOpen = false;
  bool _releasedForBackground = false;
  int _lifecycleEpoch = 0;

  bool get isAttached => _isAttached;
  bool get isActive => _isAttached && _keepOpen;

  /// Attaches this observer to [WidgetsBinding] when the camera screen mounts.
  void attach() {
    if (_isAttached) return;
    _isAttached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Opens the front camera and marks the screen as actively holding it.
  Future<bool> activate() async {
    if (!_isAttached) {
      attach();
    }
    _keepOpen = true;
    _releasedForBackground = false;
    return _openIfMounted();
  }

  /// Releases the camera and stops automatic reopening on resume.
  Future<void> deactivate() async {
    _keepOpen = false;
    _releasedForBackground = false;
    _lifecycleEpoch++;
    await cameraService.release();
    onCameraReleased?.call();
  }

  /// Detaches from [WidgetsBinding] and releases the camera when unmounting.
  Future<void> detach() async {
    _keepOpen = false;
    _releasedForBackground = false;
    _lifecycleEpoch++;
    if (_isAttached) {
      _isAttached = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    await cameraService.release();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isAttached) return;

    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
      case AppLifecycleState.detached:
        _handleBackgrounded();
      case AppLifecycleState.resumed:
        _handleResumed();
    }
  }

  void _handleBackgrounded() {
    _lifecycleEpoch++;
    if (_keepOpen) {
      _releasedForBackground = true;
    }
    unawaited(_releaseAndNotify());
  }

  Future<void> _releaseAndNotify() async {
    await cameraService.release();
    if (_isAttached) {
      onCameraReleased?.call();
    }
  }

  void _handleResumed() {
    if (!_isAttached || !_keepOpen || !_releasedForBackground) {
      return;
    }
    if (shouldReopen != null && !shouldReopen!()) {
      return;
    }
    _releasedForBackground = false;
    unawaited(_openIfMounted());
  }

  Future<bool> _openIfMounted() async {
    final epoch = ++_lifecycleEpoch;
    try {
      await cameraService.openFrontCamera();
      if (!_isAttached || !_keepOpen || epoch != _lifecycleEpoch) {
        await cameraService.release();
        return false;
      }
      if (!cameraService.isOpen) {
        onCameraError?.call(
          const CameraServiceException('Front camera is unavailable'),
        );
        return false;
      }
      onCameraOpened?.call();
      return true;
    } catch (error) {
      if (_isAttached && epoch == _lifecycleEpoch) {
        onCameraError?.call(error);
      }
      return false;
    }
  }
}
