import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/notification_service.dart';

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = createPlatformNotificationService();
  ref.onDispose(service.dispose);
  return service;
});
