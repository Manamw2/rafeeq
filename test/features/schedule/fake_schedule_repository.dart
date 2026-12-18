import 'dart:async';

import 'package:rafeeq/features/schedule/data/schedule_item.dart';
import 'package:rafeeq/features/schedule/data/schedule_repository.dart';

class FakeScheduleRepository implements ScheduleRepository {
  FakeScheduleRepository({
    Map<String, List<ScheduleItem>>? initialByChildId,
    this.errorOnWatch,
    this.stayLoading = false,
  }) {
    if (initialByChildId != null) {
      for (final entry in initialByChildId.entries) {
        _store[entry.key] = List<ScheduleItem>.from(entry.value);
      }
    }
  }

  final Map<String, List<ScheduleItem>> _store =
      <String, List<ScheduleItem>>{};
  final Map<String, List<StreamController<List<ScheduleItem>>>> _controllers =
      <String, List<StreamController<List<ScheduleItem>>>>{};
  int _nextId = 1;
  Object? errorOnWatch;
  bool stayLoading;

  List<ScheduleItem> itemsFor(String childId) {
    final list = List<ScheduleItem>.from(
      _store[childId] ?? const <ScheduleItem>[],
    )..sort(ScheduleItem.compareByTime);
    return List<ScheduleItem>.unmodifiable(list);
  }

  void _emit(String childId) {
    final controllers = _controllers[childId];
    if (controllers == null) return;
    final snapshot = itemsFor(childId);
    for (final controller in controllers) {
      if (!controller.isClosed) {
        controller.add(snapshot);
      }
    }
  }

  @override
  Stream<List<ScheduleItem>> watchItems(String childId) async* {
    if (errorOnWatch != null) {
      yield* Stream<List<ScheduleItem>>.error(errorOnWatch!);
      return;
    }
    if (!stayLoading) {
      yield itemsFor(childId);
    }
    final controller = StreamController<List<ScheduleItem>>.broadcast();
    _controllers
        .putIfAbsent(childId, () => <StreamController<List<ScheduleItem>>>[])
        .add(controller);
    yield* controller.stream;
  }

  @override
  Future<ScheduleItem> addItem(
    String childId, {
    required String title,
    required String icon,
    required String time,
    required List<int> days,
    required List<String> skillIds,
  }) async {
    final created = ScheduleItem(
      id: 'item_${_nextId++}',
      title: title.trim(),
      icon: icon,
      time: time,
      days: List<int>.unmodifiable(days),
      skillIds: List<String>.unmodifiable(skillIds),
    );
    _store.putIfAbsent(childId, () => <ScheduleItem>[]).add(created);
    _emit(childId);
    return created;
  }

  @override
  Future<void> updateItem(String childId, ScheduleItem item) async {
    final list = _store.putIfAbsent(childId, () => <ScheduleItem>[]);
    final index = list.indexWhere((existing) => existing.id == item.id);
    if (index != -1) {
      list[index] = item;
      _emit(childId);
    }
  }

  @override
  Future<void> deleteItem(String childId, String itemId) async {
    final list = _store[childId];
    if (list != null) {
      list.removeWhere((item) => item.id == itemId);
      _emit(childId);
    }
  }

  void dispose() {
    for (final list in _controllers.values) {
      for (final controller in list) {
        controller.close();
      }
    }
  }
}
