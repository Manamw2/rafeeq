import 'package:flutter/foundation.dart';

/// Curated calm avatars available for child profiles.
const List<String> kChildAvatars = <String>[
  '👧',
  '👦',
  '🧒',
  '🦁',
  '🐼',
  '🦋',
  '🌟',
  '🚀',
];

@immutable
class ChildProfile {
  const ChildProfile({
    required this.id,
    required this.name,
    required this.age,
    required this.avatar,
  });

  final String id;
  final String name;
  final int age;
  final String avatar;

  factory ChildProfile.fromMap(String id, Map<String, dynamic> data) {
    final rawAge = data['age'];
    final parsedAge = switch (rawAge) {
      int value => value,
      num value => value.toInt(),
      String value => int.tryParse(value) ?? 5,
      _ => 5,
    };

    final rawName = (data['name'] as String?)?.trim() ?? '';
    final rawAvatar = (data['avatar'] as String?)?.trim() ?? '';

    return ChildProfile(
      id: id,
      name: rawName,
      age: parsedAge.clamp(1, 25),
      avatar: rawAvatar.isNotEmpty ? rawAvatar : kChildAvatars.first,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'name': name.trim(),
      'age': age,
      'avatar': avatar,
    };
  }

  ChildProfile copyWith({
    String? id,
    String? name,
    int? age,
    String? avatar,
  }) {
    return ChildProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      age: age ?? this.age,
      avatar: avatar ?? this.avatar,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ChildProfile &&
            other.id == id &&
            other.name == name &&
            other.age == age &&
            other.avatar == avatar);
  }

  @override
  int get hashCode => Object.hash(id, name, age, avatar);
}

String formatArabicAge(int age) {
  if (age == 1) return 'سنة واحدة';
  if (age == 2) return 'سنتان';
  if (age >= 3 && age <= 10) return '$age سنوات';
  return '$age سنة';
}
