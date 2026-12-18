import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../children/data/child_profile.dart';
import '../../children/state/children_providers.dart';
import '../../parent_pin/state/device_binding_provider.dart';
import '../../schedule/data/schedule_item.dart';
import '../../schedule/state/schedule_providers.dart';
import '../data/notification_service.dart';
import 'notification_providers.dart';

/// SharedPreferences key for the per-device reminders toggle.
const String kReceivesRemindersPrefsKey = 'receives_reminders';

/// Reminder notification body suffix shared by all scheduled reminders.
const String kReminderNotificationBody = 'اضغط للبدء';

/// Builds the calm Arabic notification title for a schedule item.
String buildReminderNotificationTitle(String itemTitle) =>
    'حان وقت ${itemTitle.trim()}!';

/// Builds the calm Arabic notification body including [childName].
String buildReminderNotificationBody(String childName) {
  final trimmed = childName.trim();
  if (trimmed.isEmpty) {
    return kReminderNotificationBody;
  }
  return '$trimmed - $kReminderNotificationBody';
}

/// Strictly parses a 24-hour `"HH:mm"` schedule time string.
///
/// Returns `null` when [raw] is empty or does not strictly match `"HH:mm"`
/// (`00:00`..`23:59`), so invalid schedule items can be skipped safely.
(int hour, int minute)? parseStrictReminderTime(String raw) {
  final trimmed = raw.trim();
  final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(trimmed);
  if (match == null) return null;
  final hour = int.tryParse(match.group(1)!);
  final minute = int.tryParse(match.group(2)!);
  if (hour == null || minute == null) return null;
  if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
  return (hour, minute);
}

/// Computes a deterministic positive 32-bit Android notification ID from
/// [childId], [itemId], and [weekday].
///
/// Formula:
/// 1. Build the canonical key `"$childId:$itemId:$weekday"` where `weekday` is
///    `0` for daily reminders (`days.isEmpty`) and `1..7` (`DateTime.weekday`:
///    1 = Monday .. 7 = Sunday) for weekly reminders.
/// 2. Hash the UTF-8 bytes using 32-bit FNV-1a (offset basis `0x811C9DC5`,
///    prime `0x01000193`), which is deterministic across Dart isolates,
///    app restarts, and platforms.
/// 3. Mask to 31 bits (`hash & 0x7FFFFFFF`) so the value fits Android's signed
///    32-bit notification ID range, mapping `0` to `1` so the result is always
///    strictly positive (`1..2147483647`).
int computeReminderNotificationId(String childId, String itemId, int weekday) {
  const int fnvOffsetBasis = 0x811C9DC5;
  const int fnvPrime = 0x01000193;

  var hash = fnvOffsetBasis;
  final bytes = utf8.encode('$childId:$itemId:$weekday');
  for (final byte in bytes) {
    hash ^= byte;
    hash = (hash * fnvPrime) & 0xFFFFFFFF;
  }

  final positiveId = hash & 0x7FFFFFFF;
  return positiveId == 0 ? 1 : positiveId;
}

/// Per-device preference controlling whether this device schedules local
/// reminders. Defaults to `true` and persists via `shared_preferences`.
class ReceivesRemindersNotifier extends Notifier<bool> {
  late Future<void> _loadFuture;
  bool _hasExplicitWrite = false;

  /// Completes once the initial value has been read from `SharedPreferences`.
  Future<void> get initialized => _loadFuture;

  @override
  bool build() {
    _hasExplicitWrite = false;
    _loadFuture = _load();
    return true;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getBool(kReceivesRemindersPrefsKey);
      if (stored != null && !_hasExplicitWrite && ref.mounted) {
        state = stored;
      }
    } catch (error) {
      debugPrint('Failed to load receivesReminders preference: $error');
    }
  }

  Future<void> setEnabled(bool enabled) async {
    _hasExplicitWrite = true;
    state = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kReceivesRemindersPrefsKey, enabled);
    } catch (error) {
      debugPrint('Failed to save receivesReminders preference: $error');
    }
  }
}

final receivesRemindersProvider =
    NotifierProvider<ReceivesRemindersNotifier, bool>(
  ReceivesRemindersNotifier.new,
);

/// Current state reported by [ReminderSchedulerNotifier].
@immutable
class ReminderSchedulerState {
  const ReminderSchedulerState({
    this.exactAlarmsAllowed = true,
    this.scheduledCount = 0,
    this.isSyncing = false,
  });

  final bool exactAlarmsAllowed;
  final int scheduledCount;
  final bool isSyncing;

  ReminderSchedulerState copyWith({
    bool? exactAlarmsAllowed,
    int? scheduledCount,
    bool? isSyncing,
  }) {
    return ReminderSchedulerState(
      exactAlarmsAllowed: exactAlarmsAllowed ?? this.exactAlarmsAllowed,
      scheduledCount: scheduledCount ?? this.scheduledCount,
      isSyncing: isSyncing ?? this.isSyncing,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReminderSchedulerState &&
        other.exactAlarmsAllowed == exactAlarmsAllowed &&
        other.scheduledCount == scheduledCount &&
        other.isSyncing == isSyncing;
  }

  @override
  int get hashCode => Object.hash(exactAlarmsAllowed, scheduledCount, isSyncing);
}

class _ReminderLifecycleObserver with WidgetsBindingObserver {
  _ReminderLifecycleObserver(this._onResumed);

  final VoidCallback _onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _onResumed();
    }
  }
}

@immutable
class _ChildScheduleBundle {
  const _ChildScheduleBundle({
    required this.child,
    required this.items,
  });

  final ChildProfile child;
  final List<ScheduleItem> items;
}

@immutable
class _AllChildrenSchedulesSnapshot {
  const _AllChildrenSchedulesSnapshot({
    required this.loadedBundles,
    required this.erroredChildIds,
  });

  final List<_ChildScheduleBundle> loadedBundles;
  final List<String> erroredChildIds;

  bool get hasChildErrors => erroredChildIds.isNotEmpty;
}

/// Watches the sorted schedule items for a single [childId] under the signed-in
/// account. Automatically disposes when no longer watched (e.g. child deleted,
/// user logged out, or `receivesReminders` disabled).
final _childScheduleStreamProvider =
    StreamProvider.autoDispose.family<List<ScheduleItem>, String>((ref, childId) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null || childId.isEmpty) {
    return Stream.value(const <ScheduleItem>[]);
  }

  return ref.watch(scheduleRepositoryProvider).watchItems(childId).map((items) {
    final sorted = List<ScheduleItem>.of(items)
      ..sort(ScheduleItem.compareByTime);
    return List<ScheduleItem>.unmodifiable(sorted);
  });
});

/// Aggregates the account's children and every child's schedule stream,
/// independent of which child (if any) is currently selected in the UI.
final _allChildrenSchedulesProvider =
    Provider<AsyncValue<_AllChildrenSchedulesSnapshot>>((ref) {
  final uid = ref.watch(currentUidProvider);
  final receivesReminders = ref.watch(receivesRemindersProvider);
  if (uid == null || !receivesReminders) {
    return const AsyncData(
      _AllChildrenSchedulesSnapshot(
        loadedBundles: <_ChildScheduleBundle>[],
        erroredChildIds: <String>[],
      ),
    );
  }

  final bindingReady = ref.watch(
    deviceBindingProvider.select((s) => s.prefsLoaded || s.startupTimedOut),
  );
  if (!bindingReady) {
    return const AsyncLoading();
  }
  final boundChildId = ref.watch(boundDeviceChildIdProvider);

  final childrenAsync = ref.watch(childrenStreamProvider);
  return childrenAsync.when(
    loading: () => const AsyncLoading(),
    error: AsyncError.new,
    data: (children) {
      final targetChildren = boundChildId != null
          ? children
              .where((child) => child.id == boundChildId)
              .toList(growable: false)
          : children;
      final watched = <({
        ChildProfile child,
        AsyncValue<List<ScheduleItem>> schedule,
      })>[
        for (final child in targetChildren)
          (
            child: child,
            schedule: ref.watch(_childScheduleStreamProvider(child.id)),
          ),
      ];

      for (final entry in watched) {
        if (entry.schedule.isLoading) {
          return const AsyncLoading();
        }
      }

      final loadedBundles = <_ChildScheduleBundle>[];
      final erroredChildIds = <String>[];
      for (final entry in watched) {
        if (entry.schedule.hasError) {
          erroredChildIds.add(entry.child.id);
          if (kDebugMode) {
            debugPrint(
              '[ReminderScheduler] Schedule stream error for child '
              '${entry.child.id}: '
              '${entry.schedule.error}\n${entry.schedule.stackTrace}',
            );
          }
        } else {
          final items = entry.schedule.asData?.value;
          if (items != null) {
            loadedBundles.add(
              _ChildScheduleBundle(child: entry.child, items: items),
            );
          }
        }
      }

      return AsyncData(
        _AllChildrenSchedulesSnapshot(
          loadedBundles: List<_ChildScheduleBundle>.unmodifiable(loadedBundles),
          erroredChildIds: List<String>.unmodifiable(erroredChildIds),
        ),
      );
    },
  );
});

/// Listens to auth state, all account children, each child's schedule items,
/// per-device `receivesReminders`, and app foreground resumes, rebuilding
/// local reminders across every child without depending on the selected child.
class ReminderSchedulerNotifier extends Notifier<ReminderSchedulerState> {
  int _generation = 0;
  Future<void> _syncQueue = Future<void>.value();

  /// Completes when the currently queued sync pass finishes.
  Future<void> get pendingSync => _syncQueue;

  @override
  ReminderSchedulerState build() {
    if (kIsWeb) {
      return const ReminderSchedulerState(
        exactAlarmsAllowed: false,
        scheduledCount: 0,
        isSyncing: false,
      );
    }

    _attachLifecycleObserver();

    ref.listen<bool>(receivesRemindersProvider, (_, _) {
      _enqueueSync();
    });
    ref.listen<String?>(currentUidProvider, (_, _) {
      _enqueueSync();
    });
    ref.listen<AsyncValue<_AllChildrenSchedulesSnapshot>>(
      _allChildrenSchedulesProvider,
      (_, _) {
        _enqueueSync();
      },
      onError: (_, _) {},
    );

    Future<void>.microtask(_enqueueSync);
    return const ReminderSchedulerState();
  }

  void _attachLifecycleObserver() {
    try {
      final binding = WidgetsBinding.instance;
      final observer = _ReminderLifecycleObserver(() {
        if (ref.mounted) {
          resync();
        }
      });
      binding.addObserver(observer);
      ref.onDispose(() {
        binding.removeObserver(observer);
      });
    } catch (_) {
      // WidgetsBinding may not be initialized in pure Dart ProviderContainer tests.
    }
  }

  /// Triggers an immediate cancel-and-reschedule pass (e.g. on foreground resume).
  Future<void> resync() {
    if (kIsWeb || !ref.mounted) {
      return Future<void>.value();
    }
    _enqueueSync();
    return _syncQueue;
  }

  void _enqueueSync() {
    if (kIsWeb || !ref.mounted) return;
    final token = ++_generation;
    _syncQueue = _syncQueue.then((_) => _runSync(token));
  }

  Future<void> _runSync(int token) async {
    if (kIsWeb || !ref.mounted || token != _generation) {
      return;
    }

    try {
      await ref.read(receivesRemindersProvider.notifier).initialized;
      if (!ref.mounted || token != _generation) {
        return;
      }

      final receivesReminders = ref.read(receivesRemindersProvider);
      final uid = ref.read(currentUidProvider);
      final notificationService = ref.read(notificationServiceProvider);

      if (!receivesReminders || uid == null) {
        state = state.copyWith(isSyncing: true);
        // Note: cancelAll() also cancels any one-off reminders created later
        // by the snooze feature.
        await notificationService.cancelAll();

        final exactAllowed = await notificationService.canScheduleExactAlarms();
        if (ref.mounted && token == _generation) {
          state = ReminderSchedulerState(
            exactAlarmsAllowed: exactAllowed,
            scheduledCount: 0,
            isSyncing: false,
          );
        }
        return;
      }

      final schedulesAsync = ref.read(_allChildrenSchedulesProvider);
      if (schedulesAsync.isLoading) {
        return;
      }
      if (schedulesAsync.hasError) {
        if (kDebugMode) {
          debugPrint(
            '[ReminderScheduler] Children stream error: '
            '${schedulesAsync.error}\n${schedulesAsync.stackTrace}',
          );
        }
        return;
      }

      final snapshot = schedulesAsync.asData?.value;
      if (snapshot == null) {
        return;
      }

      if (snapshot.hasChildErrors && snapshot.loadedBundles.isEmpty) {
        return;
      }

      state = state.copyWith(isSyncing: true);
      // Only cancelAll() when every child's schedule loaded cleanly; if a
      // single child's stream errored, keep existing alarms intact and still
      // schedule reminders for the children whose streams succeeded.
      if (!snapshot.hasChildErrors) {
        // Note: cancelAll() also cancels any one-off reminders created later by
        // the snooze feature.
        await notificationService.cancelAll();
        if (!ref.mounted || token != _generation) {
          return;
        }
      }

      var exactAllowed = await notificationService.canScheduleExactAlarms();
      var scheduledCount = 0;

      for (final bundle in snapshot.loadedBundles) {
        final child = bundle.child;
        final body = buildReminderNotificationBody(child.name);

        for (final item in bundle.items) {
          if (!ref.mounted || token != _generation) {
            return;
          }

          final trimmedTitle = item.title.trim();
          final parsedTime = parseStrictReminderTime(item.time);
          if (trimmedTitle.isEmpty || parsedTime == null) {
            continue;
          }

          final (hour, minute) = parsedTime;
          final title = buildReminderNotificationTitle(trimmedTitle);
          final payload = jsonEncode(<String, String>{
            'childId': child.id,
            'itemId': item.id,
          });

          if (item.days.isEmpty) {
            final id = computeReminderNotificationId(child.id, item.id, 0);
            final usedExact = await notificationService.scheduleReminder(
              id: id,
              title: title,
              body: body,
              hour: hour,
              minute: minute,
              weekday: null,
              payload: payload,
            );
            if (kDebugMode) {
              _debugLogScheduledItem(
                id: id,
                childId: child.id,
                title: title,
                body: body,
                hour: hour,
                minute: minute,
                weekday: null,
                usedExact: usedExact,
              );
            }
            if (!usedExact) {
              exactAllowed = false;
            }
            scheduledCount += 1;
          } else {
            final validDays = <int>{
              for (final day in item.days)
                if (day >= DateTime.monday && day <= DateTime.sunday) day,
            };
            for (final weekday in validDays) {
              if (!ref.mounted || token != _generation) {
                return;
              }
              final id = computeReminderNotificationId(
                child.id,
                item.id,
                weekday,
              );
              final usedExact = await notificationService.scheduleReminder(
                id: id,
                title: title,
                body: body,
                hour: hour,
                minute: minute,
                weekday: weekday,
                payload: payload,
              );
              if (kDebugMode) {
                _debugLogScheduledItem(
                  id: id,
                  childId: child.id,
                  title: title,
                  body: body,
                  hour: hour,
                  minute: minute,
                  weekday: weekday,
                  usedExact: usedExact,
                );
              }
              if (!usedExact) {
                exactAllowed = false;
              }
              scheduledCount += 1;
            }
          }
        }
      }

      if (ref.mounted && token == _generation) {
        state = ReminderSchedulerState(
          exactAlarmsAllowed: exactAllowed,
          scheduledCount: scheduledCount,
          isSyncing: false,
        );
      }
    } catch (error, stackTrace) {
      if (kDebugMode) {
        debugPrint('[ReminderScheduler] Sync failed: $error\n$stackTrace');
      }
      if (ref.mounted && token == _generation) {
        state = state.copyWith(isSyncing: false);
      }
    }
  }

  void _debugLogScheduledItem({
    required int id,
    required String childId,
    required String title,
    required String body,
    required int hour,
    required int minute,
    required int? weekday,
    required bool usedExact,
  }) {
    String fireAtText;
    try {
      final fireAt = nextReminderDateTime(
        tz.TZDateTime.now(tz.local),
        hour: hour,
        minute: minute,
        weekday: weekday,
      );
      fireAtText = fireAt.toIso8601String();
    } catch (_) {
      fireAtText = 'tz-uninitialized (${hour.toString().padLeft(2, '0')}:'
          '${minute.toString().padLeft(2, '0')})';
    }
    debugPrint(
      '[ReminderScheduler] scheduled id=$id childId=$childId title="$title" '
      'body="$body" weekday=${weekday ?? 'daily'} fireAt=$fireAtText '
      'mode=${usedExact ? 'exact' : 'inexact'}',
    );
  }
}

final reminderSchedulerProvider =
    NotifierProvider<ReminderSchedulerNotifier, ReminderSchedulerState>(
  ReminderSchedulerNotifier.new,
);

/// Exposes whether exact alarms are currently allowed on this device, so the
/// settings screen can surface a status or prompt later.
final exactAlarmsAllowedProvider = Provider<bool>((ref) {
  return ref.watch(
    reminderSchedulerProvider.select((s) => s.exactAlarmsAllowed),
  );
});
