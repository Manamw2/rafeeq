import 'package:flutter/foundation.dart';

import 'nfc_service.dart';

String _readTrimmedString(Object? value) {
  if (value is String) {
    return value.trim();
  }
  return '';
}

/// Account-level NFC card mapping stored at `users/{uid}/cards/{tagId}`.
///
/// The document [id] is always the normalized uppercase hexadecimal [tagId]
/// without separators, so a physical card can only be linked to one skill.
@immutable
class NfcCard {
  const NfcCard({
    required this.id,
    required this.tagId,
    required this.skillId,
    required this.label,
  });

  /// Creates an [NfcCard] normalizing [tagId] and using it as the document [id].
  factory NfcCard.normalized({
    required String tagId,
    required String skillId,
    required String label,
  }) {
    final normalizedTagId =
        normalizeNfcTagIdString(tagId) ?? tagId.trim().toUpperCase();
    return NfcCard(
      id: normalizedTagId,
      tagId: normalizedTagId,
      skillId: skillId.trim(),
      label: label.trim(),
    );
  }

  final String id;
  final String tagId;
  final String skillId;
  final String label;

  /// Defensive parser for Firestore documents under `users/{uid}/cards/{tagId}`.
  factory NfcCard.fromMap(String id, Map<String, dynamic>? data) {
    final normalizedDocId =
        normalizeNfcTagIdString(id) ?? id.trim().toUpperCase();
    if (data == null) {
      return NfcCard(
        id: normalizedDocId,
        tagId: normalizedDocId,
        skillId: '',
        label: '',
      );
    }

    final rawTagId = _readTrimmedString(data['tagId']);
    final normalizedTagId = normalizeNfcTagIdString(rawTagId) ??
        (rawTagId.isNotEmpty ? rawTagId.toUpperCase() : normalizedDocId);

    return NfcCard(
      id: normalizedDocId.isNotEmpty ? normalizedDocId : normalizedTagId,
      tagId: normalizedTagId,
      skillId: _readTrimmedString(data['skillId']),
      label: _readTrimmedString(data['label']),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'tagId': tagId,
      'skillId': skillId,
      'label': label,
    };
  }

  NfcCard copyWith({
    String? id,
    String? tagId,
    String? skillId,
    String? label,
  }) {
    return NfcCard(
      id: id ?? this.id,
      tagId: tagId ?? this.tagId,
      skillId: skillId ?? this.skillId,
      label: label ?? this.label,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is NfcCard &&
            other.id == id &&
            other.tagId == tagId &&
            other.skillId == skillId &&
            other.label == label);
  }

  @override
  int get hashCode => Object.hash(id, tagId, skillId, label);
}
