import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';

/// Formats a local [DateTime] as `"yyyy-MM-dd"`.
String formatDateKey(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// Builds the Firestore completion document ID `"yyyy-MM-dd_itemId"`.
String completionDocId(String dateKey, String itemId) => '${dateKey}_$itemId';

String _readString(Object? value) {
  if (value is String) {
    return value.trim();
  }
  return '';
}

DateTime? _readDateTime(Object? value) {
  return switch (value) {
    Timestamp ts => ts.toDate(),
    DateTime dt => dt,
    String iso => DateTime.tryParse(iso),
    _ => null,
  };
}

/// Represents a completed schedule activity for a specific local date under
/// `users/{uid}/children/{childId}/completions/{yyyy-MM-dd_itemId}`.
@immutable
class Completion {
  const Completion({
    required this.id,
    required this.date,
    required this.itemId,
    required this.completedAt,
  });

  final String id;
  final String date;
  final String itemId;
  final DateTime? completedAt;

  factory Completion.forToday({
    required DateTime now,
    required String itemId,
  }) {
    final dateKey = formatDateKey(now);
    final trimmedItemId = itemId.trim();
    return Completion(
      id: completionDocId(dateKey, trimmedItemId),
      date: dateKey,
      itemId: trimmedItemId,
      completedAt: now,
    );
  }

  factory Completion.fromMap(String id, Map<String, dynamic>? data) {
    var date = data != null ? _readString(data['date']) : '';
    var itemId = data != null ? _readString(data['itemId']) : '';

    // Defensively derive date/itemId from "yyyy-MM-dd_itemId" if omitted.
    if (date.isEmpty || itemId.isEmpty) {
      final separatorIndex = id.indexOf('_');
      if (separatorIndex > 0 && separatorIndex < id.length - 1) {
        if (date.isEmpty) {
          date = id.substring(0, separatorIndex);
        }
        if (itemId.isEmpty) {
          itemId = id.substring(separatorIndex + 1);
        }
      }
    }

    return Completion(
      id: id,
      date: date,
      itemId: itemId,
      completedAt: data != null ? _readDateTime(data['completedAt']) : null,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'date': date,
      'itemId': itemId,
      if (completedAt != null) 'completedAt': Timestamp.fromDate(completedAt!),
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Completion &&
            other.id == id &&
            other.date == date &&
            other.itemId == itemId &&
            other.completedAt == completedAt);
  }

  @override
  int get hashCode => Object.hash(id, date, itemId, completedAt);
}
