import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/reminders/data/notification_service.dart';
import 'package:rafeeq/features/reminders/state/notification_providers.dart';
import 'package:rafeeq/features/reminders/state/reminder_scheduler.dart';
import 'package:rafeeq/features/schedule/data/schedule_item.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../auth/fake_auth_repository.dart';
import '../children/fake_children_repository.dart';
import '../schedule/fake_schedule_repository.dart';

class _ScheduledCall {
  const _ScheduledCall({
    required this.id,
    required this.title,
    required this.body,
    required this.hour,
    required this.minute,
    required this.weekday,
    required this.payload,
    required this.usedExact,
  });

  final int id;
  final String title;
  final String body;
  final int hour;
  final int minute;
  final int? weekday;
  final String? payload;
  final bool usedExact;
}

class _RecordingNotificationService implements NotificationService {
  _RecordingNotificationService({this.exactAlarmsAllowed = true});

  bool exactAlarmsAllowed;
  int cancelAllCalls = 0;
  final List<_ScheduledCall> activeScheduled = <_ScheduledCall>[];
  final List<String> events = <String>[];

  @override
  Future<void> init() async {}

  @override
  Future<NotificationPermissionResult> requestPermissions() async {
    return NotificationPermissionResult(
      notificationsGranted: true,
      exactAlarmsGranted: exactAlarmsAllowed,
    );
  }

  @override
  Future<bool> canScheduleExactAlarms() async => exactAlarmsAllowed;

  @override
  Future<void> cancelAll() async {
    cancelAllCalls += 1;
    activeScheduled.clear();
    events.add('cancelAll');
  }

  @override
  Future<List<PendingNotificationInfo>> pendingNotificationRequests() async {
    return activeScheduled
        .map(
          (c) => PendingNotificationInfo(
            id: c.id,
            title: c.title,
            payload: c.payload,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<bool> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    int? weekday,
    String? payload,
  }) async {
    final usedExact = exactAlarmsAllowed;
    // Match Android zonedSchedule behavior: scheduling an existing id replaces it.
    activeScheduled.removeWhere((existing) => existing.id == id);
    activeScheduled.add(
      _ScheduledCall(
        id: id,
        title: title,
        body: body,
        hour: hour,
        minute: minute,
        weekday: weekday,
        payload: payload,
        usedExact: usedExact,
      ),
    );
    events.add('schedule:$id:$weekday');
    return usedExact;
  }

  @override
  Future<void> showTestNotification() async {}

  @override
  Future<void> scheduleTestIn(Duration delay) async {}

  @override
  Stream<String?> get onNotificationTap => const Stream<String?>.empty();

  @override
  String? get launchPayload => null;

  @override
  void dispose() {}
}

class _PerChildErrorScheduleRepository extends FakeScheduleRepository {
  _PerChildErrorScheduleRepository({
    super.initialByChildId,
    Set<String>? failingChildIds,
  }) : _failingChildIds = Set<String>.from(failingChildIds ?? const <String>{});

  final Set<String> _failingChildIds;
  final Map<String, List<StreamController<List<ScheduleItem>>>>
      _errorControllers = <String, List<StreamController<List<ScheduleItem>>>>{};

  void emitErrorForChild(String childId, Object error) {
    final controllers = _errorControllers[childId];
    if (controllers == null) return;
    for (final controller in controllers) {
      if (!controller.isClosed) {
        controller.addError(error);
      }
    }
  }

  @override
  Stream<List<ScheduleItem>> watchItems(String childId) {
    if (_failingChildIds.contains(childId)) {
      return Stream<List<ScheduleItem>>.error(
        StateError('Failed to load schedule for $childId'),
      );
    }

    final controller = StreamController<List<ScheduleItem>>.broadcast();
    _errorControllers
        .putIfAbsent(childId, () => <StreamController<List<ScheduleItem>>>[])
        .add(controller);

    final upstream = super.watchItems(childId).listen(
      (items) {
        if (!controller.isClosed) {
          controller.add(items);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!controller.isClosed) {
          controller.addError(error, stackTrace);
        }
      },
    );

    controller.onCancel = () {
      if (!controller.hasListener) {
        upstream.cancel();
      }
    };

    return controller.stream;
  }

  @override
  void dispose() {
    for (final list in _errorControllers.values) {
      for (final controller in list) {
        controller.close();
      }
    }
    super.dispose();
  }
}

Future<void> _flushSync(ProviderContainer container) async {
  // Let stream emissions and microtasks enqueue sync work, then await queue.
  await Future<void>.delayed(Duration.zero);
  await container.read(reminderSchedulerProvider.notifier).pendingSync;
  await Future<void>.delayed(Duration.zero);
  await container.read(reminderSchedulerProvider.notifier).pendingSync;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    tz_data.initializeTimeZones();
  });

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Pure reminder helpers', () {
    test(
      'computeReminderNotificationId is deterministic, positive 32-bit, and unique per child',
      () {
        final ids = <int>{};
        for (final childId in <String>['child_1', 'child_2']) {
          for (final itemId in <String>['item_1', 'item_2', 'abc123XYZ']) {
            for (var weekday = 0; weekday <= 7; weekday++) {
              final id = computeReminderNotificationId(
                childId,
                itemId,
                weekday,
              );
              expect(id, greaterThan(0));
              expect(id, lessThanOrEqualTo(0x7FFFFFFF));
              expect(
                id,
                equals(computeReminderNotificationId(childId, itemId, weekday)),
              );
              ids.add(id);
            }
          }
        }
        expect(ids.length, equals(2 * 3 * 8));
        expect(
          computeReminderNotificationId('child_1', 'shared_item', 0),
          isNot(computeReminderNotificationId('child_2', 'shared_item', 0)),
        );
      },
    );

    test('buildReminderNotificationTitle and Body format Arabic copy', () {
      expect(
        buildReminderNotificationTitle('  تفريش الأسنان  '),
        'حان وقت تفريش الأسنان!',
      );
      expect(
        buildReminderNotificationBody('سارة'),
        'سارة - اضغط للبدء',
      );
      expect(
        buildReminderNotificationBody('  عمر  '),
        'عمر - اضغط للبدء',
      );
      expect(
        buildReminderNotificationBody('   '),
        'اضغط للبدء',
      );
    });

    test('parseStrictReminderTime enforces HH:mm format', () {
      expect(parseStrictReminderTime('00:00'), equals((0, 0)));
      expect(parseStrictReminderTime('08:30'), equals((8, 30)));
      expect(parseStrictReminderTime('23:59'), equals((23, 59)));
      expect(parseStrictReminderTime(''), isNull);
      expect(parseStrictReminderTime('8:30'), isNull);
      expect(parseStrictReminderTime('24:00'), isNull);
      expect(parseStrictReminderTime('12:60'), isNull);
      expect(parseStrictReminderTime('invalid'), isNull);
    });

    test('nextReminderDateTime computes daily and weekly occurrences', () {
      final cairo = tz.getLocation('Africa/Cairo');
      // Wednesday, 2026-12-09 10:00
      final now = tz.TZDateTime(cairo, 2026, 12, 9, 10, 0);
      expect(now.weekday, DateTime.wednesday);

      // Daily: later today -> today
      final dailyFuture = nextReminderDateTime(now, hour: 15, minute: 30);
      expect(dailyFuture, tz.TZDateTime(cairo, 2026, 12, 9, 15, 30));

      // Daily: already passed today -> tomorrow
      final dailyPast = nextReminderDateTime(now, hour: 9, minute: 0);
      expect(dailyPast, tz.TZDateTime(cairo, 2026, 12, 10, 9, 0));

      // Weekly: same weekday later today -> today
      final weeklySameFuture = nextReminderDateTime(
        now,
        hour: 11,
        minute: 15,
        weekday: DateTime.wednesday,
      );
      expect(weeklySameFuture, tz.TZDateTime(cairo, 2026, 12, 9, 11, 15));

      // Weekly: same weekday already passed -> next week (+7 days)
      final weeklySamePast = nextReminderDateTime(
        now,
        hour: 10,
        minute: 0,
        weekday: DateTime.wednesday,
      );
      expect(weeklySamePast, tz.TZDateTime(cairo, 2026, 12, 16, 10, 0));

      // Weekly: upcoming Friday (+2 days)
      final weeklyFriday = nextReminderDateTime(
        now,
        hour: 8,
        minute: 0,
        weekday: DateTime.friday,
      );
      expect(weeklyFriday, tz.TZDateTime(cairo, 2026, 12, 11, 8, 0));

      // Weekly: Monday (+5 days)
      final weeklyMonday = nextReminderDateTime(
        now,
        hour: 7,
        minute: 45,
        weekday: DateTime.monday,
      );
      expect(weeklyMonday, tz.TZDateTime(cairo, 2026, 12, 14, 7, 45));
    });
  });

  group('ReminderSchedulerNotifier', () {
    test(
      'schedules all children on start with empty picker, ignores child selection switches, and rebuilds on schedule/child/auth changes',
      () async {
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'uid-1',
            email: 'mama@example.com',
          ),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: <String, List<ChildProfile>>{
            'uid-1': const <ChildProfile>[
              ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
              ChildProfile(id: 'c2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakeSchedule = FakeScheduleRepository(
          initialByChildId: <String, List<ScheduleItem>>{
            'c1': const <ScheduleItem>[
              ScheduleItem(
                id: 'daily_1',
                title: 'تفريش الأسنان',
                icon: '🛁',
                time: '07:30',
                days: <int>[],
                skillIds: <String>[],
              ),
              ScheduleItem(
                id: 'weekly_1',
                title: 'المدرسة',
                icon: '🎒',
                time: '08:00',
                days: <int>[DateTime.sunday, DateTime.tuesday],
                skillIds: <String>[],
              ),
              ScheduleItem(
                id: 'bad_time',
                title: 'وقت غير صالح',
                icon: '📖',
                time: '8:00',
                days: <int>[],
                skillIds: <String>[],
              ),
              ScheduleItem(
                id: 'missing_time',
                title: 'بدون وقت',
                icon: '📖',
                time: '',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
            'c2': const <ScheduleItem>[
              ScheduleItem(
                id: 'daily_1',
                title: 'وقت النوم',
                icon: '🛏️',
                time: '20:30',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
        );
        final notifications = _RecordingNotificationService();

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            notificationServiceProvider.overrideWithValue(notifications),
          ],
        );
        addTearDown(() {
          container.dispose();
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakeSchedule.dispose();
        });

        // Start scheduler with NO child selected (empty child picker).
        // Must schedule reminders for BOTH children (3 for c1 + 1 for c2).
        expect(container.read(selectedChildIdProvider), isNull);
        final sub = container.listen(reminderSchedulerProvider, (_, _) {});
        addTearDown(sub.close);
        await _flushSync(container);

        expect(notifications.activeScheduled.length, 4);
        expect(container.read(reminderSchedulerProvider).scheduledCount, 4);
        expect(container.read(exactAlarmsAllowedProvider), isTrue);

        final child1Daily = notifications.activeScheduled.firstWhere(
          (c) => c.id == computeReminderNotificationId('c1', 'daily_1', 0),
        );
        expect(child1Daily.title, 'حان وقت تفريش الأسنان!');
        expect(child1Daily.body, 'سارة - اضغط للبدء');
        expect(child1Daily.hour, 7);
        expect(child1Daily.minute, 30);
        expect(child1Daily.weekday, isNull);
        expect(
          jsonDecode(child1Daily.payload!),
          <String, String>{'childId': 'c1', 'itemId': 'daily_1'},
        );

        final child1WeeklyDays = notifications.activeScheduled
            .where((c) => c.weekday != null)
            .map((c) => c.weekday)
            .toSet();
        expect(child1WeeklyDays, <int>{DateTime.sunday, DateTime.tuesday});

        final child2Daily = notifications.activeScheduled.firstWhere(
          (c) => c.id == computeReminderNotificationId('c2', 'daily_1', 0),
        );
        expect(child2Daily.title, 'حان وقت وقت النوم!');
        expect(child2Daily.body, 'عمر - اضغط للبدء');
        expect(
          jsonDecode(child2Daily.payload!),
          <String, String>{'childId': 'c2', 'itemId': 'daily_1'},
        );

        // Selecting a child, switching children, or clearing back to empty picker
        // must NOT cancel anything or trigger a rebuild.
        final cancelsBeforeSelection = notifications.cancelAllCalls;
        container.read(selectedChildIdProvider.notifier).select('c1');
        await _flushSync(container);
        container.read(selectedChildIdProvider.notifier).select('c2');
        await _flushSync(container);
        container.read(selectedChildIdProvider.notifier).clear();
        await _flushSync(container);
        expect(notifications.cancelAllCalls, equals(cancelsBeforeSelection));
        expect(notifications.activeScheduled.length, 4);

        // Edit schedule for an unselected child -> rebuilds all children (5 total).
        container.read(selectedChildIdProvider.notifier).select('c2');
        await _flushSync(container);
        final cancelsBeforeScheduleEdit = notifications.cancelAllCalls;
        await fakeSchedule.addItem(
          'c1',
          title: 'وقت اللعب',
          icon: '⚽',
          time: '16:00',
          days: const <int>[],
          skillIds: const <String>[],
        );
        await _flushSync(container);
        expect(
          notifications.cancelAllCalls,
          greaterThan(cancelsBeforeScheduleEdit),
        );
        expect(notifications.activeScheduled.length, 5);

        // Rename c2 -> rebuilds and updates c2's notification body.
        final cancelsBeforeRename = notifications.cancelAllCalls;
        await fakeChildren.updateChild(
          'uid-1',
          const ChildProfile(id: 'c2', name: 'عمر علي', age: 5, avatar: '👦'),
        );
        await _flushSync(container);
        expect(notifications.cancelAllCalls, greaterThan(cancelsBeforeRename));
        final renamedChild2Daily = notifications.activeScheduled.firstWhere(
          (c) => c.id == computeReminderNotificationId('c2', 'daily_1', 0),
        );
        expect(renamedChild2Daily.body, 'عمر علي - اضغط للبدء');

        // Add a new child and add a schedule item for them -> included in rebuild.
        final addedChild = await fakeChildren.addChild(
          'uid-1',
          name: 'نور',
          age: 6,
          avatar: '🦋',
        );
        await fakeSchedule.addItem(
          addedChild.id,
          title: 'الرسم',
          icon: '🎨',
          time: '14:00',
          days: const <int>[],
          skillIds: const <String>[],
        );
        await _flushSync(container);
        expect(notifications.activeScheduled.length, 6);
        expect(
          notifications.activeScheduled.any(
            (c) => c.title == 'حان وقت الرسم!' && c.body == 'نور - اضغط للبدء',
          ),
          isTrue,
        );

        // Delete c2 -> rebuilds without c2's reminders.
        await fakeChildren.deleteChild('uid-1', 'c2');
        await _flushSync(container);
        expect(notifications.activeScheduled.length, 5);
        expect(
          notifications.activeScheduled.any(
            (c) => (jsonDecode(c.payload!) as Map)['childId'] == 'c2',
          ),
          isFalse,
        );

        // Sign out -> cancels everything and schedules nothing.
        final cancelsBeforeLogout = notifications.cancelAllCalls;
        await fakeAuth.signOut();
        await _flushSync(container);
        expect(notifications.cancelAllCalls, greaterThan(cancelsBeforeLogout));
        expect(notifications.activeScheduled, isEmpty);
        expect(container.read(reminderSchedulerProvider).scheduledCount, 0);

        // Log back in -> rebuilds all remaining children even with empty picker.
        expect(container.read(selectedChildIdProvider), isNull);
        await fakeAuth.signInWithEmailAndPassword(
          email: 'mama@example.com',
          password: 'password123',
        );
        await _flushSync(container);
        expect(notifications.activeScheduled.length, 5);
        expect(container.read(reminderSchedulerProvider).scheduledCount, 5);
      },
    );

    test(
      'schedules healthy children and does not cancel when a single child schedule stream errors',
      () async {
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'parent_1',
            email: 'mama@example.com',
          ),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: <String, List<ChildProfile>>{
            'parent_1': const <ChildProfile>[
              ChildProfile(id: 'child_1', name: 'سارة', age: 7, avatar: '👧'),
              ChildProfile(id: 'child_2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakeSchedule = _PerChildErrorScheduleRepository(
          initialByChildId: <String, List<ScheduleItem>>{
            'child_1': const <ScheduleItem>[
              ScheduleItem(
                id: 'item_1',
                title: 'الفطور',
                icon: '🍽️',
                time: '07:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
          failingChildIds: <String>{'child_2'},
        );
        final notifications = _RecordingNotificationService();

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            notificationServiceProvider.overrideWithValue(notifications),
          ],
        );
        addTearDown(() {
          container.dispose();
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakeSchedule.dispose();
        });

        final sub = container.listen(reminderSchedulerProvider, (_, _) {});
        addTearDown(sub.close);
        await _flushSync(container);

        // child_2 errored -> must NOT cancelAll, and MUST still schedule child_1.
        expect(notifications.cancelAllCalls, 0);
        expect(notifications.activeScheduled.length, 1);
        expect(notifications.activeScheduled.single.title, 'حان وقت الفطور!');
        expect(notifications.activeScheduled.single.body, 'سارة - اضغط للبدء');
      },
    );

    test(
      'preserves existing reminders when one child errors later while still scheduling updates for healthy children',
      () async {
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'parent_1',
            email: 'mama@example.com',
          ),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: <String, List<ChildProfile>>{
            'parent_1': const <ChildProfile>[
              ChildProfile(id: 'child_1', name: 'سارة', age: 7, avatar: '👧'),
              ChildProfile(id: 'child_2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakeSchedule = _PerChildErrorScheduleRepository(
          initialByChildId: <String, List<ScheduleItem>>{
            'child_1': const <ScheduleItem>[
              ScheduleItem(
                id: 's1',
                title: 'الفطور',
                icon: '🍽️',
                time: '07:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
            'child_2': const <ScheduleItem>[
              ScheduleItem(
                id: 's2',
                title: 'وقت النوم',
                icon: '🛏️',
                time: '20:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
        );
        final notifications = _RecordingNotificationService();

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            notificationServiceProvider.overrideWithValue(notifications),
          ],
        );
        addTearDown(() {
          container.dispose();
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakeSchedule.dispose();
        });

        final sub = container.listen(reminderSchedulerProvider, (_, _) {});
        addTearDown(sub.close);
        await _flushSync(container);

        expect(notifications.activeScheduled.length, 2);
        final cancelsAfterInitialSync = notifications.cancelAllCalls;

        // Now child_2's stream errors and child_1 gets a new item.
        fakeSchedule.emitErrorForChild('child_2', StateError('transient error'));
        await _flushSync(container);
        await fakeSchedule.addItem(
          'child_1',
          title: 'وقت اللعب',
          icon: '⚽',
          time: '16:00',
          days: const <int>[],
          skillIds: const <String>[],
        );
        await _flushSync(container);

        // Must NOT cancelAll; child_2's existing reminder stays and child_1's new item is scheduled.
        expect(notifications.cancelAllCalls, equals(cancelsAfterInitialSync));
        expect(notifications.activeScheduled.length, 3);
        expect(
          notifications.activeScheduled.any(
            (c) => c.title == 'حان وقت وقت النوم!' && c.body == 'عمر - اضغط للبدء',
          ),
          isTrue,
        );
        expect(
          notifications.activeScheduled.any(
            (c) => c.title == 'حان وقت وقت اللعب!' && c.body == 'سارة - اضغط للبدء',
          ),
          isTrue,
        );
      },
    );

    test('does not cancelAll while schedule streams are still loading', () async {
      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'parent_1', email: 'mama@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: <String, List<ChildProfile>>{
          'parent_1': const <ChildProfile>[
            ChildProfile(id: 'child_1', name: 'سارة', age: 7, avatar: '👧'),
          ],
        },
      );
      final fakeSchedule = FakeScheduleRepository(stayLoading: true);
      final notifications = _RecordingNotificationService();

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          notificationServiceProvider.overrideWithValue(notifications),
        ],
      );
      addTearDown(() {
        container.dispose();
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakeSchedule.dispose();
      });

      final sub = container.listen(reminderSchedulerProvider, (_, _) {});
      addTearDown(sub.close);
      await _flushSync(container);

      expect(notifications.cancelAllCalls, 0);
      expect(notifications.activeScheduled, isEmpty);
    });

    test('respects receivesReminders per-device setting', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        kReceivesRemindersPrefsKey: false,
      });

      final fakeAuth = FakeAuthRepository(
        initialUser: const AuthUser(uid: 'parent_1', email: 'mama@example.com'),
      );
      final fakeChildren = FakeChildrenRepository(
        initialByUid: <String, List<ChildProfile>>{
          'parent_1': const <ChildProfile>[
            ChildProfile(id: 'child_1', name: 'سارة', age: 7, avatar: '👧'),
          ],
        },
      );
      final fakeSchedule = FakeScheduleRepository(
        initialByChildId: <String, List<ScheduleItem>>{
          'child_1': const <ScheduleItem>[
            ScheduleItem(
              id: 'daily_1',
              title: 'الفطور',
              icon: '🍽️',
              time: '07:00',
              days: <int>[],
              skillIds: <String>[],
            ),
          ],
        },
      );
      final notifications = _RecordingNotificationService();

      final container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          childrenRepositoryProvider.overrideWithValue(fakeChildren),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          notificationServiceProvider.overrideWithValue(notifications),
        ],
      );
      addTearDown(() {
        container.dispose();
        fakeAuth.dispose();
        fakeChildren.dispose();
        fakeSchedule.dispose();
      });

      final sub = container.listen(reminderSchedulerProvider, (_, _) {});
      addTearDown(sub.close);
      await _flushSync(container);

      // Persisted false -> cancels all and schedules nothing.
      expect(container.read(receivesRemindersProvider), isFalse);
      expect(notifications.cancelAllCalls, greaterThanOrEqualTo(1));
      expect(notifications.activeScheduled, isEmpty);

      // Enable -> schedules immediately even with empty picker and persists true.
      await container.read(receivesRemindersProvider.notifier).setEnabled(true);
      await _flushSync(container);
      expect(notifications.activeScheduled.length, 1);
      expect(notifications.activeScheduled.single.body, 'سارة - اضغط للبدء');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kReceivesRemindersPrefsKey), isTrue);

      // Disable again -> cancels all.
      final cancelsBeforeDisable = notifications.cancelAllCalls;
      await container
          .read(receivesRemindersProvider.notifier)
          .setEnabled(false);
      await _flushSync(container);
      expect(notifications.cancelAllCalls, greaterThan(cancelsBeforeDisable));
      expect(notifications.activeScheduled, isEmpty);
      expect(prefs.getBool(kReceivesRemindersPrefsKey), isFalse);
    });

    test(
      'falls back to inexact alarms and rebuilds on app foreground resume',
      () async {
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'parent_1',
            email: 'mama@example.com',
          ),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: <String, List<ChildProfile>>{
            'parent_1': const <ChildProfile>[
              ChildProfile(id: 'child_1', name: 'سارة', age: 7, avatar: '👧'),
            ],
          },
        );
        final fakeSchedule = FakeScheduleRepository(
          initialByChildId: <String, List<ScheduleItem>>{
            'child_1': const <ScheduleItem>[
              ScheduleItem(
                id: 'daily_1',
                title: 'قراءة قصة',
                icon: '📖',
                time: '19:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
        );
        final notifications = _RecordingNotificationService(
          exactAlarmsAllowed: false,
        );

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            notificationServiceProvider.overrideWithValue(notifications),
          ],
        );
        addTearDown(() {
          container.dispose();
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakeSchedule.dispose();
        });

        final sub = container.listen(reminderSchedulerProvider, (_, _) {});
        addTearDown(sub.close);
        await _flushSync(container);

        expect(notifications.activeScheduled.length, 1);
        expect(notifications.activeScheduled.single.usedExact, isFalse);
        expect(container.read(exactAlarmsAllowedProvider), isFalse);

        // Simulate user granting exact alarms in OS settings and returning to app.
        notifications.exactAlarmsAllowed = true;
        final cancelsBeforeResume = notifications.cancelAllCalls;
        TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await _flushSync(container);

        expect(notifications.cancelAllCalls, greaterThan(cancelsBeforeResume));
        expect(notifications.activeScheduled.length, 1);
        expect(notifications.activeScheduled.single.usedExact, isTrue);
        expect(container.read(exactAlarmsAllowedProvider), isTrue);
      },
    );

    test(
      'schedules only the bound child when locked in child mode, and all children when unbound',
      () async {
        final fakeAuth = FakeAuthRepository(
          initialUser: const AuthUser(
            uid: 'uid-1',
            email: 'mama@example.com',
          ),
        );
        final fakeChildren = FakeChildrenRepository(
          initialByUid: <String, List<ChildProfile>>{
            'uid-1': const <ChildProfile>[
              ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
              ChildProfile(id: 'c2', name: 'عمر', age: 5, avatar: '👦'),
            ],
          },
        );
        final fakeSchedule = FakeScheduleRepository(
          initialByChildId: <String, List<ScheduleItem>>{
            'c1': const <ScheduleItem>[
              ScheduleItem(
                id: 's1',
                title: 'الفطور',
                icon: '🍽️',
                time: '07:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
            'c2': const <ScheduleItem>[
              ScheduleItem(
                id: 's2',
                title: 'وقت النوم',
                icon: '🛏️',
                time: '20:00',
                days: <int>[],
                skillIds: <String>[],
              ),
            ],
          },
        );
        final notifications = _RecordingNotificationService();

        final container = ProviderContainer(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeAuth),
            childrenRepositoryProvider.overrideWithValue(fakeChildren),
            scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
            notificationServiceProvider.overrideWithValue(notifications),
          ],
        );
        addTearDown(() {
          container.dispose();
          fakeAuth.dispose();
          fakeChildren.dispose();
          fakeSchedule.dispose();
        });

        final sub = container.listen(reminderSchedulerProvider, (_, _) {});
        addTearDown(sub.close);
        await _flushSync(container);

        // Unbound -> schedules both children.
        expect(notifications.activeScheduled.length, 2);

        // Bind device to c1 via child mode -> schedules ONLY c1.
        container.read(selectedChildIdProvider.notifier).select('c1');
        final entered =
            await container.read(childModeProvider.notifier).enterChildMode();
        expect(entered, isTrue);
        await _flushSync(container);

        expect(notifications.activeScheduled.length, 1);
        expect(notifications.activeScheduled.single.body, 'سارة - اضغط للبدء');

        // Unbind device -> resumes scheduling ALL children.
        await container.read(childModeProvider.notifier).exitChildMode();
        await _flushSync(container);

        expect(notifications.activeScheduled.length, 2);
      },
    );
  });
}
