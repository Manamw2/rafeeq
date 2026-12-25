import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/nfc/data/nfc_service.dart';
import 'package:rafeeq/features/nfc/state/nfc_providers.dart';
import 'package:rafeeq/features/nfc/ui/nfc_debug_page.dart';

Widget _buildTestApp(NfcService service) {
  return ProviderScope(
    overrides: [
      nfcServiceProvider.overrideWithValue(service),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: NfcDebugPage(),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'NfcDebugPage shows availability, starts/stops scan, suppresses duplicates, and keeps last 5 tagIds',
    (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final fake = FakeNfcService(
        currentAvailability: NfcAvailability.enabled,
        clock: () => now,
      );

      await tester.pumpWidget(_buildTestApp(fake));
      await tester.pumpAndSettle();

      expect(find.text('التوفر: مفعّل'), findsOneWidget);
      expect(find.text('المسح: متوقف'), findsOneWidget);

      // Start scanning.
      await tester.tap(find.byKey(const Key('nfc_debug_toggle_scan_button')));
      await tester.pumpAndSettle();
      expect(fake.isScanning, isTrue);
      expect(find.text('المسح: نشط'), findsOneWidget);

      // Emit 6 distinct tags plus a duplicate within 1.5s.
      fake.emitRawTagBytes(const [0x01, 0x0a]);
      now = now.add(const Duration(milliseconds: 500));
      fake.emitRawTagBytes(const [0x01, 0x0a]); // duplicate suppressed
      fake.emitRawTagBytes(const [0x02, 0x0b]);
      fake.emitRawTagBytes(const [0x03, 0x0c]);
      fake.emitRawTagBytes(const [0x04, 0x0d]);
      fake.emitRawTagBytes(const [0x05, 0x0e]);
      fake.emitRawTagBytes(const [0x06, 0x0f]);
      await tester.pumpAndSettle();

      // Scroll down to recent tags card.
      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('nfc_debug_recent_tags_card')),
        200,
        scrollable: listScrollable,
      );

      // Only the last 5 normalized tags are kept, newest first.
      expect(find.text('آخر 5 كروت مقروءة (5)'), findsOneWidget);
      expect(find.text('1. 060F'), findsOneWidget);
      expect(find.text('2. 050E'), findsOneWidget);
      expect(find.text('3. 040D'), findsOneWidget);
      expect(find.text('4. 030C'), findsOneWidget);
      expect(find.text('5. 020B'), findsOneWidget);
      expect(find.textContaining('010A'), findsNothing);

      // Stop scanning explicitly.
      await tester.scrollUntilVisible(
        find.byKey(const Key('nfc_debug_availability_card')),
        -200,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const Key('nfc_debug_toggle_scan_button')));
      await tester.pumpAndSettle();
      expect(fake.isScanning, isFalse);
      expect(find.text('المسح: متوقف'), findsOneWidget);
    },
  );

  testWidgets(
    'NfcDebugPage simulator works when availability is unsupported and uses normalization and duplicate suppression',
    (tester) async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final noop = NoOpNfcService(clock: () => now);

      await tester.pumpWidget(_buildTestApp(noop));
      await tester.pumpAndSettle();

      expect(find.text('التوفر: غير مدعوم'), findsOneWidget);

      // Default simulator value is 04A2243B6C5E80.
      final field = tester.widget<TextField>(
        find.byKey(const Key('nfc_debug_simulate_field')),
      );
      expect(field.controller?.text, '04A2243B6C5E80');

      // Tap simulate without even starting scan manually; works on unsupported hardware.
      final listScrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.byKey(const Key('nfc_debug_simulate_button')),
        200,
        scrollable: listScrollable,
      );
      await tester.tap(find.byKey(const Key('nfc_debug_simulate_button')));
      await tester.pumpAndSettle();

      expect(noop.isScanning, isTrue);

      // Tap again within 1.5s with lowercase + colons: normalized to same tag -> suppressed.
      await tester.enterText(
        find.byKey(const Key('nfc_debug_simulate_field')),
        '04:a2:24:3b:6c:5e:80',
      );
      now = now.add(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('nfc_debug_simulate_button')));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.byKey(const Key('nfc_debug_recent_tags_card')),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('آخر 5 كروت مقروءة (1)'), findsOneWidget);
      expect(find.text('1. 04A2243B6C5E80'), findsOneWidget);

      // Advance 1.5s and simulate again -> accepted.
      now = now.add(const Duration(milliseconds: 1500));
      await tester.tap(find.byKey(const Key('nfc_debug_simulate_button')));
      await tester.pumpAndSettle();
      expect(find.text('آخر 5 كروت مقروءة (2)'), findsOneWidget);

      // Invalid hex shows calm tagUnreadable message and keeps scanning active.
      await tester.enterText(
        find.byKey(const Key('nfc_debug_simulate_field')),
        'invalid-tag',
      );
      await tester.tap(find.byKey(const Key('nfc_debug_simulate_button')));
      await tester.pumpAndSettle();
      expect(noop.isScanning, isTrue);

      await tester.drag(find.byType(ListView), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(
        find.text(const NfcScanError.tagUnreadable().message),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'NfcDebugPage stops scan on pause and dispose, reopens on resume, and shows calm message when openNfcSettings fails',
    (tester) async {
      final fake = FakeNfcService(
        currentAvailability: NfcAvailability.supported,
        openSettingsResult: false,
      );

      await tester.pumpWidget(_buildTestApp(fake));
      await tester.pumpAndSettle();

      expect(find.text('التوفر: مدعوم'), findsOneWidget);

      // Failing openNfcSettings returns false and surfaces a calm message.
      await tester.tap(find.byKey(const Key('nfc_debug_open_settings_button')));
      await tester.pumpAndSettle();
      expect(fake.openSettingsCalls, 1);
      expect(
        find.text(
          'تعذّر فتح إعدادات NFC من هنا، يمكنك فتحها يدويًا من إعدادات الجهاز.',
        ),
        findsOneWidget,
      );

      // Start scanning.
      await tester.tap(find.byKey(const Key('nfc_debug_toggle_scan_button')));
      await tester.pumpAndSettle();
      expect(fake.isScanning, isTrue);

      // App pause stops scan (following Flutter's lifecycle state machine).
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(fake.isScanning, isFalse);

      // App resume reopens scan while page is visible.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fake.isScanning, isTrue);

      final startCallsBeforeDispose = fake.startScanCalls;

      // Disposing the page stops scan and prevents reopening on resume.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(fake.isScanning, isFalse);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(fake.isScanning, isFalse);
      expect(fake.startScanCalls, startCallsBeforeDispose);
    },
  );
}
