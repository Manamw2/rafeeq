import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../data/nfc_card.dart';
import '../data/nfc_service.dart';
import '../state/nfc_providers.dart';
import 'nfc_scan_page.dart';

enum _NfcCardsViewMode {
  list,
  scanForLink,
  existingCardNotice,
  linkForm,
}

/// Caregiver-only screen for managing account-level NFC cards under
/// `users/{uid}/cards`.
class NfcCardsPage extends ConsumerStatefulWidget {
  const NfcCardsPage({
    super.key,
    this.initialTagId,
  });

  /// Optional normalized tagId pre-filled when arriving from the unknown-card
  /// scan screen flow.
  final String? initialTagId;

  @override
  ConsumerState<NfcCardsPage> createState() => _NfcCardsPageState();
}

class _NfcCardsPageState extends ConsumerState<NfcCardsPage> {
  late final NfcScanLifecycleBinding _lifecycleBinding;
  late final TextEditingController _labelController;
  late final TextEditingController _simulatorController;

  _NfcCardsViewMode _mode = _NfcCardsViewMode.list;
  NfcAvailability? _availability;
  String? _activeTagId;
  String? _selectedSkillId;
  String? _lastAutoFilledLabel;
  String? _validationMessage;
  String? _scanNotice;
  bool _pendingInitialTagResolution = false;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController();
    _simulatorController = TextEditingController(
      text: NfcDebugSimulator.defaultTagId,
    );

    final service = ref.read(nfcServiceProvider);
    _lifecycleBinding = NfcScanLifecycleBinding(
      nfcService: service,
      shouldResume: () =>
          mounted &&
          _mode == _NfcCardsViewMode.scanForLink &&
          (ModalRoute.of(context)?.isCurrent ?? true),
      onAvailabilityChanged: _onAvailabilityChanged,
      onTagRead: _onTagScannedForLink,
      onError: _onScanError,
    )..attach();

    final initialRaw = widget.initialTagId;
    if (initialRaw != null && initialRaw.trim().isNotEmpty) {
      final normalized = normalizeNfcTagIdString(initialRaw) ??
          initialRaw.trim().toUpperCase();
      if (normalized.isNotEmpty) {
        _activeTagId = normalized;
        _pendingInitialTagResolution = true;
      }
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _simulatorController.dispose();
    unawaited(_lifecycleBinding.detach());
    super.dispose();
  }

  void _onAvailabilityChanged(NfcAvailability availability) {
    if (!mounted) return;
    final previous = _availability;
    setState(() {
      _availability = availability;
      if (availability == NfcAvailability.enabled ||
          availability == NfcAvailability.supported) {
        if (_scanNotice == const NfcScanError.nfcOff().message) {
          _scanNotice = null;
        }
      }
    });

    if (_mode == _NfcCardsViewMode.scanForLink &&
        previous != NfcAvailability.enabled &&
        previous != NfcAvailability.supported &&
        (availability == NfcAvailability.enabled ||
            availability == NfcAvailability.supported) &&
        !_lifecycleBinding.isScanning) {
      unawaited(_lifecycleBinding.startScan());
    }
  }

  void _onScanError(NfcScanError error) {
    if (!mounted) return;
    setState(() {
      if (error.code == NfcErrorCode.nfcOff) {
        _availability = NfcAvailability.disabled;
      }
      _scanNotice = error.message;
    });
  }

  void _onTagScannedForLink(String normalizedTagId) {
    if (!mounted || _mode != _NfcCardsViewMode.scanForLink) return;
    unawaited(_lifecycleBinding.stopScan());

    final cards = ref.read(nfcCardsStreamProvider).asData?.value ?? const [];
    final skills = ref.read(skillsStreamProvider).asData?.value ?? const [];
    _openFlowForTag(normalizedTagId, cards: cards, skills: skills);
  }

  void _openFlowForTag(
    String normalizedTagId, {
    required List<NfcCard> cards,
    required List<Skill> skills,
  }) {
    NfcCard? existing;
    for (final card in cards) {
      if (card.tagId == normalizedTagId || card.id == normalizedTagId) {
        existing = card;
        break;
      }
    }

    if (existing != null) {
      final hasSkill = skills.any((s) => s.id == existing!.skillId);
      setState(() {
        _activeTagId = normalizedTagId;
        _selectedSkillId = hasSkill ? existing!.skillId : null;
        _labelController.text = existing!.label;
        _lastAutoFilledLabel = null;
        _validationMessage = null;
        _scanNotice = null;
        _mode = _NfcCardsViewMode.existingCardNotice;
      });
      return;
    }

    setState(() {
      _activeTagId = normalizedTagId;
      _selectedSkillId = null;
      _labelController.text = '';
      _lastAutoFilledLabel = null;
      _validationMessage = null;
      _scanNotice = null;
      _mode = _NfcCardsViewMode.linkForm;
    });
  }

  Future<void> _startAddCardFlow() async {
    setState(() {
      _activeTagId = null;
      _selectedSkillId = null;
      _labelController.text = '';
      _lastAutoFilledLabel = null;
      _validationMessage = null;
      _scanNotice = null;
      _mode = _NfcCardsViewMode.scanForLink;
    });

    final availability = await _lifecycleBinding.refreshAvailability();
    if (!mounted || _mode != _NfcCardsViewMode.scanForLink) return;

    if (availability == NfcAvailability.enabled ||
        availability == NfcAvailability.supported) {
      await _lifecycleBinding.startScan();
    }
  }

  Future<void> _returnToList() async {
    await _lifecycleBinding.stopScan();
    if (!mounted) return;
    setState(() {
      _activeTagId = null;
      _selectedSkillId = null;
      _labelController.text = '';
      _lastAutoFilledLabel = null;
      _validationMessage = null;
      _scanNotice = null;
      _mode = _NfcCardsViewMode.list;
    });
  }

  Future<void> _openNfcSettings() async {
    final launched = await ref.read(nfcServiceProvider).openNfcSettings();
    if (!mounted) return;
    if (!launched) {
      setState(() {
        _scanNotice =
            'تعذّر فتح إعدادات NFC من هنا، يمكنك فتحها يدويًا من إعدادات الجهاز.';
      });
    }
  }

  Future<void> _simulateCardForLink() async {
    if (!kDebugMode) return;
    final simulator = ref.read(nfcDebugSimulatorProvider);
    if (simulator == null) return;

    if (!_lifecycleBinding.isScanning) {
      await _lifecycleBinding.startScan();
      await Future<void>.microtask(() {});
      if (!mounted || _mode != _NfcCardsViewMode.scanForLink) return;
    }

    if (!_lifecycleBinding.isScanning) return;
    simulator.emitTag(_simulatorController.text);
  }

  void _selectSkill(Skill skill) {
    final currentLabel = _labelController.text.trim();
    final shouldAutoFill =
        currentLabel.isEmpty || currentLabel == _lastAutoFilledLabel;

    setState(() {
      _selectedSkillId = skill.id;
      if (shouldAutoFill) {
        _labelController.text = skill.title;
        _lastAutoFilledLabel = skill.title;
      }
      _validationMessage = null;
    });
  }

  Future<void> _saveCard() async {
    final tagId = _activeTagId;
    final skillId = _selectedSkillId;
    final label = _labelController.text.trim();

    if (tagId == null || tagId.isEmpty) {
      setState(() {
        _validationMessage = 'امسح الكارت أولًا للمتابعة.';
      });
      return;
    }

    if (skillId == null || skillId.isEmpty) {
      setState(() {
        _validationMessage = 'اختر مهارة لربطها بالكارت.';
      });
      return;
    }

    if (label.isEmpty) {
      setState(() {
        _validationMessage = 'أدخل اسمًا قصيرًا للكارت.';
      });
      return;
    }

    final saved = await ref
        .read(nfcCardsControllerProvider.notifier)
        .upsertCard(
          NfcCard.normalized(
            tagId: tagId,
            skillId: skillId,
            label: label,
          ),
        );

    if (!mounted) return;
    if (saved) {
      await _returnToList();
    } else {
      setState(() {
        _validationMessage = 'تعذّر حفظ الكارت الآن، حاول مرة أخرى.';
      });
    }
  }

  Future<void> _confirmAndDeleteCard(NfcCard card) async {
    final palette = context.colors;
    final displayLabel = card.label.isNotEmpty ? card.label : card.tagId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          key: const Key('nfc_card_delete_dialog'),
          backgroundColor: palette.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            side: BorderSide(color: palette.line),
          ),
          title: const Text('حذف الكارت'),
          content: Text('هل تريد إلغاء ربط كارت "$displayLabel"؟'),
          actions: [
            TextButton(
              key: const Key('nfc_card_delete_cancel'),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              key: const Key('nfc_card_delete_confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: palette.primary,
                textStyle: const TextStyle(fontWeight: FontWeight.w800),
              ),
              child: const Text('حذف'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !mounted) return;

    final deleted = await ref
        .read(nfcCardsControllerProvider.notifier)
        .deleteCard(card.tagId);
    if (!deleted && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تعذّر حذف الكارت الآن، حاول مرة أخرى.'),
        ),
      );
    }
  }

  void _maybeResolveInitialTag(
    AsyncValue<List<NfcCard>> cardsAsync,
    AsyncValue<List<Skill>> skillsAsync,
  ) {
    if (!_pendingInitialTagResolution || _activeTagId == null) return;
    if (cardsAsync.isLoading || skillsAsync.isLoading) return;
    if (cardsAsync.hasError || skillsAsync.hasError) return;

    final tagId = _activeTagId!;
    _pendingInitialTagResolution = false;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _openFlowForTag(
        tagId,
        cards: cardsAsync.asData?.value ?? const <NfcCard>[],
        skills: skillsAsync.asData?.value ?? const <Skill>[],
      );
    });
  }

  String _titleForMode() {
    return switch (_mode) {
      _NfcCardsViewMode.list => 'ربط كروت NFC',
      _NfcCardsViewMode.scanForLink => 'مسح كارت جديد',
      _NfcCardsViewMode.existingCardNotice => 'كارت مرتبط بالفعل',
      _NfcCardsViewMode.linkForm => 'ربط الكارت بمهارة',
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final cardsAsync = ref.watch(nfcCardsStreamProvider);
    final skillsAsync = ref.watch(skillsStreamProvider);
    final isMutating = ref.watch(nfcCardsControllerProvider).isLoading;

    _maybeResolveInitialTag(cardsAsync, skillsAsync);

    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        title: Text(_titleForMode()),
        leading: _mode != _NfcCardsViewMode.list
            ? IconButton(
                key: const Key('nfc_cards_subview_back_button'),
                tooltip: 'رجوع',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => unawaited(_returnToList()),
              )
            : null,
      ),
      body: SafeArea(
        child: _buildBody(
          context,
          cardsAsync: cardsAsync,
          skillsAsync: skillsAsync,
          isMutating: isMutating,
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required AsyncValue<List<NfcCard>> cardsAsync,
    required AsyncValue<List<Skill>> skillsAsync,
    required bool isMutating,
  }) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    if (_pendingInitialTagResolution &&
        (cardsAsync.isLoading || skillsAsync.isLoading)) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: palette.primary),
            const SizedBox(height: AppSpacing.md),
            Text('جارٍ تجهيز الكارت...', style: textTheme.bodyLarge),
          ],
        ),
      );
    }

    return switch (_mode) {
      _NfcCardsViewMode.list => _buildCardsList(
          context,
          cardsAsync: cardsAsync,
          skillsAsync: skillsAsync,
          isMutating: isMutating,
        ),
      _NfcCardsViewMode.scanForLink => _buildScanForLinkStep(
          context,
          cardsAsync: cardsAsync,
        ),
      _NfcCardsViewMode.existingCardNotice => _buildExistingCardNotice(
          context,
          cardsAsync: cardsAsync,
          skillsAsync: skillsAsync,
        ),
      _NfcCardsViewMode.linkForm => _buildLinkForm(
          context,
          skillsAsync: skillsAsync,
          isMutating: isMutating,
        ),
    };
  }

  Widget _buildCardsList(
    BuildContext context, {
    required AsyncValue<List<NfcCard>> cardsAsync,
    required AsyncValue<List<Skill>> skillsAsync,
    required bool isMutating,
  }) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return cardsAsync.when(
      loading: () => Center(
        key: const Key('nfc_cards_loading'),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: palette.primary),
            const SizedBox(height: AppSpacing.md),
            Text('جارٍ تحميل الكروت...', style: textTheme.bodyLarge),
          ],
        ),
      ),
      error: (_, _) => EmptyState(
        key: const Key('nfc_cards_error'),
        emoji: '💛',
        title: 'تعذّر تحميل الكروت',
        subtitle: 'تحقق من الاتصال بالإنترنت وحاول مرة أخرى.',
        actionLabel: 'إعادة المحاولة',
        onAction: () => ref.invalidate(nfcCardsStreamProvider),
      ),
      data: (cards) {
        if (cards.isEmpty) {
          return EmptyState(
            key: const Key('nfc_cards_empty'),
            emoji: '🏷️',
            title: 'لا توجد كروت مرتبطة بعد',
            subtitle: 'اربط كارت NFC بمهارة ليفتحها الطفل بلمسة واحدة.',
            actionLabel: 'إضافة كارت',
            onAction: () => unawaited(_startAddCardFlow()),
          );
        }

        final skillsById = <String, Skill>{
          for (final skill in skillsAsync.asData?.value ?? const <Skill>[])
            skill.id: skill,
        };

        return ListView(
          padding: AppSpacing.pagePadding,
          children: [
            for (final card in cards) ...[
              _LinkedCardTile(
                card: card,
                skill: skillsById[card.skillId],
                skillsLoading: skillsAsync.isLoading,
                isMutating: isMutating,
                onTap: () {
                  _openFlowForTag(
                    card.tagId,
                    cards: cards,
                    skills: skillsAsync.asData?.value ?? const <Skill>[],
                  );
                },
                onDelete: () => unawaited(_confirmAndDeleteCard(card)),
              ),
              const SizedBox(height: AppSpacing.sm),
            ],
            const SizedBox(height: AppSpacing.sm),
            BigButton(
              key: const Key('nfc_cards_add_button'),
              label: 'إضافة كارت',
              icon: Icons.add_rounded,
              variant: BigButtonVariant.primary,
              onPressed: isMutating ? null : () => unawaited(_startAddCardFlow()),
            ),
          ],
        );
      },
    );
  }

  Widget _buildScanForLinkStep(
    BuildContext context, {
    required AsyncValue<List<NfcCard>> cardsAsync,
  }) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final knownCards = cardsAsync.asData?.value ?? const <NfcCard>[];

    return ListView(
      key: const Key('nfc_link_scan_step'),
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.md),
        if (_availability == NfcAvailability.disabled) ...[
          const Center(
            child: Text('📲', style: TextStyle(fontSize: 64)),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'خاصية NFC غير مفعّلة حاليًا',
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'شغّل NFC من الإعدادات ثم قرّب الكارت لربطه.',
            style: textTheme.bodyLarge?.copyWith(color: palette.mute),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.md),
          BigButton(
            key: const Key('nfc_link_open_settings_button'),
            label: 'فتح إعدادات NFC',
            variant: BigButtonVariant.primary,
            onPressed: () => unawaited(_openNfcSettings()),
          ),
        ] else if (_availability == NfcAvailability.unsupported) ...[
          const Center(
            child: Text('📲', style: TextStyle(fontSize: 64)),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'هذا الجهاز لا يدعم قراءة كروت NFC',
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'استخدم جهازًا يدعم NFC لربط الكروت.',
            style: textTheme.bodyLarge?.copyWith(color: palette.mute),
            textAlign: TextAlign.center,
          ),
        ] else ...[
          const Center(child: NfcPulsingIcon()),
          const SizedBox(height: AppSpacing.md),
          Text(
            'ضع الكارت خلف الجهاز',
            style: textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'سيتم التعرّف على الكارت لاختيار المهارة المرتبطة به.',
            style: textTheme.bodyLarge?.copyWith(color: palette.mute),
            textAlign: TextAlign.center,
          ),
        ],
        if (_scanNotice != null) ...[
          const SizedBox(height: AppSpacing.md),
          AppCard(
            backgroundColor: palette.sunSoft,
            borderColor: palette.sun,
            child: Text(
              _scanNotice!,
              style: textTheme.bodyMedium?.copyWith(color: palette.sunInk),
              textAlign: TextAlign.center,
            ),
          ),
        ],
        if (kDebugMode) ...[
          const SizedBox(height: AppSpacing.lg),
          NfcDebugSimulatorSection(
            controller: _simulatorController,
            quickTagChips: knownCards,
            onSimulate: () => unawaited(_simulateCardForLink()),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        BigButton(
          key: const Key('nfc_link_scan_cancel_button'),
          label: 'رجوع',
          variant: BigButtonVariant.secondary,
          onPressed: () => unawaited(_returnToList()),
        ),
      ],
    );
  }

  Widget _buildExistingCardNotice(
    BuildContext context, {
    required AsyncValue<List<NfcCard>> cardsAsync,
    required AsyncValue<List<Skill>> skillsAsync,
  }) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final tagId = _activeTagId ?? '';
    final cards = cardsAsync.asData?.value ?? const <NfcCard>[];
    NfcCard? existing;
    for (final card in cards) {
      if (card.tagId == tagId || card.id == tagId) {
        existing = card;
        break;
      }
    }

    final skills = skillsAsync.asData?.value ?? const <Skill>[];
    Skill? linkedSkill;
    if (existing != null) {
      for (final skill in skills) {
        if (skill.id == existing.skillId) {
          linkedSkill = skill;
          break;
        }
      }
    }

    final currentSkillTitle = linkedSkill != null && linkedSkill.title.isNotEmpty
        ? linkedSkill.title
        : 'مهارة غير متوفرة حاليًا';

    return ListView(
      key: const Key('nfc_existing_card_notice'),
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.md),
        AppCard(
          backgroundColor: palette.sunSoft,
          borderColor: palette.sun,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Center(
                child: Text('🏷️', style: TextStyle(fontSize: 56)),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                'هذا الكارت مرتبط بالفعل',
                style: textTheme.titleLarge?.copyWith(color: palette.sunInk),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'المهارة الحالية: $currentSkillTitle',
                key: const Key('nfc_existing_card_skill_text'),
                style: textTheme.bodyLarge?.copyWith(color: palette.sunInk),
                textAlign: TextAlign.center,
              ),
              if (existing != null && existing.label.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'الاسم: ${existing.label}',
                  style: textTheme.bodyMedium?.copyWith(color: palette.sunInk),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        BigButton(
          key: const Key('nfc_link_change_skill_button'),
          label: 'تغيير المهارة',
          variant: BigButtonVariant.primary,
          onPressed: () {
            setState(() {
              _validationMessage = null;
              _mode = _NfcCardsViewMode.linkForm;
            });
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        BigButton(
          key: const Key('nfc_existing_card_back_button'),
          label: 'رجوع',
          variant: BigButtonVariant.secondary,
          onPressed: () => unawaited(_returnToList()),
        ),
      ],
    );
  }

  Widget _buildLinkForm(
    BuildContext context, {
    required AsyncValue<List<Skill>> skillsAsync,
    required bool isMutating,
  }) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final tagId = _activeTagId ?? '';

    return ListView(
      key: const Key('nfc_link_form'),
      padding: AppSpacing.pagePadding,
      children: [
        AppCard(
          child: Row(
            children: [
              const Text('🏷️', style: TextStyle(fontSize: 32)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('معرّف الكارت', style: textTheme.bodySmall),
                    Text(
                      tagId,
                      key: const Key('nfc_link_form_tag_id'),
                      textDirection: TextDirection.ltr,
                      style: textTheme.titleMedium,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        Text('اسم قصير للكارت', style: textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        TextField(
          key: const Key('nfc_link_label_field'),
          controller: _labelController,
          decoration: const InputDecoration(
            hintText: 'مثال: الكارت الأزرق',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) {
            if (_validationMessage != null) {
              setState(() => _validationMessage = null);
            }
          },
        ),
        const SizedBox(height: AppSpacing.md),
        Text('اختر المهارة', style: textTheme.titleMedium),
        const SizedBox(height: AppSpacing.xs),
        skillsAsync.when(
          loading: () => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: CircularProgressIndicator(color: palette.primary),
            ),
          ),
          error: (_, _) => EmptyState(
            emoji: '💛',
            title: 'تعذّر تحميل المهارات',
            subtitle: 'تحقق من الاتصال وحاول مرة أخرى.',
            actionLabel: 'إعادة المحاولة',
            onAction: () => ref.invalidate(skillsStreamProvider),
          ),
          data: (skills) {
            if (skills.isEmpty) {
              return AppCard(
                child: Text(
                  'لا توجد مهارات متوفرة حاليًا للربط.',
                  style: textTheme.bodyMedium,
                ),
              );
            }

            return Column(
              children: [
                for (final skill in skills) ...[
                  _SelectableSkillTile(
                    skill: skill,
                    selected: _selectedSkillId == skill.id,
                    onTap: () => _selectSkill(skill),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                ],
              ],
            );
          },
        ),
        if (_validationMessage != null) ...[
          const SizedBox(height: AppSpacing.sm),
          AppCard(
            key: const Key('nfc_link_validation_card'),
            backgroundColor: palette.sunSoft,
            borderColor: palette.sun,
            child: Text(
              _validationMessage!,
              style: textTheme.bodyMedium?.copyWith(color: palette.sunInk),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        BigButton(
          key: const Key('nfc_link_save_button'),
          label: isMutating ? 'جارٍ الحفظ...' : 'حفظ',
          variant: BigButtonVariant.primary,
          onPressed: isMutating ? null : () => unawaited(_saveCard()),
        ),
        const SizedBox(height: AppSpacing.sm),
        BigButton(
          key: const Key('nfc_link_cancel_button'),
          label: 'إلغاء',
          variant: BigButtonVariant.secondary,
          onPressed: isMutating ? null : () => unawaited(_returnToList()),
        ),
      ],
    );
  }
}

class _LinkedCardTile extends StatelessWidget {
  const _LinkedCardTile({
    required this.card,
    required this.skill,
    required this.skillsLoading,
    required this.isMutating,
    required this.onTap,
    required this.onDelete,
  });

  final NfcCard card;
  final Skill? skill;
  final bool skillsLoading;
  final bool isMutating;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final displayLabel = card.label.isNotEmpty ? card.label : card.tagId;
    final skillSubtitle = skill != null && skill!.title.isNotEmpty
        ? skill!.title
        : (skillsLoading ? 'جارٍ التحميل...' : 'مهارة غير متوفرة حاليًا');

    return AppCard(
      key: Key('nfc_card_tile_${card.tagId}'),
      onTap: onTap,
      borderRadius: AppSpacing.radiusButton,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: Row(
          children: [
            const Text('🏷️', style: TextStyle(fontSize: 32)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    displayLabel,
                    style: textTheme.titleMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    skillSubtitle,
                    style: textTheme.bodyMedium?.copyWith(color: palette.mute),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Tooltip(
              message: 'حذف',
              child: Material(
                key: Key('nfc_card_delete_${card.tagId}'),
                color: palette.soft,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusInput),
                  side: BorderSide(color: palette.line),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: isMutating ? null : onDelete,
                  child: SizedBox(
                    width: AppSpacing.minTouchTarget,
                    height: AppSpacing.minTouchTarget,
                    child: Icon(
                      Icons.delete_outline_rounded,
                      color: palette.ink,
                      size: 24,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectableSkillTile extends StatelessWidget {
  const _SelectableSkillTile({
    required this.skill,
    required this.selected,
    required this.onTap,
  });

  final Skill skill;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final categoryInfo = skillCategoryInfoFor(skill.category);
    final title = skill.title.isNotEmpty ? skill.title : 'مهارة';

    return AppCard(
      key: Key('nfc_link_skill_option_${skill.id}'),
      onTap: onTap,
      backgroundColor: selected ? palette.soft : palette.card,
      borderColor: selected ? palette.primary : palette.line,
      borderWidth: selected ? 2 : 1,
      borderRadius: AppSpacing.radiusButton,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: AppSpacing.minTouchTarget),
        child: Row(
          children: [
            Text(categoryInfo.emoji, style: const TextStyle(fontSize: 28)),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                title,
                style: textTheme.titleMedium,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (selected)
              Icon(
                Icons.check_circle_rounded,
                color: palette.primary,
                size: 24,
              ),
          ],
        ),
      ),
    );
  }
}
