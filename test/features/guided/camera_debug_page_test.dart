import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';
import 'package:rafeeq/features/guided/state/camera_providers.dart';
import 'package:rafeeq/features/guided/ui/camera_debug_page.dart';

void main() {
  testWidgets(
    'CameraDebugPage transitions from permission to preview and handles lifecycle release/reopen and unmount',
    (tester) async {
      final fakeCamera = FakeCameraService();
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.notDetermined,
        requestResult: CameraPermissionStatus.granted,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cameraServiceProvider.overrideWithValue(fakeCamera),
            cameraPermissionServiceProvider.overrideWithValue(fakePermission),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: CameraDebugPage(
                previewOverride: const ColoredBox(color: Color(0xFF2B7A78)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Starts on permission screen.
      expect(
        find.text('الكاميرا تشتغل فقط وقت دورك في الخطوة، ولا نحفظ أي صور'),
        findsOneWidget,
      );
      expect(fakeCamera.isOpen, isFalse);

      // Granting opens the front camera preview.
      await tester.tap(find.byKey(const Key('allow_camera_button')));
      await tester.pumpAndSettle();

      expect(fakeCamera.isOpen, isTrue);
      expect(find.text('الكاميرا تعمل'), findsOneWidget);

      // App inactive releases camera.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pumpAndSettle();
      expect(fakeCamera.isOpen, isFalse);

      // App resumed reopens camera while mounted.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fakeCamera.isOpen, isTrue);

      // App paused releases camera.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(fakeCamera.isOpen, isFalse);

      // App resumed reopens camera again.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fakeCamera.isOpen, isTrue);
      final openCallsBeforeDispose = fakeCamera.openCalls;

      // Leaving the debug screen releases the camera and keeps it closed.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(fakeCamera.isOpen, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fakeCamera.isOpen, isFalse);
      expect(fakeCamera.openCalls, openCallsBeforeDispose);
    },
  );

  testWidgets(
    'CameraDebugPage shows calm fallback when opening the front camera fails',
    (tester) async {
      final fakeCamera = FakeCameraService(
        openError: const CameraServiceException('Hardware busy'),
      );
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.notDetermined,
        requestResult: CameraPermissionStatus.granted,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cameraServiceProvider.overrideWithValue(fakeCamera),
            cameraPermissionServiceProvider.overrideWithValue(fakePermission),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: CameraDebugPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('allow_camera_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('retry_camera_button')), findsOneWidget);
      expect(find.byKey(const Key('caregiver_manual_note')), findsOneWidget);

      // Clear error and retry succeeds.
      fakeCamera.openError = null;
      await tester.tap(find.byKey(const Key('retry_camera_button')));
      await tester.pumpAndSettle();

      expect(fakeCamera.isOpen, isTrue);
      expect(find.text('الكاميرا تعمل'), findsOneWidget);
    },
  );
}
