import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rafeeq/app.dart';
import 'package:rafeeq/core/router/app_router.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';
import 'package:rafeeq/features/auth/state/auth_providers.dart';
import 'package:rafeeq/features/child_home/state/child_schedule_providers.dart';
import 'package:rafeeq/features/children/data/child_profile.dart';
import 'package:rafeeq/features/children/state/children_providers.dart';
import 'package:rafeeq/features/guided/data/camera_permission_service.dart';
import 'package:rafeeq/features/guided/data/camera_service.dart';
import 'package:rafeeq/features/guided/state/camera_providers.dart';
import 'package:rafeeq/features/nfc/data/nfc_card.dart';
import 'package:rafeeq/features/nfc/data/nfc_service.dart';
import 'package:rafeeq/features/nfc/state/nfc_providers.dart';
import 'package:rafeeq/features/parent_pin/data/device_binding_storage.dart';
import 'package:rafeeq/features/parent_pin/data/pin_hasher.dart';
import 'package:rafeeq/features/parent_pin/state/parent_pin_providers.dart';
import 'package:rafeeq/features/schedule/state/schedule_providers.dart';
import 'package:rafeeq/features/skills/data/skill.dart';
import 'package:rafeeq/features/skills/state/skills_providers.dart';
import 'package:rafeeq/features/skills/ui/skill_video_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../auth/fake_auth_repository.dart';
import '../child_home/fake_completions_repository.dart';
import '../children/fake_children_repository.dart';
import '../parent_pin/fake_parent_pin_repository.dart';
import '../schedule/fake_schedule_repository.dart';
import '../skills/fake_skills_repository.dart';
import '../skills/skill_video_player_test.dart';
import 'fake_nfc_cards_repository.dart';

const List<Skill> _sampleSkills = <Skill>[
  Skill(
    id: 'bed',
    category: SkillCategories.independence,
    title: 'ترتيب السرير',
    thumbnail: '',
    cameraCheck: true,
    steps: <SkillStep>[
      SkillStep(
        text: 'شدّ الملاءة على السرير',
        videoUrl: 'asset:assets/videos/bed_1.mp4',
        checkPrompt: '',
      ),
    ],
  ),
  Skill(
    id: 'greet',
    category: SkillCategories.social,
    title: 'إلقاء السلام',
    thumbnail: '',
    cameraCheck: false,
    steps: <SkillStep>[
      SkillStep(
        text: 'ألقِ السلام بابتسامة',
        videoUrl: 'asset:assets/videos/greet_1.mp4',
        checkPrompt: '',
      ),
    ],
  ),
];

const List<ChildProfile> _twoChildren = <ChildProfile>[
  ChildProfile(id: 'c1', name: 'سارة', age: 7, avatar: '👧'),
  ChildProfile(id: 'c2', name: 'يوسف', age: 9, avatar: '👦'),
];

class _Harness {
  _Harness({
    required this.container,
    required this.nfcService,
    required this.cardsRepo,
    required this.completionsRepo,
    required this.skillsRepo,
  });

  final ProviderContainer container;
  final FakeNfcService nfcService;
  final FakeNfcCardsRepository cardsRepo;
  final FakeCompletionsRepository completionsRepo;
  final FakeSkillsRepository skillsRepo;
}

Future<_Harness> _pumpApp(
  WidgetTester tester, {
  FakeNfcService? nfcService,
  FakeNfcCardsRepository? cardsRepo,
  List<Skill> skills = _sampleSkills,
  Map<String, Object> initialPrefs = const <String, Object>{},
  bool enterChildModeDirectly = false,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = const Size(412, 915);
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });

  final prefs = <String, Object>{...initialPrefs};
  if (enterChildModeDirectly) {
    prefs[kChildModeActiveKey] = true;
    prefs[kDeviceChildIdKey] = 'c1';
    prefs[kDeviceChildUidKey] = 'u1';
    prefs[kSelectedChildIdKey] = 'c1';
  }
  SharedPreferences.setMockInitialValues(prefs);

  final fakeAuth = FakeAuthRepository(
    initialUser: const AuthUser(uid: 'u1', email: 'mama@example.com'),
  );
  final fakeChildren = FakeChildrenRepository(
    initialByUid: const <String, List<ChildProfile>>{'u1': _twoChildren},
  );
  final hasher = PinHasher(iterations: 100);
  final fakePin = FakeParentPinRepository(
    initialHashes: <String, String>{'u1': hasher.hashPin('1234')},
  );
  final fakeSchedule = FakeScheduleRepository();
  final fakeCompletions = FakeCompletionsRepository();
  final fakeSkills = FakeSkillsRepository(initialSkills: skills);
  final fakeCards = cardsRepo ?? FakeNfcCardsRepository();
  final fakeNfc = nfcService ?? FakeNfcService();

  addTearDown(() {
    fakeAuth.dispose();
    fakeChildren.dispose();
    fakePin.dispose();
    fakeSchedule.dispose();
    fakeCompletions.dispose();
    fakeSkills.dispose();
    fakeCards.dispose();
  });

  final container = ProviderContainer(
    overrides: [
      authRepositoryProvider.overrideWithValue(fakeAuth),
      childrenRepositoryProvider.overrideWithValue(fakeChildren),
      parentPinRepositoryProvider.overrideWithValue(fakePin),
      pinHasherProvider.overrideWithValue(hasher),
      scheduleRepositoryProvider.overrideWithValue(fakeSchedule),
      completionsRepositoryProvider.overrideWithValue(fakeCompletions),
      skillsRepositoryProvider.overrideWithValue(fakeSkills),
      nfcCardsRepositoryProvider.overrideWithValue(fakeCards),
      nfcServiceProvider.overrideWithValue(fakeNfc),
      skillVideoControllerFactoryProvider.overrideWithValue(
        (source) => FakeSkillVideoController(source: source),
      ),
      screenWakeLockProvider.overrideWithValue(FakeScreenWakeLock()),
      cameraServiceProvider.overrideWithValue(FakeCameraService()),
      cameraPermissionServiceProvider.overrideWithValue(
        FakeCameraPermissionService(
          currentStatus: CameraPermissionStatus.granted,
          requestResult: CameraPermissionStatus.granted,
        ),
      ),
    ],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const RafeeqApp(),
    ),
  );
  await tester.pumpAndSettle();

  return _Harness(
    container: container,
    nfcService: fakeNfc,
    cardsRepo: fakeCards,
    completionsRepo: fakeCompletions,
    skillsRepo: fakeSkills,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('NfcCard model & repository', () {
    test('fromMap and toMap use exact PROJECT.md fields and handle missing data defensively', () {
      const card = NfcCard(
        id: '04A2243B6C5E80',
        tagId: '04A2243B6C5E80',
        skillId: 'bed',
        label: 'الكارت الأزرق',
      );
      expect(card.toMap(), <String, dynamic>{
        'tagId': '04A2243B6C5E80',
        'skillId': 'bed',
        'label': 'الكارت الأزرق',
      });

      final parsed = NfcCard.fromMap('04:a2:24:3b:6c:5e:80', card.toMap());
      expect(parsed, card);

      // Defensive parsing for null / malformed maps.
      final fromNull = NfcCard.fromMap('04a2', null);
      expect(fromNull.id, '04A2');
      expect(fromNull.tagId, '04A2');
      expect(fromNull.skillId, '');
      expect(fromNull.label, '');

      final fromMalformed = NfcCard.fromMap('04a2', <String, dynamic>{
        'tagId': 123,
        'skillId': null,
        'label': 456,
      });
      expect(fromMalformed.tagId, '04A2');
      expect(fromMalformed.skillId, '');
      expect(fromMalformed.label, '');
    });

    test('FakeNfcCardsRepository upserts by normalized tagId without duplicates and deletes cleanly', () async {
      final repo = FakeNfcCardsRepository();
      addTearDown(repo.dispose);

      await repo.upsertCard(
        'u1',
        NfcCard.normalized(
          tagId: '04:a2:24:3b:6c:5e:80',
          skillId: 'bed',
          label: 'الأزرق',
        ),
      );
      await repo.upsertCard(
        'u1',
        NfcCard.normalized(
          tagId: '04A2243B6C5E80',
          skillId: 'greet',
          label: 'الأخضر',
        ),
      );

      final stored = repo.cardsFor('u1');
      expect(stored.length, 1);
      expect(stored.first.id, '04A2243B6C5E80');
      expect(stored.first.skillId, 'greet');
      expect(stored.first.label, 'الأخضر');

      await repo.deleteCard('u1', '04:a2:24:3b:6c:5e:80');
      expect(repo.cardsFor('u1'), isEmpty);
    });
  });

  group('NfcScanPage flows', () {
    testWidgets(
      'known card opens guided player when cameraCheck=true and plain player when cameraCheck=false without markDone, and stops scan',
      (tester) async {
        final cardsRepo = FakeNfcCardsRepository(
          initialByUid: const <String, List<NfcCard>>{
            'u1': <NfcCard>[
              NfcCard(
                id: '04A2243B6C5E80',
                tagId: '04A2243B6C5E80',
                skillId: 'bed',
                label: 'كارت السرير',
              ),
              NfcCard(
                id: '11223344',
                tagId: '11223344',
                skillId: 'greet',
                label: 'كارت السلام',
              ),
            ],
          },
        );
        final h = await _pumpApp(
          tester,
          cardsRepo: cardsRepo,
          enterChildModeDirectly: true,
        );

        // Child home shows one big 56px+ "كارت" button and opens scan with no PIN.
        final cardBtn = find.byKey(const Key('child_home_nfc_button'));
        expect(cardBtn, findsOneWidget);
        expect(tester.getSize(cardBtn).height, greaterThanOrEqualTo(56));
        await tester.tap(cardBtn);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        expect(find.text('ضع الكارت خلف الجهاز'), findsOneWidget);
        expect(find.text('رمز المشرف'), findsNothing);
        expect(h.nfcService.isScanning, isTrue);

        // Scan guided skill card -> confirmation -> auto-opens GuidedStepPlayerPage.
        h.nfcService.emitRawTagBytes(
          const [0x04, 0xA2, 0x24, 0x3B, 0x6C, 0x5E, 0x80],
        );
        await tester.pump();
        expect(find.text('تم التعرّف على الكارت'), findsOneWidget);
        expect(find.text('ترتيب السرير'), findsOneWidget);
        expect(find.byKey(const Key('nfc_known_skill_icon')), findsOneWidget);
        expect(h.nfcService.isScanning, isFalse);

        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('guided_ready_button')), findsOneWidget);
        expect(h.nfcService.isScanning, isFalse);

        // Close button returns straight to child home without PIN or markDone.
        await tester.tap(find.byTooltip('رجوع'));
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(h.completionsRepo.markDoneCalls, 0);
        expect(h.nfcService.isScanning, isFalse);

        // Scan plain video skill card -> opens SkillVideoPlayerPage, done returns to child home without markDone.
        await tester.tap(find.byKey(const Key('child_home_nfc_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        h.nfcService.emitRawTagBytes(const [0x11, 0x22, 0x33, 0x44]);
        await tester.pump();
        expect(find.text('تم التعرّف على الكارت'), findsOneWidget);
        expect(find.text('إلقاء السلام'), findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('video_done_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('video_done_button')));
        await tester.pumpAndSettle();

        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(h.completionsRepo.markDoneCalls, 0);
        expect(h.nfcService.isScanning, isFalse);
      },
    );

    testWidgets(
      'shows calm loading while cards stream has not emitted first snapshot and resolves known card once loaded',
      (tester) async {
        final cardsRepo = FakeNfcCardsRepository(
          delayFirstEmission: true,
          initialByUid: const <String, List<NfcCard>>{
            'u1': <NfcCard>[
              NfcCard(
                id: '04A2243B6C5E80',
                tagId: '04A2243B6C5E80',
                skillId: 'greet',
                label: 'كارت السلام',
              ),
            ],
          },
        );
        final h = await _pumpApp(
          tester,
          cardsRepo: cardsRepo,
          enterChildModeDirectly: true,
        );

        await tester.tap(find.byKey(const Key('child_home_nfc_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Cards stream hasn't emitted yet -> calm loading, never unknown.
        expect(find.byKey(const Key('nfc_scan_loading_state')), findsOneWidget);
        expect(find.text('هذا الكارت غير مرتبط بعد'), findsNothing);

        // Even if a tag is tapped during initial load, hold until cards load.
        h.nfcService.emitRawTagBytes(
          const [0x04, 0xA2, 0x24, 0x3B, 0x6C, 0x5E, 0x80],
        );
        await tester.pump();
        expect(find.text('هذا الكارت غير مرتبط بعد'), findsNothing);
        expect(find.byKey(const Key('nfc_scan_loading_state')), findsOneWidget);

        // Emit first snapshot -> resolves as known card!
        cardsRepo.emitCurrentFor('u1');
        await tester.pump();
        await tester.pump();

        expect(find.text('تم التعرّف على الكارت'), findsOneWidget);
        expect(find.text('إلقاء السلام'), findsOneWidget);

        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('video_done_button')), findsOneWidget);
      },
    );

    testWidgets(
      'unknown card and deleted skill show gentle message; caregiver sees link button with pre-filled tagId, child does not',
      (tester) async {
        final cardsRepo = FakeNfcCardsRepository(
          initialByUid: const <String, List<NfcCard>>{
            'u1': <NfcCard>[
              NfcCard(
                id: 'DEAD0001',
                tagId: 'DEAD0001',
                skillId: 'deleted_skill_id',
                label: 'مهارة محذوفة',
              ),
            ],
          },
        );
        final h = await _pumpApp(tester, cardsRepo: cardsRepo);

        // Pick child -> Caregiver Home -> open scan screen via "مسح كارت NFC".
        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('caregiver_home_nfc_scan_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        // Scan card linked to a deleted skill -> same gentle unknown-card message.
        h.nfcService.emitRawTagBytes(const [0xDE, 0xAD, 0x00, 0x01]);
        await tester.pump();
        expect(find.text('هذا الكارت غير مرتبط بعد'), findsOneWidget);
        expect(find.byKey(const Key('nfc_scan_link_card_button')), findsOneWidget);

        // Try another -> scan truly unknown card -> tap "ربط هذا الكارت" -> pre-filled in NfcCardsPage.
        await tester.tap(find.byKey(const Key('nfc_scan_try_another_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));

        h.nfcService.emitRawTagBytes(const [0xAA, 0xBB, 0xCC, 0xDD]);
        await tester.pump();
        expect(find.text('هذا الكارت غير مرتبط بعد'), findsOneWidget);

        await tester.tap(find.byKey(const Key('nfc_scan_link_card_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('nfc_link_form')), findsOneWidget);
        expect(find.text('AABBCCDD'), findsOneWidget);
        expect(h.nfcService.isScanning, isFalse);
      },
    );

    testWidgets(
      'NFC off offers openNfcSettings() and NFC unsupported offers manual skills list (caregiver -> library, child -> child-safe list)',
      (tester) async {
        // 1) Caregiver mode: NFC off
        final nfcOff = FakeNfcService(
          currentAvailability: NfcAvailability.disabled,
          openSettingsResult: true,
        );
        final h1 = await _pumpApp(tester, nfcService: nfcOff);
        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('caregiver_home_nfc_scan_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('nfc_scan_disabled_view')), findsOneWidget);
        await tester.tap(find.byKey(const Key('nfc_scan_open_settings_button')));
        await tester.pumpAndSettle();
        expect(h1.nfcService.openSettingsCalls, 1);

        // Leave scan screen.
        await tester.tap(find.byKey(const Key('nfc_scan_back_button')));
        await tester.pumpAndSettle();

        // Switch availability to unsupported in caregiver mode -> manual skills button opens library.
        h1.nfcService.currentAvailability = NfcAvailability.unsupported;
        await tester.tap(find.byKey(const Key('caregiver_home_nfc_scan_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('nfc_scan_unsupported_view')),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const Key('nfc_scan_manual_skills_button')));
        await tester.pumpAndSettle();
        expect(find.text('مكتبة المهارات'), findsWidgets);

        // 2) Child mode: NFC unsupported -> child-safe manual skills list + debug simulator works.
        final noopNfc = FakeNfcService(
          currentAvailability: NfcAvailability.unsupported,
        );
        final cardsRepo = FakeNfcCardsRepository(
          initialByUid: const <String, List<NfcCard>>{
            'u1': <NfcCard>[
              NfcCard(
                id: '04A2243B6C5E80',
                tagId: '04A2243B6C5E80',
                skillId: 'greet',
                label: 'كارت السلام',
              ),
            ],
          },
        );
        await _pumpApp(
          tester,
          nfcService: noopNfc,
          cardsRepo: cardsRepo,
          enterChildModeDirectly: true,
        );

        await tester.tap(find.byKey(const Key('child_home_nfc_button')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('nfc_scan_unsupported_view')),
          findsOneWidget,
        );

        // Debug simulator works on scan screen even when NFC is unsupported!
        final listScrollable = find.byType(Scrollable).first;
        await tester.scrollUntilVisible(
          find.byKey(const Key('nfc_simulator_emit_button')),
          200,
          scrollable: listScrollable,
        );
        await tester.tap(find.byKey(const Key('nfc_simulator_emit_button')));
        await tester.pump();
        await tester.pump();
        expect(find.text('تم التعرّف على الكارت'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('video_done_button')), findsOneWidget);
        await tester.tap(find.byKey(const Key('video_done_button')));
        await tester.pumpAndSettle();

        // Manual skills list in child mode stays inside child mode (no bottom nav).
        await tester.tap(find.byKey(const Key('child_home_nfc_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nfc_scan_manual_skills_button')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('child_manual_skills_list')), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        await tester.tap(find.byKey(const Key('child_manual_skill_greet')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('video_done_button')), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
      },
    );

    testWidgets(
      'same card works identically across different selected children because cards belong to the account',
      (tester) async {
        final cardsRepo = FakeNfcCardsRepository(
          initialByUid: const <String, List<NfcCard>>{
            'u1': <NfcCard>[
              NfcCard(
                id: '04A2243B6C5E80',
                tagId: '04A2243B6C5E80',
                skillId: 'greet',
                label: 'كارت السلام',
              ),
            ],
          },
        );
        final h = await _pumpApp(tester, cardsRepo: cardsRepo);

        // Select Child 1 (سارة) -> scan card -> opens إلقاء السلام.
        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();
        expect(h.container.read(selectedChildIdProvider), 'c1');

        await tester.tap(find.byKey(const Key('caregiver_home_nfc_scan_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        h.nfcService.emitRawTagBytes(
          const [0x04, 0xA2, 0x24, 0x3B, 0x6C, 0x5E, 0x80],
        );
        await tester.pump();
        expect(find.text('تم التعرّف على الكارت'), findsOneWidget);
        expect(find.text('إلقاء السلام'), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('video_done_button')));
        await tester.pumpAndSettle();

        // Switch to Child 2 (يوسف) -> exact same card works identically!
        await tester.tap(find.text('تبديل الطفل'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('يوسف'));
        await tester.pumpAndSettle();
        expect(h.container.read(selectedChildIdProvider), 'c2');

        await tester.tap(find.byKey(const Key('caregiver_home_nfc_scan_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        h.nfcService.emitRawTagBytes(
          const [0x04, 0xA2, 0x24, 0x3B, 0x6C, 0x5E, 0x80],
        );
        await tester.pump();
        expect(find.text('تم التعرّف على الكارت'), findsOneWidget);
        expect(find.text('إلقاء السلام'), findsOneWidget);
      },
    );

    testWidgets(
      'child mode cannot leave via scan screen, blocks caregiver NFC routes by deep link and restart, and stops scan on leave',
      (tester) async {
        final h = await _pumpApp(tester, enterChildModeDirectly: true);

        // Open child scan screen.
        await tester.tap(find.byKey(const Key('child_home_nfc_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(h.nfcService.isScanning, isTrue);

        // Unknown card in child mode has NO caregiver "ربط هذا الكارت" button.
        h.nfcService.emitRawTagBytes(const [0x99, 0x88, 0x77, 0x66]);
        await tester.pump();
        expect(find.text('هذا الكارت غير مرتبط بعد'), findsOneWidget);
        expect(find.byKey(const Key('nfc_scan_link_card_button')), findsNothing);
        expect(h.nfcService.isScanning, isFalse);

        // Back button returns to child home without PIN.
        await tester.tap(find.byKey(const Key('nfc_scan_back_button')));
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.text('رمز المشرف'), findsNothing);

        // Re-open scan screen and verify leaving via close button stops scanning.
        await tester.tap(find.byKey(const Key('child_home_nfc_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(h.nfcService.isScanning, isTrue);

        await tester.tap(find.byKey(const Key('nfc_scan_close_button')));
        await tester.pumpAndSettle();
        expect(h.nfcService.isScanning, isFalse);
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);

        // Deep linking to caregiver NFC scan or caregiver cards page is blocked in child mode.
        final router = h.container.read(appRouterProvider);
        router.go(AppRoutes.caregiverNfcScan);
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        router.go(AppRoutes.nfcCards);
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.text('ربط كروت NFC'), findsNothing);

        router.go(AppRoutes.nfcCardsPath(tagId: '04A2243B6C5E80'));
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        expect(find.byKey(const Key('nfc_link_form')), findsNothing);

        // Verify route guard directly for restart / deep-link safety.
        expect(AppRoutes.isChildRoute(AppRoutes.childNfcScan), isTrue);
        expect(AppRoutes.isChildRoute(AppRoutes.childSkillPlayPath('bed')), isTrue);
        expect(AppRoutes.isChildRoute(AppRoutes.caregiverNfcScan), isFalse);
        expect(AppRoutes.isChildRoute(AppRoutes.nfcCards), isFalse);

        // App restart while child mode persisted stays in child mode and blocks caregiver NFC routes.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();

        final restarted = await _pumpApp(tester, enterChildModeDirectly: true);
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        restarted.container.read(appRouterProvider).go(AppRoutes.caregiverNfcScan);
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
        restarted.container.read(appRouterProvider).go(AppRoutes.nfcCards);
        await tester.pumpAndSettle();
        expect(find.text('مرحبًا يا سارة 🌈'), findsOneWidget);
      },
    );
  });

  group('Caregiver NfcCardsPage link flow', () {
    testWidgets(
      'supports error+retry, empty state, new card via simulator (unsupported hardware), validation, existing card change skill, deleted skill safety, and unlink dialog',
      (tester) async {
        final cardsRepo = FakeNfcCardsRepository(
          emitErrorOnWatch: StateError('offline'),
        );
        final nfcService = FakeNfcService(
          currentAvailability: NfcAvailability.unsupported,
        );
        final h = await _pumpApp(
          tester,
          cardsRepo: cardsRepo,
          nfcService: nfcService,
        );

        // Enter Caregiver -> Settings -> "ربط كروت NFC".
        await tester.tap(find.text('سارة'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('الإعدادات'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings_nfc_cards_button')));
        await tester.pumpAndSettle();

        // Error state with retry.
        expect(find.byKey(const Key('nfc_cards_error')), findsOneWidget);
        cardsRepo.emitErrorOnWatch = null;
        await tester.tap(find.text('إعادة المحاولة'));
        await tester.pumpAndSettle();

        // Empty state -> tap "إضافة كارت".
        expect(find.byKey(const Key('nfc_cards_empty')), findsOneWidget);
        await tester.tap(find.text('إضافة كارت'));
        await tester.pumpAndSettle();

        // Scan step has debug simulator working even with unsupported hardware!
        expect(find.byKey(const Key('nfc_link_scan_step')), findsOneWidget);
        await tester.tap(find.byKey(const Key('nfc_simulator_emit_button')));
        await tester.pumpAndSettle();

        // Form opened with normalized default tagId.
        expect(find.byKey(const Key('nfc_link_form')), findsOneWidget);
        expect(find.text('04A2243B6C5E80'), findsOneWidget);

        // Validation: missing skill.
        await tester.tap(find.byKey(const Key('nfc_link_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('اختر مهارة لربطها بالكارت.'), findsOneWidget);

        // Select skill -> label defaults to skill title.
        await tester.tap(find.byKey(const Key('nfc_link_skill_option_bed')));
        await tester.pumpAndSettle();
        final labelField = tester.widget<TextField>(
          find.byKey(const Key('nfc_link_label_field')),
        );
        expect(labelField.controller?.text, 'ترتيب السرير');

        // Validation: clearing label triggers short Arabic label validation.
        await tester.enterText(find.byKey(const Key('nfc_link_label_field')), '   ');
        await tester.tap(find.byKey(const Key('nfc_link_save_button')));
        await tester.pumpAndSettle();
        expect(find.text('أدخل اسمًا قصيرًا للكارت.'), findsOneWidget);

        // Enter label and save -> returns to list showing the linked card.
        await tester.enterText(
          find.byKey(const Key('nfc_link_label_field')),
          'الكارت الأزرق',
        );
        await tester.tap(find.byKey(const Key('nfc_link_save_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('nfc_card_tile_04A2243B6C5E80')), findsOneWidget);
        expect(find.text('الكارت الأزرق'), findsOneWidget);
        expect(find.text('ترتيب السرير'), findsOneWidget);

        // Seed a card for a deleted skill -> renders safely without crashing!
        await cardsRepo.upsertCard(
          'u1',
          const NfcCard(
            id: 'DEAD9999',
            tagId: 'DEAD9999',
            skillId: 'missing_skill',
            label: 'كارت قديم',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfc_card_tile_DEAD9999')), findsOneWidget);
        expect(find.text('مهارة غير متوفرة حاليًا'), findsOneWidget);

        // Scan an ALREADY LINKED card -> shows current skill & offers "تغيير المهارة".
        await tester.tap(find.byKey(const Key('nfc_cards_add_button')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nfc_simulator_emit_button')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('nfc_existing_card_notice')), findsOneWidget);
        expect(
          find.text('المهارة الحالية: ترتيب السرير'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const Key('nfc_link_change_skill_button')));
        await tester.pumpAndSettle();

        // Change linked skill to 'greet' and save.
        await tester.tap(find.byKey(const Key('nfc_link_skill_option_greet')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nfc_link_save_button')));
        await tester.pumpAndSettle();

        expect(find.text('إلقاء السلام'), findsOneWidget);
        expect(
          h.cardsRepo.cardsFor('u1').where((c) => c.tagId == '04A2243B6C5E80').single.skillId,
          'greet',
        );

        // Unlink via delete button + confirmation dialog.
        await tester.tap(find.byKey(const Key('nfc_card_delete_04A2243B6C5E80')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfc_card_delete_dialog')), findsOneWidget);

        // Cancel keeps the card.
        await tester.tap(find.byKey(const Key('nfc_card_delete_cancel')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfc_card_tile_04A2243B6C5E80')), findsOneWidget);

        // Confirm deletes the card.
        await tester.tap(find.byKey(const Key('nfc_card_delete_04A2243B6C5E80')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('nfc_card_delete_confirm')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nfc_card_tile_04A2243B6C5E80')), findsNothing);
      },
    );
  });
}
