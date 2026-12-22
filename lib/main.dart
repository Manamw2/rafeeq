import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'features/reminders/data/notification_service.dart';
import 'features/reminders/state/notification_providers.dart';
import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
  } catch (error) {
    debugPrint('Skipping .env load (AI check will fall back to manual): $error');
  }
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  NotificationService notificationService = createPlatformNotificationService();
  try {
    await notificationService.init();
  } catch (error, stackTrace) {
    debugPrint('Failed to initialize notifications: $error\n$stackTrace');
    notificationService.dispose();
    notificationService = NoOpNotificationService();
  }

  runApp(
    ProviderScope(
      overrides: [
        notificationServiceProvider.overrideWithValue(notificationService),
      ],
      child: const RafeeqApp(),
    ),
  );
}
