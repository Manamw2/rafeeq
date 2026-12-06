import 'dart:async';

import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/data/children_repository.dart';

class FakeChildrenRepository implements ChildrenRepository {
  FakeChildrenRepository({Map<String, List<ChildProfile>>? initialByUid}) {
    if (initialByUid != null) {
      for (final entry in initialByUid.entries) {
        _store[entry.key] = List<ChildProfile>.from(entry.value);
      }
    }
  }

  final Map<String, List<ChildProfile>> _store = <String, List<ChildProfile>>{};
  final Map<String, StreamController<List<ChildProfile>>> _controllers =
      <String, StreamController<List<ChildProfile>>>{};
  int _nextId = 1;

  StreamController<List<ChildProfile>> _controllerFor(String uid) {
    return _controllers.putIfAbsent(
      uid,
      () => StreamController<List<ChildProfile>>.broadcast(),
    );
  }

  List<ChildProfile> _sorted(String uid) {
    final list = List<ChildProfile>.from(_store[uid] ?? const <ChildProfile>[]);
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  void _emit(String uid) {
    final controller = _controllers[uid];
    if (controller != null && !controller.isClosed) {
      controller.add(_sorted(uid));
    }
  }

  @override
  Stream<List<ChildProfile>> watchChildren(String uid) async* {
    yield _sorted(uid);
    yield* _controllerFor(uid).stream;
  }

  @override
  Future<ChildProfile> addChild(
    String uid, {
    required String name,
    required int age,
    required String avatar,
  }) async {
    final created = ChildProfile(
      id: 'child_${_nextId++}',
      name: name.trim(),
      age: age,
      avatar: avatar,
    );
    _store.putIfAbsent(uid, () => <ChildProfile>[]).add(created);
    _emit(uid);
    return created;
  }

  @override
  Future<void> updateChild(String uid, ChildProfile child) async {
    final list = _store.putIfAbsent(uid, () => <ChildProfile>[]);
    final index = list.indexWhere((c) => c.id == child.id);
    if (index != -1) {
      list[index] = child;
      _emit(uid);
    }
  }

  @override
  Future<void> deleteChild(String uid, String childId) async {
    final list = _store[uid];
    if (list != null) {
      list.removeWhere((c) => c.id == childId);
      _emit(uid);
    }
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.close();
    }
  }
}
