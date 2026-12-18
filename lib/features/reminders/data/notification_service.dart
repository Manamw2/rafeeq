import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// Result of requesting local notification permissions on Android.
@immutable
class NotificationPermissionResult {
  const NotificationPermissionResult({
    required this.notificationsGranted,
    required this.exactAlarmsGranted,
  });

  final bool notificationsGranted;
  final bool exactAlarmsGranted;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NotificationPermissionResult &&
        other.notificationsGranted == notificationsGranted &&
        other.exactAlarmsGranted == exactAlarmsGranted;
  }

  @override
  int get hashCode => Object.hash(notificationsGranted, exactAlarmsGranted);

  @override
  String toString() =>
      'NotificationPermissionResult('
      'notificationsGranted: $notificationsGranted, '
      'exactAlarmsGranted: $exactAlarmsGranted)';
}

/// Summary of a pending scheduled notification returned by the plugin.
@immutable
class PendingNotificationInfo {
  const PendingNotificationInfo({
    required this.id,
    this.title,
    this.payload,
  });

  final int id;
  final String? title;
  final String? payload;
}

/// Computes the next future wall-clock occurrence for a daily (`weekday == null`)
/// or weekly (`weekday` in `1..7`, matching `DateTime.weekday`) reminder in
/// [now]'s timezone location.
tz.TZDateTime nextReminderDateTime(
  tz.TZDateTime now, {
  required int hour,
  required int minute,
  int? weekday,
}) {
  if (weekday == null) {
    final today = tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );
    if (today.isAfter(now)) {
      return today;
    }
    return tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day + 1,
      hour,
      minute,
    );
  }

  final daysUntil = (weekday - now.weekday) % 7;
  final candidate = tz.TZDateTime(
    now.location,
    now.year,
    now.month,
    now.day + daysUntil,
    hour,
    minute,
  );
  if (candidate.isAfter(now)) {
    return candidate;
  }
  return tz.TZDateTime(
    now.location,
    now.year,
    now.month,
    now.day + daysUntil + 7,
    hour,
    minute,
  );
}

/// Platform-agnostic interface for local reminder notifications.
abstract class NotificationService {
  /// Initializes timezone data, local timezone location, plugin settings,
  /// and the Android notification channel.
  Future<void> init();

  /// Requests notification permission (Android 13+) and exact alarms
  /// permission, returning which permissions are granted.
  Future<NotificationPermissionResult> requestPermissions();

  /// Returns whether the platform currently allows exact alarm scheduling.
  Future<bool> canScheduleExactAlarms();

  /// Cancels all scheduled and active local notifications for this app.
  Future<void> cancelAll();

  /// Returns all currently pending scheduled notification requests.
  Future<List<PendingNotificationInfo>> pendingNotificationRequests();

  /// Schedules a repeating reminder at [hour]:[minute] in the device's local
  /// timezone. When [weekday] is `null`, repeats daily; otherwise repeats
  /// weekly on [weekday] (`DateTime.weekday`: 1 = Mon .. 7 = Sun).
  ///
  /// Returns `true` if scheduled with exact alarms, or `false` if it fell back
  /// to inexact scheduling.
  Future<bool> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    int? weekday,
    String? payload,
  });

  /// Immediately displays a test notification.
  Future<void> showTestNotification();

  /// Schedules a test notification after [delay].
  Future<void> scheduleTestIn(Duration delay);

  /// Emits notification payloads when a notification is tapped while the app
  /// is running.
  Stream<String?> get onNotificationTap;

  /// Payload captured if the app was cold-launched by tapping a notification.
  String? get launchPayload;

  /// Releases stream resources.
  void dispose();
}

/// Returns the Android implementation on Android devices, and a safe no-op
/// implementation on web and non-Android platforms.
NotificationService createPlatformNotificationService() {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return AndroidNotificationService();
  }
  return NoOpNotificationService();
}

/// Android implementation backed by `flutter_local_notifications`.
class AndroidNotificationService implements NotificationService {
  AndroidNotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  static const String remindersChannelId = 'reminders';
  static const String remindersChannelName = 'التذكيرات';
  static const String remindersChannelDescription = 'تذكيرات جدول رفيق اليومي';

  static const int _testNowNotificationId = 900001;
  static const int _testScheduledNotificationId = 900002;

  static const NotificationDetails _reminderNotificationDetails =
      NotificationDetails(
        android: AndroidNotificationDetails(
          remindersChannelId,
          remindersChannelName,
          channelDescription: remindersChannelDescription,
          importance: Importance.high,
          priority: Priority.high,
          playSound: true,
          enableVibration: false,
        ),
      );

  final FlutterLocalNotificationsPlugin _plugin;
  final StreamController<String?> _tapController =
      StreamController<String?>.broadcast();

  bool _initialized = false;
  String? _launchPayload;

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  AndroidFlutterLocalNotificationsPlugin? get _androidPlugin =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  @override
  Stream<String?> get onNotificationTap => _tapController.stream;

  @override
  String? get launchPayload => _launchPayload;

  @override
  Future<void> init() async {
    if (!_isAndroid || _initialized) {
      return;
    }

    tz_data.initializeTimeZones();
    final TimezoneInfo tzInfo = await FlutterTimezone.getLocalTimezone();
    try {
      tz.setLocalLocation(tz.getLocation(tzInfo.identifier));
    } catch (_) {
      tz.setLocalLocation(tz.UTC);
    }

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
      onDidReceiveNotificationResponse: _onDidReceiveNotificationResponse,
    );

    final launchDetails = await _plugin.getNotificationAppLaunchDetails();
    if (launchDetails?.didNotificationLaunchApp == true) {
      _launchPayload = launchDetails?.notificationResponse?.payload;
    }

    const channel = AndroidNotificationChannel(
      remindersChannelId,
      remindersChannelName,
      description: remindersChannelDescription,
      importance: Importance.high,
      playSound: true,
      enableVibration: false,
    );
    await _androidPlugin?.createNotificationChannel(channel);

    _initialized = true;
  }

  void _onDidReceiveNotificationResponse(NotificationResponse response) {
    if (!_tapController.isClosed) {
      _tapController.add(response.payload);
    }
  }

  @override
  Future<NotificationPermissionResult> requestPermissions() async {
    if (!_isAndroid) {
      return const NotificationPermissionResult(
        notificationsGranted: false,
        exactAlarmsGranted: false,
      );
    }

    if (!_initialized) {
      await init();
    }

    final android = _androidPlugin;
    final notificationsGranted =
        (await android?.requestNotificationsPermission()) ??
            (await android?.areNotificationsEnabled()) ??
            false;

    final alreadyExact =
        (await android?.canScheduleExactNotifications()) ?? false;
    final exactAlarmsGranted = alreadyExact
        ? true
        : ((await android?.requestExactAlarmsPermission()) ??
            (await android?.canScheduleExactNotifications()) ??
            false);

    return NotificationPermissionResult(
      notificationsGranted: notificationsGranted,
      exactAlarmsGranted: exactAlarmsGranted,
    );
  }

  @override
  Future<bool> canScheduleExactAlarms() async {
    if (!_isAndroid) {
      return false;
    }

    if (!_initialized) {
      await init();
    }

    return (await _androidPlugin?.canScheduleExactNotifications()) ?? false;
  }

  @override
  Future<void> cancelAll() async {
    if (!_isAndroid) {
      return;
    }

    if (!_initialized) {
      await init();
    }

    await _plugin.cancelAll();
  }

  @override
  Future<List<PendingNotificationInfo>> pendingNotificationRequests() async {
    if (!_isAndroid) {
      return const <PendingNotificationInfo>[];
    }

    if (!_initialized) {
      await init();
    }

    final pending = await _plugin.pendingNotificationRequests();
    return pending
        .map(
          (item) => PendingNotificationInfo(
            id: item.id,
            title: item.title,
            payload: item.payload,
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
    if (!_isAndroid) {
      return false;
    }

    if (!_initialized) {
      await init();
    }

    final scheduledDate = nextReminderDateTime(
      tz.TZDateTime.now(tz.local),
      hour: hour,
      minute: minute,
      weekday: weekday,
    );
    final matchComponents = weekday == null
        ? DateTimeComponents.time
        : DateTimeComponents.dayOfWeekAndTime;
    final canExact = await canScheduleExactAlarms();

    if (canExact) {
      try {
        await _plugin.zonedSchedule(
          id: id,
          title: title,
          body: body,
          scheduledDate: scheduledDate,
          notificationDetails: _reminderNotificationDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
          matchDateTimeComponents: matchComponents,
          payload: payload,
        );
        return true;
      } on PlatformException {
        // Fall through to inexact scheduling below.
      }
    }

    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: scheduledDate,
      notificationDetails: _reminderNotificationDetails,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: matchComponents,
      payload: payload,
    );
    return false;
  }

  @override
  Future<void> showTestNotification() async {
    if (!_isAndroid) {
      return;
    }

    if (!_initialized) {
      await init();
    }

    await _plugin.show(
      id: _testNowNotificationId,
      title: 'حان وقت اختبار التذكير!',
      body: 'اضغط للبدء',
      notificationDetails: _reminderNotificationDetails,
      payload: 'test_now',
    );
  }

  @override
  Future<void> scheduleTestIn(Duration delay) async {
    if (!_isAndroid) {
      return;
    }

    if (!_initialized) {
      await init();
    }

    final scheduledDate = tz.TZDateTime.now(tz.local).add(delay);
    final canScheduleExact =
        (await _androidPlugin?.canScheduleExactNotifications()) ?? false;
    final primaryMode = canScheduleExact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;

    try {
      await _plugin.zonedSchedule(
        id: _testScheduledNotificationId,
        title: 'حان وقت التذكير المجدول!',
        body: 'اضغط للبدء',
        scheduledDate: scheduledDate,
        notificationDetails: _reminderNotificationDetails,
        androidScheduleMode: primaryMode,
        payload: 'test_scheduled',
      );
    } on PlatformException {
      if (primaryMode == AndroidScheduleMode.inexactAllowWhileIdle) {
        rethrow;
      }
      await _plugin.zonedSchedule(
        id: _testScheduledNotificationId,
        title: 'حان وقت التذكير المجدول!',
        body: 'اضغط للبدء',
        scheduledDate: scheduledDate,
        notificationDetails: _reminderNotificationDetails,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: 'test_scheduled',
      );
    }
  }

  @override
  void dispose() {
    if (!_tapController.isClosed) {
      _tapController.close();
    }
  }
}

/// No-op implementation used on web, non-Android platforms, and fallback cases.
class NoOpNotificationService implements NotificationService {
  @override
  Future<void> init() async {}

  @override
  Future<NotificationPermissionResult> requestPermissions() async {
    return const NotificationPermissionResult(
      notificationsGranted: false,
      exactAlarmsGranted: false,
    );
  }

  @override
  Future<bool> canScheduleExactAlarms() async => false;

  @override
  Future<void> cancelAll() async {}

  @override
  Future<List<PendingNotificationInfo>> pendingNotificationRequests() async =>
      const <PendingNotificationInfo>[];

  @override
  Future<bool> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required int hour,
    required int minute,
    int? weekday,
    String? payload,
  }) async => false;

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
