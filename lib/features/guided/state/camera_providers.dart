import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/camera_permission_service.dart';
import '../data/camera_service.dart';

final cameraServiceProvider = Provider<CameraService>((ref) {
  final service = createPlatformCameraService();
  ref.onDispose(() {
    unawaited(service.release());
  });
  return service;
});

final cameraPermissionServiceProvider = Provider<CameraPermissionService>((
  ref,
) {
  return createPlatformCameraPermissionService();
});
