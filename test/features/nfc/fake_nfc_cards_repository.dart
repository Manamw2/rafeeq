import 'dart:async';

import 'package:rafeeq/features/nfc/data/nfc_card.dart';
import 'package:rafeeq/features/nfc/data/nfc_cards_repository.dart';
import 'package:rafeeq/features/nfc/data/nfc_service.dart';

/// In-memory [NfcCardsRepository] for unit and widget tests.
class FakeNfcCardsRepository implements NfcCardsRepository {
  FakeNfcCardsRepository({
    Map<String, List<NfcCard>>? initialByUid,
    this.delayFirstEmission = false,
    this.emitErrorOnWatch,
    this.upsertError,
    this.deleteError,
  }) {
    if (initialByUid != null) {
      for (final entry in initialByUid.entries) {
        final byId = <String, NfcCard>{};
        for (final card in entry.value) {
          final normalized = _normalize(card.tagId.isNotEmpty ? card.tagId : card.id);
          byId[normalized] = NfcCard(
            id: normalized,
            tagId: normalized,
            skillId: card.skillId.trim(),
            label: card.label.trim(),
          );
        }
        _store[entry.key] = byId;
      }
    }
  }

  final Map<String, Map<String, NfcCard>> _store =
      <String, Map<String, NfcCard>>{};
  final Map<String, StreamController<List<NfcCard>>> _controllers =
      <String, StreamController<List<NfcCard>>>{};

  bool delayFirstEmission;
  Object? emitErrorOnWatch;
  Object? upsertError;
  Object? deleteError;

  int watchCalls = 0;
  int upsertCalls = 0;
  int deleteCalls = 0;

  String _normalize(String raw) {
    return normalizeNfcTagIdString(raw) ?? raw.trim().toUpperCase();
  }

  List<NfcCard> _sortedCardsFor(String uid) {
    final map = _store[uid];
    if (map == null) return const <NfcCard>[];
    final list = map.values.toList(growable: false)
      ..sort((a, b) {
        final labelCompare = a.label.compareTo(b.label);
        if (labelCompare != 0) return labelCompare;
        return a.tagId.compareTo(b.tagId);
      });
    return List<NfcCard>.unmodifiable(list);
  }

  List<NfcCard> cardsFor(String uid) => _sortedCardsFor(uid);

  StreamController<List<NfcCard>> _controllerFor(String uid) {
    return _controllers.putIfAbsent(
      uid,
      () => StreamController<List<NfcCard>>.broadcast(),
    );
  }

  /// Manually flushes the current snapshot for [uid] (used when
  /// [delayFirstEmission] is `true`).
  void emitCurrentFor(String uid) {
    final controller = _controllers[uid];
    if (controller != null && !controller.isClosed) {
      controller.add(_sortedCardsFor(uid));
    }
  }

  @override
  Stream<List<NfcCard>> watchCards(String uid) {
    watchCalls++;
    final controller = _controllerFor(uid);
    return Stream<List<NfcCard>>.multi((multi) {
      if (emitErrorOnWatch != null) {
        multi.addError(emitErrorOnWatch!);
        return;
      }
      if (!delayFirstEmission) {
        multi.add(_sortedCardsFor(uid));
      }
      final sub = controller.stream.listen(
        multi.add,
        onError: multi.addError,
        onDone: multi.close,
      );
      multi.onCancel = sub.cancel;
    });
  }

  @override
  Future<void> upsertCard(String uid, NfcCard card) async {
    upsertCalls++;
    if (upsertError != null) {
      throw upsertError!;
    }
    final normalized = _normalize(card.tagId.isNotEmpty ? card.tagId : card.id);
    if (normalized.isEmpty) return;

    final map = _store.putIfAbsent(uid, () => <String, NfcCard>{});
    map[normalized] = NfcCard(
      id: normalized,
      tagId: normalized,
      skillId: card.skillId.trim(),
      label: card.label.trim(),
    );
    emitCurrentFor(uid);
  }

  @override
  Future<void> deleteCard(String uid, String tagId) async {
    deleteCalls++;
    if (deleteError != null) {
      throw deleteError!;
    }
    final normalized = _normalize(tagId);
    _store[uid]?.remove(normalized);
    emitCurrentFor(uid);
  }

  void dispose() {
    for (final controller in _controllers.values) {
      controller.close();
    }
    _controllers.clear();
  }
}
