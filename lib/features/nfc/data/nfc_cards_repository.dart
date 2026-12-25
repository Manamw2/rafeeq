import 'package:cloud_firestore/cloud_firestore.dart';

import 'nfc_card.dart';
import 'nfc_service.dart';

/// Contract for account-level NFC cards stored at `users/{uid}/cards`.
///
/// Cards belong to the parent account, never to an individual child.
abstract class NfcCardsRepository {
  Stream<List<NfcCard>> watchCards(String uid);

  Future<void> upsertCard(String uid, NfcCard card);

  Future<void> deleteCard(String uid, String tagId);
}

class FirestoreNfcCardsRepository implements NfcCardsRepository {
  FirestoreNfcCardsRepository(this._firestore);

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _cardsRef(String uid) {
    return _firestore.collection('users').doc(uid).collection('cards');
  }

  String _normalizeDocId(String rawTagId) {
    return normalizeNfcTagIdString(rawTagId) ?? rawTagId.trim().toUpperCase();
  }

  @override
  Stream<List<NfcCard>> watchCards(String uid) {
    return _cardsRef(uid).snapshots().map((snapshot) {
      final cards = snapshot.docs
          .map((doc) => NfcCard.fromMap(doc.id, doc.data()))
          .toList(growable: false);
      cards.sort((a, b) {
        final labelCompare = a.label.compareTo(b.label);
        if (labelCompare != 0) return labelCompare;
        return a.tagId.compareTo(b.tagId);
      });
      return List<NfcCard>.unmodifiable(cards);
    });
  }

  @override
  Future<void> upsertCard(String uid, NfcCard card) async {
    final normalizedTagId = _normalizeDocId(
      card.tagId.isNotEmpty ? card.tagId : card.id,
    );
    if (normalizedTagId.isEmpty) return;

    final normalizedCard = NfcCard(
      id: normalizedTagId,
      tagId: normalizedTagId,
      skillId: card.skillId.trim(),
      label: card.label.trim(),
    );

    await _cardsRef(uid).doc(normalizedTagId).set(normalizedCard.toMap());
  }

  @override
  Future<void> deleteCard(String uid, String tagId) async {
    final normalizedTagId = _normalizeDocId(tagId);
    if (normalizedTagId.isEmpty) return;
    await _cardsRef(uid).doc(normalizedTagId).delete();
  }
}
