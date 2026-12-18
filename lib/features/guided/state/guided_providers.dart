import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/step_checker.dart';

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
/// Used as the default [stepCheckerProvider] in Step 8 and as the fallback
/// checker whenever camera permission or hardware is unavailable.
final manualStepCheckerProvider = Provider<StepChecker>((ref) {
  final coordinator = ref.watch(manualStepCheckCoordinatorProvider);
  return ManualStepChecker(onCheckRequested: coordinator.requestDecision);
});

/// Active [StepChecker] used by guided step sessions.
///
/// Step 8 binds this to [ManualStepChecker]; Step 9 can override it with an AI
/// implementation behind the exact same [StepChecker] interface.
final stepCheckerProvider = Provider<StepChecker>((ref) {
  return ref.watch(manualStepCheckerProvider);
});
