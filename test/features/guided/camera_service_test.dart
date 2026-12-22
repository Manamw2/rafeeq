import 'dart:io';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rafeeq/features/guided/data/ai_check_config.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';

Uint8List _createSampleJpeg({required int width, required int height}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(43, 122, 120));
  return Uint8List.fromList(img.encodeJpg(image, quality: 90));
}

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
    expect(await cameraService.captureJpegFrame(), isNull);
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

  test('downscaleJpegInIsolate resizes longest side to ~768px off main thread', () async {
    final raw = _createSampleJpeg(width: 1600, height: 1200);
    final processed = await downscaleJpegInIsolate(
      raw,
      maxLongestSide: AiStepCheckConfig.maxFrameLongestSide,
      jpegQuality: AiStepCheckConfig.jpegQuality,
    );

    expect(processed, isNotNull);
    // Valid JPEG SOI marker.
    expect(processed![0], 0xFF);
    expect(processed[1], 0xD8);

    final decoded = img.decodeImage(processed);
    expect(decoded, isNotNull);
    expect(decoded!.width, 768);
    expect(decoded.height, 576);
  });

  test('PlatformCameraService.captureJpegFrame downscales and deletes temp file on success', () async {
    final tempDir = await Directory.systemTemp.createTemp('rafeeq_cam_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    final tempFile = File('${tempDir.path}/capture_ok.jpg');
    await tempFile.writeAsBytes(_createSampleJpeg(width: 1200, height: 1600));
    expect(await tempFile.exists(), isTrue);

    final service = PlatformCameraService(
      isWebOverride: false,
      platformOverride: TargetPlatform.android,
      pictureTaker: (_) async => XFile(tempFile.path),
    );

    final bytes = await service.captureJpegFrame();
    expect(bytes, isNotNull);
    // Temp file MUST be deleted immediately after reading.
    expect(await tempFile.exists(), isFalse);

    final decoded = img.decodeImage(bytes!);
    expect(decoded, isNotNull);
    expect(decoded!.height, 768);
    expect(decoded.width, 576);
  });

  test('PlatformCameraService.captureJpegFrame deletes temp file even when reading or decoding fails', () async {
    final tempDir = await Directory.systemTemp.createTemp('rafeeq_cam_err_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    // Case 1: temp file read throws an error.
    final readFailFile = File('${tempDir.path}/capture_read_err.jpg');
    await readFailFile.writeAsBytes(<int>[1, 2, 3]);
    expect(await readFailFile.exists(), isTrue);

    final readFailService = PlatformCameraService(
      isWebOverride: false,
      platformOverride: TargetPlatform.android,
      pictureTaker: (_) async => XFile(readFailFile.path),
      tempFileBytesReader: (_) async => throw const FileSystemException('Read failed'),
    );

    expect(await readFailService.captureJpegFrame(), isNull);
    expect(await readFailFile.exists(), isFalse);

    // Case 2: temp file has corrupt non-image bytes so decoding fails.
    final corruptFile = File('${tempDir.path}/capture_corrupt.jpg');
    await corruptFile.writeAsBytes(<int>[10, 20, 30, 40]);
    expect(await corruptFile.exists(), isTrue);

    final corruptService = PlatformCameraService(
      isWebOverride: false,
      platformOverride: TargetPlatform.android,
      pictureTaker: (_) async => XFile(corruptFile.path),
    );

    expect(await corruptService.captureJpegFrame(), isNull);
    expect(await corruptFile.exists(), isFalse);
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
