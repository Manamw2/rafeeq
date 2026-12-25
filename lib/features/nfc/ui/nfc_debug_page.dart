import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../data/nfc_service.dart';
import '../state/nfc_providers.dart';

/// Temporary kDebugMode-only screen to inspect NFC availability, start/stop a
/// foreground scan session, view the last 5 normalized tagIds, and simulate
/// card taps through the same pipeline.
class NfcDebugPage extends ConsumerStatefulWidget {
  const NfcDebugPage({super.key});

  @override
  ConsumerState<NfcDebugPage> createState() => _NfcDebugPageState();
}

class _NfcDebugPageState extends ConsumerState<NfcDebugPage> {
  static const int _maxRecentTags = 5;

  late final NfcScanLifecycleBinding _lifecycleBinding;
  late final TextEditingController _simulateController;

  NfcAvailability? _availability;
  bool _isScanning = false;
  String? _statusMessage;
  final List<String> _recentTagIds = <String>[];

  @override
  void initState() {
    super.initState();
    _simulateController = TextEditingController(
      text: NfcDebugSimulator.defaultTagId,
    );

    final service = ref.read(nfcServiceProvider);
    _lifecycleBinding = NfcScanLifecycleBinding(
      nfcService: service,
      shouldResume: () => mounted && (ModalRoute.of(context)?.isCurrent ?? true),
      onAvailabilityChanged: (availability) {
        if (!mounted) return;
        setState(() {
          _availability = availability;
        });
      },
      onScanningChanged: (isScanning) {
        if (!mounted) return;
        setState(() {
          _isScanning = isScanning;
        });
      },
      onTagRead: (tagId) {
        if (!mounted) return;
        setState(() {
          _recentTagIds.insert(0, tagId);
          if (_recentTagIds.length > _maxRecentTags) {
            _recentTagIds.removeRange(_maxRecentTags, _recentTagIds.length);
          }
          _statusMessage = 'تمت قراءة الكارت بنجاح.';
        });
      },
      onError: (error) {
        if (!mounted) return;
        setState(() {
          _statusMessage = error.message;
        });
      },
    )..attach();

    unawaited(_lifecycleBinding.refreshAvailability());
  }

  @override
  void dispose() {
    _simulateController.dispose();
    unawaited(_lifecycleBinding.detach());
    super.dispose();
  }

  String _availabilityLabel(NfcAvailability? availability) {
    return switch (availability) {
      null => 'جاري الفحص...',
      NfcAvailability.enabled => 'مفعّل',
      NfcAvailability.disabled => 'مغلق',
      NfcAvailability.supported => 'مدعوم',
      NfcAvailability.unsupported => 'غير مدعوم',
    };
  }

  Future<void> _refreshAvailability() async {
    await _lifecycleBinding.refreshAvailability();
  }

  Future<void> _toggleScan() async {
    if (_isScanning) {
      await _lifecycleBinding.stopScan();
      if (!mounted) return;
      setState(() {
        _statusMessage = 'تم إيقاف المسح.';
      });
      return;
    }

    setState(() {
      _statusMessage = 'جاري انتظار تقريب الكارت...';
    });
    await _lifecycleBinding.startScan();
  }

  Future<void> _openNfcSettings() async {
    final launched = await ref.read(nfcServiceProvider).openNfcSettings();
    if (!mounted) return;
    if (!launched) {
      setState(() {
        _statusMessage =
            'تعذّر فتح إعدادات NFC من هنا، يمكنك فتحها يدويًا من إعدادات الجهاز.';
      });
    }
  }

  Future<void> _simulateCard() async {
    if (!kDebugMode) return;
    final simulator = ref.read(nfcDebugSimulatorProvider);
    if (simulator == null) return;

    if (!_lifecycleBinding.isScanning) {
      await _lifecycleBinding.startScan();
      // Let any immediate availability validation run before simulating.
      await Future<void>.delayed(Duration.zero);
      if (!mounted) return;
    }

    if (!_lifecycleBinding.isScanning) {
      return;
    }

    simulator.emitTag(_simulateController.text);
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.colors;

    return Scaffold(
      appBar: AppBar(title: const Text('اختبار NFC')),
      body: SafeArea(
        child: ListView(
          padding: AppSpacing.pagePadding,
          children: [
            AppCard(
              key: const Key('nfc_debug_availability_card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('حالة NFC', style: textTheme.titleMedium),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'التوفر: ${_availabilityLabel(_availability)}',
                    key: const Key('nfc_debug_availability_text'),
                    style: textTheme.bodyLarge,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'المسح: ${_isScanning ? 'نشط' : 'متوقف'}',
                    key: const Key('nfc_debug_scan_state_text'),
                    style: textTheme.bodyMedium,
                  ),
                  if (_statusMessage != null) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Container(
                      key: const Key('nfc_debug_status_message'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: palette.background,
                        borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                        border: Border.all(color: palette.line),
                      ),
                      child: Text(
                        _statusMessage!,
                        style: textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            BigButton(
              key: const Key('nfc_debug_toggle_scan_button'),
              label: _isScanning ? 'إيقاف المسح' : 'بدء المسح',
              variant: _isScanning
                  ? BigButtonVariant.secondary
                  : BigButtonVariant.primary,
              onPressed: () => unawaited(_toggleScan()),
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              key: const Key('nfc_debug_refresh_availability_button'),
              label: 'تحديث حالة NFC',
              variant: BigButtonVariant.secondary,
              onPressed: () => unawaited(_refreshAvailability()),
            ),
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              key: const Key('nfc_debug_open_settings_button'),
              label: 'فتح إعدادات NFC',
              variant: BigButtonVariant.secondary,
              onPressed: () => unawaited(_openNfcSettings()),
            ),
            if (kDebugMode) ...[
              const SizedBox(height: AppSpacing.md),
              AppCard(
                key: const Key('nfc_debug_simulator_card'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('محاكاة كارت (للتطوير فقط)', style: textTheme.titleMedium),
                    const SizedBox(height: AppSpacing.xs),
                    TextField(
                      key: const Key('nfc_debug_simulate_field'),
                      controller: _simulateController,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(
                        labelText: 'معرّف الكارت (Hex)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    BigButton(
                      key: const Key('nfc_debug_simulate_button'),
                      label: 'محاكاة كارت',
                      variant: BigButtonVariant.sun,
                      onPressed: () => unawaited(_simulateCard()),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            AppCard(
              key: const Key('nfc_debug_recent_tags_card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'آخر 5 كروت مقروءة (${_recentTagIds.length})',
                    style: textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  if (_recentTagIds.isEmpty)
                    Text(
                      'لم تتم قراءة أي كارت بعد.',
                      style: textTheme.bodyMedium,
                    )
                  else
                    for (var i = 0; i < _recentTagIds.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Text(
                          '${i + 1}. ${_recentTagIds[i]}',
                          key: Key('nfc_debug_tag_item_$i'),
                          textDirection: TextDirection.ltr,
                          style: textTheme.bodyMedium,
                        ),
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
