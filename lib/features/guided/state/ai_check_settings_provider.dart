import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../data/ai_check_settings_storage.dart';

/// Shared title for the AI camera checking setting and consent dialog.
const String kAiCameraCheckSettingTitle = 'فحص الكاميرا بالذكاء الاصطناعي';

/// Required privacy note shown in Settings and the one-time consent dialog.
const String kAiCameraCheckPrivacyNote =
    'تُرسل صورة واحدة لحظة الفحص ولا تُحفظ';

final aiCheckSettingsStorageProvider = Provider<AiCheckSettingsStorage>((ref) {
  return SharedPreferencesAiCheckSettingsStorage();
});

class AiCheckSettingsNotifier extends Notifier<AiCheckSettingsState> {
  int _mutationVersion = 0;

  @override
  AiCheckSettingsState build() {
    unawaited(_load());
    return const AiCheckSettingsState();
  }

  Future<void> _load() async {
    final versionAtStart = _mutationVersion;
    final loaded = await ref.read(aiCheckSettingsStorageProvider).read();
    if (!ref.mounted || versionAtStart != _mutationVersion) return;
    state = loaded;
  }

  /// Ensures preferences have been read from storage before checking whether
  /// to show the one-time consent dialog.
  Future<AiCheckSettingsState> ensureLoaded() async {
    if (state.isLoaded) return state;
    final versionAtStart = _mutationVersion;
    final loaded = await ref.read(aiCheckSettingsStorageProvider).read();
    if (!ref.mounted) return loaded;
    if (versionAtStart == _mutationVersion) {
      state = loaded;
    }
    return state;
  }

  /// Accepts the one-time privacy note and enables AI camera checking.
  Future<void> acceptConsentAndEnable() async {
    _mutationVersion++;
    state = state.copyWith(
      consentAccepted: true,
      enabled: true,
      consentPromptedOnGuidedLaunch: true,
      isLoaded: true,
    );
    await ref.read(aiCheckSettingsStorageProvider).write(
      enabled: true,
      consentAccepted: true,
      consentPromptedOnGuidedLaunch: true,
    );
  }

  /// Records that the caregiver declined the one-time guided-launch consent
  /// prompt so it won't re-open automatically on every guided session.
  Future<void> declineConsentOnGuidedLaunch() async {
    _mutationVersion++;
    state = state.copyWith(
      consentAccepted: false,
      enabled: false,
      consentPromptedOnGuidedLaunch: true,
      isLoaded: true,
    );
    await ref.read(aiCheckSettingsStorageProvider).write(
      enabled: false,
      consentAccepted: false,
      consentPromptedOnGuidedLaunch: true,
    );
  }

  /// Toggles AI camera checking after consent has already been accepted (or
  /// turns it off at any time).
  Future<void> setEnabled(bool enabled) async {
    if (enabled && !state.consentAccepted) {
      return;
    }
    _mutationVersion++;
    state = state.copyWith(
      enabled: enabled,
      isLoaded: true,
    );
    await ref.read(aiCheckSettingsStorageProvider).write(
      enabled: enabled,
      consentAccepted: state.consentAccepted,
      consentPromptedOnGuidedLaunch: state.consentPromptedOnGuidedLaunch,
    );
  }
}

final aiCheckSettingsProvider =
    NotifierProvider<AiCheckSettingsNotifier, AiCheckSettingsState>(
      AiCheckSettingsNotifier.new,
    );

/// Shows the one-time caregiver privacy consent dialog for AI camera checking.
///
/// Returns `true` if the caregiver accepted, or `false` if cancelled/dismissed.
Future<bool> showAiCheckConsentDialog(BuildContext context) async {
  final palette = context.colors;
  final accepted = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return AlertDialog(
        key: const Key('ai_check_consent_dialog'),
        backgroundColor: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          side: BorderSide(color: palette.line),
        ),
        title: const Text(kAiCameraCheckSettingTitle),
        content: const Text(
          '$kAiCameraCheckPrivacyNote.\n\n'
          'يمكنك إيقاف هذه الميزة في أي وقت من الإعدادات.',
        ),
        actions: [
          TextButton(
            key: const Key('ai_consent_decline_button'),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('ليس الآن'),
          ),
          TextButton(
            key: const Key('ai_consent_accept_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(
              foregroundColor: palette.primary,
              textStyle: const TextStyle(fontWeight: FontWeight.w800),
            ),
            child: const Text('موافق'),
          ),
        ],
      );
    },
  );
  return accepted == true;
}
