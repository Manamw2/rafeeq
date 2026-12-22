import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rafeeq/features/guided/data/ai_check_config.dart';
import 'package:rafeeq/features/guided/data/ai_check_settings_storage.dart';
import 'package:rafeeq/features/guided/data/ai_step_checker.dart';
import 'package:rafeeq/features/guided/data/step_checker.dart';
import 'package:rafeeq/features/guided/state/ai_check_settings_provider.dart';
import 'package:rafeeq/features/guided/state/guided_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Real response fixture from the verified Gemini Interactions API call.
const String _realFixtureResponse = '''
{
  "id": "v1_fixture_123",
  "status": "completed",
  "usage": {"total_tokens": 1172, "total_input_tokens": 1137, "total_output_tokens": 35},
  "steps": [
    {"signature": "EqMB_thought_sig", "type": "thought"},
    {
      "content": [
        {
          "text": "```json\\n{\\"correct\\": true, \\"confidence\\": 0.95, \\"hint\\": \\"شد الشرشف جيداً ليكون مسطحاً\\"}\\n```",
          "type": "text"
        }
      ],
      "type": "model_output"
    }
  ],
  "object": "interaction",
  "model": "gemini-3.5-flash-lite"
}
''';

final Uint8List _fakeJpeg = Uint8List.fromList(<int>[0xFF, 0xD8, 0x01, 0xFF, 0xD9]);

StepCheckRequest _sampleRequest({StepCheckCancellationToken? token}) {
  return StepCheckRequest(
    skillId: 'bed',
    stepIndex: 0,
    stepText: 'شدّ الملاءة على السرير',
    checkPrompt: 'الملاءة مفرودة ومسطحة على السرير',
    cameraFrames: <Uint8List>[_fakeJpeg],
    cancellationToken: token,
  );
}

String _wrapModelOutput(
  String innerText, {
  String status = 'completed',
  List<Map<String, Object?>> extraSteps = const <Map<String, Object?>>[],
}) {
  return jsonEncode(<String, Object?>{
    'id': 'v1_test',
    'status': status,
    'steps': <Map<String, Object?>>[
      ...extraSteps,
      <String, Object?>{
        'type': 'model_output',
        'content': <Map<String, Object?>>[
          <String, Object?>{'type': 'text', 'text': innerText},
        ],
      },
    ],
    'object': 'interaction',
    'model': 'gemini-3.5-flash-lite',
  });
}

void main() {
  const testEnv = AiEnvConfig(
    apiKey: 'test-secret-key',
    model: 'gemini-3.5-flash-lite',
  );

  group('AiStepChecker with fake HTTP client', () {
    test(
      'parses real Interactions API fixture with fences, ignores thought step, suppresses hint when correct, and sends expected request without response_format',
      () async {
        http.Request? capturedRequest;
        AiCheckDebugRecord? debugRecord;

        final client = MockClient((request) async {
          capturedRequest = request;
          return http.Response(
            _realFixtureResponse,
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });

        final checker = AiStepChecker(
          envConfig: testEnv,
          connectivityHint: FakeConnectivityHintService(online: true),
          httpClient: client,
          onDebugRecord: (r) => debugRecord = r,
        );

        final result = await checker.check(_sampleRequest());

        expect(result.isUnavailable, isFalse);
        expect(result.correct, isTrue);
        expect(result.confidence, 0.95);
        expect(result.source, StepCheckSource.ai);
        // Never show a hint when correct is true.
        expect(result.hint, isEmpty);

        // Verify HTTP contract.
        expect(capturedRequest, isNotNull);
        expect(capturedRequest!.method, 'POST');
        expect(
          capturedRequest!.url.toString(),
          AiStepCheckConfig.interactionsEndpoint,
        );
        expect(capturedRequest!.headers['x-goog-api-key'], 'test-secret-key');
        expect(
          capturedRequest!.headers['Api-Revision'],
          AiStepCheckConfig.apiRevision,
        );
        expect(
          capturedRequest!.headers['Content-Type'],
          contains('application/json'),
        );

        final decodedBody =
            jsonDecode(capturedRequest!.body) as Map<String, dynamic>;
        expect(decodedBody['model'], 'gemini-3.5-flash-lite');
        expect(decodedBody.containsKey('response_format'), isFalse);

        final input = decodedBody['input'] as List<dynamic>;
        expect(input, hasLength(2));
        expect((input[0] as Map)['type'], 'text');
        expect((input[0] as Map)['text'], contains('شدّ الملاءة على السرير'));
        expect((input[0] as Map)['text'], contains('الملاءة مفرودة ومسطحة'));
        expect((input[1] as Map)['type'], 'image');
        expect((input[1] as Map)['mime_type'], 'image/jpeg');
        expect((input[1] as Map)['data'], base64Encode(_fakeJpeg));

        // Verify safe debug telemetry.
        expect(debugRecord, isNotNull);
        expect(debugRecord!.decision, 'correct');
        expect(debugRecord!.source, StepCheckSource.ai);
        expect(debugRecord!.parsedCorrect, isTrue);
        expect(debugRecord!.parsedConfidence, 0.95);
        expect(debugRecord!.httpStatus, 200);
      },
    );

    test('ignores thought steps even if they contain text or JSON', () async {
      final client = MockClient((_) async {
        final body = _wrapModelOutput(
          '{"correct": false, "confidence": 0.88, "hint": "اسحب طرف الملاءة بلطف"}',
          extraSteps: <Map<String, Object?>>[
            <String, Object?>{
              'type': 'thought',
              'content': <Map<String, Object?>>[
                <String, Object?>{
                  'type': 'text',
                  'text': '{"correct": true, "confidence": 0.99, "hint": ""}',
                },
              ],
            },
          ],
        );
        return http.Response(
          body,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final checker = AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: client,
      );

      final result = await checker.check(_sampleRequest());
      expect(result.isUnavailable, isFalse);
      expect(result.correct, isFalse);
      expect(result.confidence, 0.88);
      expect(result.hint, 'اسحب طرف الملاءة بلطف');
      expect(result.source, StepCheckSource.ai);
    });

    test('returns unavailable when top-level status is not completed', () async {
      final client = MockClient((_) async {
        return http.Response(
          _wrapModelOutput(
            '{"correct": true, "confidence": 0.95, "hint": ""}',
            status: 'in_progress',
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final checker = AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: client,
      );

      final result = await checker.check(_sampleRequest());
      expect(result.isUnavailable, isTrue);
    });

    test('returns unavailable for malformed JSON or missing required fields', () async {
      final malformedPayloads = <String>[
        'not json at all',
        _wrapModelOutput('just plain Arabic without braces'),
        _wrapModelOutput('{"confidence": 0.9, "hint": "تلميح"}'),
        _wrapModelOutput('{"correct": "yes", "confidence": 0.9, "hint": ""}'),
        _wrapModelOutput('{"correct": true, "confidence": "high"}'),
        jsonEncode(<String, Object?>{'status': 'completed', 'steps': []}),
      ];

      for (final body in malformedPayloads) {
        final client = MockClient((_) async {
          return http.Response(
            body,
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final checker = AiStepChecker(
          envConfig: testEnv,
          connectivityHint: FakeConnectivityHintService(online: true),
          httpClient: client,
        );

        final result = await checker.check(_sampleRequest());
        expect(result.isUnavailable, isTrue, reason: 'Failed for body: $body');
      }
    });

    test('tolerates missing/null hint and clamps confidence to 0..1', () async {
      final clientTrue = MockClient((_) async {
        return http.Response(
          _wrapModelOutput('```json\n{"correct": true, "confidence": 1.8}\n```'),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final checkerTrue = AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: clientTrue,
      );

      final trueResult = await checkerTrue.check(_sampleRequest());
      expect(trueResult.isUnavailable, isFalse);
      expect(trueResult.correct, isTrue);
      expect(trueResult.confidence, 1.0);
      expect(trueResult.hint, isEmpty);

      final clientFalse = MockClient((_) async {
        return http.Response(
          _wrapModelOutput('{"correct": false, "confidence": 0.85, "hint": null}'),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final checkerFalse = AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: clientFalse,
      );

      final falseResult = await checkerFalse.check(_sampleRequest());
      expect(falseResult.isUnavailable, isFalse);
      expect(falseResult.correct, isFalse);
      expect(falseResult.hint, AiStepCheckConfig.defaultKindHint);
    });

    test('applies confidence thresholds (0.6 overall, 0.75 for correct=false)', () async {
      Future<StepCheckResult> runWith(bool correct, double confidence) {
        final client = MockClient((_) async {
          return http.Response(
            _wrapModelOutput(
              '{"correct": $correct, "confidence": $confidence, "hint": "جرّب شد الطرف"}',
            ),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });
        return AiStepChecker(
          envConfig: testEnv,
          connectivityHint: FakeConnectivityHintService(online: true),
          httpClient: client,
        ).check(_sampleRequest());
      }

      expect((await runWith(true, 0.59)).isUnavailable, isTrue);
      expect((await runWith(true, 0.60)).isUnavailable, isFalse);
      expect((await runWith(true, 0.60)).correct, isTrue);

      expect((await runWith(false, 0.59)).isUnavailable, isTrue);
      expect((await runWith(false, 0.74)).isUnavailable, isTrue);
      final validFalse = await runWith(false, 0.75);
      expect(validFalse.isUnavailable, isFalse);
      expect(validFalse.correct, isFalse);
      expect(validFalse.hint, 'جرّب شد الطرف');
    });

    test('returns unavailable on timeout without retrying', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response(_realFixtureResponse, 200);
      });

      final checker = AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: client,
        requestTimeout: const Duration(milliseconds: 30),
      );

      final result = await checker.check(_sampleRequest());
      expect(result.isUnavailable, isTrue);
      expect(calls, 1);
    });

    test('retries once on network error and does not retry on 4xx or 429', () async {
      // 1) Network error succeeds on retry.
      var retryCalls = 0;
      final retryClient = MockClient((_) async {
        retryCalls++;
        if (retryCalls == 1) {
          throw const SocketException('Temporary disconnect');
        }
        return http.Response(
          _realFixtureResponse,
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final retryResult = await AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: retryClient,
      ).check(_sampleRequest());

      expect(retryCalls, 2);
      expect(retryResult.isUnavailable, isFalse);
      expect(retryResult.correct, isTrue);

      // 2) Persistent network error fails after 1 retry (2 total calls).
      var failCalls = 0;
      final failClient = MockClient((_) async {
        failCalls++;
        throw http.ClientException('Connection reset');
      });
      final failResult = await AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: failClient,
      ).check(_sampleRequest());
      expect(failCalls, 2);
      expect(failResult.isUnavailable, isTrue);

      // 3) 429 rate limit: no retry, returns calm caregiver message.
      var rateLimitCalls = 0;
      final rateLimitClient = MockClient((_) async {
        rateLimitCalls++;
        return http.Response('{"error": "rate_limited"}', 429);
      });
      final rateLimitResult = await AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: rateLimitClient,
      ).check(_sampleRequest());
      expect(rateLimitCalls, 1);
      expect(rateLimitResult.isUnavailable, isTrue);
      expect(
        rateLimitResult.caregiverMessage,
        AiStepCheckConfig.rateLimitFallbackMessage,
      );

      // 4) Other 4xx (400): no retry.
      var badRequestCalls = 0;
      final badRequestClient = MockClient((_) async {
        badRequestCalls++;
        return http.Response('{"error": "bad_request"}', 400);
      });
      final badRequestResult = await AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: badRequestClient,
      ).check(_sampleRequest());
      expect(badRequestCalls, 1);
      expect(badRequestResult.isUnavailable, isTrue);
    });

    test('skips HTTP when offline hint is false, or when API key/model is missing', () async {
      var httpCalls = 0;
      final client = MockClient((_) async {
        httpCalls++;
        return http.Response(_realFixtureResponse, 200);
      });

      // Offline hint.
      final offlineResult = await AiStepChecker(
        envConfig: testEnv,
        connectivityHint: FakeConnectivityHintService(online: false),
        httpClient: client,
      ).check(_sampleRequest());
      expect(offlineResult.isUnavailable, isTrue);
      expect(httpCalls, 0);

      // Missing API key.
      final missingKeyResult = await AiStepChecker(
        envConfig: const AiEnvConfig(apiKey: '', model: 'gemini-3.5-flash-lite'),
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: client,
      ).check(_sampleRequest());
      expect(missingKeyResult.isUnavailable, isTrue);
      expect(httpCalls, 0);

      // Missing model.
      final missingModelResult = await AiStepChecker(
        envConfig: const AiEnvConfig(apiKey: 'key-only', model: ''),
        connectivityHint: FakeConnectivityHintService(online: true),
        httpClient: client,
      ).check(_sampleRequest());
      expect(missingModelResult.isUnavailable, isTrue);
      expect(httpCalls, 0);
    });
  });

  group('sanitizeAiHint', () {
    test('replaces empty, overlong, negative, or raw non-Arabic hints and allows bare لا', () {
      expect(sanitizeAiHint(''), AiStepCheckConfig.defaultKindHint);
      expect(sanitizeAiHint('   '), AiStepCheckConfig.defaultKindHint);
      expect(sanitizeAiHint(null), AiStepCheckConfig.defaultKindHint);

      // Too long (> 80 chars).
      final overlong = List<String>.filled(20, 'افرد الملاءة').join(' ');
      expect(overlong.length, greaterThan(AiStepCheckConfig.maxHintLength));
      expect(sanitizeAiHint(overlong), AiStepCheckConfig.defaultKindHint);

      // Targeted negative / blaming words.
      expect(sanitizeAiHint('هذا خطأ، أعد المحاولة'), AiStepCheckConfig.defaultKindHint);
      expect(sanitizeAiHint('عملك غلط اليوم'), AiStepCheckConfig.defaultKindHint);
      expect(sanitizeAiHint('لقد فشلت في الخطوة'), AiStepCheckConfig.defaultKindHint);

      // Raw JSON / non-Arabic model text.
      expect(sanitizeAiHint('{"hint": "try again"}'), AiStepCheckConfig.defaultKindHint);
      expect(sanitizeAiHint('Try smoothing the sheet'), AiStepCheckConfig.defaultKindHint);

      // Kind Arabic phrases, including bare "لا" in "لا تقلق".
      expect(
        sanitizeAiHint('لا تقلق، جرّب شدّ الطرف بهدوء'),
        'لا تقلق، جرّب شدّ الطرف بهدوء',
      );
      expect(
        sanitizeAiHint('اسحب الملاءة بلطف نحو الطرف'),
        'اسحب الملاءة بلطف نحو الطرف',
      );
    });
  });

  group('stepCheckerProvider selection', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('uses AiStepChecker only when configured, consented+enabled, and online', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kAiCameraCheckConsentAcceptedKey: true,
        kAiCameraCheckEnabledKey: true,
      });

      final container = ProviderContainer(
        overrides: [
          aiEnvConfigProvider.overrideWithValue(testEnv),
          connectivityHintServiceProvider.overrideWithValue(
            FakeConnectivityHintService(online: true),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(aiCheckSettingsProvider.notifier).ensureLoaded();
      expect(container.read(stepCheckerProvider), isA<AiStepChecker>());

      // Turning setting off switches back to ManualStepChecker.
      await container.read(aiCheckSettingsProvider.notifier).setEnabled(false);
      expect(container.read(stepCheckerProvider), isA<ManualStepChecker>());
    });

    test('uses ManualStepChecker when key is missing, unconsented, or offline', () async {
      // Unconsented (default).
      final unconsentedContainer = ProviderContainer(
        overrides: [
          aiEnvConfigProvider.overrideWithValue(testEnv),
          connectivityHintServiceProvider.overrideWithValue(
            FakeConnectivityHintService(online: true),
          ),
        ],
      );
      addTearDown(unconsentedContainer.dispose);
      await unconsentedContainer
          .read(aiCheckSettingsProvider.notifier)
          .ensureLoaded();
      expect(
        unconsentedContainer.read(stepCheckerProvider),
        isA<ManualStepChecker>(),
      );

      // Consented + enabled, but key missing.
      SharedPreferences.setMockInitialValues(<String, Object>{
        kAiCameraCheckConsentAcceptedKey: true,
        kAiCameraCheckEnabledKey: true,
      });
      final missingKeyContainer = ProviderContainer(
        overrides: [
          aiEnvConfigProvider.overrideWithValue(
            const AiEnvConfig(apiKey: '', model: 'gemini-3.5-flash-lite'),
          ),
          connectivityHintServiceProvider.overrideWithValue(
            FakeConnectivityHintService(online: true),
          ),
        ],
      );
      addTearDown(missingKeyContainer.dispose);
      await missingKeyContainer
          .read(aiCheckSettingsProvider.notifier)
          .ensureLoaded();
      expect(
        missingKeyContainer.read(stepCheckerProvider),
        isA<ManualStepChecker>(),
      );

      // Consented + enabled + key set, but offline hint.
      final offlineContainer = ProviderContainer(
        overrides: [
          aiEnvConfigProvider.overrideWithValue(testEnv),
          connectivityHintServiceProvider.overrideWithValue(
            FakeConnectivityHintService(online: false),
          ),
        ],
      );
      addTearDown(offlineContainer.dispose);
      await offlineContainer
          .read(aiCheckSettingsProvider.notifier)
          .ensureLoaded();
      await offlineContainer
          .read(connectivityOnlineHintProvider.notifier)
          .refresh();
      expect(
        offlineContainer.read(stepCheckerProvider),
        isA<ManualStepChecker>(),
      );
    });
  });
}
