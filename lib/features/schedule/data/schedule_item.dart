import 'package:flutter/foundation.dart';

/// Fixed set of 8 calm activity icons for schedule items.
const List<String> kScheduleIcons = <String>[
  '🍽️',
  '🛏️',
  '🛁',
  '📖',
  '🎨',
  '⚽',
  '🗣️',
  '🎒',
];

/// Arabic weekday label paired with Dart's `DateTime.weekday` constant
/// (1 = Monday ... 7 = Sunday).
@immutable
class ScheduleWeekday {
  const ScheduleWeekday({
    required this.weekday,
    required this.label,
  });

  final int weekday;
  final String label;
}

/// Ordered Arabic week from Sunday (7) through Saturday (6).
const List<ScheduleWeekday> kScheduleWeekdays = <ScheduleWeekday>[
  ScheduleWeekday(weekday: DateTime.sunday, label: 'الأحد'),
  ScheduleWeekday(weekday: DateTime.monday, label: 'الإثنين'),
  ScheduleWeekday(weekday: DateTime.tuesday, label: 'الثلاثاء'),
  ScheduleWeekday(weekday: DateTime.wednesday, label: 'الأربعاء'),
  ScheduleWeekday(weekday: DateTime.thursday, label: 'الخميس'),
  ScheduleWeekday(weekday: DateTime.friday, label: 'الجمعة'),
  ScheduleWeekday(weekday: DateTime.saturday, label: 'السبت'),
];

String weekdayArabicLabel(int weekday) {
  for (final day in kScheduleWeekdays) {
    if (day.weekday == weekday) {
      return day.label;
    }
  }
  return '';
}

/// Formats repeat days for caregiver display. An empty list means every day.
String formatRepeatDays(List<int> days) {
  final unique = days
      .where((day) => day >= DateTime.monday && day <= DateTime.sunday)
      .toSet();
  if (unique.isEmpty || unique.length == 7) {
    return 'كل يوم';
  }
  final orderedLabels = <String>[
    for (final day in kScheduleWeekdays)
      if (unique.contains(day.weekday)) day.label,
  ];
  return orderedLabels.join('، ');
}

/// Formats 24-hour time as zero-padded "HH:mm".
String formatScheduleTime(int hour, int minute) {
  final hh = hour.clamp(0, 23).toString().padLeft(2, '0');
  final mm = minute.clamp(0, 59).toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Parses a 24-hour "HH:mm" (or "H:mm") string into `(hour, minute)`.
/// Returns `null` when invalid.
(int hour, int minute)? parseScheduleTime(String raw) {
  final trimmed = raw.trim();
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(trimmed);
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return (hour, minute);
}

String _readString(Object? value) {
  if (value is String) {
    return value.trim();
  }
  return '';
}

List<int> _readDays(Object? value) {
  if (value is! Iterable) {
    return const <int>[];
  }
  final seen = <int>{};
  final result = <int>[];
  for (final entry in value) {
    final parsed = switch (entry) {
      int v => v,
      num v => v == v.toInt() ? v.toInt() : null,
      String v => int.tryParse(v.trim()),
      _ => null,
    };
    if (parsed != null &&
        parsed >= DateTime.monday &&
        parsed <= DateTime.sunday &&
        seen.add(parsed)) {
      result.add(parsed);
    }
  }
  return List<int>.unmodifiable(result);
}

List<String> _readSkillIds(Object? value) {
  if (value is! Iterable) {
    return const <String>[];
  }
  final seen = <String>{};
  final result = <String>[];
  for (final entry in value) {
    if (entry is String) {
      final trimmed = entry.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }
  }
  return List<String>.unmodifiable(result);
}

@immutable
class ScheduleItem {
  const ScheduleItem({
    required this.id,
    required this.title,
    required this.icon,
    required this.time,
    required this.days,
    required this.skillIds,
  });

  final String id;
  final String title;
  final String icon;
  final String time;
  final List<int> days;
  final List<String> skillIds;

  /// Returns whether this activity applies to [weekday] (`DateTime.weekday`, 1..7).
  /// An empty [days] list means the activity repeats every day.
  bool appliesToWeekday(int weekday) {
    if (weekday < DateTime.monday || weekday > DateTime.sunday) {
      return false;
    }
    return days.isEmpty || days.contains(weekday);
  }

  /// Minutes since midnight for reliable sorting; malformed times sort last.
  int get timeInMinutes {
    final parsed = parseScheduleTime(time);
    if (parsed == null) return 24 * 60;
    return parsed.$1 * 60 + parsed.$2;
  }

  static int compareByTime(ScheduleItem a, ScheduleItem b) {
    final byMinutes = a.timeInMinutes.compareTo(b.timeInMinutes);
    if (byMinutes != 0) return byMinutes;
    final byTime = a.time.compareTo(b.time);
    if (byTime != 0) return byTime;
    final byTitle = a.title.compareTo(b.title);
    if (byTitle != 0) return byTitle;
    return a.id.compareTo(b.id);
  }

  factory ScheduleItem.fromMap(String id, Map<String, dynamic>? data) {
    if (data == null) {
      return ScheduleItem(
        id: id,
        title: '',
        icon: kScheduleIcons.first,
        time: '',
        days: const <int>[],
        skillIds: const <String>[],
      );
    }

    final rawIcon = _readString(data['icon']);
    final rawTime = _readString(data['time']);
    final parsedTime = parseScheduleTime(rawTime);

    return ScheduleItem(
      id: id,
      title: _readString(data['title']),
      icon: rawIcon.isNotEmpty ? rawIcon : kScheduleIcons.first,
      time: parsedTime != null
          ? formatScheduleTime(parsedTime.$1, parsedTime.$2)
          : '',
      days: _readDays(data['days']),
      skillIds: _readSkillIds(data['skillIds']),
    );
  }

  Map<String, dynamic> toMap() {
    final parsedTime = parseScheduleTime(time);
    final normalizedTime = parsedTime != null
        ? formatScheduleTime(parsedTime.$1, parsedTime.$2)
        : time.trim();

    return <String, dynamic>{
      'title': title.trim(),
      'icon': icon.trim().isNotEmpty ? icon.trim() : kScheduleIcons.first,
      'time': normalizedTime,
      'days': List<int>.from(days),
      'skillIds': List<String>.from(skillIds),
    };
  }

  ScheduleItem copyWith({
    String? id,
    String? title,
    String? icon,
    String? time,
    List<int>? days,
    List<String>? skillIds,
  }) {
    return ScheduleItem(
      id: id ?? this.id,
      title: title ?? this.title,
      icon: icon ?? this.icon,
      time: time ?? this.time,
      days: days ?? this.days,
      skillIds: skillIds ?? this.skillIds,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ScheduleItem &&
            other.id == id &&
            other.title == title &&
            other.icon == icon &&
            other.time == time &&
            listEquals(other.days, days) &&
            listEquals(other.skillIds, skillIds));
  }

  @override
  int get hashCode => Object.hash(
        id,
        title,
        icon,
        time,
        Object.hashAll(days),
        Object.hashAll(skillIds),
      );
}
