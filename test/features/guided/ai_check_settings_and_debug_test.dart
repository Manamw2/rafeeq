import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/guided/data/ai_check_config.dart';
import 'package:rafeeq/features/guided/data/ai_check_settings_storage.dart';
import 'package:rafeeq/features/guided/data/step_checker.dart';
import 'package:rafeeq/features/guided/state/ai_check_settings_provider.dart';
import 'package:rafeeq/features/guided/state/guided_providers.dart';
import 'package:rafeeq/features/guided/ui/ai_check_debug_page.dart';
import 'package:rafeeq/features/settings/ui/settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/fake_auth_repository.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  testWidgets(
    'SettingsPage shows AI toggle with privacy note, requires one-time consent dialog, and persists choice',
    (tester) async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
      );
      addTearDown(fakeAuth.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authRepositoryProvider.overrideWithValue(fakeAuth)],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: SettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Setting title + privacy note + NFC cards button visible, default OFF before consent.
      expect(find.text(kAiCameraCheckSettingTitle), findsOneWidget);
      expect(find.text(kAiCameraCheckPrivacyNote), findsOneWidget);
      expect(find.byKey(const Key('settings_nfc_cards_button')), findsOneWidget);

      SwitchListTile switchTile() => tester.widget<SwitchListTile>(
        find.byKey(const Key('settings_ai_check_switch')),
      );
      expect(switchTile().value, isFalse);

      // Tapping toggle before consent opens the one-time consent dialog.
      await tester.tap(find.byKey(const Key('settings_ai_check_switch')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsOneWidget);
      expect(find.textContaining(kAiCameraCheckPrivacyNote), findsAtLeastNWidgets(1));

      // Declining keeps toggle OFF.
      await tester.tap(find.byKey(const Key('ai_consent_decline_button')));
      await tester.pumpAndSettle();
      expect(switchTile().value, isFalse);

      // Tapping again opens consent dialog; accepting turns it ON and persists.
      await tester.tap(find.byKey(const Key('settings_ai_check_switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ai_consent_accept_button')));
      await tester.pumpAndSettle();
      expect(switchTile().value, isTrue);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kAiCameraCheckConsentAcceptedKey), isTrue);
      expect(prefs.getBool(kAiCameraCheckEnabledKey), isTrue);

      // Subsequent OFF -> ON toggles do NOT show the consent dialog again.
      await tester.tap(find.byKey(const Key('settings_ai_check_switch')));
      await tester.pumpAndSettle();
      expect(switchTile().value, isFalse);
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsNothing);

      await tester.tap(find.byKey(const Key('settings_ai_check_switch')));
      await tester.pumpAndSettle();
      expect(switchTile().value, isTrue);
      expect(find.byKey(const Key('ai_check_consent_dialog')), findsNothing);
    },
  );

  testWidgets(
    'AiCheckDebugPage displays last request time, parsed result, source, and decision, and never shows an image',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          aiEnvConfigProvider.overrideWithValue(
            const AiEnvConfig(
              apiKey: 'secret-never-shown',
              model: 'gemini-3.5-flash-lite',
            ),
          ),
          connectivityHintServiceProvider.overrideWithValue(
            FakeConnectivityHintService(online: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(lastAiCheckDebugProvider.notifier).record(
        AiCheckDebugRecord(
          requestedAt: DateTime(2026, 12, 19, 12, 30, 45),
          durationMs: 1420,
          model: 'gemini-3.5-flash-lite',
          source: StepCheckSource.ai,
          decision: 'wrong',
          reason: 'ai_decided',
          httpStatus: 200,
          parsedCorrect: false,
          parsedConfidence: 0.88,
          parsedHint: 'اسحب طرف الملاءة بلطف',
        ),
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: AiCheckDebugPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('ai_debug_request_time')), findsOneWidget);
      expect(find.textContaining('1420 ms'), findsOneWidget);
      expect(find.textContaining('ai'), findsWidgets);
      expect(find.textContaining('wrong (ai_decided)'), findsOneWidget);
      expect(find.textContaining('0.88'), findsOneWidget);
      expect(find.textContaining('اسحب طرف الملاءة بلطف'), findsOneWidget);

      // Never displays the API key or any Image widget.
      expect(find.textContaining('secret-never-shown'), findsNothing);
      expect(find.byType(Image), findsNothing);

      // Also reflects supervisor skip source in memory.
      container.read(lastAiCheckDebugProvider.notifier).record(
        AiCheckDebugRecord(
          requestedAt: DateTime(2026, 12, 19, 12, 31, 0),
          durationMs: 0,
          model: '',
          source: StepCheckSource.skipped,
          decision: 'correct',
          reason: 'supervisor_skipped',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('skipped'), findsWidgets);
    },
  );
}
