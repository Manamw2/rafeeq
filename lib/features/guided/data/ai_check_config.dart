import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'step_checker.dart';

/// Central place for all AI step-checker thresholds, protocol constants, and
/// fallback strings so they can be tuned easily.
abstract final class AiStepCheckConfig {
  /// Gemini Interactions API REST endpoint.
  static const String interactionsEndpoint =
      'https://generativelanguage.googleapis.com/v1beta/interactions';

  /// Required Gemini Interactions API revision header.
  static const String apiRevision = '2026-05-20';

  /// Minimum confidence required to accept any AI decision; below this falls
  /// back to manual caregiver confirmation.
  static const double minConfidence = 0.5;

  /// Minimum confidence required to tell the child `correct = false`; below
  /// this falls back to manual caregiver confirmation.
  static const double minFalseConfidence = 0.85;

  /// Per-attempt HTTP timeout.
  static const Duration requestTimeout = Duration(seconds: 10);

  /// Maximum number of retries after a transient network error. Never retried
  /// on 4xx (including 429) or timeout.
  static const int maxNetworkRetries = 1;

  /// Maximum allowed character length for an AI hint shown to a child.
  static const int maxHintLength = 80;

  /// Target maximum longest side (in pixels) for downscaled JPEG frames.
  static const int maxFrameLongestSide = 768;

  /// JPEG encoding quality (0..100) for captured frames.
  static const int jpegQuality = 85;

  /// Default calm Arabic fallback banner message when AI is unavailable.
  static const String defaultFallbackMessage = kDefaultAiUnavailableMessage;

  /// Calm Arabic caregiver message when the AI API returns HTTP 429.
  static const String rateLimitFallbackMessage =
      'خدمة الفحص مشغولة حاليًا، نحتاج مساعدة من المشرف.';

  /// Generic warm Arabic fallback hint if the model's hint is empty, too long,
  /// or contains negative/blaming language.
  static const String defaultKindHint = 'جرّب مرة أخرى، أنت تستطيع';

  /// Targeted negative or blaming words blocked in child-facing hints.
  ///
  /// Intentionally avoids blocking bare "لا" so kind phrases such as
  /// "لا تقلق" remain allowed.
  static const List<String> blockedHintTerms = <String>[
    'خطأ',
    'خطا',
    'خطأك',
    'غلط',
    'غلطت',
    'فشل',
    'فشلت',
    'فاشل',
    'سيء',
    'سيئ',
    'غبي',
    'كسول',
    'مهمل',
    'مستحيل',
    'غير صحيح',
    'لم تنجح',
    'لا تستطيع',
    'لا تقدر',
    'عيب',
    'wrong',
    'failed',
    'failure',
    'incorrect',
    'error',
    'stupid',
    'lazy',
  ];
}

/// Environment configuration for the AI step checker read from `.env`.
///
/// Never logs or prints the API key.
@immutable
class AiEnvConfig {
  const AiEnvConfig({
    required this.apiKey,
    required this.model,
  });

  final String apiKey;
  final String model;

  bool get hasApiKey => apiKey.trim().isNotEmpty;
  bool get hasModel => model.trim().isNotEmpty;
  bool get isConfigured => hasApiKey && hasModel;

  /// Reads `AI_API_KEY` and `AI_MODEL` from [dotenv], safely returning empty
  /// values if `.env` was not loaded.
  factory AiEnvConfig.fromDotEnv() {
    if (!dotenv.isInitialized) {
      return const AiEnvConfig(apiKey: '', model: '');
    }
    return AiEnvConfig(
      apiKey: (dotenv.env['AI_API_KEY'] ?? '').trim(),
      model: (dotenv.env['AI_MODEL'] ?? '').trim(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AiEnvConfig &&
          other.apiKey == apiKey &&
          other.model == model);

  @override
  int get hashCode => Object.hash(apiKey, model);

  @override
  String toString() =>
      'AiEnvConfig(hasApiKey: $hasApiKey, model: $model)';
}

/// Lightweight connectivity hint used before invoking the AI HTTP call.
///
/// Treated as a hint only:
/// - If it reports `false` (offline), AI is skipped and falls back to manual.
/// - If it reports `true` (online), the HTTP call still decides and falls back
///   to manual on any failure.
abstract class ConnectivityHintService {
  Future<bool> isLikelyOnline();
}

/// `connectivity_plus`-backed implementation of [ConnectivityHintService].
class ConnectivityPlusHintService implements ConnectivityHintService {
  ConnectivityPlusHintService({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<bool> isLikelyOnline() async {
    try {
      final results = await _connectivity.checkConnectivity();
      if (results.isEmpty) {
        return false;
      }
      return results.any((result) => result != ConnectivityResult.none);
    } catch (_) {
      // Hint only: if the platform plugin fails, let the HTTP call decide.
      return true;
    }
  }
}

/// Configurable fake [ConnectivityHintService] for tests.
class FakeConnectivityHintService implements ConnectivityHintService {
  FakeConnectivityHintService({this.online = true});

  bool online;
  int checkCalls = 0;

  @override
  Future<bool> isLikelyOnline() async {
    checkCalls++;
    return online;
  }
}

/// Sanitizes an AI-generated hint before it can ever be displayed to a child.
///
/// Replaces the hint with [AiStepCheckConfig.defaultKindHint] if it is empty,
/// exceeds [AiStepCheckConfig.maxHintLength], looks like raw JSON/code output,
/// or contains targeted negative/blaming terms. Never blocks bare "لا".
String sanitizeAiHint(String? rawHint) {
  if (rawHint == null) {
    return AiStepCheckConfig.defaultKindHint;
  }

  var cleaned = rawHint
      .replaceAll(RegExp(r'[\r\n\t]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  // Strip surrounding quotation marks if the model added them.
  if (cleaned.length >= 2 &&
      ((cleaned.startsWith('"') && cleaned.endsWith('"')) ||
          (cleaned.startsWith("'") && cleaned.endsWith("'")))) {
    cleaned = cleaned.substring(1, cleaned.length - 1).trim();
  }

  if (cleaned.isEmpty || cleaned.length > AiStepCheckConfig.maxHintLength) {
    return AiStepCheckConfig.defaultKindHint;
  }

  // Reject raw JSON / code-fence / markup artifacts.
  if (cleaned.contains('{') ||
      cleaned.contains('}') ||
      cleaned.contains('```') ||
      cleaned.contains('[') ||
      cleaned.contains(']')) {
    return AiStepCheckConfig.defaultKindHint;
  }

  // Require at least some Arabic letters so raw non-Arabic model output is
  // never shown to the child.
  final hasArabic = RegExp(r'[\u0600-\u06FF]').hasMatch(cleaned);
  if (!hasArabic) {
    return AiStepCheckConfig.defaultKindHint;
  }

  final lower = cleaned.toLowerCase();
  for (final term in AiStepCheckConfig.blockedHintTerms) {
    if (lower.contains(term)) {
      return AiStepCheckConfig.defaultKindHint;
    }
  }

  return cleaned;
}

/// In-memory diagnostic snapshot of the most recent step check or skip.
///
/// Shown on the `kDebugMode` AI check debug page. Never stores images, bytes,
/// base64 payloads, or API keys.
@immutable
class AiCheckDebugRecord {
  const AiCheckDebugRecord({
    required this.requestedAt,
    required this.durationMs,
    required this.model,
    required this.source,
    required this.decision,
    required this.reason,
    this.httpStatus,
    this.parsedCorrect,
    this.parsedConfidence,
    this.parsedHint,
  });

  final DateTime requestedAt;
  final int durationMs;
  final String model;
  final String source;
  final String decision;
  final String reason;
  final int? httpStatus;
  final bool? parsedCorrect;
  final double? parsedConfidence;
  final String? parsedHint;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is AiCheckDebugRecord &&
            other.requestedAt == requestedAt &&
            other.durationMs == durationMs &&
            other.model == model &&
            other.source == source &&
            other.decision == decision &&
            other.reason == reason &&
            other.httpStatus == httpStatus &&
            other.parsedCorrect == parsedCorrect &&
            other.parsedConfidence == parsedConfidence &&
            other.parsedHint == parsedHint);
  }

  @override
  int get hashCode => Object.hash(
    requestedAt,
    durationMs,
    model,
    source,
    decision,
    reason,
    httpStatus,
    parsedCorrect,
    parsedConfidence,
    parsedHint,
  );
}
