import 'dart:async';

import 'package:flutter/foundation.dart';

/// Supported origins for a [StepCheckResult].
abstract final class StepCheckSource {
  static const String manual = 'manual';
  static const String ai = 'ai';
}

/// Input passed to a [StepChecker] to verify whether a child completed a step.
///
/// Camera frames are transient in-memory bytes only and must never be saved or
/// logged.
@immutable
class StepCheckRequest {
  const StepCheckRequest({
    required this.skillId,
    required this.stepIndex,
    required this.stepText,
    required this.checkPrompt,
    this.cameraFrame,
  });

  final String skillId;
  final int stepIndex;
  final String stepText;
  final String checkPrompt;
  final Uint8List? cameraFrame;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StepCheckRequest &&
            other.skillId == skillId &&
            other.stepIndex == stepIndex &&
            other.stepText == stepText &&
            other.checkPrompt == checkPrompt &&
            listEquals(other.cameraFrame, cameraFrame));
  }

  @override
  int get hashCode => Object.hash(
    skillId,
    stepIndex,
    stepText,
    checkPrompt,
    cameraFrame == null ? null : Object.hashAll(cameraFrame!),
  );

  @override
  String toString() =>
      'StepCheckRequest('
      'skillId: $skillId, '
      'stepIndex: $stepIndex, '
      'stepText: $stepText, '
      'checkPrompt: $checkPrompt, '
      'hasFrame: ${cameraFrame != null})';
}

/// Outcome returned by a [StepChecker].
@immutable
class StepCheckResult {
  const StepCheckResult({
    required this.correct,
    required this.hint,
    required this.source,
  }) : assert(
         source == StepCheckSource.manual || source == StepCheckSource.ai,
         'StepCheckResult.source must be "manual" or "ai".',
       );

  final bool correct;
  final String hint;
  final String source;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StepCheckResult &&
            other.correct == correct &&
            other.hint == hint &&
            other.source == source);
  }

  @override
  int get hashCode => Object.hash(correct, hint, source);

  @override
  String toString() =>
      'StepCheckResult(correct: $correct, hint: $hint, source: $source)';
}

/// Interface for checking whether the current guided step was completed.
///
/// Step 8 provides [ManualStepChecker]; Step 9 plugs an AI checker behind the
/// exact same interface without changing the guided session flow.
abstract class StepChecker {
  Future<StepCheckResult> check(StepCheckRequest request);
}

/// Callback used by [ManualStepChecker] to ask a caregiver for confirmation.
typedef ManualStepDecisionCallback =
    Future<StepCheckResult> Function(StepCheckRequest request);

/// Thrown internally when an in-flight manual check is cancelled (for example,
/// when leaving the guided screen).
class StepCheckCancelledException implements Exception {
  const StepCheckCancelledException();
}

/// Caregiver-backed [StepChecker] that delegates step verification to a
/// callback.
class ManualStepChecker implements StepChecker {
  const ManualStepChecker({required this.onCheckRequested});

  final ManualStepDecisionCallback onCheckRequested;

  @override
  Future<StepCheckResult> check(StepCheckRequest request) {
    return onCheckRequested(request);
  }
}

/// Coordinates pending manual caregiver confirmation requests between
/// [ManualStepChecker] and the guided `checking` UI.
class ManualStepCheckCoordinator extends ChangeNotifier {
  StepCheckRequest? _pendingRequest;
  Completer<StepCheckResult>? _pendingCompleter;
  bool _disposed = false;

  StepCheckRequest? get pendingRequest => _pendingRequest;

  bool get hasPendingRequest => _pendingRequest != null;

  /// Called by [ManualStepChecker] when a caregiver decision is needed.
  Future<StepCheckResult> requestDecision(StepCheckRequest request) {
    _cancelActiveCompleter();
    final completer = Completer<StepCheckResult>();
    _pendingRequest = request;
    _pendingCompleter = completer;
    _notifySafe();
    return completer.future;
  }

  /// Resolves the pending caregiver confirmation with [correct] and optional
  /// [hint].
  void submitDecision({
    required bool correct,
    String hint = '',
  }) {
    final completer = _pendingCompleter;
    if (completer == null || completer.isCompleted) {
      return;
    }
    _pendingRequest = null;
    _pendingCompleter = null;
    completer.complete(
      StepCheckResult(
        correct: correct,
        hint: hint,
        source: StepCheckSource.manual,
      ),
    );
    _notifySafe();
  }

  /// Cancels any pending caregiver request without leaking an unresolved
  /// future.
  void cancelPending() {
    final hadPending = _pendingRequest != null || _pendingCompleter != null;
    _cancelActiveCompleter();
    if (hadPending) {
      _notifySafe();
    }
  }

  void _cancelActiveCompleter() {
    final completer = _pendingCompleter;
    _pendingRequest = null;
    _pendingCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(const StepCheckCancelledException());
    }
  }

  void _notifySafe() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelActiveCompleter();
    super.dispose();
  }
}
