import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/widgets/big_button.dart';
import '../../../core/widgets/empty_state.dart';
import '../../guided/ui/guided_step_player_page.dart';
import '../../skills/data/skill.dart';
import '../../skills/state/skills_providers.dart';
import '../../skills/ui/skill_video_player_page.dart';
import '../data/nfc_card.dart';
import '../data/nfc_service.dart';
import '../state/nfc_providers.dart';

enum _NfcScanStage {
  scanning,
  resolvingTag,
  knownCard,
  unknownCard,
  manualSkillsChild,
}

/// Calm pulsing NFC icon matching `rafeeq-ui.html` (`.pulse`), automatically
/// staying still when reduce-motion is enabled.
class NfcPulsingIcon extends StatefulWidget {
  const NfcPulsingIcon({super.key});

  @override
  State<NfcPulsingIcon> createState() => _NfcPulsingIconState();
}

class _NfcPulsingIconState extends State<NfcPulsingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
    _scale = Tween<double>(begin: 1.0, end: 1.07).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations = MediaQuery.disableAnimationsOf(context);
    if (disableAnimations) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;

    return ScaleTransition(
      scale: _scale,
      child: Container(
        key: const Key('nfc_pulsing_circle'),
        width: 150,
        height: 150,
        decoration: BoxDecoration(
          color: palette.soft,
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: const Text('📲', style: TextStyle(fontSize: 56)),
      ),
    );
  }
}

/// Shared kDebugMode-only card simulator panel so scan and link flows can be
/// tested end-to-end without NFC hardware. Dead-code eliminated outside
/// [kDebugMode].
class NfcDebugSimulatorSection extends StatelessWidget {
  const NfcDebugSimulatorSection({
    super.key,
    required this.controller,
    required this.onSimulate,
    this.quickTagChips = const <NfcCard>[],
  });

  final TextEditingController controller;
  final VoidCallback onSimulate;
  final List<NfcCard> quickTagChips;

  @override
  Widget build(BuildContext context) {
    if (!kDebugMode) return const SizedBox.shrink();

    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return AppCard(
      key: const Key('nfc_debug_simulator_panel'),
      backgroundColor: palette.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'محاكاة كارت (للتطوير فقط)',
            style: textTheme.titleMedium,
          ),
          const SizedBox(height: AppSpacing.xs),
          TextField(
            key: const Key('nfc_simulator_tag_field'),
            controller: controller,
            textDirection: TextDirection.ltr,
            decoration: const InputDecoration(
              labelText: 'معرّف الكارت (Hex)',
              border: OutlineInputBorder(),
            ),
          ),
          if (quickTagChips.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final card in quickTagChips.take(4))
                  ActionChip(
                    label: Text(
                      card.label.isNotEmpty ? card.label : card.tagId,
                    ),
                    onPressed: () {
                      controller.text = card.tagId;
                    },
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          BigButton(
            key: const Key('nfc_simulator_emit_button'),
            label: 'محاكاة كارت',
            variant: BigButtonVariant.sun,
            onPressed: onSimulate,
          ),
        ],
      ),
    );
  }
}

/// Foreground NFC scan screen shared by caregiver mode and child mode.
///
/// - Scanning runs ONLY while this screen is visible in the scanning stage.
/// - Waits for the account's cards and skills streams before resolving a tag so
///   a known card is never treated as unknown during initial load.
/// - In child mode, keeps [PopScope] back-blocking intact, requires no PIN,
///   returns straight to child home, and never exposes caregiver screens.
class NfcScanPage extends ConsumerStatefulWidget {
  const NfcScanPage({
    super.key,
    required this.isChildMode,
    this.autoOpenDelay = const Duration(milliseconds: 900),
  });

  final bool isChildMode;

  /// Short confirmation delay before opening a recognized skill automatically.
  final Duration autoOpenDelay;

  @override
  ConsumerState<NfcScanPage> createState() => _NfcScanPageState();
}

class _NfcScanPageState extends ConsumerState<NfcScanPage> {
  late final NfcScanLifecycleBinding _lifecycleBinding;
  late final TextEditingController _simulatorController;

  NfcAvailability? _availability;
  _NfcScanStage _stage = _NfcScanStage.scanning;
  String? _pendingTagId;
  NfcCard? _matchedCard;
  Skill? _matchedSkill;
  String? _unknownTagId;
  String? _calmNotice;
  bool _openingSkill = false;
  Timer? _autoOpenTimer;

  @override
  void initState() {
    super.initState();
    _simulatorController = TextEditingController(
      text: NfcDebugSimulator.defaultTagId,
    );

    final service = ref.read(nfcServiceProvider);
    _lifecycleBinding = NfcScanLifecycleBinding(
      nfcService: service,
      shouldResume: _canResumeScan,
      onAvailabilityChanged: _handleAvailabilityChanged,
      onTagRead: _handleTagRead,
      onError: _handleScanError,
    )..attach();

    unawaited(_initializeScan());
  }

  @override
  void dispose() {
    _cancelAutoOpenTimer();
    _simulatorController.dispose();
    unawaited(_lifecycleBinding.detach());
    super.dispose();
  }

  bool _canResumeScan() {
    if (!mounted) return false;
    if (_stage != _NfcScanStage.scanning) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    return true;
  }

  void _cancelAutoOpenTimer() {
    _autoOpenTimer?.cancel();
    _autoOpenTimer = null;
  }

  Future<void> _initializeScan() async {
    final availability = await _lifecycleBinding.refreshAvailability();
    if (!mounted) return;
    if (_stage != _NfcScanStage.scanning) return;

    if (availability == NfcAvailability.enabled ||
        availability == NfcAvailability.supported) {
      await _lifecycleBinding.startScan();
    }
  }

  void _handleAvailabilityChanged(NfcAvailability availability) {
    if (!mounted) return;
    final previous = _availability;
    setState(() {
      _availability = availability;
      if (availability == NfcAvailability.enabled ||
          availability == NfcAvailability.supported) {
        if (_calmNotice == const NfcScanError.nfcOff().message) {
          _calmNotice = null;
        }
      }
    });

    // If user enabled NFC in Android settings and returned to this visible
    // scanning screen, automatically begin scanning.
    if (_stage == _NfcScanStage.scanning &&
        previous != NfcAvailability.enabled &&
        previous != NfcAvailability.supported &&
        (availability == NfcAvailability.enabled ||
            availability == NfcAvailability.supported) &&
        !_lifecycleBinding.isScanning &&
        _canResumeScan()) {
      unawaited(_lifecycleBinding.startScan());
    }
  }

  void _handleScanError(NfcScanError error) {
    if (!mounted) return;
    setState(() {
      if (error.code == NfcErrorCode.nfcOff) {
        _availability = NfcAvailability.disabled;
      }
      _calmNotice = error.message;
    });
  }

  void _handleTagRead(String normalizedTagId) {
    if (!mounted || _stage != _NfcScanStage.scanning) return;

    unawaited(_lifecycleBinding.stopScan());

    final cardsAsync = ref.read(nfcCardsStreamProvider);
    final skillsAsync = ref.read(skillsStreamProvider);

    if (cardsAsync.isLoading || skillsAsync.isLoading) {
      setState(() {
        _pendingTagId = normalizedTagId;
        _stage = _NfcScanStage.resolvingTag;
        _calmNotice = null;
      });
      return;
    }

    _resolveTagWithData(
      normalizedTagId,
      cards: cardsAsync.asData?.value ?? const <NfcCard>[],
      skills: skillsAsync.asData?.value ?? const <Skill>[],
    );
  }

  void _resolveTagWithData(
    String normalizedTagId, {
    required List<NfcCard> cards,
    required List<Skill> skills,
  }) {
    NfcCard? matchedCard;
    for (final card in cards) {
      if (card.tagId == normalizedTagId || card.id == normalizedTagId) {
        matchedCard = card;
        break;
      }
    }

    Skill? matchedSkill;
    if (matchedCard != null && matchedCard.skillId.isNotEmpty) {
      for (final skill in skills) {
        if (skill.id == matchedCard.skillId) {
          matchedSkill = skill;
          break;
        }
      }
    }

    if (matchedCard != null && matchedSkill != null) {
      setState(() {
        _pendingTagId = null;
        _matchedCard = matchedCard;
        _matchedSkill = matchedSkill;
        _unknownTagId = null;
        _calmNotice = null;
        _stage = _NfcScanStage.knownCard;
      });
      _scheduleAutoOpen(matchedSkill);
      return;
    }

    setState(() {
      _pendingTagId = null;
      _matchedCard = null;
      _matchedSkill = null;
      _unknownTagId = normalizedTagId;
      _calmNotice = null;
      _stage = _NfcScanStage.unknownCard;
    });
  }

  void _scheduleAutoOpen(Skill skill) {
    _cancelAutoOpenTimer();
    _autoOpenTimer = Timer(widget.autoOpenDelay, () {
      if (!mounted || _stage != _NfcScanStage.knownCard) return;
      unawaited(_openMatchedSkill(skill));
    });
  }

  Future<void> _openMatchedSkill(Skill skill) async {
    if (_openingSkill || !mounted) return;
    _openingSkill = true;
    _cancelAutoOpenTimer();
    await _lifecycleBinding.stopScan();
    if (!mounted) return;

    if (widget.isChildMode) {
      context.pushReplacement(AppRoutes.childSkillPlayPath(skill.id));
    } else {
      final path = skill.cameraCheck
          ? AppRoutes.skillGuidedPath(skill.id)
          : AppRoutes.skillPlayPath(skill.id);
      context.pushReplacement(path);
    }
  }

  Future<void> _exitScreen() async {
    _cancelAutoOpenTimer();
    await _lifecycleBinding.stopScan();
    if (!mounted) return;

    if (widget.isChildMode) {
      context.go(AppRoutes.childHome);
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.caregiverHome);
    }
  }

  Future<void> _scanAnotherCard() async {
    _cancelAutoOpenTimer();
    setState(() {
      _pendingTagId = null;
      _matchedCard = null;
      _matchedSkill = null;
      _unknownTagId = null;
      _calmNotice = null;
      _openingSkill = false;
      _stage = _NfcScanStage.scanning;
    });
    await _initializeScan();
  }

  Future<void> _openLinkFlowForUnknownCard() async {
    if (widget.isChildMode) return;
    final tagId = _unknownTagId;
    if (tagId == null || tagId.isEmpty) return;

    _cancelAutoOpenTimer();
    await _lifecycleBinding.stopScan();
    if (!mounted) return;

    context.pushReplacement(AppRoutes.nfcCardsPath(tagId: tagId));
  }

  Future<void> _openNfcSettings() async {
    final launched = await ref.read(nfcServiceProvider).openNfcSettings();
    if (!mounted) return;
    if (!launched) {
      setState(() {
        _calmNotice =
            'تعذّر فتح إعدادات NFC من هنا، يمكنك فتحها يدويًا من إعدادات الجهاز.';
      });
    }
  }

  Future<void> _openManualSkillsList() async {
    _cancelAutoOpenTimer();
    await _lifecycleBinding.stopScan();
    if (!mounted) return;

    if (widget.isChildMode) {
      setState(() {
        _stage = _NfcScanStage.manualSkillsChild;
        _calmNotice = null;
      });
    } else {
      context.go(AppRoutes.skills);
    }
  }

  Future<void> _simulateCard() async {
    if (!kDebugMode) return;
    final simulator = ref.read(nfcDebugSimulatorProvider);
    if (simulator == null) return;

    if (_stage != _NfcScanStage.scanning) {
      setState(() {
        _pendingTagId = null;
        _matchedCard = null;
        _matchedSkill = null;
        _unknownTagId = null;
        _calmNotice = null;
        _stage = _NfcScanStage.scanning;
      });
    }

    if (!_lifecycleBinding.isScanning) {
      await _lifecycleBinding.startScan();
      await Future<void>.microtask(() {});
      if (!mounted) return;
    }

    if (!_lifecycleBinding.isScanning) return;
    simulator.emitTag(_simulatorController.text);
  }

  void _maybeResolvePendingTag(
    AsyncValue<List<NfcCard>> cardsAsync,
    AsyncValue<List<Skill>> skillsAsync,
  ) {
    final pending = _pendingTagId;
    if (pending == null || _stage != _NfcScanStage.resolvingTag) return;
    if (cardsAsync.isLoading || skillsAsync.isLoading) return;
    if (cardsAsync.hasError || skillsAsync.hasError) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _pendingTagId != pending ||
          _stage != _NfcScanStage.resolvingTag) {
        return;
      }
      _resolveTagWithData(
        pending,
        cards: cardsAsync.asData?.value ?? const <NfcCard>[],
        skills: skillsAsync.asData?.value ?? const <Skill>[],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final cardsAsync = ref.watch(nfcCardsStreamProvider);
    final skillsAsync = ref.watch(skillsStreamProvider);

    _maybeResolvePendingTag(cardsAsync, skillsAsync);

    final content = Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              child: _buildStageBody(
                context,
                cardsAsync: cardsAsync,
                skillsAsync: skillsAsync,
              ),
            ),
          ],
        ),
      ),
    );

    if (widget.isChildMode) {
      return PopScope(
        canPop: false,
        child: content,
      );
    }
    return content;
  }

  Widget _buildTopBar(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(AppSpacing.radiusInput);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.pageHorizontal,
        AppSpacing.sm,
        AppSpacing.pageHorizontal,
        AppSpacing.xs,
      ),
      child: Row(
        children: [
          Tooltip(
            message: 'رجوع',
            child: Material(
              key: const Key('nfc_scan_close_button'),
              color: palette.card,
              shape: RoundedRectangleBorder(
                borderRadius: radius,
                side: BorderSide(color: palette.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => unawaited(_exitScreen()),
                borderRadius: radius,
                child: SizedBox(
                  width: AppSpacing.minTouchTarget,
                  height: AppSpacing.minTouchTarget,
                  child: Icon(
                    widget.isChildMode
                        ? Icons.close_rounded
                        : Icons.arrow_back_rounded,
                    color: palette.ink,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              _stage == _NfcScanStage.manualSkillsChild
                  ? 'اختر مهارة'
                  : 'كارت NFC',
              style: textTheme.headlineSmall,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStageBody(
    BuildContext context, {
    required AsyncValue<List<NfcCard>> cardsAsync,
    required AsyncValue<List<Skill>> skillsAsync,
  }) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    if (_stage == _NfcScanStage.manualSkillsChild) {
      return _buildChildManualSkillsList(context, skillsAsync);
    }

    if (cardsAsync.hasError || skillsAsync.hasError) {
      return EmptyState(
        emoji: '💛',
        title: 'نحتاج لحظة لتجهيز الكروت',
        subtitle: 'اضغط للمحاولة من جديد.',
        actionLabel: 'إعادة المحاولة',
        onAction: () {
          ref.invalidate(nfcCardsStreamProvider);
          ref.invalidate(skillsStreamProvider);
        },
      );
    }

    // Never treat a card as unknown while the first snapshot hasn't arrived.
    if (cardsAsync.isLoading ||
        skillsAsync.isLoading ||
        _stage == _NfcScanStage.resolvingTag) {
      return Center(
        key: const Key('nfc_scan_loading_state'),
        child: Padding(
          padding: AppSpacing.pagePadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: palette.primary),
              const SizedBox(height: AppSpacing.md),
              Text(
                _stage == _NfcScanStage.resolvingTag
                    ? 'جارٍ التحقق من الكارت...'
                    : 'جارٍ تجهيز الكروت...',
                style: textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    if (_stage == _NfcScanStage.knownCard && _matchedSkill != null) {
      return _buildKnownCardView(context, _matchedSkill!, _matchedCard);
    }

    if (_stage == _NfcScanStage.unknownCard) {
      return _buildUnknownCardView(context);
    }

    final knownCards = cardsAsync.asData?.value ?? const <NfcCard>[];

    if (_availability == NfcAvailability.disabled) {
      return _buildNfcOffView(context, knownCards);
    }

    if (_availability == NfcAvailability.unsupported) {
      return _buildNfcUnsupportedView(context, knownCards);
    }

    return _buildScanningView(context, knownCards);
  }

  Widget _buildScanningView(BuildContext context, List<NfcCard> knownCards) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.md),
        const Center(child: NfcPulsingIcon()),
        const SizedBox(height: AppSpacing.md),
        Text(
          'ضع الكارت خلف الجهاز',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'سنفتح المهارة تلقائيًا',
          style: textTheme.bodyLarge?.copyWith(color: palette.mute),
          textAlign: TextAlign.center,
        ),
        if (_calmNotice != null) ...[
          const SizedBox(height: AppSpacing.md),
          AppCard(
            key: const Key('nfc_scan_notice_card'),
            backgroundColor: palette.sunSoft,
            borderColor: palette.sun,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _calmNotice!,
                  style: textTheme.bodyLarge?.copyWith(color: palette.sunInk),
                  textAlign: TextAlign.center,
                ),
                if (!_lifecycleBinding.isScanning) ...[
                  const SizedBox(height: AppSpacing.sm),
                  BigButton(
                    key: const Key('nfc_scan_retry_button'),
                    label: 'إعادة المحاولة',
                    variant: BigButtonVariant.primary,
                    onPressed: () => unawaited(_scanAnotherCard()),
                  ),
                ],
              ],
            ),
          ),
        ],
        if (kDebugMode) ...[
          const SizedBox(height: AppSpacing.lg),
          NfcDebugSimulatorSection(
            controller: _simulatorController,
            quickTagChips: knownCards,
            onSimulate: () => unawaited(_simulateCard()),
          ),
        ],
      ],
    );
  }

  Widget _buildKnownCardView(
    BuildContext context,
    Skill skill,
    NfcCard? card,
  ) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final categoryInfo = skillCategoryInfoFor(skill.category);
    final skillTitle = skill.title.isNotEmpty ? skill.title : 'المهارة';

    return ListView(
      key: const Key('nfc_scan_known_card_view'),
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.md),
        const Center(
          child: Text('✅', style: TextStyle(fontSize: 72)),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'تم التعرّف على الكارت',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.md),
        AppCard(
          backgroundColor: palette.card,
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            children: [
              Text(
                categoryInfo.emoji,
                key: const Key('nfc_known_skill_icon'),
                style: const TextStyle(fontSize: 52),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                skillTitle,
                key: const Key('nfc_known_skill_title'),
                style: textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              if (card != null &&
                  card.label.isNotEmpty &&
                  card.label != skillTitle) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  card.label,
                  style: textTheme.bodyMedium?.copyWith(color: palette.mute),
                  textAlign: TextAlign.center,
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        BigButton(
          key: const Key('nfc_open_matched_skill_button'),
          label: 'افتح المهارة',
          variant: BigButtonVariant.primary,
          onPressed: () => unawaited(_openMatchedSkill(skill)),
        ),
      ],
    );
  }

  Widget _buildUnknownCardView(BuildContext context) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      key: const Key('nfc_scan_unknown_card_view'),
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.lg),
        const Center(
          child: Text('💛', style: TextStyle(fontSize: 72)),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'هذا الكارت غير مرتبط بعد',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          widget.isChildMode
              ? 'يمكننا تجربة كارت آخر أو العودة ليومك.'
              : 'يمكنك ربط هذا الكارت بمهارة الآن أو تجربة كارت آخر.',
          style: textTheme.bodyLarge?.copyWith(color: palette.mute),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.lg),
        if (!widget.isChildMode) ...[
          BigButton(
            key: const Key('nfc_scan_link_card_button'),
            label: 'ربط هذا الكارت',
            emoji: '🏷️',
            variant: BigButtonVariant.primary,
            onPressed: () => unawaited(_openLinkFlowForUnknownCard()),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        BigButton(
          key: const Key('nfc_scan_try_another_button'),
          label: 'مسح كارت آخر',
          variant: widget.isChildMode
              ? BigButtonVariant.primary
              : BigButtonVariant.secondary,
          onPressed: () => unawaited(_scanAnotherCard()),
        ),
        const SizedBox(height: AppSpacing.sm),
        BigButton(
          key: const Key('nfc_scan_back_button'),
          label: 'رجوع',
          variant: BigButtonVariant.secondary,
          onPressed: () => unawaited(_exitScreen()),
        ),
      ],
    );
  }

  Widget _buildNfcOffView(BuildContext context, List<NfcCard> knownCards) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      key: const Key('nfc_scan_disabled_view'),
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.lg),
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
          'يمكنك تشغيلها من إعدادات الجهاز لبدء قراءة الكروت.',
          style: textTheme.bodyLarge?.copyWith(color: palette.mute),
          textAlign: TextAlign.center,
        ),
        if (_calmNotice != null) ...[
          const SizedBox(height: AppSpacing.md),
          AppCard(
            backgroundColor: palette.sunSoft,
            borderColor: palette.sun,
            child: Text(
              _calmNotice!,
              style: textTheme.bodyMedium?.copyWith(color: palette.sunInk),
              textAlign: TextAlign.center,
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        BigButton(
          key: const Key('nfc_scan_open_settings_button'),
          label: 'فتح إعدادات NFC',
          variant: BigButtonVariant.primary,
          onPressed: () => unawaited(_openNfcSettings()),
        ),
        const SizedBox(height: AppSpacing.sm),
        BigButton(
          key: const Key('nfc_scan_manual_skills_button'),
          label: 'اختيار مهارة يدويًا',
          variant: BigButtonVariant.secondary,
          onPressed: () => unawaited(_openManualSkillsList()),
        ),
        const SizedBox(height: AppSpacing.sm),
        BigButton(
          key: const Key('nfc_scan_back_button'),
          label: 'رجوع',
          variant: BigButtonVariant.secondary,
          onPressed: () => unawaited(_exitScreen()),
        ),
      ],
    );
  }

  Widget _buildNfcUnsupportedView(
    BuildContext context,
    List<NfcCard> knownCards,
  ) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return ListView(
      key: const Key('nfc_scan_unsupported_view'),
      padding: AppSpacing.pagePadding,
      children: [
        const SizedBox(height: AppSpacing.lg),
        const Center(
          child: Text('📚', style: TextStyle(fontSize: 64)),
        ),
        const SizedBox(height: AppSpacing.md),
        Text(
          'هذا الجهاز لا يدعم كروت NFC',
          style: textTheme.headlineSmall,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'يمكنك اختيار المهارة مباشرة من قائمة المهارات.',
          style: textTheme.bodyLarge?.copyWith(color: palette.mute),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSpacing.lg),
        BigButton(
          key: const Key('nfc_scan_manual_skills_button'),
          label: 'اختيار مهارة يدويًا',
          variant: BigButtonVariant.primary,
          onPressed: () => unawaited(_openManualSkillsList()),
        ),
        const SizedBox(height: AppSpacing.sm),
        BigButton(
          key: const Key('nfc_scan_back_button'),
          label: 'رجوع',
          variant: BigButtonVariant.secondary,
          onPressed: () => unawaited(_exitScreen()),
        ),
        if (kDebugMode) ...[
          const SizedBox(height: AppSpacing.lg),
          NfcDebugSimulatorSection(
            controller: _simulatorController,
            quickTagChips: knownCards,
            onSimulate: () => unawaited(_simulateCard()),
          ),
        ],
      ],
    );
  }

  /// Minimal child-safe manual skills list shown ONLY inside child mode when
  /// NFC is unsupported; opens skills strictly via the child skill route.
  Widget _buildChildManualSkillsList(
    BuildContext context,
    AsyncValue<List<Skill>> skillsAsync,
  ) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;

    return skillsAsync.when(
      loading: () => Center(
        child: CircularProgressIndicator(color: palette.primary),
      ),
      error: (_, _) => EmptyState(
        emoji: '💛',
        title: 'نحتاج لحظة لتجهيز المهارات',
        subtitle: 'اضغط للمحاولة من جديد.',
        actionLabel: 'إعادة المحاولة',
        onAction: () => ref.invalidate(skillsStreamProvider),
      ),
      data: (skills) {
        if (skills.isEmpty) {
          return EmptyState(
            emoji: '🌈',
            title: 'لا توجد مهارات متوفرة الآن',
            actionLabel: 'رجوع',
            onAction: () => unawaited(_exitScreen()),
          );
        }

        return ListView.separated(
          key: const Key('child_manual_skills_list'),
          padding: AppSpacing.pagePadding,
          itemCount: skills.length,
          separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
          itemBuilder: (context, index) {
            final skill = skills[index];
            final categoryInfo = skillCategoryInfoFor(skill.category);
            final title = skill.title.isNotEmpty ? skill.title : 'مهارة';

            return AppCard(
              key: Key('child_manual_skill_${skill.id}'),
              onTap: () => unawaited(_openMatchedSkill(skill)),
              borderRadius: AppSpacing.radiusButton,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: AppSpacing.minTouchTarget,
                ),
                child: Row(
                  children: [
                    Text(
                      categoryInfo.emoji,
                      style: const TextStyle(fontSize: 32),
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        title,
                        style: textTheme.titleMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Standalone skill runner inside child mode opened from an NFC card or the
/// child manual skills fallback.
///
/// Reuses [GuidedStepPlayerPage] (`cameraCheck == true`) or
/// [SkillVideoPlayerPage] (`cameraCheck == false`), keeps [PopScope] back
/// blocking intact, returns straight to child home on close/complete without
/// PIN, and never calls `markDone`.
class ChildStandaloneSkillPlayerPage extends ConsumerWidget {
  const ChildStandaloneSkillPlayerPage({
    super.key,
    required this.skillId,
  });

  final String skillId;

  void _returnToChildHome(BuildContext context) {
    context.go(AppRoutes.childHome);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.colors;
    final textTheme = Theme.of(context).textTheme;
    final skillAsync = ref.watch(skillByIdProvider(skillId));

    return PopScope(
      canPop: false,
      child: skillAsync.when(
        loading: () => Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: palette.primary),
                  const SizedBox(height: AppSpacing.md),
                  Text('جارٍ تجهيز المهارة...', style: textTheme.bodyLarge),
                ],
              ),
            ),
          ),
        ),
        error: (_, _) => Scaffold(
          backgroundColor: palette.background,
          body: SafeArea(
            child: EmptyState(
              emoji: '💛',
              title: 'نحتاج لحظة لتجهيز المهارة',
              subtitle: 'اضغط للمحاولة من جديد.',
              actionLabel: 'إعادة المحاولة',
              onAction: () => ref.invalidate(skillsStreamProvider),
            ),
          ),
        ),
        data: (skill) {
          if (skill == null) {
            return Scaffold(
              backgroundColor: palette.background,
              body: SafeArea(
                child: EmptyState(
                  emoji: '💛',
                  title: 'هذا الكارت غير مرتبط بعد',
                  actionLabel: 'رجوع',
                  onAction: () => _returnToChildHome(context),
                ),
              ),
            );
          }

          if (skill.cameraCheck) {
            return GuidedStepPlayerPage(
              key: ValueKey<String>('child_nfc_guided_${skill.id}'),
              skillId: skill.id,
              onExit: () => _returnToChildHome(context),
              onCompleted: () => _returnToChildHome(context),
            );
          }

          return SkillVideoPlayerPage(
            key: ValueKey<String>('child_nfc_video_${skill.id}'),
            skillId: skill.id,
            onExit: () => _returnToChildHome(context),
            onCompleted: () => _returnToChildHome(context),
          );
        },
      ),
    );
  }
}
