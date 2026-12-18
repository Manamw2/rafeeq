import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rafeeq/features/guided/data/step_checker.dart';

void main() {
  group('StepChecker domain', () {
    test('StepCheckRequest holds fields and never logs raw frame bytes', () {
      final frame = Uint8List.fromList(<int>[1, 2, 3, 4, 5]);
      final request = StepCheckRequest(
        skillId: 'bed',
        stepIndex: 1,
        stepText: 'ضع الوسادة في مكانها',
        checkPrompt: 'هل الوسادة في مكانها؟',
        cameraFrame: frame,
      );

      expect(request.skillId, 'bed');
      expect(request.stepIndex, 1);
      expect(request.stepText, 'ضع الوسادة في مكانها');
      expect(request.checkPrompt, 'هل الوسادة في مكانها؟');
      expect(request.cameraFrame, frame);
      expect(request.toString(), isNot(contains('[1, 2, 3, 4, 5]')));
      expect(request.toString(), contains('hasFrame: true'));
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

    test('ManualStepCheckCoordinator submits decisions and cancels pending cleanly', () async {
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
    });
  });
}
