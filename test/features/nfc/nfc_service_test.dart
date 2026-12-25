import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nfc_manager/nfc_manager.dart' as nfc;
import 'package:rafeeq/features/nfc/data/nfc_service.dart';
import 'package:rafeeq/features/nfc/state/nfc_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Tag UID normalization', () {
    test('normalizes raw bytes to uppercase hex without separators', () {
      expect(
        normalizeNfcTagIdBytes(const [0x04, 0x0a, 0x24, 0x3b, 0x6c, 0x5e, 0x80]),
        '040A243B6C5E80',
      );
      expect(normalizeNfcTagIdBytes(const [0x00, 0xff]), '00FF');
      expect(normalizeNfcTagIdBytes(const []), isNull);
      expect(normalizeNfcTagIdBytes(null), isNull);
    });

    test('normalizes hex strings with separators, prefix, and lowercase', () {
      expect(
        normalizeNfcTagIdString('04:a2-24 3b_6c:5e:80'),
        '04A2243B6C5E80',
      );
      expect(normalizeNfcTagIdString('0x04a2243b'), '04A2243B');
      expect(normalizeNfcTagIdString(''), isNull);
      expect(normalizeNfcTagIdString('   '), isNull);
      expect(normalizeNfcTagIdString('04A'), isNull);
      expect(normalizeNfcTagIdString('not-hex!'), isNull);
    });
  });

  group('Duplicate suppression', () {
    test('suppresses same tagId within 1.5s and allows after 1.5s or different tag', () {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final suppressor = NfcDuplicateSuppressor(
        window: const Duration(milliseconds: 1500),
        clock: () => now,
      );

      expect(suppressor.shouldEmit('04A2243B6C5E80'), isTrue);

      now = now.add(const Duration(milliseconds: 500));
      expect(suppressor.shouldEmit('04A2243B6C5E80'), isFalse);

      now = now.add(const Duration(milliseconds: 999)); // total 1499ms
      expect(suppressor.shouldEmit('04A2243B6C5E80'), isFalse);

      // Different tag is emitted immediately.
      expect(suppressor.shouldEmit('11223344'), isTrue);

      // Returning to the first tag right away works because last tag changed.
      expect(suppressor.shouldEmit('04A2243B6C5E80'), isTrue);

      // Exactly 1500ms later, same tag is accepted again.
      now = now.add(const Duration(milliseconds: 1500));
      expect(suppressor.shouldEmit('04A2243B6C5E80'), isTrue);
    });

    test('real reads and debug simulated reads share the same pipeline and suppressor', () async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final logged = <String>[];
      final fake = FakeNfcService(
        currentAvailability: NfcAvailability.enabled,
        clock: () => now,
        tagLogger: logged.add,
      );

      final received = <String>[];
      final sub = fake.startScan().listen(received.add);
      await Future<void>.delayed(Duration.zero);

      // Hardware read emits normalized tagId.
      expect(
        fake.emitRawTagBytes(const [0x04, 0xa2, 0x24, 0x3b, 0x6c, 0x5e, 0x80]),
        isTrue,
      );

      // Simulated read of the same tag within 1.5s is suppressed.
      now = now.add(const Duration(milliseconds: 800));
      expect(fake.simulateTagRead('04:a2:24:3b:6c:5e:80'), isFalse);

      // After 1.5s, simulated read emits through the same pipeline.
      now = now.add(const Duration(milliseconds: 800));
      expect(fake.simulateTagRead('04-a2-24-3b-6c-5e-80'), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(received, ['04A2243B6C5E80', '04A2243B6C5E80']);
      expect(logged, ['04A2243B6C5E80', '04A2243B6C5E80']);

      await sub.cancel();
    });
  });

  group('Availability states and platform factory', () {
    test('createPlatformNfcService selects AndroidNfcService only on Android', () {
      expect(
        createPlatformNfcService(isWebOverride: true),
        isA<NoOpNfcService>(),
      );
      expect(
        createPlatformNfcService(
          isWebOverride: false,
          platformOverride: TargetPlatform.windows,
        ),
        isA<NoOpNfcService>(),
      );
      expect(
        createPlatformNfcService(
          isWebOverride: false,
          platformOverride: TargetPlatform.iOS,
        ),
        isA<NoOpNfcService>(),
      );
      expect(
        createPlatformNfcService(
          isWebOverride: false,
          platformOverride: TargetPlatform.android,
        ),
        isA<AndroidNfcService>(),
      );
    });

    test('FakeNfcService reports all availability states accurately', () async {
      final fake = FakeNfcService();
      for (final state in NfcAvailability.values) {
        fake.currentAvailability = state;
        expect(await fake.availability(), state);
        expect(fake.isSupported, state != NfcAvailability.unsupported);
      }
    });

    test('AndroidNfcService maps nfc_manager availability and handles errors', () async {
      nfc.NfcAvailability nextResult = nfc.NfcAvailability.enabled;
      var throwOnCheck = false;

      final service = AndroidNfcService(
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        availabilityChecker: () async {
          if (throwOnCheck) {
            throw PlatformException(code: 'unavailable');
          }
          return nextResult;
        },
      );

      expect(await service.availability(), NfcAvailability.enabled);

      nextResult = nfc.NfcAvailability.disabled;
      expect(await service.availability(), NfcAvailability.disabled);

      nextResult = nfc.NfcAvailability.unsupported;
      expect(await service.availability(), NfcAvailability.unsupported);

      throwOnCheck = true;
      expect(await service.availability(), NfcAvailability.unsupported);
    });
  });

  group('Error handling, stopScan idempotency, and settings launch', () {
    test('stopScan is strictly idempotent', () async {
      final fake = FakeNfcService();
      final sub = fake.startScan().listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(fake.isScanning, isTrue);

      await fake.stopScan();
      await fake.stopScan();
      await fake.stopScan();

      expect(fake.isScanning, isFalse);
      expect(fake.stopScanCalls, 3);
      expect(fake.actualStopCount, 1);

      await sub.cancel();
    });

    test('nfcOff stops the session', () async {
      final fake = FakeNfcService(
        currentAvailability: NfcAvailability.disabled,
      );
      final errors = <Object>[];

      final sub = fake.startScan().listen(
        (_) {},
        onError: errors.add,
      );
      await Future<void>.delayed(Duration.zero);

      expect(errors, [const NfcScanError.nfcOff()]);
      expect(fake.isScanning, isFalse);

      await sub.cancel();
    });

    test('sessionFailed stops the session', () async {
      final fake = FakeNfcService(
        currentAvailability: NfcAvailability.enabled,
        startSessionError: const NfcScanError.sessionFailed(),
      );
      final errors = <Object>[];

      final sub = fake.startScan().listen(
        (_) {},
        onError: errors.add,
      );
      await Future<void>.delayed(Duration.zero);

      expect(errors, [const NfcScanError.sessionFailed()]);
      expect(fake.isScanning, isFalse);

      await sub.cancel();
    });

    test('tagUnreadable surfaces calm error and keeps the session running', () async {
      final fake = FakeNfcService(
        currentAvailability: NfcAvailability.enabled,
      );
      final tags = <String>[];
      final errors = <Object>[];

      final sub = fake.startScan().listen(
        tags.add,
        onError: errors.add,
        cancelOnError: false,
      );
      await Future<void>.delayed(Duration.zero);

      // Unreadable empty hardware read.
      expect(fake.emitRawTagBytes(const []), isFalse);
      await Future<void>.delayed(Duration.zero);

      expect(errors, [const NfcScanError.tagUnreadable()]);
      expect(fake.isScanning, isTrue);

      // Subsequent valid tag read still works in the same session!
      expect(fake.emitRawTagBytes(const [0x04, 0xab, 0xcd]), isTrue);
      await Future<void>.delayed(Duration.zero);

      expect(tags, ['04ABCD']);
      expect(fake.isScanning, isTrue);

      await sub.cancel();
    });

    test('AndroidNfcService keeps hardware session running on tagUnreadable and stops on sessionFailed', () async {
      void Function(nfc.NfcTag)? discoveredCallback;
      var stopCalls = 0;
      var failStart = false;
      Uint8List? extractedBytes;

      final service = AndroidNfcService(
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        availabilityChecker: () async => nfc.NfcAvailability.enabled,
        sessionStarter: ({
          required Set<nfc.NfcPollingOption> pollingOptions,
          required void Function(nfc.NfcTag tag) onDiscovered,
        }) async {
          if (failStart) {
            throw PlatformException(code: 'session_error');
          }
          discoveredCallback = onDiscovered;
        },
        sessionStopper: () async {
          stopCalls++;
        },
        tagIdExtractor: (_) => extractedBytes,
      );

      final tags = <String>[];
      final errors = <Object>[];
      final sub = service.startScan().listen(
        tags.add,
        onError: errors.add,
        cancelOnError: false,
      );
      await Future<void>.delayed(Duration.zero);

      expect(discoveredCallback, isNotNull);

      // Unreadable tag emits error without stopping the hardware session.
      extractedBytes = null;
      discoveredCallback!(const nfc.NfcTag(data: 'bad'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, [const NfcScanError.tagUnreadable()]);
      expect(service.isScanning, isTrue);
      expect(stopCalls, 0);

      // Next valid tag still emits.
      extractedBytes = Uint8List.fromList(const [0x04, 0x0f, 0xaa]);
      discoveredCallback!(const nfc.NfcTag(data: 'ok'));
      await Future<void>.delayed(Duration.zero);
      expect(tags, ['040FAA']);
      expect(service.isScanning, isTrue);

      await service.stopScan();
      expect(stopCalls, 1);
      await sub.cancel();

      // Starting when hardware throws stops session and surfaces sessionFailed.
      failStart = true;
      final failErrors = <Object>[];
      final sub2 = service.startScan().listen((_) {}, onError: failErrors.add);
      await Future<void>.delayed(Duration.zero);
      expect(failErrors, [const NfcScanError.sessionFailed()]);
      expect(service.isScanning, isFalse);
      await sub2.cancel();
    });

    test('openNfcSettings returns true on launch and false when launch fails', () async {
      var shouldThrow = false;
      final service = AndroidNfcService(
        isWebOverride: false,
        platformOverride: TargetPlatform.android,
        settingsLauncher: () async {
          if (shouldThrow) {
            throw PlatformException(code: 'no_activity');
          }
        },
      );

      expect(await service.openNfcSettings(), isTrue);

      shouldThrow = true;
      expect(await service.openNfcSettings(), isFalse);
    });
  });

  group('Debug simulator', () {
    test('works via provider even when availability is unsupported (NoOpNfcService)', () async {
      var now = DateTime(2026, 1, 1, 12, 0, 0);
      final noop = NoOpNfcService(clock: () => now);

      final container = ProviderContainer(
        overrides: [
          nfcServiceProvider.overrideWithValue(noop),
        ],
      );
      addTearDown(container.dispose);

      expect(await noop.availability(), NfcAvailability.unsupported);
      final simulator = container.read(nfcDebugSimulatorProvider);
      expect(simulator, isNotNull);

      final tags = <String>[];
      final errors = <Object>[];
      final sub = noop.startScan().listen(
        tags.add,
        onError: errors.add,
        cancelOnError: false,
      );

      // Normalizes and emits even on unsupported platform.
      expect(simulator!.emitTag('04:a2:24:3b:6c:5e:80'), isTrue);
      // Duplicate within 1.5s is suppressed.
      now = now.add(const Duration(milliseconds: 500));
      expect(simulator.emitTag('04A2243B6C5E80'), isFalse);
      // Invalid input triggers tagUnreadable without ending session.
      expect(simulator.emitTag('not-valid'), isFalse);
      // After 1.5s, same tag emits again.
      now = now.add(const Duration(milliseconds: 1100));
      expect(simulator.emitTag('04A2243B6C5E80'), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(tags, ['04A2243B6C5E80', '04A2243B6C5E80']);
      expect(errors, [const NfcScanError.tagUnreadable()]);
      expect(noop.isScanning, isTrue);

      await sub.cancel();
      expect(noop.isScanning, isFalse);
    });

    test('blocks simulation when release mode guard is active', () async {
      final noopRelease = NoOpNfcService(debugModeOverride: false);
      final sub = noopRelease.startScan().listen((_) {});
      expect(noopRelease.isScanning, isFalse);
      expect(noopRelease.simulateTagRead('04A2243B6C5E80'), isFalse);
      await sub.cancel();

      final fakeRelease = FakeNfcService(
        currentAvailability: NfcAvailability.unsupported,
        debugModeOverride: false,
      );
      final sub2 = fakeRelease.startScan().listen((_) {});
      await Future<void>.delayed(Duration.zero);
      expect(fakeRelease.isScanning, isFalse);
      expect(fakeRelease.simulateTagRead('04A2243B6C5E80'), isFalse);
      await sub2.cancel();
    });
  });

  group('NfcScanLifecycleBinding', () {
    testWidgets(
      'stops on pause/inactive and dispose, reopens on resume only while visible, and keeps scanning on tagUnreadable',
      (tester) async {
        final fake = FakeNfcService(
          currentAvailability: NfcAvailability.enabled,
        );
        var screenVisible = true;
        final tags = <String>[];
        final errors = <NfcScanError>[];

        final binding = NfcScanLifecycleBinding(
          nfcService: fake,
          shouldResume: () => screenVisible,
          onTagRead: tags.add,
          onError: errors.add,
        );

        binding.attach();
        await binding.startScan();
        await tester.pump();
        expect(fake.isScanning, isTrue);
        expect(fake.startScanCalls, 1);

        // Unreadable tag surfaces calm error and keeps scanning active.
        fake.emitRawTagBytes(const []);
        await tester.pump();
        expect(errors, [const NfcScanError.tagUnreadable()]);
        expect(fake.isScanning, isTrue);

        // App inactive stops scan.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await tester.pump();
        expect(fake.isScanning, isFalse);

        // Resuming while NOT visible does NOT reopen scan.
        screenVisible = false;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(fake.isScanning, isFalse);
        expect(fake.startScanCalls, 1);

        // Resuming while visible DOES reopen scan.
        screenVisible = true;
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(fake.isScanning, isTrue);
        expect(fake.startScanCalls, 2);

        // App paused stops scan.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await tester.pump();
        expect(fake.isScanning, isFalse);

        // Resuming while visible reopens scan.
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(fake.isScanning, isTrue);
        expect(fake.startScanCalls, 3);

        // Detach (dispose) stops scan and prevents future reopens.
        await binding.detach();
        await tester.pump();
        expect(fake.isScanning, isFalse);

        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await tester.pump();
        expect(fake.isScanning, isFalse);
        expect(fake.startScanCalls, 3);
      },
    );

    testWidgets(
      'stops scanning on nfcOff and sessionFailed errors',
      (tester) async {
        final fake = FakeNfcService(
          currentAvailability: NfcAvailability.disabled,
        );
        final errors = <NfcScanError>[];
        final binding = NfcScanLifecycleBinding(
          nfcService: fake,
          onError: errors.add,
        );

        binding.attach();
        await binding.startScan();
        await tester.pump();

        expect(errors, [const NfcScanError.nfcOff()]);
        expect(fake.isScanning, isFalse);

        // Now test sessionFailed.
        fake.currentAvailability = NfcAvailability.enabled;
        fake.startSessionError = const NfcScanError.sessionFailed();
        await binding.startScan();
        await tester.pump();

        expect(
          errors,
          [const NfcScanError.nfcOff(), const NfcScanError.sessionFailed()],
        );
        expect(fake.isScanning, isFalse);

        await binding.detach();
      },
    );
  });
}
