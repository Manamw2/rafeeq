import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../data/ai_check_config.dart';
import '../data/ai_step_checker.dart';
import '../data/step_checker.dart';
import 'ai_check_settings_provider.dart';

/// Environment config (`AI_API_KEY` and `AI_MODEL`) read from `.env`.
final aiEnvConfigProvider = Provider<AiEnvConfig>((ref) {
  return AiEnvConfig.fromDotEnv();
});

/// Connectivity hint service backed by `connectivity_plus`.
final connectivityHintServiceProvider = Provider<ConnectivityHintService>((
  ref,
) {
  return ConnectivityPlusHintService();
});

/// Reactive online/offline hint provider.
///
/// Treated as a hint only: defaults to `true`, refreshes asynchronously from
/// [connectivityHintServiceProvider], and listens to `connectivity_plus`
/// updates when running on a supported platform.
class ConnectivityOnlineHintNotifier extends Notifier<bool> {
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  @override
  bool build() {
    final hintService = ref.watch(connectivityHintServiceProvider);
    unawaited(_refresh(hintService));

    if (hintService is ConnectivityPlusHintService) {
      try {
        _subscription = Connectivity().onConnectivityChanged.listen(
          (results) {
            if (!ref.mounted) return;
            state =
                results.isNotEmpty &&
                results.any((r) => r != ConnectivityResult.none);
          },
          onError: (_) {
            // Hint only: ignore stream errors and let HTTP decide.
          },
        );
      } catch (_) {
        // Unsupported platform or test binding without plugin registration.
      }
    }

    ref.onDispose(() {
      unawaited(_subscription?.cancel());
    });

    return true;
  }

  Future<void> _refresh(ConnectivityHintService service) async {
    final online = await service.isLikelyOnline();
    if (!ref.mounted) return;
    state = online;
  }

  /// Refreshes the online/offline connectivity hint immediately.
  Future<bool> refresh() async {
    final online = await ref
        .read(connectivityHintServiceProvider)
        .isLikelyOnline();
    if (ref.mounted) {
      state = online;
    }
    return online;
  }
}

final connectivityOnlineHintProvider =
    NotifierProvider<ConnectivityOnlineHintNotifier, bool>(
      ConnectivityOnlineHintNotifier.new,
    );

/// Shared plain [http.Client] used by [AiStepChecker].
final aiHttpClientProvider = Provider<http.Client>((ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
});

/// In-memory diagnostic record of the latest AI check or supervisor skip.
///
/// Never persisted and never contains image bytes, base64, or API keys.
class LastAiCheckDebugNotifier extends Notifier<AiCheckDebugRecord?> {
  @override
  AiCheckDebugRecord? build() => null;

  void record(AiCheckDebugRecord entry) {
    state = entry;
  }

  void clear() {
    state = null;
  }
}

final lastAiCheckDebugProvider =
    NotifierProvider<LastAiCheckDebugNotifier, AiCheckDebugRecord?>(
      LastAiCheckDebugNotifier.new,
    );

/// Coordinates pending manual caregiver confirmation requests for the active
/// guided session.
final manualStepCheckCoordinatorProvider = Provider<ManualStepCheckCoordinator>(
  (ref) {
    final coordinator = ManualStepCheckCoordinator();
    ref.onDispose(coordinator.dispose);
    return coordinator;
  },
);

/// Manual [StepChecker] wired to [manualStepCheckCoordinatorProvider].
///
/// Used whenever AI checking is disabled, unconsented, unconfigured, offline,
/// or falls back to manual confirmation.
final manualStepCheckerProvider = Provider<StepChecker>((ref) {
  final coordinator = ref.watch(manualStepCheckCoordinatorProvider);
  return ManualStepChecker(onCheckRequested: coordinator.requestDecision);
});

/// AI-backed [StepChecker] using the Gemini Interactions REST API.
final aiStepCheckerProvider = Provider<AiStepChecker>((ref) {
  final envConfig = ref.watch(aiEnvConfigProvider);
  final connectivityHint = ref.watch(connectivityHintServiceProvider);
  final httpClient = ref.watch(aiHttpClientProvider);
  final debugNotifier = ref.read(lastAiCheckDebugProvider.notifier);

  return AiStepChecker(
    envConfig: envConfig,
    connectivityHint: connectivityHint,
    httpClient: httpClient,
    onDebugRecord: debugNotifier.record,
  );
});

/// Active [StepChecker] used by guided step sessions.
///
/// Selects [AiStepChecker] when `AI_API_KEY` + `AI_MODEL` are configured, the
/// caregiver has accepted the privacy note and left the setting enabled, and
/// the connectivity hint is online. Otherwise selects [ManualStepChecker].
final stepCheckerProvider = Provider<StepChecker>((ref) {
  final envConfig = ref.watch(aiEnvConfigProvider);
  final settings = ref.watch(aiCheckSettingsProvider);
  final likelyOnline = ref.watch(connectivityOnlineHintProvider);

  if (envConfig.isConfigured && settings.isEffectivelyEnabled && likelyOnline) {
    return ref.watch(aiStepCheckerProvider);
  }
  return ref.watch(manualStepCheckerProvider);
});
