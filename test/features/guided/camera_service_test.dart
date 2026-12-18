import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('createPlatformCameraService returns NoOp on unsupported platforms', () {
    expect(
      createPlatformCameraService(isWebOverride: true),
      isA<NoOpCameraService>(),
    );
    expect(
      createPlatformCameraService(
        isWebOverride: false,
        platformOverride: TargetPlatform.windows,
      ),
      isA<NoOpCameraService>(),
    );
    expect(
      createPlatformCameraService(
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
      ),
      isA<PlatformCameraService>(),
    );
  });

  test('NoOpCameraService and NoOpCameraPermissionService are safe no-ops', () async {
    final cameraService = NoOpCameraService();
    expect(cameraService.isSupported, isFalse);
    expect(cameraService.controller, isNull);
    expect(cameraService.isOpen, isFalse);
    expect(await cameraService.availableFrontCamera(), isNull);
    expect(await cameraService.openFrontCamera(), isNull);
    await cameraService.release();
    await cameraService.release();

    final permissionService = NoOpCameraPermissionService();
    expect(permissionService.isSupported, isFalse);
    expect(
      await permissionService.checkStatus(),
      CameraPermissionStatus.unsupported,
    );
    expect(
      await permissionService.requestPermission(),
      CameraPermissionStatus.unsupported,
    );
    expect(await permissionService.openAppSettings(), isFalse);
  });

  test('FakeCameraService release is idempotent', () async {
    final fake = FakeCameraService();
    expect(await fake.availableFrontCamera(), isNotNull);

    await fake.openFrontCamera();
    expect(fake.isOpen, isTrue);
    expect(fake.openCalls, 1);

    await fake.release();
    await fake.release();
    await fake.release();

    expect(fake.isOpen, isFalse);
    expect(fake.releaseCalls, 3);
    expect(fake.actualReleaseCount, 1);
  });

  testWidgets(
    'CameraLifecycleBinding releases on inactive and paused, reopens on resumed, and stays released after detach',
    (tester) async {
      final fake = FakeCameraService();
      final binding = CameraLifecycleBinding(cameraService: fake);

      binding.attach();
      final opened = await binding.activate();
      expect(opened, isTrue);
      expect(fake.isOpen, isTrue);
      expect(fake.openCalls, 1);

      // Inactive immediately releases the camera.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(fake.isOpen, isFalse);

      // Resuming while attached reopens the camera.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fake.isOpen, isTrue);
      expect(fake.openCalls, 2);

      // Paused immediately releases the camera.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(fake.isOpen, isFalse);

      // Resuming while attached reopens the camera again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fake.isOpen, isTrue);
      expect(fake.openCalls, 3);

      // Detaching releases the camera and prevents future reopens.
      await binding.detach();
      expect(fake.isOpen, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(fake.isOpen, isFalse);
      expect(fake.openCalls, 3);
    },
  );
}
