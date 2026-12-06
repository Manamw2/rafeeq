import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_provider.dart';
import '../../auth/state/auth_providers.dart';
import '../../children/state/children_providers.dart';
import '../data/parent_pin_repository.dart';
import '../data/pin_hasher.dart';

final pinHasherProvider = Provider<PinHasher>((ref) {
  return PinHasher();
});

final parentPinRepositoryProvider = Provider<ParentPinRepository>((ref) {
  return FirestoreParentPinRepository(ref.watch(firestoreProvider));
});

final parentPinHashProvider = StreamProvider<String?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) {
    return Stream.value(null);
  }
  return ref.watch(parentPinRepositoryProvider).watchPinHash(uid);
});

final hasParentPinProvider = Provider<bool?>((ref) {
  final pinHashAsync = ref.watch(parentPinHashProvider);
  return pinHashAsync.when(
    data: (hash) => hash != null && hash.isNotEmpty,
    loading: () => null,
    error: (_, _) => null,
  );
});

class ChildModeNotifier extends Notifier<bool> {
  @override
  bool build() {
    // Reset child mode whenever auth user signs out or changes.
    ref.watch(currentUidProvider);
    return false;
  }

  void enterChildMode() {
    state = true;
  }

  void exitChildMode() {
    state = false;
  }
}

final childModeProvider = NotifierProvider<ChildModeNotifier, bool>(
  ChildModeNotifier.new,
);

class ParentPinController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<bool> hasPin() async {
    final cached = ref.read(hasParentPinProvider);
    if (cached != null) return cached;

    final uid = ref.read(currentUidProvider);
    if (uid == null) return false;

    final hash = await ref.read(parentPinRepositoryProvider).getPinHash(uid);
    return hash != null && hash.isNotEmpty;
  }

  Future<bool> saveNewPin(String pin) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null || !PinHasher.isValidPin(pin)) {
      return false;
    }

    state = const AsyncLoading();
    try {
      final hash = ref.read(pinHasherProvider).hashPin(pin);
      final email = ref.read(authStateChangesProvider).asData?.value?.email ??
          ref.read(authRepositoryProvider).currentUser?.email;

      await ref.read(parentPinRepositoryProvider).savePinHash(
            uid,
            pinHash: hash,
            email: email,
          );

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

  Future<bool> verifyAndExitChildMode(String pin) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null || !PinHasher.isValidPin(pin)) {
      return false;
    }

    state = const AsyncLoading();
    try {
      var storedHash = ref.read(parentPinHashProvider).asData?.value;
      storedHash ??= await ref.read(parentPinRepositoryProvider).getPinHash(uid);

      final isValid = storedHash != null &&
          ref.read(pinHasherProvider).verifyPin(pin, storedHash);

      if (ref.mounted) {
        if (isValid) {
          ref.read(childModeProvider.notifier).exitChildMode();
        }
        state = const AsyncData(null);
      }
      return isValid;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return false;
    }
  }
}

final parentPinControllerProvider =
    NotifierProvider<ParentPinController, AsyncValue<void>>(
  ParentPinController.new,
);
