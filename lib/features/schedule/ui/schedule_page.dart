import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/empty_state.dart';

class SchedulePage extends StatelessWidget {
  const SchedulePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الجدول')),
      body: const SafeArea(
        child: EmptyState(
          emoji: '🗓️',
          title: 'الجدول اليومي',
          subtitle: 'يمكنك تنظيم الأنشطة اليومية وربطها بالمهارات هنا قريبًا.',
        ),
      ),
    );
  }
}
