import 'package:cloud_firestore/cloud_firestore.dart';

import 'completion.dart';

/// Contract for reading and recording daily completions at
/// `users/{uid}/children/{childId}/completions/{yyyy-MM-dd_itemId}`.
abstract class CompletionsRepository {
  Stream<List<Completion>> watchToday(String childId);

  /// Records [itemId] as done for today using an idempotent `set()`.
  Future<void> markDone(String childId, String itemId);
}

class FirestoreCompletionsRepository implements CompletionsRepository {
  FirestoreCompletionsRepository(
    this._firestore, {
    required this.uid,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final FirebaseFirestore _firestore;
  final String? uid;
  final DateTime Function() _clock;

  CollectionReference<Map<String, dynamic>> _completionsRef(String childId) {
    final currentUid = uid;
    if (currentUid == null || currentUid.isEmpty) {
      throw StateError('Cannot access completions without a signed-in user.');
    }
    return _firestore
        .collection('users')
        .doc(currentUid)
        .collection('children')
        .doc(childId)
        .collection('completions');
  }

  @override
  Stream<List<Completion>> watchToday(String childId) {
    if (uid == null || uid!.isEmpty || childId.isEmpty) {
      return Stream.value(const <Completion>[]);
    }

    final todayKey = formatDateKey(_clock());
    return _completionsRef(childId)
        .where('date', isEqualTo: todayKey)
        .snapshots()
        .map((snapshot) {
      final completions = snapshot.docs
          .map((doc) => Completion.fromMap(doc.id, doc.data()))
          .where((c) => c.itemId.isNotEmpty)
          .toList(growable: false);
      return List<Completion>.unmodifiable(completions);
    });
  }

  @override
  Future<void> markDone(String childId, String itemId) async {
    final trimmedItemId = itemId.trim();
    if (childId.isEmpty || trimmedItemId.isEmpty) return;

    final completion = Completion.forToday(
      now: _clock(),
      itemId: trimmedItemId,
    );
    await _completionsRef(childId)
        .doc(completion.id)
        .set(completion.toMap());
  }
}
