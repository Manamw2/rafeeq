import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/guided/ui/camera_frame.dart';

void main() {
  testWidgets(
    'CameraFrame shows live indicator, mirrors front preview, and sizes cleanly in portrait and landscape',
    (tester) async {
      // Portrait surface.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: CameraFrame(
                  isActive: true,
                  mirrorFrontCamera: true,
                  previewOverride: const ColoredBox(color: Color(0xFF2B7A78)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الكاميرا تعمل'), findsOneWidget);
      expect(find.byKey(const Key('camera_live_indicator')), findsOneWidget);
      expect(find.byKey(const Key('camera_frame_mirror')), findsOneWidget);

      final portraitSize =
          tester.getSize(find.byKey(const Key('camera_frame_container')));
      expect(portraitSize.height, greaterThan(portraitSize.width));
      expect(tester.takeException(), isNull);

      // Landscape surface.
      await tester.binding.setSurfaceSize(const Size(844, 390));
      await tester.pumpAndSettle();

      final landscapeSize =
          tester.getSize(find.byKey(const Key('camera_frame_container')));
      expect(landscapeSize.width, greaterThan(landscapeSize.height));
      expect(find.text('الكاميرا تعمل'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'CameraFrame hides live indicator when inactive and skips mirroring when disabled',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: CameraFrame(
                isActive: false,
                mirrorFrontCamera: false,
                previewOverride: const ColoredBox(color: Color(0xFF2B7A78)),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('الكاميرا تعمل'), findsNothing);
      expect(find.byKey(const Key('camera_frame_mirror')), findsNothing);
    },
  );
}
