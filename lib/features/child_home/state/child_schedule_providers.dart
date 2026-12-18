import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_provider.dart';
import '../../children/state/children_providers.dart';
import '../../schedule/data/schedule_item.dart';
import '../../schedule/state/schedule_providers.dart';
import '../data/completion.dart';
import '../data/completions_repository.dart';

/// Injectable local clock so tests can control the current date/time cleanly.
final clockNowProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Emits the current local [DateTime], automatically updating at every minute
/// boundary (including midnight) via a [Timer] that is cancelled on dispose.
class TodayTimeNotifier extends Notifier<DateTime> {
  Timer? _timer;

  @override
  DateTime build() {
    final clock = ref.watch(clockNowProvider);
    final initial = clock();
    _scheduleNextTick(clock, initial);
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    return initial;
  }

  void _scheduleNextTick(DateTime Function() clock, DateTime reference) {
    final nextMinute = DateTime(
      reference.year,
      reference.month,
      reference.day,
      reference.hour,
      reference.minute + 1,
    );
    var delay = nextMinute.difference(reference);
    if (delay <= Duration.zero) {
      delay = const Duration(minutes: 1);
    }
    // Small cushion ensures the clock has crossed the minute/midnight boundary.
    delay += const Duration(milliseconds: 50);

    _timer?.cancel();
    _timer = Timer(delay, () {
      if (!ref.mounted) return;
      final current = clock();
      state = current;
      _scheduleNextTick(clock, current);
    });
  }

  /// Forces an immediate clock read (e.g., on app resume or in tests).
  void refresh() {
    final clock = ref.read(clockNowProvider);
    final current = clock();
    state = current;
    _scheduleNextTick(clock, current);
  }
}

final todayTimeProvider = NotifierProvider<TodayTimeNotifier, DateTime>(
  TodayTimeNotifier.new,
);

/// Today's local date key (`"yyyy-MM-dd"`). Changes only at midnight.
final todayDateKeyProvider = Provider<String>((ref) {
  return formatDateKey(ref.watch(todayTimeProvider));
});

/// Today's `DateTime.weekday` (`1=Mon..7=Sun`). Changes only at midnight.
final todayWeekdayProvider = Provider<int>((ref) {
  return ref.watch(todayTimeProvider).weekday;
});

final completionsRepositoryProvider = Provider<CompletionsRepository>((ref) {
  return FirestoreCompletionsRepository(
    ref.watch(firestoreProvider),
    uid: ref.watch(currentUidProvider),
    clock: ref.watch(clockNowProvider),
  );
});

/// Watches today's completion records for the selected child.
/// Automatically re-subscribes at midnight or when the selected child changes.
final todayCompletionsStreamProvider =
    StreamProvider<List<Completion>>((ref) {
  final uid = ref.watch(currentUidProvider);
  final childId = ref.watch(selectedChildIdProvider);
  // Watching the date key triggers a fresh stream right after midnight.
  ref.watch(todayDateKeyProvider);

  if (uid == null || childId == null) {
    return Stream.value(const <Completion>[]);
  }
  return ref.watch(completionsRepositoryProvider).watchToday(childId);
});

/// Combined child-facing view of today's schedule following PROJECT.md rules:
/// - "Now" = latest undone item whose time has passed today (`time <= now`).
/// - "Next" = first undone item after the current time (`time > now`).
@immutable
class ChildScheduleView {
  const ChildScheduleView({
    required this.allTodayItems,
    required this.doneItemIds,
    required this.doneItems,
    required this.nowItem,
    required this.nextItem,
    required this.upcomingItems,
  });

  final List<ScheduleItem> allTodayItems;
  final Set<String> doneItemIds;
  final List<ScheduleItem> doneItems;
  final ScheduleItem? nowItem;
  final ScheduleItem? nextItem;
  final List<ScheduleItem> upcomingItems;

  bool get isEmpty => allTodayItems.isEmpty;

  bool get allDone =>
      allTodayItems.isNotEmpty && doneItems.length == allTodayItems.length;

  bool isDone(String itemId) => doneItemIds.contains(itemId);

  factory ChildScheduleView.compute({
    required List<ScheduleItem> todayItems,
    required Set<String> doneItemIds,
    required DateTime now,
  }) {
    final sorted = List<ScheduleItem>.of(todayItems)
      ..sort(ScheduleItem.compareByTime);
    final nowMinutes = now.hour * 60 + now.minute;

    final done = <ScheduleItem>[];
    ScheduleItem? latestPastUndone;
    final upcoming = <ScheduleItem>[];

    for (final item in sorted) {
      if (doneItemIds.contains(item.id)) {
        done.add(item);
        continue;
      }

      if (item.timeInMinutes <= nowMinutes) {
        latestPastUndone = item;
      } else {
        upcoming.add(item);
      }
    }

    return ChildScheduleView(
      allTodayItems: List<ScheduleItem>.unmodifiable(sorted),
      doneItemIds: Set<String>.unmodifiable(doneItemIds),
      doneItems: List<ScheduleItem>.unmodifiable(done),
      nowItem: latestPastUndone,
      nextItem: upcoming.isNotEmpty ? upcoming.first : null,
      upcomingItems: List<ScheduleItem>.unmodifiable(upcoming),
    );
  }
}

/// Combines today's items (reusing `scheduleItemsForWeekdayProvider`), today's
/// completions, and the current local time into a [ChildScheduleView].
final childScheduleViewProvider = Provider<AsyncValue<ChildScheduleView>>((ref) {
  final now = ref.watch(todayTimeProvider);
  final weekday = ref.watch(todayWeekdayProvider);
  final itemsAsync = ref.watch(scheduleItemsForWeekdayProvider(weekday));
  final completionsAsync = ref.watch(todayCompletionsStreamProvider);

  if (itemsAsync.hasError) {
    return AsyncError<ChildScheduleView>(
      itemsAsync.error!,
      itemsAsync.stackTrace ?? StackTrace.current,
    );
  }
  if (completionsAsync.hasError) {
    return AsyncError<ChildScheduleView>(
      completionsAsync.error!,
      completionsAsync.stackTrace ?? StackTrace.current,
    );
  }

  final items = itemsAsync.asData?.value;
  final completions = completionsAsync.asData?.value;
  if (items == null || completions == null) {
    return const AsyncLoading<ChildScheduleView>();
  }

  final doneIds = <String>{
    for (final completion in completions)
      if (completion.itemId.isNotEmpty) completion.itemId,
  };

  return AsyncData<ChildScheduleView>(
    ChildScheduleView.compute(
      todayItems: items,
      doneItemIds: doneIds,
      now: now,
    ),
  );
});

class CompletionsController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<bool> markDone(String itemId) async {
    final uid = ref.read(currentUidProvider);
    final childId = ref.read(selectedChildIdProvider);
    if (uid == null || childId == null) return false;

    state = const AsyncLoading();
    try {
      await ref.read(completionsRepositoryProvider).markDone(childId, itemId);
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

final completionsControllerProvider =
    NotifierProvider<CompletionsController, AsyncValue<void>>(
  CompletionsController.new,
);
