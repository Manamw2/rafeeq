import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';
import 'package:rafeeq/features/guided/state/camera_providers.dart';
import 'package:rafeeq/features/guided/ui/camera_permission_page.dart';

Widget _buildTestApp({
  required CameraService cameraService,
  required CameraPermissionService permissionService,
  required Widget child,
}) {
  return ProviderScope(
    overrides: [
      cameraServiceProvider.overrideWithValue(cameraService),
      cameraPermissionServiceProvider.overrideWithValue(permissionService),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: child,
      ),
    ),
  );
}

void main() {
  testWidgets(
    'shows privacy explanation and big allow button before asking',
    (tester) async {
      final fakeCamera = FakeCameraService();
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.notDetermined,
        requestResult: CameraPermissionStatus.granted,
      );
      var readyCalls = 0;

      await tester.pumpWidget(
        _buildTestApp(
          cameraService: fakeCamera,
          permissionService: fakePermission,
          child: CameraPermissionPage(
            onCameraReady: () => readyCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('الكاميرا تشتغل فقط وقت دورك في الخطوة، ولا نحفظ أي صور'),
        findsOneWidget,
      );
      final allowButton = find.byKey(const Key('allow_camera_button'));
      expect(allowButton, findsOneWidget);
      expect(find.text('السماح بالكاميرا'), findsOneWidget);
      expect(tester.getSize(allowButton).height, greaterThanOrEqualTo(56));

      await tester.tap(allowButton);
      await tester.pumpAndSettle();

      expect(fakePermission.requestPermissionCalls, 1);
      expect(readyCalls, 1);
    },
  );

  testWidgets(
    'denied permission shows gentle message and opens app settings',
    (tester) async {
      final fakeCamera = FakeCameraService();
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.notDetermined,
        requestResult: CameraPermissionStatus.denied,
      );
      var readyCalls = 0;

      await tester.pumpWidget(
        _buildTestApp(
          cameraService: fakeCamera,
          permissionService: fakePermission,
          child: CameraPermissionPage(
            onCameraReady: () => readyCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('allow_camera_button')));
      await tester.pumpAndSettle();

      final settingsButton =
          find.byKey(const Key('open_camera_settings_button'));
      expect(settingsButton, findsOneWidget);
      expect(find.text('فتح إعدادات التطبيق'), findsOneWidget);

      await tester.tap(settingsButton);
      await tester.pumpAndSettle();
      expect(fakePermission.openAppSettingsCalls, 1);

      // Returning from app settings after enabling permission proceeds.
      fakePermission.currentStatus = CameraPermissionStatus.granted;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(readyCalls, 1);
    },
  );

  testWidgets(
    'permanently denied permission shows the same settings flow',
    (tester) async {
      final fakeCamera = FakeCameraService();
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.notDetermined,
        requestResult: CameraPermissionStatus.permanentlyDenied,
      );

      await tester.pumpWidget(
        _buildTestApp(
          cameraService: fakeCamera,
          permissionService: fakePermission,
          child: const CameraPermissionPage(),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('allow_camera_button')));
      await tester.pumpAndSettle();

      final settingsButton =
          find.byKey(const Key('open_camera_settings_button'));
      expect(settingsButton, findsOneWidget);
      await tester.tap(settingsButton);
      await tester.pumpAndSettle();

      expect(fakePermission.openAppSettingsCalls, 1);
    },
  );

  testWidgets(
    'missing or failed front camera shows calm retry button and caregiver manual note',
    (tester) async {
      final fakeCamera = FakeCameraService(frontCamera: null);
      final fakePermission = FakeCameraPermissionService(
        currentStatus: CameraPermissionStatus.notDetermined,
        requestResult: CameraPermissionStatus.granted,
      );
      var readyCalls = 0;

      await tester.pumpWidget(
        _buildTestApp(
          cameraService: fakeCamera,
          permissionService: fakePermission,
          child: CameraPermissionPage(
            onCameraReady: () => readyCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('allow_camera_button')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('retry_camera_button')), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.byKey(const Key('caregiver_manual_note')), findsOneWidget);
      expect(
        find.text('يمكن للمشرف تأكيد الخطوات يدويًا في أي وقت.'),
        findsOneWidget,
      );
      expect(readyCalls, 0);

      // Camera becomes available and retry succeeds.
      fakeCamera.frontCamera = FakeCameraService.defaultFrontCamera;
      await tester.tap(find.byKey(const Key('retry_camera_button')));
      await tester.pumpAndSettle();

      expect(readyCalls, 1);
    },
  );
}
