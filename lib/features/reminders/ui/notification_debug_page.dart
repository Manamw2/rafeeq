import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../children/state/children_providers.dart';
import '../../schedule/state/schedule_providers.dart';
import '../data/notification_service.dart';
import '../state/notification_providers.dart';
import '../state/reminder_scheduler.dart';

class _ScheduledDiagnosticsSnapshot {
  const _ScheduledDiagnosticsSnapshot({
    required this.tzLocalName,
    required this.currentLocalTime,
    required this.selectedChildId,
    required this.scheduleItemsSummary,
    required this.receivesReminders,
    required this.exactAlarmsAllowed,
    required this.pendingRequests,
  });

  final String tzLocalName;
  final String currentLocalTime;
  final String? selectedChildId;
  final String scheduleItemsSummary;
  final bool receivesReminders;
  final bool exactAlarmsAllowed;
  final List<PendingNotificationInfo> pendingRequests;
}

class NotificationDebugPage extends ConsumerStatefulWidget {
  const NotificationDebugPage({super.key});

  @override
  ConsumerState<NotificationDebugPage> createState() =>
      _NotificationDebugPageState();
}

class _NotificationDebugPageState extends ConsumerState<NotificationDebugPage> {
  StreamSubscription<String?>? _tapSubscription;
  NotificationPermissionResult? _permissionResult;
  _ScheduledDiagnosticsSnapshot? _diagnosticsSnapshot;
  String? _statusMessage;
  String? _lastTapPayload;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final service = ref.read(notificationServiceProvider);
    _lastTapPayload = service.launchPayload;
    _tapSubscription = service.onNotificationTap.listen((payload) {
      if (!mounted) return;
      setState(() {
        _lastTapPayload = payload;
      });
    });
  }

  @override
  void dispose() {
    _tapSubscription?.cancel();
    super.dispose();
  }

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
    });
    try {
      await action();
    } catch (error) {
      if (mounted) {
        setState(() {
          _statusMessage = 'حدثت ملاحظة أثناء التجربة: $error';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _requestPermissions() async {
    await _runAction(() async {
      final result =
          await ref.read(notificationServiceProvider).requestPermissions();
      if (!mounted) return;
      setState(() {
        _permissionResult = result;
        _statusMessage = 'تم التحقق من الأذونات.';
      });
    });
  }

  Future<void> _showNow() async {
    await _runAction(() async {
      await ref.read(notificationServiceProvider).showTestNotification();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'تم إرسال إشعار تجريبي الآن.';
      });
    });
  }

  Future<void> _scheduleIn30Seconds() async {
    await _runAction(() async {
      await ref
          .read(notificationServiceProvider)
          .scheduleTestIn(const Duration(seconds: 30));
      if (!mounted) return;
      setState(() {
        _statusMessage = 'تم جدولة إشعار تجريبي بعد 30 ثانية.';
      });
    });
  }

  Future<void> _loadScheduledDiagnostics() async {
    if (!kDebugMode) return;
    await _runAction(() async {
      final pending = await ref
          .read(notificationServiceProvider)
          .pendingNotificationRequests();

      String tzLocalName;
      String currentLocalTime;
      try {
        tzLocalName = tz.local.name;
        currentLocalTime = tz.TZDateTime.now(tz.local).toIso8601String();
      } catch (_) {
        tzLocalName = 'tz-uninitialized';
        currentLocalTime = DateTime.now().toIso8601String();
      }

      final selectedChildId = ref.read(selectedChildIdProvider);
      final scheduleAsync = ref.read(selectedChildScheduleStreamProvider);
      final scheduleItemsSummary = scheduleAsync.when(
        data: (items) => '${items.length}',
        loading: () => 'loading',
        error: (error, _) => 'error ($error)',
      );
      final receivesReminders = ref.read(receivesRemindersProvider);
      final exactAlarmsAllowed = ref.read(exactAlarmsAllowedProvider);

      final buffer = StringBuffer()
        ..writeln('[NotificationDebug] === Scheduled Diagnostics ===')
        ..writeln('tz.local.name: $tzLocalName')
        ..writeln('currentLocalTime: $currentLocalTime')
        ..writeln('selectedChildId: ${selectedChildId ?? 'null'}')
        ..writeln('scheduleItemsCount: $scheduleItemsSummary')
        ..writeln('receivesReminders: $receivesReminders')
        ..writeln('exactAlarmsAllowed: $exactAlarmsAllowed')
        ..writeln('pendingNotificationRequests (${pending.length}):');
      for (final req in pending) {
        buffer.writeln(
          '  - id=${req.id}, title=${req.title}, payload=${req.payload}',
        );
      }
      debugPrint(buffer.toString());

      if (!mounted) return;
      setState(() {
        _diagnosticsSnapshot = _ScheduledDiagnosticsSnapshot(
          tzLocalName: tzLocalName,
          currentLocalTime: currentLocalTime,
          selectedChildId: selectedChildId,
          scheduleItemsSummary: scheduleItemsSummary,
          receivesReminders: receivesReminders,
          exactAlarmsAllowed: exactAlarmsAllowed,
          pendingRequests: pending,
        );
        _statusMessage = 'تم تحديث قائمة الإشعارات المجدولة (${pending.length}).';
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final permissions = _permissionResult;

    return Scaffold(
      appBar: AppBar(title: const Text('اختبار الإشعارات')),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            BigButton(
              label: 'اطلب الأذونات',
              variant: BigButtonVariant.primary,
              onPressed: _busy ? null : _requestPermissions,
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              label: 'إشعار الآن',
              variant: BigButtonVariant.secondary,
              onPressed: _busy ? null : _showNow,
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              label: 'إشعار بعد 30 ثانية',
              variant: BigButtonVariant.sun,
              onPressed: _busy ? null : _scheduleIn30Seconds,
            ),
            if (kDebugMode) ...[
              const SizedBox(height: AppSpacing.sm),
              BigButton(
                label: 'عرض المجدول',
                variant: BigButtonVariant.secondary,
                onPressed: _busy ? null : _loadScheduledDiagnostics,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('حالة الاختبار', style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _statusMessage ?? 'اضغط على أحد الأزرار لتجربة الإشعارات.',
                    style: textTheme.bodyMedium,
                  ),
                  if (permissions != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'إذن الإشعارات: ${permissions.notificationsGranted ? 'مفعل' : 'غير مفعل'}',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'إذن المنبهات الدقيقة: ${permissions.exactAlarmsGranted ? 'مفعل' : 'غير مفعل'}',
                      style: textTheme.bodyMedium,
                    ),
                  ],
                  if (_lastTapPayload != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'آخر إشعار تم فتحه: $_lastTapPayload',
                      style: textTheme.bodyMedium,
                    ),
                  ],
                ],
              ),
            ),
            if (kDebugMode && _diagnosticsSnapshot != null) ...[
              const SizedBox(height: AppSpacing.md),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('تشخيص الإشعارات المجدولة', style: textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'المنطقة الزمنية (tz.local): ${_diagnosticsSnapshot!.tzLocalName}',
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'الوقت المحلي الحالي: ${_diagnosticsSnapshot!.currentLocalTime}',
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'الطفل المختار (childId): ${_diagnosticsSnapshot!.selectedChildId ?? 'غير محدد'}',
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'عدد عناصر الجدول: ${_diagnosticsSnapshot!.scheduleItemsSummary}',
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'receivesReminders: ${_diagnosticsSnapshot!.receivesReminders}',
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'exactAlarmsAllowed: ${_diagnosticsSnapshot!.exactAlarmsAllowed}',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'الإشعارات المجدولة (${_diagnosticsSnapshot!.pendingRequests.length}):',
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (_diagnosticsSnapshot!.pendingRequests.isEmpty)
                      Text(
                        'لا توجد إشعارات مجدولة حاليًا.',
                        style: textTheme.bodyMedium,
                      )
                    else
                      for (final req in _diagnosticsSnapshot!.pendingRequests)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                          child: Text(
                            '• id: ${req.id} | title: ${req.title ?? '-'} | payload: ${req.payload ?? '-'}',
                            style: textTheme.bodySmall,
                          ),
                        ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
