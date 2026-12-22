import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key for whether AI camera step checking is turned on.
const String kAiCameraCheckEnabledKey = 'aiCameraCheckEnabled';

/// SharedPreferences key for whether the caregiver has accepted the one-time
/// AI privacy consent note.
const String kAiCameraCheckConsentAcceptedKey = 'aiCameraCheckConsentAccepted';

/// SharedPreferences key for whether the one-time consent dialog has already
/// been shown when starting a guided skill in caregiver mode.
const String kAiCameraCheckConsentPromptedKey = 'aiCameraCheckConsentPrompted';

/// Snapshot of caregiver preferences for AI camera step checking.
@immutable
class AiCheckSettingsState {
  const AiCheckSettingsState({
    this.enabled = false,
    this.consentAccepted = false,
    this.consentPromptedOnGuidedLaunch = false,
    this.isLoaded = false,
  });

  final bool enabled;
  final bool consentAccepted;
  final bool consentPromptedOnGuidedLaunch;
  final bool isLoaded;

  /// Effective active flag: always OFF until consent has been accepted once,
  /// then follows [enabled].
  bool get isEffectivelyEnabled => consentAccepted && enabled;

  AiCheckSettingsState copyWith({
    bool? enabled,
    bool? consentAccepted,
    bool? consentPromptedOnGuidedLaunch,
    bool? isLoaded,
  }) {
    return AiCheckSettingsState(
      enabled: enabled ?? this.enabled,
      consentAccepted: consentAccepted ?? this.consentAccepted,
      consentPromptedOnGuidedLaunch:
          consentPromptedOnGuidedLaunch ?? this.consentPromptedOnGuidedLaunch,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiCheckSettingsState &&
          other.enabled == enabled &&
          other.consentAccepted == consentAccepted &&
          other.consentPromptedOnGuidedLaunch ==
              consentPromptedOnGuidedLaunch &&
          other.isLoaded == isLoaded);

  @override
  int get hashCode => Object.hash(
    enabled,
    consentAccepted,
    consentPromptedOnGuidedLaunch,
    isLoaded,
  );
}

/// Persistence contract for AI camera step-checking preferences.
abstract class AiCheckSettingsStorage {
  Future<AiCheckSettingsState> read();

  Future<void> write({
    required bool enabled,
    required bool consentAccepted,
    required bool consentPromptedOnGuidedLaunch,
  });
}

/// `SharedPreferences`-backed implementation of [AiCheckSettingsStorage].
class SharedPreferencesAiCheckSettingsStorage
    implements AiCheckSettingsStorage {
  Future<void> _writeQueue = Future<void>.value();
  bool _storageUnavailable = false;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<SharedPreferences?> _getPrefs() async {
    if (_storageUnavailable) return null;
    try {
      return await SharedPreferences.getInstance();
    } catch (error) {
      _storageUnavailable = true;
      debugPrint('Failed to access SharedPreferences for AI settings: $error');
      return null;
    }
  }

  @override
  Future<AiCheckSettingsState> read() {
    return _enqueue(() async {
      final prefs = await _getPrefs();
      if (prefs == null) {
        return const AiCheckSettingsState(isLoaded: true);
      }

      final consentAccepted =
          prefs.getBool(kAiCameraCheckConsentAcceptedKey) ?? false;
      final storedEnabled = prefs.getBool(kAiCameraCheckEnabledKey);
      // Default is OFF before consent; once consent is accepted, default is ON
      // unless explicitly toggled OFF.
      final enabled = consentAccepted ? (storedEnabled ?? true) : false;
      final prompted =
          prefs.getBool(kAiCameraCheckConsentPromptedKey) ?? consentAccepted;

      return AiCheckSettingsState(
        enabled: enabled,
        consentAccepted: consentAccepted,
        consentPromptedOnGuidedLaunch: prompted,
        isLoaded: true,
      );
    });
  }

  @override
  Future<void> write({
    required bool enabled,
    required bool consentAccepted,
    required bool consentPromptedOnGuidedLaunch,
  }) {
    return _enqueue(() async {
      final prefs = await _getPrefs();
      if (prefs == null) return;
      await Future.wait<bool>([
        prefs.setBool(kAiCameraCheckConsentAcceptedKey, consentAccepted),
        prefs.setBool(kAiCameraCheckEnabledKey, consentAccepted && enabled),
        prefs.setBool(
          kAiCameraCheckConsentPromptedKey,
          consentPromptedOnGuidedLaunch,
        ),
      ]);
    });
  }
}
