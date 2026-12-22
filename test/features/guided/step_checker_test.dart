import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rafeeq/features/guided/data/step_checker.dart';

void main() {
  group('StepChecker domain', () {
    test('StepCheckRequest holds cameraFrames list and never logs raw bytes', () {
      final frame = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      final request = StepCheckRequest(
        skillId: 'bed',
        stepIndex: 1,
        stepText: 'ضع الوسادة في مكانها',
        checkPrompt: 'هل الوسادة في مكانها؟',
        cameraFrames: <Uint8List>[frame],
      );

      expect(request.skillId, 'bed');
      expect(request.stepIndex, 1);
      expect(request.stepText, 'ضع الوسادة في مكانها');
      expect(request.checkPrompt, 'هل الوسادة في مكانها؟');
      expect(request.cameraFrames, hasLength(1));
      expect(request.primaryFrame, frame);
      expect(request.toString(), isNot(contains('[1, 2, 3, 4, 5]')));
      expect(request.toString(), contains('frameCount: 1'));
    });

    test('StepCheckResult supports unavailable and skipped constructors', () {
      const unavailable = StepCheckResult.unavailable();
      expect(unavailable.isUnavailable, isTrue);
      expect(unavailable.correct, isFalse);
      expect(unavailable.caregiverMessage, kDefaultAiUnavailableMessage);
      expect(unavailable.source, StepCheckSource.ai);

      const skipped = StepCheckResult.skipped();
      expect(skipped.isUnavailable, isFalse);
      expect(skipped.correct, isTrue);
      expect(skipped.hint, isEmpty);
      expect(skipped.source, StepCheckSource.skipped);
    });

    test('StepCheckCancellationToken notifies listeners once on cancel', () async {
      final token = StepCheckCancellationToken();
      expect(token.isCancelled, isFalse);

      var completed = false;
      final future = token.onCancelled.then((_) => completed = true);

      token.cancel();
      token.cancel(); // idempotent
      await future;

      expect(token.isCancelled, isTrue);
      expect(completed, isTrue);
    });

    test('ManualStepChecker delegates to callback and returns result', () async {
      StepCheckRequest? captured;
      final checker = ManualStepChecker(
        onCheckRequested: (request) async {
          captured = request;
          return const StepCheckResult(
            correct: true,
            hint: '',
            source: StepCheckSource.manual,
          );
        },
      );

      const request = StepCheckRequest(
        skillId: 'bed',
        stepIndex: 0,
        stepText: 'شدّ الملاءة',
        checkPrompt: 'هل الملاءة مشدودة؟',
      );

      final result = await checker.check(request);
      expect(captured, request);
      expect(
        result,
        const StepCheckResult(
          correct: true,
          hint: '',
          source: StepCheckSource.manual,
        ),
      );
    });

    test(
      'ManualStepCheckCoordinator submits decisions and cancels pending cleanly',
      () async {
        final coordinator = ManualStepCheckCoordinator();
        addTearDown(coordinator.dispose);

        const req = StepCheckRequest(
          skillId: 'bed',
          stepIndex: 0,
          stepText: 'شدّ الملاءة',
          checkPrompt: 'هل الملاءة مشدودة؟',
        );

        final future = coordinator.requestDecision(req);
        expect(coordinator.hasPendingRequest, isTrue);
        expect(coordinator.pendingRequest, req);

        coordinator.submitDecision(correct: false, hint: 'جرّب شدّ الطرفين');
        final result = await future;
        expect(result.correct, isFalse);
        expect(result.hint, 'جرّب شدّ الطرفين');
        expect(result.source, StepCheckSource.manual);
        expect(coordinator.hasPendingRequest, isFalse);

        // Pending request cancelled cleanly on exit.
        final cancelledFuture = coordinator.requestDecision(req);
        coordinator.cancelPending();
        expect(coordinator.hasPendingRequest, isFalse);
        await expectLater(
          cancelledFuture,
          throwsA(isA<StepCheckCancelledException>()),
        );
      },
    );
  });
}
