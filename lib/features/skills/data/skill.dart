import 'package:flutter/foundation.dart';

/// Supported skill category identifiers from PROJECT.md.
abstract final class SkillCategories {
  static const String independence = 'independence';
  static const String social = 'social';
  static const String vocational = 'vocational';
}

@immutable
class SkillCategoryInfo {
  const SkillCategoryInfo({
    required this.id,
    required this.title,
    required this.emoji,
  });

  final String id;
  final String title;
  final String emoji;
}

/// Ordered category cards displayed in the skills library screen.
const List<SkillCategoryInfo> kSkillCategories = <SkillCategoryInfo>[
  SkillCategoryInfo(
    id: SkillCategories.independence,
    title: 'مهارات الاستقلالية',
    emoji: '🏠',
  ),
  SkillCategoryInfo(
    id: SkillCategories.social,
    title: 'المهارات الاجتماعية',
    emoji: '🤝',
  ),
  SkillCategoryInfo(
    id: SkillCategories.vocational,
    title: 'التأهيل المهني',
    emoji: '🧰',
  ),
];

SkillCategoryInfo skillCategoryInfoFor(String category) {
  for (final info in kSkillCategories) {
    if (info.id == category) {
      return info;
    }
  }
  return const SkillCategoryInfo(
    id: '',
    title: 'مهارات',
    emoji: '📚',
  );
}

String _readString(Object? value) {
  if (value is String) {
    return value.trim();
  }
  return '';
}

bool _readBool(Object? value) {
  if (value is bool) {
    return value;
  }
  return false;
}

@immutable
class SkillStep {
  const SkillStep({
    required this.text,
    required this.videoUrl,
    required this.checkPrompt,
  });

  final String text;
  final String videoUrl;
  final String checkPrompt;

  factory SkillStep.fromMap(Map<String, dynamic>? data) {
    if (data == null) {
      return const SkillStep(text: '', videoUrl: '', checkPrompt: '');
    }
    return SkillStep(
      text: _readString(data['text']),
      videoUrl: _readString(data['videoUrl']),
      checkPrompt: _readString(data['checkPrompt']),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'text': text,
      'videoUrl': videoUrl,
      'checkPrompt': checkPrompt,
    };
  }

  SkillStep copyWith({
    String? text,
    String? videoUrl,
    String? checkPrompt,
  }) {
    return SkillStep(
      text: text ?? this.text,
      videoUrl: videoUrl ?? this.videoUrl,
      checkPrompt: checkPrompt ?? this.checkPrompt,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is SkillStep &&
            other.text == text &&
            other.videoUrl == videoUrl &&
            other.checkPrompt == checkPrompt);
  }

  @override
  int get hashCode => Object.hash(text, videoUrl, checkPrompt);
}

@immutable
class Skill {
  const Skill({
    required this.id,
    required this.category,
    required this.title,
    required this.thumbnail,
    required this.cameraCheck,
    required this.steps,
  });

  final String id;
  final String category;
  final String title;
  final String thumbnail;
  final bool cameraCheck;
  final List<SkillStep> steps;

  factory Skill.fromMap(String id, Map<String, dynamic>? data) {
    if (data == null) {
      return Skill(
        id: id,
        category: '',
        title: '',
        thumbnail: '',
        cameraCheck: false,
        steps: const <SkillStep>[],
      );
    }

    final rawSteps = data['steps'];
    final parsedSteps = <SkillStep>[];
    if (rawSteps is Iterable) {
      for (final entry in rawSteps) {
        if (entry is Map<String, dynamic>) {
          parsedSteps.add(SkillStep.fromMap(entry));
        } else if (entry is Map) {
          final normalized = <String, dynamic>{
            for (final item in entry.entries) item.key.toString(): item.value,
          };
          parsedSteps.add(SkillStep.fromMap(normalized));
        }
      }
    }

    return Skill(
      id: id,
      category: _readString(data['category']),
      title: _readString(data['title']),
      thumbnail: _readString(data['thumbnail']),
      cameraCheck: _readBool(data['cameraCheck']),
      steps: List<SkillStep>.unmodifiable(parsedSteps),
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'category': category,
      'title': title,
      'thumbnail': thumbnail,
      'cameraCheck': cameraCheck,
      'steps': steps.map((step) => step.toMap()).toList(growable: false),
    };
  }

  Skill copyWith({
    String? id,
    String? category,
    String? title,
    String? thumbnail,
    bool? cameraCheck,
    List<SkillStep>? steps,
  }) {
    return Skill(
      id: id ?? this.id,
      category: category ?? this.category,
      title: title ?? this.title,
      thumbnail: thumbnail ?? this.thumbnail,
      cameraCheck: cameraCheck ?? this.cameraCheck,
      steps: steps ?? this.steps,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is Skill &&
            other.id == id &&
            other.category == category &&
            other.title == title &&
            other.thumbnail == thumbnail &&
            other.cameraCheck == cameraCheck &&
            listEquals(other.steps, steps));
  }

  @override
  int get hashCode => Object.hash(
        id,
        category,
        title,
        thumbnail,
        cameraCheck,
        Object.hashAll(steps),
      );
}

String formatArabicStepCount(int count) {
  if (count <= 0) return 'بدون خطوات';
  if (count == 1) return 'خطوة واحدة';
  if (count == 2) return 'خطوتان';
  if (count >= 3 && count <= 10) return '$count خطوات';
  return '$count خطوة';
}
