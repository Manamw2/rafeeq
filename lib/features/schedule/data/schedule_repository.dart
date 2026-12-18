import 'package:cloud_firestore/cloud_firestore.dart';

import 'schedule_item.dart';

/// Contract for CRUD operations on `users/{uid}/children/{childId}/schedule`.
abstract class ScheduleRepository {
  Stream<List<ScheduleItem>> watchItems(String childId);

  Future<ScheduleItem> addItem(
    String childId, {
    required String title,
    required String icon,
    required String time,
    required List<int> days,
    required List<String> skillIds,
  });

  Future<void> updateItem(String childId, ScheduleItem item);

  Future<void> deleteItem(String childId, String itemId);
}

class FirestoreScheduleRepository implements ScheduleRepository {
  FirestoreScheduleRepository(
    this._firestore, {
    required this.uid,
  });

  final FirebaseFirestore _firestore;
  final String? uid;

  CollectionReference<Map<String, dynamic>> _scheduleRef(String childId) {
    final currentUid = uid;
    if (currentUid == null || currentUid.isEmpty) {
      throw StateError('Cannot access schedule without a signed-in user.');
    }
    return _firestore
        .collection('users')
        .doc(currentUid)
        .collection('children')
        .doc(childId)
        .collection('schedule');
  }

  @override
  Stream<List<ScheduleItem>> watchItems(String childId) {
    if (uid == null || uid!.isEmpty || childId.isEmpty) {
      return Stream.value(const <ScheduleItem>[]);
    }
    return _scheduleRef(childId).snapshots().map((snapshot) {
      final items = snapshot.docs
          .map((doc) => ScheduleItem.fromMap(doc.id, doc.data()))
          .toList(growable: false)
        ..sort(ScheduleItem.compareByTime);
      return List<ScheduleItem>.unmodifiable(items);
    });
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
    final draft = ScheduleItem(
      id: '',
      title: title.trim(),
      icon: icon.trim().isNotEmpty ? icon.trim() : kScheduleIcons.first,
      time: time.trim(),
      days: List<int>.unmodifiable(days),
      skillIds: List<String>.unmodifiable(skillIds),
    );
    final docRef = await _scheduleRef(childId).add(draft.toMap());
    return draft.copyWith(id: docRef.id);
  }

  @override
  Future<void> updateItem(String childId, ScheduleItem item) async {
    await _scheduleRef(childId).doc(item.id).update(item.toMap());
  }

  @override
  Future<void> deleteItem(String childId, String itemId) async {
    await _scheduleRef(childId).doc(itemId).delete();
  }
}
