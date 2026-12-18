import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/core/theme/app_theme.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/reminders/data/notification_service.dart';
import 'package:rafeeq/features/reminders/state/notification_providers.dart';
import 'package:rafeeq/features/reminders/ui/notification_debug_page.dart';
import 'package:rafeeq/features/schedule/data/schedule_item.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/fake_auth_repository.dart';
import '../schedule/fake_schedule_repository.dart';

class _FakeNotificationService implements NotificationService {
  _FakeNotificationService({
    this.permissionResult = const NotificationPermissionResult(
      notificationsGranted: true,
      exactAlarmsGranted: true,
    ),
    this.pending = const <PendingNotificationInfo>[],
  });

  final NotificationPermissionResult permissionResult;
  final List<PendingNotificationInfo> pending;
  final StreamController<String?> _tapController =
      StreamController<String?>.broadcast();

  int requestPermissionsCalls = 0;
  int showNowCalls = 0;
  final List<Duration> scheduledDelays = [];

  void emitTap(String? payload) => _tapController.add(payload);

  @override
  Future<void> init() async {}

  @override
  Future<NotificationPermissionResult> requestPermissions() async {
    requestPermissionsCalls += 1;
    return permissionResult;
  }

  @override
  Future<bool> canScheduleExactAlarms() async =>
      permissionResult.exactAlarmsGranted;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<PendingNotificationInfo>> pendingNotificationRequests() async =>
      pending;

  @override
  Future<bool> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    int? weekday,
    String? payload,
  }) async => permissionResult.exactAlarmsGranted;

  @override
  Future<void> showTestNotification() async {
    showNowCalls += 1;
  }

  @override
  Future<void> scheduleTestIn(Duration delay) async {
    scheduledDelays.add(delay);
  }

  @override
  Stream<String?> get onNotificationTap => _tapController.stream;

  @override
  String? get launchPayload => null;

  @override
  void dispose() {
    _tapController.close();
  }
}

void main() {
  testWidgets('NotificationDebugPage triggers actions and displays tap payload', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final fakeAuth = FakeAuthRepository(
      initialUser: const AuthUser(uid: 'parent_1', email: 'mama@example.com'),
    );
    final fakeSchedule = FakeScheduleRepository(
      initialByChildId: const <String, List<ScheduleItem>>{
        'child_1': <ScheduleItem>[
          ScheduleItem(
            id: 'item_1',
            title: 'الفطور',
            icon: '🍽️',
            time: '08:00',
            days: <int>[],
            skillIds: <String>[],
          ),
        ],
      },
    );
    final fakeService = _FakeNotificationService(
      permissionResult: const NotificationPermissionResult(
        notificationsGranted: true,
        exactAlarmsGranted: false,
      ),
      pending: const <PendingNotificationInfo>[
        PendingNotificationInfo(
          id: 42,
          title: 'حان وقت الفطور!',
          payload: '{"childId":"child_1","itemId":"item_1"}',
        ),
      ],
    );
    addTearDown(() {
      fakeService.dispose();
      fakeAuth.dispose();
      fakeSchedule.dispose();
    });

    late WidgetRef capturedRef;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeAuth),
          scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
          notificationServiceProvider.overrideWithValue(fakeService),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Consumer(
              builder: (context, ref, _) {
                capturedRef = ref;
                return const NotificationDebugPage();
              },
            ),
          ),
        ),
      ),
    );

    capturedRef.read(selectedChildIdProvider.notifier).select('child_1');
    await tester.pumpAndSettle();

    await tester.tap(find.text('اطلب الأذونات'));
    await tester.pumpAndSettle();
    expect(fakeService.requestPermissionsCalls, 1);
    expect(find.text('إذن الإشعارات: مفعل'), findsOneWidget);
    expect(find.text('إذن المنبهات الدقيقة: غير مفعل'), findsOneWidget);

    await tester.tap(find.text('إشعار الآن'));
    await tester.pumpAndSettle();
    expect(fakeService.showNowCalls, 1);

    await tester.tap(find.text('إشعار بعد 30 ثانية'));
    await tester.pumpAndSettle();
    expect(fakeService.scheduledDelays, [const Duration(seconds: 30)]);

    await tester.tap(find.text('عرض المجدول'));
    await tester.pumpAndSettle();
    expect(find.textContaining('الطفل المختار (childId): child_1'), findsOneWidget);
    expect(find.textContaining('receivesReminders: true'), findsOneWidget);
    expect(find.textContaining('id: 42 | title: حان وقت الفطور!'), findsOneWidget);

    fakeService.emitTap('test_scheduled');
    await tester.pumpAndSettle();
    expect(find.text('آخر إشعار تم فتحه: test_scheduled'), findsOneWidget);
  });

  test('NoOpNotificationService safely completes without side effects', () async {
    final service = NoOpNotificationService();
    await service.init();
    final result = await service.requestPermissions();
    expect(result.notificationsGranted, isFalse);
    expect(result.exactAlarmsGranted, isFalse);
    await service.showTestNotification();
    await service.scheduleTestIn(const Duration(seconds: 30));
    expect(service.launchPayload, isNull);
    service.dispose();
  });
}
