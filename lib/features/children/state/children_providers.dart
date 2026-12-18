import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firestore_provider.dart';
import '../../auth/state/auth_providers.dart';
import '../../parent_pin/state/device_binding_provider.dart';
import '../data/child_profile.dart';
import '../data/children_repository.dart';

final childrenRepositoryProvider = Provider<ChildrenRepository>((ref) {
  return FirestoreChildrenRepository(ref.watch(firestoreProvider));
});

final currentUidProvider = Provider<String?>((ref) {
  final authState = ref.watch(authStateChangesProvider);
  return authState.when(
    data: (user) => user?.uid,
    loading: () => ref.read(authRepositoryProvider).currentUser?.uid,
    error: (_, _) => null,
  );
});

final childrenStreamProvider = StreamProvider<List<ChildProfile>>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) {
    return Stream.value(const <ChildProfile>[]);
  }
  return ref.watch(childrenRepositoryProvider).watchChildren(uid);
});

class SelectedChildIdNotifier extends Notifier<String?> {
  @override
  String? build() {
    return ref.watch(
      deviceBindingProvider.select((s) => s.selectedChildId),
    );
  }

  void select(String childId) {
    ref.read(deviceBindingProvider.notifier).selectChild(childId);
  }

  void clear() {
    ref.read(deviceBindingProvider.notifier).clearSelectedChild();
  }
}

final selectedChildIdProvider =
    NotifierProvider<SelectedChildIdNotifier, String?>(
  SelectedChildIdNotifier.new,
);

final selectedChildProvider = Provider<ChildProfile?>((ref) {
  final selectedId = ref.watch(selectedChildIdProvider);
  final children = ref.watch(childrenStreamProvider).asData?.value;
  if (selectedId == null || children == null) {
    return null;
  }
  for (final child in children) {
    if (child.id == selectedId) {
      return child;
    }
  }
  return null;
});

class ChildrenController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  String? _requireUid() => ref.read(currentUidProvider);

  Future<ChildProfile?> addChild({
    required String name,
    required int age,
    required String avatar,
  }) async {
    final uid = _requireUid();
    if (uid == null) return null;

    state = const AsyncLoading();
    try {
      final created = await ref.read(childrenRepositoryProvider).addChild(
            uid,
            name: name.trim(),
            age: age,
            avatar: avatar,
          );
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return created;
    } catch (error, stackTrace) {
      if (ref.mounted) {
        state = AsyncError(error, stackTrace);
      }
      return null;
    }
  }

  Future<bool> updateChild(ChildProfile child) async {
    final uid = _requireUid();
    if (uid == null) return false;

    state = const AsyncLoading();
    try {
      await ref.read(childrenRepositoryProvider).updateChild(uid, child);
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

  Future<bool> deleteChild(String childId) async {
    final uid = _requireUid();
    if (uid == null) return false;

    state = const AsyncLoading();
    try {
      await ref.read(childrenRepositoryProvider).deleteChild(uid, childId);
      if (ref.mounted) {
        if (ref.read(selectedChildIdProvider) == childId) {
          ref.read(selectedChildIdProvider.notifier).clear();
        }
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

final childrenControllerProvider =
    NotifierProvider<ChildrenController, AsyncValue<void>>(
  ChildrenController.new,
);
