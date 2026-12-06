import 'dart:async';

import 'package:rafeeq/features/parent_pin/data/parent_pin_repository.dart';

class FakeParentPinRepository implements ParentPinRepository {
  FakeParentPinRepository({Map<String, String>? initialHashes}) {
    if (initialHashes != null) {
      _hashes.addAll(initialHashes);
    }
  }

  final Map<String, String> _hashes = <String, String>{};
  final Map<String, StreamController<String?>> _controllers =
      <String, StreamController<String?>>{};
  String? lastSavedEmail;

  String? hashFor(String uid) => _hashes[uid];

  StreamController<String?> _controllerFor(String uid) {
    return _controllers.putIfAbsent(
      uid,
      () => StreamController<String?>.broadcast(),
    );
  }

  @override
  Stream<String?> watchPinHash(String uid) async* {
    yield _hashes[uid];
    yield* _controllerFor(uid).stream;
  }

  @override
  Future<String?> getPinHash(String uid) async => _hashes[uid];

  @override
  Future<void> savePinHash(
    String uid, {
    required String pinHash,
    String? email,
  }) async {
    _hashes[uid] = pinHash;
    lastSavedEmail = email;
    final controller = _controllers[uid];
    if (controller != null && !controller.isClosed) {
      controller.add(pinHash);
    }
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.close();
    }
  }
}
