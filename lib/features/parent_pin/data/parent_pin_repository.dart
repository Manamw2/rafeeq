import 'package:cloud_firestore/cloud_firestore.dart';

/// Contract for storing and reading the hashed parent PIN under `users/{uid}`.
abstract class ParentPinRepository {
  Stream<String?> watchPinHash(String uid);

  Future<String?> getPinHash(String uid);

  Future<void> savePinHash(
    String uid, {
    required String pinHash,
    String? email,
  });
}

class FirestoreParentPinRepository implements ParentPinRepository {
  FirestoreParentPinRepository(this._firestore);

  final FirebaseFirestore _firestore;

  DocumentReference<Map<String, dynamic>> _userDoc(String uid) {
    return _firestore.collection('users').doc(uid);
  }

  String? _extractPinHash(Map<String, dynamic>? data) {
    final hash = (data?['pinHash'] as String?)?.trim();
    return (hash == null || hash.isEmpty) ? null : hash;
  }

  @override
  Stream<String?> watchPinHash(String uid) {
    return _userDoc(uid).snapshots().map((doc) => _extractPinHash(doc.data()));
  }

  @override
  Future<String?> getPinHash(String uid) async {
    final doc = await _userDoc(uid).get();
    return _extractPinHash(doc.data());
  }

  @override
  Future<void> savePinHash(
    String uid, {
    required String pinHash,
    String? email,
  }) async {
    await _userDoc(uid).set(
      <String, dynamic>{
        'pinHash': pinHash,
        if (email != null && email.isNotEmpty) 'email': email,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );
  }
}
