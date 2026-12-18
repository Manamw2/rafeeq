import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart' as ph;

import 'camera_service.dart';

/// Simplified camera permission status used across guided camera UI.
enum CameraPermissionStatus {
  notDetermined,
  granted,
  denied,
  permanentlyDenied,
  unsupported,
}

/// Platform-agnostic interface for checking and requesting camera permission.
abstract class CameraPermissionService {
  bool get isSupported;

  Future<CameraPermissionStatus> checkStatus();

  Future<CameraPermissionStatus> requestPermission();

  Future<bool> openAppSettings();
}

/// Creates the platform-appropriate [CameraPermissionService], falling back to
/// [NoOpCameraPermissionService] on unsupported platforms.
CameraPermissionService createPlatformCameraPermissionService({
  bool? isWebOverride,
  TargetPlatform? platformOverride,
}) {
  if (!isCameraPlatformSupported(
    isWebOverride: isWebOverride,
    platformOverride: platformOverride,
  )) {
    return NoOpCameraPermissionService();
  }
  return PlatformCameraPermissionService();
}

/// Real implementation backed by `package:permission_handler`.
class PlatformCameraPermissionService implements CameraPermissionService {
  @override
  bool get isSupported => true;

  @override
  Future<CameraPermissionStatus> checkStatus() async {
    final status = await ph.Permission.camera.status;
    return _mapStatus(status, isInitialCheck: true);
  }

  @override
  Future<CameraPermissionStatus> requestPermission() async {
    final status = await ph.Permission.camera.request();
    return _mapStatus(status, isInitialCheck: false);
  }

  @override
  Future<bool> openAppSettings() => ph.openAppSettings();

  CameraPermissionStatus _mapStatus(
    ph.PermissionStatus status, {
    required bool isInitialCheck,
  }) {
    if (status.isGranted || status.isLimited) {
      return CameraPermissionStatus.granted;
    }
    if (status.isPermanentlyDenied || status.isRestricted) {
      return CameraPermissionStatus.permanentlyDenied;
    }
    if (status.isDenied) {
      return isInitialCheck
          ? CameraPermissionStatus.notDetermined
          : CameraPermissionStatus.denied;
    }
    return CameraPermissionStatus.denied;
  }
}

/// Safe no-op [CameraPermissionService] for unsupported platforms.
class NoOpCameraPermissionService implements CameraPermissionService {
  @override
  bool get isSupported => false;

  @override
  Future<CameraPermissionStatus> checkStatus() async =>
      CameraPermissionStatus.unsupported;

  @override
  Future<CameraPermissionStatus> requestPermission() async =>
      CameraPermissionStatus.unsupported;

  @override
  Future<bool> openAppSettings() async => false;
}

/// Configurable fake [CameraPermissionService] for unit and widget tests.
class FakeCameraPermissionService implements CameraPermissionService {
  FakeCameraPermissionService({
    this.supported = true,
    this.currentStatus = CameraPermissionStatus.notDetermined,
    this.requestResult,
    this.openSettingsResult = true,
  });

  bool supported;
  CameraPermissionStatus currentStatus;
  CameraPermissionStatus? requestResult;
  bool openSettingsResult;

  int checkStatusCalls = 0;
  int requestPermissionCalls = 0;
  int openAppSettingsCalls = 0;

  @override
  bool get isSupported => supported;

  @override
  Future<CameraPermissionStatus> checkStatus() async {
    checkStatusCalls++;
    if (!supported) return CameraPermissionStatus.unsupported;
    return currentStatus;
  }

  @override
  Future<CameraPermissionStatus> requestPermission() async {
    requestPermissionCalls++;
    if (!supported) return CameraPermissionStatus.unsupported;
    final next = requestResult ?? currentStatus;
    currentStatus = next;
    return next;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return openSettingsResult;
  }
}
