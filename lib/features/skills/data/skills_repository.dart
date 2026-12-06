import 'package:cloud_firestore/cloud_firestore.dart';

import 'skill.dart';

/// Read-only contract for the shared `skills` collection.
abstract class SkillsRepository {
  Stream<List<Skill>> watchSkills();
}

class FirestoreSkillsRepository implements SkillsRepository {
  FirestoreSkillsRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _skillsRef =>
      _firestore.collection('skills');

  @override
  Stream<List<Skill>> watchSkills() {
    return _skillsRef.snapshots().map((snapshot) {
      final skills = snapshot.docs
          .map((doc) => Skill.fromMap(doc.id, doc.data()))
          .toList(growable: false);
      skills.sort((a, b) => a.title.compareTo(b.title));
      return skills;
    });
  }
}
