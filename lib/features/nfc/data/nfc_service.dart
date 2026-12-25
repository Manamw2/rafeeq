import 'dart:async';

import 'package:android_intent_plus/android_intent.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:nfc_manager/nfc_manager.dart' as nfc;
import 'package:nfc_manager/nfc_manager_android.dart' as nfc_android;

/// Returns whether foreground NFC hardware reading is supported on this platform.
///
/// Rafeeq supports Android-only foreground NFC reading; web and desktop return
/// `false` so non-Android builds never touch NFC platform channels.
bool isNfcPlatformSupported({
  bool? isWebOverride,
  TargetPlatform? platformOverride,
}) {
  final isWeb = isWebOverride ?? kIsWeb;
  if (isWeb) return false;
  final platform = platformOverride ?? defaultTargetPlatform;
  return platform == TargetPlatform.android;
}

/// Parses a hex tag identifier string (ignoring whitespace and `:`, `-`, `_`
/// separators and an optional `0x` prefix) into raw bytes.
///
/// Returns `null` if [raw] is empty, has odd length, or contains non-hex characters.
Uint8List? parseNfcTagIdHexToBytes(String? raw) {
  if (raw == null) return null;
  var cleaned = raw.trim();
  if (cleaned.startsWith('0x') || cleaned.startsWith('0X')) {
    cleaned = cleaned.substring(2);
  }
  cleaned = cleaned.replaceAll(RegExp(r'[\s:\-_]+'), '');
  if (cleaned.isEmpty || cleaned.length.isOdd) return null;
  if (!RegExp(r'^[0-9A-Fa-f]+$').hasMatch(cleaned)) return null;

  final bytes = Uint8List(cleaned.length ~/ 2);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = int.parse(cleaned.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return bytes;
}

/// Normalizes raw NFC tag UID bytes into an uppercase hexadecimal string with
/// no separators (e.g. `[0x04, 0x0a, 0xff]` -> `'040AFF'`).
///
/// Returns `null` when [bytes] is `null` or empty.
String? normalizeNfcTagIdBytes(List<int>? bytes) {
  if (bytes == null || bytes.isEmpty) return null;
  final buffer = StringBuffer();
  for (final byte in bytes) {
    buffer.write((byte & 0xFF).toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString().toUpperCase();
}

/// Normalizes a raw hex tag identifier string using the exact same byte
/// normalization rules as hardware tag reads.
String? normalizeNfcTagIdString(String? raw) {
  return normalizeNfcTagIdBytes(parseNfcTagIdHexToBytes(raw));
}

/// Current NFC availability on the device.
enum NfcAvailability {
  /// NFC hardware is present on the device (generic supported state).
  supported,

  /// NFC hardware is present and currently turned on.
  enabled,

  /// NFC hardware is present but currently turned off in system settings.
  disabled,

  /// NFC hardware or platform support is unavailable.
  unsupported;

  bool get isSupported => this != NfcAvailability.unsupported;
}

/// Calm, categorized error codes for NFC reading.
enum NfcErrorCode {
  nfcOff,
  sessionFailed,
  tagUnreadable,
}

/// Calm error type surfaced by [NfcService] without alarming wording.
class NfcScanError implements Exception {
  const NfcScanError({
    required this.code,
    required this.message,
  });

  const NfcScanError.nfcOff()
      : code = NfcErrorCode.nfcOff,
        message = 'خاصية NFC غير مفعّلة حاليًا، يمكنك تشغيلها من الإعدادات.';

  const NfcScanError.sessionFailed()
      : code = NfcErrorCode.sessionFailed,
        message = 'تعذّر بدء قراءة الكارت الآن، جرّب مرة أخرى.';

  const NfcScanError.tagUnreadable()
      : code = NfcErrorCode.tagUnreadable,
        message = 'لم نتمكن من قراءة هذا الكارت، قرّبه مرة أخرى بهدوء.';

  final NfcErrorCode code;
  final String message;

  /// Only [NfcErrorCode.nfcOff] and [NfcErrorCode.sessionFailed] stop a scan.
  /// [NfcErrorCode.tagUnreadable] keeps the session running for the next tap.
  bool get stopsSession => code != NfcErrorCode.tagUnreadable;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is NfcScanError &&
            runtimeType == other.runtimeType &&
            code == other.code &&
            message == other.message;
  }

  @override
  int get hashCode => Object.hash(code, message);

  @override
  String toString() => 'NfcScanError(${code.name})';
}

typedef NfcClock = DateTime Function();
typedef NfcTagLogger = void Function(String normalizedTagId);

/// Default window during which repeated reads of the same tag UID are ignored.
const Duration kDefaultNfcDuplicateWindow = Duration(milliseconds: 1500);

/// Suppresses duplicate reads of the same normalized `tagId` within [window]
/// so a single tap produces one event.
class NfcDuplicateSuppressor {
  NfcDuplicateSuppressor({
    this.window = kDefaultNfcDuplicateWindow,
    NfcClock? clock,
  }) : _clock = clock ?? DateTime.now;

  final Duration window;
  final NfcClock _clock;

  String? _lastTagId;
  DateTime? _lastAcceptedAt;

  /// Returns `true` if [normalizedTagId] should be emitted now, or `false` if
  /// the same tag was already emitted within [window].
  bool shouldEmit(String normalizedTagId) {
    final now = _clock();
    final lastId = _lastTagId;
    final lastAt = _lastAcceptedAt;
    if (lastId == normalizedTagId && lastAt != null) {
      final elapsed = now.difference(lastAt);
      if (!elapsed.isNegative && elapsed < window) {
        return false;
      }
    }
    _lastTagId = normalizedTagId;
    _lastAcceptedAt = now;
    return true;
  }

  /// Clears remembered duplicate state.
  void reset() {
    _lastTagId = null;
    _lastAcceptedAt = null;
  }
}

/// Shared read pipeline used by both hardware tag reads and debug-only
/// simulated reads so normalization, duplicate suppression, logging, and
/// unreadable-tag handling follow one identical path.
class _NfcReadPipeline {
  _NfcReadPipeline({
    Duration duplicateWindow = kDefaultNfcDuplicateWindow,
    NfcClock? clock,
    NfcTagLogger? tagLogger,
  }) : _suppressor = NfcDuplicateSuppressor(
          window: duplicateWindow,
          clock: clock,
        ),
        _tagLogger = tagLogger ?? _defaultTagLogger;

  static void _defaultTagLogger(String normalizedTagId) {
    if (kDebugMode) {
      // Never log anything beyond the normalized tagId.
      debugPrint('NFC tagId: $normalizedTagId');
    }
  }

  final NfcDuplicateSuppressor _suppressor;
  final NfcTagLogger _tagLogger;

  StreamController<String>? _controller;

  bool get isActive => _controller != null && !_controller!.isClosed;

  Stream<String> open({required void Function() onExternalCancel}) {
    close();
    late final StreamController<String> controller;
    controller = StreamController<String>(
      onCancel: () {
        if (identical(_controller, controller)) {
          scheduleMicrotask(() {
            if (identical(_controller, controller)) {
              onExternalCancel();
            }
          });
        }
      },
    );
    _controller = controller;
    return controller.stream;
  }

  /// Processes raw UID bytes through normalization and duplicate suppression.
  ///
  /// Returns `true` if a normalized `tagId` was emitted. If [rawBytes] is null
  /// or empty, emits [NfcScanError.tagUnreadable] and keeps the session active.
  bool processTagBytes(List<int>? rawBytes) {
    final controller = _controller;
    if (controller == null || controller.isClosed) {
      return false;
    }

    final normalized = normalizeNfcTagIdBytes(rawBytes);
    if (normalized == null) {
      controller.addError(const NfcScanError.tagUnreadable());
      return false;
    }

    if (!_suppressor.shouldEmit(normalized)) {
      return false;
    }

    _tagLogger(normalized);
    controller.add(normalized);
    return true;
  }

  /// Processes a raw hex tag string through the exact same byte pipeline as a
  /// hardware tag read.
  bool processRawTagString(String rawTagId) {
    return processTagBytes(parseNfcTagIdHexToBytes(rawTagId));
  }

  void emitError(NfcScanError error) {
    final controller = _controller;
    if (controller == null || controller.isClosed) {
      return;
    }
    controller.addError(error);
  }

  void close() {
    final controller = _controller;
    _controller = null;
    _suppressor.reset();
    if (controller != null && !controller.isClosed) {
      unawaited(controller.close());
    }
  }
}

/// Foreground read-only NFC service abstraction.
///
/// Never writes to tags and never logs anything beyond the normalized `tagId`.
abstract class NfcService {
  /// Whether this service supports NFC hardware on the current platform.
  bool get isSupported;

  /// Whether a scan session is currently active.
  bool get isScanning;

  /// Checks current NFC availability on the device.
  Future<NfcAvailability> availability();

  /// Starts a foreground read-only scan session emitting one normalized
  /// uppercase hex `tagId` per tap (with ~1.5s duplicate suppression).
  ///
  /// Errors are surfaced as [NfcScanError] on the returned stream:
  /// - [NfcErrorCode.nfcOff] and [NfcErrorCode.sessionFailed] stop the session.
  /// - [NfcErrorCode.tagUnreadable] keeps the session running.
  Stream<String> startScan();

  /// Stops the active scan session, if any. Strictly idempotent.
  Future<void> stopScan();

  /// Opens the Android NFC settings screen.
  ///
  /// Returns `true` if the settings screen launched, or `false` if unsupported
  /// or if launching failed.
  Future<bool> openNfcSettings();

  /// Debug-only hook to emit [rawTagId] through the exact same normalization and
  /// duplicate-suppression pipeline as a real read.
  ///
  /// Always returns `false` outside [kDebugMode] so release builds cannot
  /// simulate cards.
  bool simulateTagRead(String rawTagId);
}

/// Debug-only simulator exposed via Riverpod for the NFC debug page and the
/// upcoming scan screen.
///
/// Outside [kDebugMode], `nfcDebugSimulatorProvider` returns `null` and
/// [emitTag] is a dead-code-eliminated no-op.
class NfcDebugSimulator {
  const NfcDebugSimulator(this._service);

  static const String defaultTagId = '04A2243B6C5E80';

  final NfcService _service;

  bool emitTag(String rawTagId) {
    if (!kDebugMode) return false;
    return _service.simulateTagRead(rawTagId);
  }
}

/// Creates the platform-appropriate [NfcService], falling back to
/// [NoOpNfcService] on Web and non-Android platforms.
NfcService createPlatformNfcService({
  bool? isWebOverride,
  TargetPlatform? platformOverride,
}) {
  if (!isNfcPlatformSupported(
    isWebOverride: isWebOverride,
    platformOverride: platformOverride,
  )) {
    return NoOpNfcService();
  }
  return AndroidNfcService();
}

typedef AndroidNfcSettingsLauncher = Future<void> Function();
typedef NfcAvailabilityChecker = Future<nfc.NfcAvailability> Function();
typedef NfcSessionStarter = Future<void> Function({
  required Set<nfc.NfcPollingOption> pollingOptions,
  required void Function(nfc.NfcTag tag) onDiscovered,
});
typedef NfcSessionStopper = Future<void> Function();
typedef NfcTagIdExtractor = Uint8List? Function(nfc.NfcTag tag);

/// Android foreground read-only [NfcService] backed by `package:nfc_manager`
/// (v4.x API) and `package:android_intent_plus`.
class AndroidNfcService implements NfcService {
  AndroidNfcService({
    NfcAvailabilityChecker? availabilityChecker,
    NfcSessionStarter? sessionStarter,
    NfcSessionStopper? sessionStopper,
    NfcTagIdExtractor? tagIdExtractor,
    AndroidNfcSettingsLauncher? settingsLauncher,
    Duration duplicateWindow = kDefaultNfcDuplicateWindow,
    NfcClock? clock,
    NfcTagLogger? tagLogger,
    this.isWebOverride,
    this.platformOverride,
    @visibleForTesting this.debugModeOverride,
  }) : _availabilityChecker = availabilityChecker ?? _defaultAvailabilityChecker,
       _sessionStarter = sessionStarter ?? _defaultSessionStarter,
       _sessionStopper = sessionStopper ?? _defaultSessionStopper,
       _tagIdExtractor = tagIdExtractor ?? _defaultTagIdExtractor,
       _settingsLauncher = settingsLauncher ?? _defaultSettingsLauncher,
       _pipeline = _NfcReadPipeline(
         duplicateWindow: duplicateWindow,
         clock: clock,
         tagLogger: tagLogger,
       );

  static const Set<nfc.NfcPollingOption> _pollingOptions = {
    nfc.NfcPollingOption.iso14443,
    nfc.NfcPollingOption.iso15693,
    nfc.NfcPollingOption.iso18092,
  };

  static Future<nfc.NfcAvailability> _defaultAvailabilityChecker() {
    return nfc.NfcManager.instance.checkAvailability();
  }

  static Future<void> _defaultSessionStarter({
    required Set<nfc.NfcPollingOption> pollingOptions,
    required void Function(nfc.NfcTag tag) onDiscovered,
  }) {
    return nfc.NfcManager.instance.startSession(
      pollingOptions: pollingOptions,
      onDiscovered: onDiscovered,
    );
  }

  static Future<void> _defaultSessionStopper() {
    return nfc.NfcManager.instance.stopSession();
  }

  static Uint8List? _defaultTagIdExtractor(nfc.NfcTag tag) {
    try {
      return nfc_android.NfcTagAndroid.from(tag)?.id;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _defaultSettingsLauncher() async {
    const intent = AndroidIntent(
      action: 'android.settings.NFC_SETTINGS',
    );
    await intent.launch();
  }

  final NfcAvailabilityChecker _availabilityChecker;
  final NfcSessionStarter _sessionStarter;
  final NfcSessionStopper _sessionStopper;
  final NfcTagIdExtractor _tagIdExtractor;
  final AndroidNfcSettingsLauncher _settingsLauncher;
  final bool? isWebOverride;
  final TargetPlatform? platformOverride;
  @visibleForTesting
  final bool? debugModeOverride;
  final _NfcReadPipeline _pipeline;

  int _sessionToken = 0;
  bool _hardwareSessionActive = false;

  bool get _simulationAllowed => kDebugMode && (debugModeOverride ?? true);

  @override
  bool get isSupported => isNfcPlatformSupported(
    isWebOverride: isWebOverride,
    platformOverride: platformOverride,
  );

  @override
  bool get isScanning => _pipeline.isActive;

  @override
  Future<NfcAvailability> availability() async {
    if (!isSupported) return NfcAvailability.unsupported;
    try {
      final result = await _availabilityChecker();
      return switch (result) {
        nfc.NfcAvailability.enabled => NfcAvailability.enabled,
        nfc.NfcAvailability.disabled => NfcAvailability.disabled,
        nfc.NfcAvailability.unsupported => NfcAvailability.unsupported,
      };
    } on UnsupportedError {
      return NfcAvailability.unsupported;
    } on PlatformException {
      return NfcAvailability.unsupported;
    } on MissingPluginException {
      return NfcAvailability.unsupported;
    } catch (_) {
      return NfcAvailability.unsupported;
    }
  }

  @override
  Stream<String> startScan() {
    final token = ++_sessionToken;
    if (_hardwareSessionActive) {
      _hardwareSessionActive = false;
      unawaited(_stopHardwareSessionQuietly());
    }

    final stream = _pipeline.open(
      onExternalCancel: () {
        if (token == _sessionToken) {
          unawaited(stopScan());
        }
      },
    );

    unawaited(_startHardwareSessionIfAvailable(token));
    return stream;
  }

  Future<void> _startHardwareSessionIfAvailable(int token) async {
    final currentAvailability = await availability();
    if (token != _sessionToken || !_pipeline.isActive) {
      return;
    }

    if (currentAvailability == NfcAvailability.disabled) {
      _pipeline.emitError(const NfcScanError.nfcOff());
      await stopScan();
      return;
    }

    if (currentAvailability == NfcAvailability.unsupported) {
      if (_simulationAllowed) {
        // In debug builds, keep the pipeline open so simulated cards work even
        // on devices/emulators without NFC hardware.
        return;
      }
      await stopScan();
      return;
    }

    try {
      _hardwareSessionActive = true;
      await _sessionStarter(
        pollingOptions: _pollingOptions,
        onDiscovered: (nfc.NfcTag tag) {
          if (token != _sessionToken || !_pipeline.isActive) {
            return;
          }
          // Read UID only; never write to tags or log raw tag contents.
          final rawBytes = _tagIdExtractor(tag);
          _pipeline.processTagBytes(rawBytes);
        },
      );
    } catch (_) {
      _hardwareSessionActive = false;
      if (token != _sessionToken) {
        return;
      }
      _pipeline.emitError(const NfcScanError.sessionFailed());
      await stopScan();
      return;
    }

    if (token != _sessionToken || !_pipeline.isActive) {
      _hardwareSessionActive = false;
      await _stopHardwareSessionQuietly();
    }
  }

  @override
  Future<void> stopScan() async {
    _sessionToken++;
    final wasHardwareActive = _hardwareSessionActive;
    _hardwareSessionActive = false;
    _pipeline.close();
    if (wasHardwareActive) {
      await _stopHardwareSessionQuietly();
    }
  }

  Future<void> _stopHardwareSessionQuietly() async {
    try {
      await _sessionStopper();
    } catch (_) {
      // Ignore stop errors so stopScan remains strictly idempotent.
    }
  }

  @override
  Future<bool> openNfcSettings() async {
    if (!isSupported) return false;
    try {
      await _settingsLauncher();
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  bool simulateTagRead(String rawTagId) {
    if (!kDebugMode) return false;
    if (!_simulationAllowed) return false;
    return _pipeline.processRawTagString(rawTagId);
  }
}

/// Safe no-op [NfcService] for Web and non-Android platforms.
///
/// In [kDebugMode], [startScan] keeps the shared read pipeline open without
/// hardware so debug card simulation still works on unsupported platforms.
/// In release builds, [startScan] returns an empty closed stream and
/// [simulateTagRead] is a dead-code-eliminated no-op.
class NoOpNfcService implements NfcService {
  NoOpNfcService({
    Duration duplicateWindow = kDefaultNfcDuplicateWindow,
    NfcClock? clock,
    NfcTagLogger? tagLogger,
    @visibleForTesting this.debugModeOverride,
  }) : _pipeline = _NfcReadPipeline(
         duplicateWindow: duplicateWindow,
         clock: clock,
         tagLogger: tagLogger,
       );

  @visibleForTesting
  final bool? debugModeOverride;
  final _NfcReadPipeline _pipeline;

  bool get _simulationAllowed => kDebugMode && (debugModeOverride ?? true);

  @override
  bool get isSupported => false;

  @override
  bool get isScanning => _pipeline.isActive;

  @override
  Future<NfcAvailability> availability() async => NfcAvailability.unsupported;

  @override
  Stream<String> startScan() {
    if (!_simulationAllowed) {
      return const Stream<String>.empty();
    }
    return _pipeline.open(
      onExternalCancel: () {
        unawaited(stopScan());
      },
    );
  }

  @override
  Future<void> stopScan() async {
    _pipeline.close();
  }

  @override
  Future<bool> openNfcSettings() async => false;

  @override
  bool simulateTagRead(String rawTagId) {
    if (!kDebugMode) return false;
    if (!_simulationAllowed) return false;
    return _pipeline.processRawTagString(rawTagId);
  }
}

/// Configurable fake [NfcService] for unit and widget tests.
class FakeNfcService implements NfcService {
  FakeNfcService({
    this.currentAvailability = NfcAvailability.enabled,
    this.startSessionError,
    this.openSettingsResult = true,
    this.openSettingsError,
    Duration duplicateWindow = kDefaultNfcDuplicateWindow,
    NfcClock? clock,
    NfcTagLogger? tagLogger,
    @visibleForTesting this.debugModeOverride,
  }) : _pipeline = _NfcReadPipeline(
         duplicateWindow: duplicateWindow,
         clock: clock,
         tagLogger: tagLogger,
       );

  NfcAvailability currentAvailability;
  NfcScanError? startSessionError;
  bool openSettingsResult;
  Object? openSettingsError;

  @visibleForTesting
  final bool? debugModeOverride;
  final _NfcReadPipeline _pipeline;

  int availabilityCalls = 0;
  int startScanCalls = 0;
  int stopScanCalls = 0;
  int actualStopCount = 0;
  int openSettingsCalls = 0;
  int simulatedReadCalls = 0;

  int _sessionToken = 0;

  bool get _simulationAllowed => kDebugMode && (debugModeOverride ?? true);

  @override
  bool get isSupported => currentAvailability.isSupported;

  @override
  bool get isScanning => _pipeline.isActive;

  @override
  Future<NfcAvailability> availability() async {
    availabilityCalls++;
    return currentAvailability;
  }

  @override
  Stream<String> startScan() {
    startScanCalls++;
    final token = ++_sessionToken;
    final stream = _pipeline.open(
      onExternalCancel: () {
        if (token == _sessionToken) {
          unawaited(stopScan());
        }
      },
    );
    unawaited(_validateSessionStart(token));
    return stream;
  }

  Future<void> _validateSessionStart(int token) async {
    final avail = await availability();
    if (token != _sessionToken || !_pipeline.isActive) {
      return;
    }

    if (avail == NfcAvailability.disabled) {
      _pipeline.emitError(const NfcScanError.nfcOff());
      await stopScan();
      return;
    }

    if (avail == NfcAvailability.unsupported) {
      if (_simulationAllowed) {
        return;
      }
      await stopScan();
      return;
    }

    if (startSessionError != null) {
      final error = startSessionError!;
      _pipeline.emitError(error);
      if (error.stopsSession) {
        await stopScan();
      }
    }
  }

  /// Simulates a hardware tag read with raw UID bytes through the same
  /// normalization and duplicate-suppression pipeline.
  bool emitRawTagBytes(List<int>? rawBytes) {
    return _pipeline.processTagBytes(rawBytes);
  }

  /// Injects a calm [NfcScanError] into the active scan stream.
  ///
  /// Only errors with `stopsSession == true` ([NfcErrorCode.nfcOff],
  /// [NfcErrorCode.sessionFailed]) end the scan session.
  Future<void> emitError(NfcScanError error) async {
    if (!_pipeline.isActive) return;
    _pipeline.emitError(error);
    if (error.stopsSession) {
      await stopScan();
    }
  }

  @override
  Future<void> stopScan() async {
    stopScanCalls++;
    _sessionToken++;
    if (!_pipeline.isActive) return;
    _pipeline.close();
    actualStopCount++;
  }

  @override
  Future<bool> openNfcSettings() async {
    openSettingsCalls++;
    if (openSettingsError != null) {
      return false;
    }
    return openSettingsResult;
  }

  @override
  bool simulateTagRead(String rawTagId) {
    if (!kDebugMode) return false;
    if (!_simulationAllowed) return false;
    simulatedReadCalls++;
    return _pipeline.processRawTagString(rawTagId);
  }
}

/// Manages foreground NFC scan lifecycle tied to a mounted scan screen.
///
/// Stops scanning when the app is paused/inactive/hidden/detached, when the
/// screen is left/disposed, or when an error with `stopsSession == true`
/// (`nfcOff` or `sessionFailed`) occurs. Reopens scanning on `resumed` only
/// while the screen remains attached, visible, and active.
class NfcScanLifecycleBinding with WidgetsBindingObserver {
  NfcScanLifecycleBinding({
    required this.nfcService,
    this.shouldResume,
    this.onTagRead,
    this.onError,
    this.onScanningChanged,
    this.onAvailabilityChanged,
  });

  final NfcService nfcService;
  final bool Function()? shouldResume;
  final void Function(String tagId)? onTagRead;
  final void Function(NfcScanError error)? onError;
  final void Function(bool isScanning)? onScanningChanged;
  final void Function(NfcAvailability availability)? onAvailabilityChanged;

  StreamSubscription<String>? _subscription;
  bool _isAttached = false;
  bool _keepScanning = false;
  bool _pausedForBackground = false;
  int _lifecycleEpoch = 0;

  bool get isAttached => _isAttached;
  bool get isScanning => _subscription != null && nfcService.isScanning;

  /// Attaches this observer to [WidgetsBinding] when the screen mounts.
  void attach() {
    if (_isAttached) return;
    _isAttached = true;
    WidgetsBinding.instance.addObserver(this);
  }

  /// Queries current NFC availability and notifies [onAvailabilityChanged].
  Future<NfcAvailability> refreshAvailability() async {
    final result = await nfcService.availability();
    if (_isAttached) {
      onAvailabilityChanged?.call(result);
    }
    return result;
  }

  /// Starts foreground scanning and marks this screen as actively scanning.
  Future<void> startScan() async {
    if (!_isAttached) {
      attach();
    }
    _keepScanning = true;
    _pausedForBackground = false;
    await _beginScan();
  }

  /// Stops scanning and disables automatic resume reopening.
  Future<void> stopScan() async {
    _keepScanning = false;
    _pausedForBackground = false;
    _lifecycleEpoch++;
    await _stopCurrentSubscription();
    if (_isAttached) {
      onScanningChanged?.call(false);
    }
  }

  /// Detaches from [WidgetsBinding] and stops any active scan when unmounting.
  Future<void> detach() async {
    _keepScanning = false;
    _pausedForBackground = false;
    _lifecycleEpoch++;
    if (_isAttached) {
      _isAttached = false;
      WidgetsBinding.instance.removeObserver(this);
    }
    await _stopCurrentSubscription();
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
    if (_keepScanning) {
      _pausedForBackground = true;
    }
    unawaited(_stopForBackground());
  }

  Future<void> _stopForBackground() async {
    await _stopCurrentSubscription();
    if (_isAttached) {
      onScanningChanged?.call(false);
    }
  }

  void _handleResumed() {
    if (!_isAttached) return;
    unawaited(refreshAvailability());

    if (!_keepScanning || !_pausedForBackground) {
      return;
    }
    if (shouldResume != null && !shouldResume!()) {
      return;
    }
    _pausedForBackground = false;
    unawaited(_beginScan());
  }

  Future<void> _beginScan() async {
    final epoch = ++_lifecycleEpoch;
    if (_subscription != null || nfcService.isScanning) {
      await _stopCurrentSubscription();
    }
    if (!_isAttached || !_keepScanning || epoch != _lifecycleEpoch) {
      return;
    }

    final stream = nfcService.startScan();
    if (!nfcService.isScanning) {
      _keepScanning = false;
      if (_isAttached) {
        onScanningChanged?.call(false);
      }
      return;
    }

    _subscription = stream.listen(
      (tagId) {
        if (!_isAttached || epoch != _lifecycleEpoch) return;
        onTagRead?.call(tagId);
      },
      onError: (Object error, StackTrace _) {
        if (!_isAttached || epoch != _lifecycleEpoch) return;
        final scanError = error is NfcScanError
            ? error
            : const NfcScanError.sessionFailed();
        if (scanError.stopsSession) {
          _keepScanning = false;
          _pausedForBackground = false;
          final sub = _subscription;
          _subscription = null;
          if (sub != null) {
            unawaited(sub.cancel());
          }
          unawaited(nfcService.stopScan());
          onScanningChanged?.call(false);
        }
        onError?.call(scanError);
      },
      onDone: () {
        if (epoch != _lifecycleEpoch) return;
        _subscription = null;
        if (!_pausedForBackground) {
          _keepScanning = false;
        }
        if (_isAttached) {
          onScanningChanged?.call(false);
        }
      },
      cancelOnError: false,
    );

    if (_isAttached && epoch == _lifecycleEpoch) {
      onScanningChanged?.call(true);
    }
  }

  Future<void> _stopCurrentSubscription() async {
    final sub = _subscription;
    _subscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    await nfcService.stopScan();
  }
}
