import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_provider.dart';
import '../../children/state/children_providers.dart';
import '../data/nfc_card.dart';
import '../data/nfc_cards_repository.dart';
import '../data/nfc_service.dart';

final nfcServiceProvider = Provider<NfcService>((ref) {
  final service = createPlatformNfcService();
  ref.onDispose(() {
    unawaited(service.stopScan());
  });
  return service;
});

/// Debug-only card simulator shared by the NFC debug page, scan screen, and
/// caregiver link screen. Always returns `null` outside [kDebugMode].
final nfcDebugSimulatorProvider = Provider<NfcDebugSimulator?>((ref) {
  if (!kDebugMode) return null;
  final service = ref.watch(nfcServiceProvider);
  return NfcDebugSimulator(service);
});

final nfcCardsRepositoryProvider = Provider<NfcCardsRepository>((ref) {
  return FirestoreNfcCardsRepository(ref.watch(firestoreProvider));
});

/// Watches all NFC cards belonging to the signed-in parent account at
/// `users/{uid}/cards`. Intentionally independent of the selected or bound child.
final nfcCardsStreamProvider = StreamProvider<List<NfcCard>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null || uid.isEmpty) {
    return Stream.value(const <NfcCard>[]);
  }
  return ref.watch(nfcCardsRepositoryProvider).watchCards(uid);
});

/// Looks up a single account card by normalized [tagId], preserving loading and
/// error states so scans are never misclassified before cards finish loading.
final nfcCardByTagIdProvider =
    Provider.family<AsyncValue<NfcCard?>, String>((ref, tagId) {
  final normalized =
      normalizeNfcTagIdString(tagId) ?? tagId.trim().toUpperCase();
  final cardsAsync = ref.watch(nfcCardsStreamProvider);
  return cardsAsync.whenData((cards) {
    if (normalized.isEmpty) return null;
    for (final card in cards) {
      if (card.tagId == normalized || card.id == normalized) {
        return card;
      }
    }
    return null;
  });
});

class NfcCardsController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  String? _requireUid() => ref.read(currentUidProvider);

  Future<bool> upsertCard(NfcCard card) async {
    final uid = _requireUid();
    if (uid == null || uid.isEmpty) return false;

    state = const AsyncLoading();
    try {
      await ref.read(nfcCardsRepositoryProvider).upsertCard(uid, card);
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return true;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return false;
    }
  }

  Future<bool> deleteCard(String tagId) async {
    final uid = _requireUid();
    if (uid == null || uid.isEmpty) return false;

    state = const AsyncLoading();
    try {
      await ref.read(nfcCardsRepositoryProvider).deleteCard(uid, tagId);
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return true;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return false;
    }
  }
}

final nfcCardsControllerProvider =
    NotifierProvider<NfcCardsController, AsyncValue<void>>(
  NfcCardsController.new,
);
