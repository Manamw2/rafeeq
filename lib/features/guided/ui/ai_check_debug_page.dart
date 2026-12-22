import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../data/ai_step_checker.dart';
import '../state/ai_check_settings_provider.dart';
import '../state/guided_providers.dart';

/// `kDebugMode`-only diagnostics page for AI step checking.
///
/// Displays the last request time, parsed result, source (`ai` / `manual` /
/// `skipped`), and final decision, while NEVER storing or showing any image,
/// bytes, base64 payload, or API key.
class AiCheckDebugPage extends ConsumerWidget {
  const AiCheckDebugPage({super.key});

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final ss = local.second.toString().padLeft(2, '0');
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} $hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final textTheme = Theme.of(context).textTheme;
    final envConfig = ref.watch(aiEnvConfigProvider);
    final settings = ref.watch(aiCheckSettingsProvider);
    final likelyOnline = ref.watch(connectivityOnlineHintProvider);
    final activeChecker = ref.watch(stepCheckerProvider);
    final lastRecord = ref.watch(lastAiCheckDebugProvider);

    final isUsingAi = activeChecker is AiStepChecker;

    return Scaffold(
      appBar: AppBar(title: const Text('تشخيص فحص الذكاء الاصطناعي')),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            AppCard(
              key: const Key('ai_debug_status_card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('الحالة الحالية', style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'المزوّد النشط: ${isUsingAi ? 'الذكاء الاصطناعي (AI)' : 'يدوي (Manual)'}',
                    style: textTheme.bodyMedium,
                  ),
                  Text(
                    'مفتاح API: ${envConfig.hasApiKey ? 'مضبوط' : 'غير مضبوط'}',
                    style: textTheme.bodyMedium,
                  ),
                  Text(
                    'النموذج: ${envConfig.hasModel ? envConfig.model : 'غير مضبوط'}',
                    style: textTheme.bodyMedium,
                  ),
                  Text(
                    'الموافقة والتفعيل: ${settings.isEffectivelyEnabled ? 'مفعّل' : 'متوقف'}',
                    style: textTheme.bodyMedium,
                  ),
                  Text(
                    'مؤشر الاتصال: ${likelyOnline ? 'متصل' : 'غير متصل'}',
                    style: textTheme.bodyMedium,
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            AppCard(
              key: const Key('ai_debug_last_record_card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('آخر فحص', style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  if (lastRecord == null)
                    Text(
                      'لا يوجد فحص مسجّل في هذه الجلسة بعد.',
                      style: textTheme.bodyMedium,
                    )
                  else ...[
                    Text(
                      'وقت الطلب: ${_formatTimestamp(lastRecord.requestedAt)} (${lastRecord.durationMs} ms)',
                      key: const Key('ai_debug_request_time'),
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'المصدر: ${lastRecord.source}',
                      key: const Key('ai_debug_source'),
                      style: textTheme.bodyMedium,
                    ),
                    Text(
                      'القرار: ${lastRecord.decision} (${lastRecord.reason})',
                      key: const Key('ai_debug_decision'),
                      style: textTheme.bodyMedium,
                    ),
                    if (lastRecord.httpStatus != null)
                      Text(
                        'رمز HTTP: ${lastRecord.httpStatus}',
                        style: textTheme.bodyMedium,
                      ),
                    Text(
                      'النتيجة المحللة: '
                      'correct=${lastRecord.parsedCorrect ?? '-'}, '
                      'confidence=${lastRecord.parsedConfidence?.toStringAsFixed(2) ?? '-'}, '
                      'hint=${(lastRecord.parsedHint == null || lastRecord.parsedHint!.isEmpty) ? '-' : lastRecord.parsedHint}',
                      key: const Key('ai_debug_parsed_result'),
                      style: textTheme.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'ملاحظة خصوصية: لا يتم حفظ أو عرض أي صور هنا.',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
