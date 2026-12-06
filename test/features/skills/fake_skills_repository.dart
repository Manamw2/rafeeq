import 'dart:async';

import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/data/skills_repository.dart';

class FakeSkillsRepository implements SkillsRepository {
  FakeSkillsRepository({
    List<Skill>? initialSkills,
    this.errorOnWatch,
    this.stayLoading = false,
  }) : _skills = List<Skill>.from(initialSkills ?? const <Skill>[]);

  List<Skill> _skills;
  Object? errorOnWatch;
  bool stayLoading;
  int watchCalls = 0;

  final List<StreamController<List<Skill>>> _controllers =
      <StreamController<List<Skill>>>[];

  void emitSkills(List<Skill> skills) {
    _skills = List<Skill>.from(skills);
    for (final controller in _controllers) {
      if (!controller.isClosed) {
        controller.add(List<Skill>.unmodifiable(_skills));
      }
    }
  }

  @override
  Stream<List<Skill>> watchSkills() async* {
    watchCalls++;
    if (errorOnWatch != null) {
      yield* Stream<List<Skill>>.error(errorOnWatch!);
      return;
    }
    if (!stayLoading) {
      yield List<Skill>.unmodifiable(_skills);
    }
    final controller = StreamController<List<Skill>>.broadcast();
    _controllers.add(controller);
    yield* controller.stream;
  }

  void dispose() {
    for (final controller in _controllers) {
      controller.close();
    }
  }
}
