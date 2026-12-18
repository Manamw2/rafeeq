import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_provider.dart';
import '../../children/state/children_providers.dart';
import '../data/schedule_item.dart';
import '../data/schedule_repository.dart';

final scheduleRepositoryProvider = Provider<ScheduleRepository>((ref) {
  final firestore = ref.watch(firestoreProvider);
  final uid = ref.watch(currentUidProvider);
  return FirestoreScheduleRepository(firestore, uid: uid);
});

class SelectedScheduleWeekdayNotifier extends Notifier<int> {
  @override
  int build() => DateTime.now().weekday;

  void select(int weekday) {
    if (weekday >= DateTime.monday &&
        weekday <= DateTime.sunday &&
        state != weekday) {
      state = weekday;
    }
  }
}

final selectedScheduleWeekdayProvider =
    NotifierProvider<SelectedScheduleWeekdayNotifier, int>(
  SelectedScheduleWeekdayNotifier.new,
);

/// Watches all schedule items for the currently selected child, sorted by time.
/// Automatically switches streams whenever the selected child or user changes.
final selectedChildScheduleStreamProvider =
    StreamProvider<List<ScheduleItem>>((ref) {
  final uid = ref.watch(currentUidProvider);
  final childId = ref.watch(selectedChildIdProvider);
  if (uid == null || childId == null) {
    return Stream.value(const <ScheduleItem>[]);
  }

  return ref.watch(scheduleRepositoryProvider).watchItems(childId).map((items) {
    final sorted = List<ScheduleItem>.of(items)
      ..sort(ScheduleItem.compareByTime);
    return List<ScheduleItem>.unmodifiable(sorted);
  });
});

/// Filtered view of the selected child's schedule items for a given weekday
/// (`DateTime.weekday`: 1=Mon .. 7=Sun), sorted by time and preserving
/// loading/error states.
final scheduleItemsForWeekdayProvider =
    Provider.family<AsyncValue<List<ScheduleItem>>, int>((ref, weekday) {
  final allItems = ref.watch(selectedChildScheduleStreamProvider);
  return allItems.whenData(
    (items) => items
        .where((item) => item.appliesToWeekday(weekday))
        .toList(growable: false),
  );
});

/// Lookup of a single schedule item for the selected child by document ID.
final scheduleItemByIdProvider =
    Provider.family<AsyncValue<ScheduleItem?>, String>((ref, itemId) {
  final allItems = ref.watch(selectedChildScheduleStreamProvider);
  return allItems.whenData((items) {
    for (final item in items) {
      if (item.id == itemId) {
        return item;
      }
    }
    return null;
  });
});

class ScheduleController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  String? _requireChildId() {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return null;
    return ref.read(selectedChildIdProvider);
  }

  Future<ScheduleItem?> addItem({
    required String title,
    required String icon,
    required String time,
    required List<int> days,
    required List<String> skillIds,
  }) async {
    final childId = _requireChildId();
    if (childId == null) return null;

    state = const AsyncLoading();
    try {
      final created = await ref.read(scheduleRepositoryProvider).addItem(
            childId,
            title: title.trim(),
            icon: icon,
            time: time,
            days: days,
            skillIds: skillIds,
          );
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return created;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return null;
    }
  }

  Future<bool> updateItem(ScheduleItem item) async {
    final childId = _requireChildId();
    if (childId == null) return false;

    state = const AsyncLoading();
    try {
      await ref.read(scheduleRepositoryProvider).updateItem(childId, item);
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return true;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return false;
    }
  }

  Future<bool> deleteItem(String itemId) async {
    final childId = _requireChildId();
    if (childId == null) return false;

    state = const AsyncLoading();
    try {
      await ref.read(scheduleRepositoryProvider).deleteItem(childId, itemId);
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return true;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return false;
    }
  }
}

final scheduleControllerProvider =
    NotifierProvider<ScheduleController, AsyncValue<void>>(
  ScheduleController.new,
);
