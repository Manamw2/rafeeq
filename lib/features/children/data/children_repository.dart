import 'package:cloud_firestore/cloud_firestore.dart';

import 'child_profile.dart';

/// Contract for CRUD operations on `users/{uid}/children`.
abstract class ChildrenRepository {
  Stream<List<ChildProfile>> watchChildren(String uid);

  Future<ChildProfile> addChild(
    String uid, {
    required String name,
    required int age,
    required String avatar,
  });

  Future<void> updateChild(String uid, ChildProfile child);

  Future<void> deleteChild(String uid, String childId);
}

class FirestoreChildrenRepository implements ChildrenRepository {
  FirestoreChildrenRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _childrenRef(String uid) {
    return _firestore.collection('users').doc(uid).collection('children');
  }

  @override
  Stream<List<ChildProfile>> watchChildren(String uid) {
    return _childrenRef(uid).snapshots().map((snapshot) {
      final children = snapshot.docs
          .map((doc) => ChildProfile.fromMap(doc.id, doc.data()))
          .toList(growable: false);
      children.sort((a, b) => a.name.compareTo(b.name));
      return children;
    });
  }

  @override
  Future<ChildProfile> addChild(
    String uid, {
    required String name,
    required int age,
    required String avatar,
  }) async {
    final trimmedName = name.trim();
    final docRef = await _childrenRef(uid).add(<String, dynamic>{
      'name': trimmedName,
      'age': age,
      'avatar': avatar,
    });

    return ChildProfile(
      id: docRef.id,
      name: trimmedName,
      age: age,
      avatar: avatar,
    );
  }

  @override
  Future<void> updateChild(String uid, ChildProfile child) async {
    await _childrenRef(uid).doc(child.id).update(child.toMap());
  }

  @override
  Future<void> deleteChild(String uid, String childId) async {
    await _childrenRef(uid).doc(childId).delete();
  }
}
