import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'ai_check_config.dart';
import 'step_checker.dart';

/// Callback invoked whenever [AiStepChecker] finishes an attempt, supplying a
/// safe in-memory [AiCheckDebugRecord] (never containing image bytes, base64,
/// or the API key).
typedef AiDebugRecordCallback = void Function(AiCheckDebugRecord record);

/// Parsed payload extracted from a Gemini Interactions API response.
@immutable
class ParsedAiStepAnswer {
  const ParsedAiStepAnswer({
    required this.correct,
    required this.confidence,
    required this.hint,
  });

  final bool correct;
  final double confidence;
  final String hint;
}

/// Builds the neutral step-checking prompt from [request].
///
/// Describes only what the step is and what correct looks like (never comments
/// on the child) and instructs the model to reply with JSON only.
String buildAiStepCheckPrompt(StepCheckRequest request) {
  final stepDescription = request.stepText.trim().isNotEmpty
      ? request.stepText.trim()
      : 'Step ${request.stepIndex + 1}';
  final criteria = request.checkPrompt.trim().isNotEmpty
      ? request.checkPrompt.trim()
      : stepDescription;

  return 'Step: $stepDescription.\n'
      'What correct looks like: $criteria.\n'
      'Evaluate only whether the visible task matches what correct looks like. '
      'Never describe, judge, or comment on any person or child.\n'
      'Answer ONLY valid JSON with these exact keys: '
      '{"correct": boolean, "confidence": number between 0 and 1, "hint": string}.\n'
      'If correct is true, set "hint" to an empty string "".\n'
      'If correct is false, set "hint" to one short, simple, kind Arabic sentence '
      '(maximum ${AiStepCheckConfig.maxHintLength} characters) about what to try next '
      'with the task, with no negative or blaming words.';
}

/// Plain-HTTP Gemini Interactions API implementation of [StepChecker].
///
/// Uses `POST https://generativelanguage.googleapis.com/v1beta/interactions`
/// with `Api-Revision` header and no Google SDK or `response_format` parameter.
class AiStepChecker implements StepChecker {
  AiStepChecker({
    required this.envConfig,
    required this.connectivityHint,
    http.Client? httpClient,
    this.onDebugRecord,
    this.requestTimeout = AiStepCheckConfig.requestTimeout,
    this.maxNetworkRetries = AiStepCheckConfig.maxNetworkRetries,
    DateTime Function()? clock,
  }) : _httpClient = httpClient ?? http.Client(),
       _ownsClient = httpClient == null,
       _clock = clock ?? DateTime.now;

  final AiEnvConfig envConfig;
  final ConnectivityHintService connectivityHint;
  final http.Client _httpClient;
  final bool _ownsClient;
  final AiDebugRecordCallback? onDebugRecord;
  final Duration requestTimeout;
  final int maxNetworkRetries;
  final DateTime Function() _clock;

  /// Closes the internally created [http.Client], if this checker owns it.
  void dispose() {
    if (_ownsClient) {
      _httpClient.close();
    }
  }

  @override
  Future<StepCheckResult> check(StepCheckRequest request) async {
    final startedAt = _clock();
    final stopwatch = Stopwatch()..start();
    final token = request.cancellationToken;

    void throwIfCancelled() {
      if (token != null && token.isCancelled) {
        throw const StepCheckCancelledException();
      }
    }

    StepCheckResult recordAndReturn({
      required StepCheckResult result,
      required String decision,
      required String reason,
      int? httpStatus,
      bool? parsedCorrect,
      double? parsedConfidence,
      String? parsedHint,
    }) {
      stopwatch.stop();
      onDebugRecord?.call(
        AiCheckDebugRecord(
          requestedAt: startedAt,
          durationMs: stopwatch.elapsedMilliseconds,
          model: envConfig.model,
          source: result.source,
          decision: decision,
          reason: reason,
          httpStatus: httpStatus,
          parsedCorrect: parsedCorrect,
          parsedConfidence: parsedConfidence,
          parsedHint: parsedHint,
        ),
      );
      return result;
    }

    throwIfCancelled();

    if (!envConfig.isConfigured) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: 'missing_config',
      );
    }

    final frameBytes = request.primaryFrame;
    if (frameBytes == null || frameBytes.isEmpty) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: 'missing_frame',
      );
    }

    final likelyOnline = await connectivityHint.isLikelyOnline();
    throwIfCancelled();
    if (!likelyOnline) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: 'offline',
      );
    }

    final uri = Uri.parse(AiStepCheckConfig.interactionsEndpoint);
    final payload = jsonEncode(<String, Object?>{
      'model': envConfig.model,
      'input': <Map<String, Object?>>[
        <String, Object?>{
          'type': 'text',
          'text': buildAiStepCheckPrompt(request),
        },
        <String, Object?>{
          'type': 'image',
          'data': base64Encode(frameBytes),
          'mime_type': 'image/jpeg',
        },
      ],
    });

    http.Response? response;
    for (var attempt = 0; attempt <= maxNetworkRetries; attempt++) {
      throwIfCancelled();
      try {
        response = await _sendOnce(
          uri: uri,
          payload: payload,
          cancellationToken: token,
        );
        break;
      } on StepCheckCancelledException {
        rethrow;
      } on http.RequestAbortedException {
        throw const StepCheckCancelledException();
      } on TimeoutException {
        return recordAndReturn(
          result: const StepCheckResult.unavailable(),
          decision: 'unavailable',
          reason: 'timeout',
        );
      } on SocketException {
        if (attempt >= maxNetworkRetries) {
          return recordAndReturn(
            result: const StepCheckResult.unavailable(),
            decision: 'unavailable',
            reason: 'network_error',
          );
        }
      } on http.ClientException {
        if (attempt >= maxNetworkRetries) {
          return recordAndReturn(
            result: const StepCheckResult.unavailable(),
            decision: 'unavailable',
            reason: 'network_error',
          );
        }
      } on IOException {
        if (attempt >= maxNetworkRetries) {
          return recordAndReturn(
            result: const StepCheckResult.unavailable(),
            decision: 'unavailable',
            reason: 'network_error',
          );
        }
      }
    }

    throwIfCancelled();

    if (response == null) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: 'network_error',
      );
    }

    final statusCode = response.statusCode;
    if (statusCode == 429) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(
          caregiverMessage: AiStepCheckConfig.rateLimitFallbackMessage,
        ),
        decision: 'unavailable',
        reason: 'rate_limited_429',
        httpStatus: statusCode,
      );
    }

    if (statusCode >= 400 && statusCode < 500) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: 'http_4xx',
        httpStatus: statusCode,
      );
    }

    if (statusCode < 200 || statusCode >= 300) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: 'http_error',
        httpStatus: statusCode,
      );
    }

    final parsedOutcome = parseInteractionsResponse(response.body);
    if (parsedOutcome.answer == null) {
      return recordAndReturn(
        result: const StepCheckResult.unavailable(),
        decision: 'unavailable',
        reason: parsedOutcome.errorReason ?? 'malformed_json',
        httpStatus: statusCode,
      );
    }

    final answer = parsedOutcome.answer!;

    if (answer.confidence < AiStepCheckConfig.minConfidence) {
      return recordAndReturn(
        result: StepCheckResult.unavailable(confidence: answer.confidence),
        decision: 'unavailable',
        reason: 'low_confidence',
        httpStatus: statusCode,
        parsedCorrect: answer.correct,
        parsedConfidence: answer.confidence,
        parsedHint: answer.hint,
      );
    }

    if (!answer.correct &&
        answer.confidence < AiStepCheckConfig.minFalseConfidence) {
      return recordAndReturn(
        result: StepCheckResult.unavailable(confidence: answer.confidence),
        decision: 'unavailable',
        reason: 'low_confidence_false',
        httpStatus: statusCode,
        parsedCorrect: answer.correct,
        parsedConfidence: answer.confidence,
        parsedHint: answer.hint,
      );
    }

    if (answer.correct) {
      // Never show any hint to the child when correct is true.
      return recordAndReturn(
        result: StepCheckResult(
          correct: true,
          hint: '',
          source: StepCheckSource.ai,
          confidence: answer.confidence,
        ),
        decision: 'correct',
        reason: 'ai_decided',
        httpStatus: statusCode,
        parsedCorrect: true,
        parsedConfidence: answer.confidence,
        parsedHint: '',
      );
    }

    final safeHint = sanitizeAiHint(answer.hint);
    return recordAndReturn(
      result: StepCheckResult(
        correct: false,
        hint: safeHint,
        source: StepCheckSource.ai,
        confidence: answer.confidence,
      ),
      decision: 'wrong',
      reason: 'ai_decided',
      httpStatus: statusCode,
      parsedCorrect: false,
      parsedConfidence: answer.confidence,
      parsedHint: safeHint,
    );
  }

  Future<http.Response> _sendOnce({
    required Uri uri,
    required String payload,
    required StepCheckCancellationToken? cancellationToken,
  }) async {
    final httpRequest = http.AbortableRequest(
      'POST',
      uri,
      abortTrigger: cancellationToken?.onCancelled,
    )
      ..headers['Content-Type'] = 'application/json'
      ..headers['x-goog-api-key'] = envConfig.apiKey
      ..headers['Api-Revision'] = AiStepCheckConfig.apiRevision
      ..body = payload;

    final responseFuture = _httpClient
        .send(httpRequest)
        .then(http.Response.fromStream)
        .timeout(requestTimeout);

    if (cancellationToken == null) {
      return responseFuture;
    }

    final completer = Completer<http.Response>();

    unawaited(
      cancellationToken.onCancelled.then((_) {
        if (!completer.isCompleted) {
          completer.completeError(const StepCheckCancelledException());
        }
      }),
    );

    unawaited(
      responseFuture.then(
        (res) {
          if (!completer.isCompleted) {
            completer.complete(res);
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          if (!completer.isCompleted) {
            completer.completeError(error, stackTrace);
          }
        },
      ),
    );

    return completer.future;
  }

  /// Parses the raw HTTP body from `POST /v1beta/interactions`.
  ///
  /// Built from the real Interactions API response shape:
  /// - Requires top-level `"status": "completed"`.
  /// - Reads `"steps"`, ignores `"type": "thought"`, concatenates `"text"` from
  ///   `"type": "model_output"` content items with `"type": "text"`.
  /// - Falls back to legacy `"outputs"` / `"output_text"` only if `"steps"`
  ///   yields no text.
  /// - Strips Markdown fences, slices from first `"{"` to last `"}"`, decodes
  ///   JSON, validates `correct` (bool) and `confidence` (num clamped to 0..1),
  ///   and tolerates missing/null `hint`.
  @visibleForTesting
  static ({ParsedAiStepAnswer? answer, String? errorReason})
  parseInteractionsResponse(String rawBody) {
    Object? decodedRoot;
    try {
      decodedRoot = jsonDecode(rawBody);
    } catch (_) {
      return (answer: null, errorReason: 'malformed_json');
    }

    if (decodedRoot is! Map) {
      return (answer: null, errorReason: 'malformed_json');
    }

    final status = decodedRoot['status'];
    if (status != 'completed') {
      return (answer: null, errorReason: 'status_not_completed');
    }

    final extractedText = _extractResponseText(decodedRoot);
    if (extractedText.trim().isEmpty) {
      return (answer: null, errorReason: 'empty_output');
    }

    final jsonText = _stripFencesAndSliceJson(extractedText);
    if (jsonText == null) {
      return (answer: null, errorReason: 'malformed_json');
    }

    Object? decodedPayload;
    try {
      decodedPayload = jsonDecode(jsonText);
    } catch (_) {
      return (answer: null, errorReason: 'malformed_json');
    }

    if (decodedPayload is! Map) {
      return (answer: null, errorReason: 'malformed_json');
    }

    final rawCorrect = decodedPayload['correct'];
    final rawConfidence = decodedPayload['confidence'];
    final rawHint = decodedPayload['hint'];

    if (rawCorrect is! bool) {
      return (answer: null, errorReason: 'malformed_json');
    }

    if (rawConfidence is! num || !rawConfidence.isFinite) {
      return (answer: null, errorReason: 'malformed_json');
    }

    final clampedConfidence = rawConfidence.toDouble().clamp(0.0, 1.0);
    final hint = rawHint is String ? rawHint.trim() : '';

    return (
      answer: ParsedAiStepAnswer(
        correct: rawCorrect,
        confidence: clampedConfidence,
        hint: hint,
      ),
      errorReason: null,
    );
  }

  static String _extractResponseText(Map<dynamic, dynamic> root) {
    // Primary shape (Api-Revision: 2026-05-20): steps -> model_output -> content -> text.
    final steps = root['steps'];
    if (steps is List) {
      final buffer = StringBuffer();
      for (final step in steps) {
        if (step is! Map) continue;
        final stepType = step['type'];
        if (stepType == 'thought') continue;
        if (stepType != 'model_output') continue;

        final content = step['content'];
        if (content is List) {
          for (final part in content) {
            if (part is! Map) continue;
            if (part['type'] == 'text' && part['text'] is String) {
              buffer.write(part['text'] as String);
            }
          }
        }
      }
      if (buffer.isNotEmpty) {
        return buffer.toString();
      }
    }

    // Fallback shape 1: legacy `outputs` array.
    final outputs = root['outputs'];
    if (outputs is List) {
      final buffer = StringBuffer();
      for (final item in outputs) {
        if (item is! Map) continue;
        if (item['type'] == 'text' && item['text'] is String) {
          buffer.write(item['text'] as String);
        }
      }
      if (buffer.isNotEmpty) {
        return buffer.toString();
      }
    }

    // Fallback shape 2: top-level `output_text`.
    final outputText = root['output_text'];
    if (outputText is String && outputText.trim().isNotEmpty) {
      return outputText;
    }

    return '';
  }

  static String? _stripFencesAndSliceJson(String text) {
    var cleaned = text.trim();

    // Remove opening/closing markdown code fences if present.
    cleaned = cleaned.replaceAll(RegExp(r'^```[a-zA-Z0-9_-]*\s*'), '');
    cleaned = cleaned.replaceAll(RegExp(r'\s*```$'), '');
    cleaned = cleaned.trim();

    final firstBrace = cleaned.indexOf('{');
    final lastBrace = cleaned.lastIndexOf('}');
    if (firstBrace == -1 || lastBrace == -1 || lastBrace < firstBrace) {
      return null;
    }

    return cleaned.substring(firstBrace, lastBrace + 1);
  }
}
