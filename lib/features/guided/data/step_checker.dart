import 'dart:async';

import 'package:flutter/foundation.dart';

/// Supported origins for a [StepCheckResult].
abstract final class StepCheckSource {
  static const String manual = 'manual';
  static const String ai = 'ai';
  static const String skipped = 'skipped';
}

/// Default calm Arabic fallback message shown when AI checking is unavailable
/// and caregiver help is needed.
const String kDefaultAiUnavailableMessage = 'نحتاج مساعدة من المشرف';

/// Cooperative cancellation token for an in-flight [StepChecker.check] call.
///
/// Allows callers (such as supervisor skip or leaving the guided screen) to
/// cancel an active check immediately and ignore any late result.
class StepCheckCancellationToken {
  bool _isCancelled = false;
  final Completer<void> _cancelledCompleter = Completer<void>();

  bool get isCancelled => _isCancelled;

  Future<void> get onCancelled => _cancelledCompleter.future;

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    if (!_cancelledCompleter.isCompleted) {
      _cancelledCompleter.complete();
    }
  }
}

/// Input passed to a [StepChecker] to verify whether a child completed a step.
///
/// Camera frames are transient in-memory JPEG bytes only and must never be
/// saved or logged. Uses a list so future multi-frame checks can be added
/// without changing the [StepChecker] interface.
@immutable
class StepCheckRequest {
  const StepCheckRequest({
    required this.skillId,
    required this.stepIndex,
    required this.stepText,
    required this.checkPrompt,
    this.cameraFrames = const <Uint8List>[],
    this.cancellationToken,
  });

  final String skillId;
  final int stepIndex;
  final String stepText;
  final String checkPrompt;
  final List<Uint8List> cameraFrames;
  final StepCheckCancellationToken? cancellationToken;

  /// Convenience accessor for the primary frame (first frame if present).
  Uint8List? get primaryFrame =>
      cameraFrames.isEmpty ? null : cameraFrames.first;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! StepCheckRequest) return false;
    if (other.skillId != skillId ||
        other.stepIndex != stepIndex ||
        other.stepText != stepText ||
        other.checkPrompt != checkPrompt ||
        other.cameraFrames.length != cameraFrames.length) {
      return false;
    }
    for (var i = 0; i < cameraFrames.length; i++) {
      if (!listEquals(other.cameraFrames[i], cameraFrames[i])) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    skillId,
    stepIndex,
    stepText,
    checkPrompt,
    Object.hashAll(
      cameraFrames.map((frame) => Object.hashAll(frame)),
    ),
  );

  @override
  String toString() =>
      'StepCheckRequest('
      'skillId: $skillId, '
      'stepIndex: $stepIndex, '
      'stepText: $stepText, '
      'checkPrompt: $checkPrompt, '
      'frameCount: ${cameraFrames.length})';
}

/// Outcome returned by a [StepChecker].
@immutable
class StepCheckResult {
  const StepCheckResult({
    required this.correct,
    required this.hint,
    required this.source,
    this.isUnavailable = false,
    this.confidence,
    this.caregiverMessage = '',
  }) : assert(
         source == StepCheckSource.manual ||
             source == StepCheckSource.ai ||
             source == StepCheckSource.skipped,
         'StepCheckResult.source must be "manual", "ai", or "skipped".',
       );

  /// Creates an unavailable result that falls back calmly to the manual
  /// caregiver confirmation panel.
  const StepCheckResult.unavailable({
    this.caregiverMessage = kDefaultAiUnavailableMessage,
    this.source = StepCheckSource.ai,
    this.confidence,
  }) : correct = false,
       hint = '',
       isUnavailable = true;

  /// Creates an in-memory result for a supervisor-skipped step.
  const StepCheckResult.skipped()
    : correct = true,
      hint = '',
      source = StepCheckSource.skipped,
      isUnavailable = false,
      confidence = null,
      caregiverMessage = '';

  final bool correct;
  final String hint;
  final String source;
  final bool isUnavailable;
  final double? confidence;
  final String caregiverMessage;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is StepCheckResult &&
            other.correct == correct &&
            other.hint == hint &&
            other.source == source &&
            other.isUnavailable == isUnavailable &&
            other.confidence == confidence &&
            other.caregiverMessage == caregiverMessage);
  }

  @override
  int get hashCode => Object.hash(
    correct,
    hint,
    source,
    isUnavailable,
    confidence,
    caregiverMessage,
  );

  @override
  String toString() =>
      'StepCheckResult('
      'correct: $correct, '
      'hint: $hint, '
      'source: $source, '
      'isUnavailable: $isUnavailable, '
      'confidence: $confidence)';
}

/// Interface for checking whether the current guided step was completed.
abstract class StepChecker {
  Future<StepCheckResult> check(StepCheckRequest request);
}

/// Callback used by [ManualStepChecker] to ask a caregiver for confirmation.
typedef ManualStepDecisionCallback =
    Future<StepCheckResult> Function(StepCheckRequest request);

/// Thrown internally when an in-flight check is cancelled (for example, when
/// skipping a step or leaving the guided screen).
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
