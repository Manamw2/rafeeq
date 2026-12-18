import 'dart:async';

import 'package:rafeeq/features/child_home/data/completion.dart';
import 'package:rafeeq/features/child_home/data/completions_repository.dart';

class FakeCompletionsRepository implements CompletionsRepository {
  FakeCompletionsRepository({
    Map<String, List<Completion>>? initialByChildId,
    DateTime Function()? clock,
    this.errorOnWatch,
    this.stayLoading = false,
  }) : _clock = clock ?? DateTime.now {
    if (initialByChildId != null) {
      for (final entry in initialByChildId.entries) {
        final map = <String, Completion>{};
        for (final completion in entry.value) {
          map[completion.id] = completion;
        }
        _store[entry.key] = map;
      }
    }
  }

  final Map<String, Map<String, Completion>> _store =
      <String, Map<String, Completion>>{};
  final Map<String, List<StreamController<List<Completion>>>> _controllers =
      <String, List<StreamController<List<Completion>>>>{};
  DateTime Function() _clock;
  Object? errorOnWatch;
  bool stayLoading;
  int markDoneCalls = 0;

  set clock(DateTime Function() value) => _clock = value;

  List<Completion> todayCompletionsFor(String childId) {
    final todayKey = formatDateKey(_clock());
    final map = _store[childId];
    if (map == null) return const <Completion>[];
    return List<Completion>.unmodifiable(
      map.values.where((c) => c.date == todayKey),
    );
  }

  Map<String, Completion> allStoredFor(String childId) {
    return Map<String, Completion>.unmodifiable(
      _store[childId] ?? const <String, Completion>{},
    );
  }

  void _emit(String childId) {
    final controllers = _controllers[childId];
    if (controllers == null) return;
    final snapshot = todayCompletionsFor(childId);
    for (final controller in controllers) {
      if (!controller.isClosed) {
        controller.add(snapshot);
      }
    }
  }

  @override
  Stream<List<Completion>> watchToday(String childId) async* {
    if (errorOnWatch != null) {
      yield* Stream<List<Completion>>.error(errorOnWatch!);
      return;
    }
    if (!stayLoading) {
      yield todayCompletionsFor(childId);
    }
    final controller = StreamController<List<Completion>>.broadcast();
    _controllers
        .putIfAbsent(childId, () => <StreamController<List<Completion>>>[])
        .add(controller);
    yield* controller.stream;
  }

  @override
  Future<void> markDone(String childId, String itemId) async {
    markDoneCalls++;
    final completion = Completion.forToday(
      now: _clock(),
      itemId: itemId,
    );
    // Simulates Firestore `.doc(id).set(...)`: idempotent overwrite by doc ID.
    _store.putIfAbsent(childId, () => <String, Completion>{})[completion.id] =
        completion;
    _emit(childId);
  }

  void dispose() {
    for (final list in _controllers.values) {
      for (final controller in list) {
        controller.close();
      }
    }
  }
}
