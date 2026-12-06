import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_provider.dart';
import '../data/skill.dart';
import '../data/skills_repository.dart';

final skillsRepositoryProvider = Provider<SkillsRepository>((ref) {
  return FirestoreSkillsRepository(ref.watch(firestoreProvider));
});

/// Watches all skills from the shared `skills` Firestore collection.
final skillsStreamProvider = StreamProvider<List<Skill>>((ref) {
  return ref.watch(skillsRepositoryProvider).watchSkills();
});

class SelectedSkillCategoryNotifier extends Notifier<String> {
  @override
  String build() => SkillCategories.independence;

  void select(String category) {
    if (state != category) {
      state = category;
    }
  }
}

final selectedSkillCategoryProvider =
    NotifierProvider<SelectedSkillCategoryNotifier, String>(
  SelectedSkillCategoryNotifier.new,
);

/// Filtered view of skills for a specific category, preserving loading/error state.
final skillsByCategoryProvider =
    Provider.family<AsyncValue<List<Skill>>, String>((ref, category) {
  final allSkills = ref.watch(skillsStreamProvider);
  return allSkills.whenData(
    (skills) => skills
        .where((skill) => skill.category == category)
        .toList(growable: false),
  );
});

/// Lookup of a single skill by document ID, preserving loading/error state.
final skillByIdProvider =
    Provider.family<AsyncValue<Skill?>, String>((ref, skillId) {
  final allSkills = ref.watch(skillsStreamProvider);
  return allSkills.whenData((skills) {
    for (final skill in skills) {
      if (skill.id == skillId) {
        return skill;
      }
    }
    return null;
  });
});
