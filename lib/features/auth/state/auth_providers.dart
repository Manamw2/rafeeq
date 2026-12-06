import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/auth_error_mapper.dart';
import '../data/auth_repository.dart';

final firebaseAuthProvider = Provider<FirebaseAuth>((ref) {
  return FirebaseAuth.instance;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return FirebaseAuthRepository(ref.watch(firebaseAuthProvider));
});

final authStateChangesProvider = StreamProvider<AuthUser?>((ref) {
  return ref.watch(authRepositoryProvider).authStateChanges();
});

class AuthController extends Notifier<AsyncValue<void>> {
  @override
  AsyncValue<void> build() => const AsyncData(null);

  Future<bool> signIn({
    required String email,
    required String password,
  }) {
    return _run(
      () => ref.read(authRepositoryProvider).signInWithEmailAndPassword(
            email: email.trim(),
            password: password,
          ),
    );
  }

  Future<bool> signUp({
    required String email,
    required String password,
  }) {
    return _run(
      () => ref.read(authRepositoryProvider).signUpWithEmailAndPassword(
            email: email.trim(),
            password: password,
          ),
    );
  }

  Future<bool> sendPasswordReset({required String email}) {
    return _run(
      () => ref.read(authRepositoryProvider).sendPasswordResetEmail(
            email: email.trim(),
          ),
    );
  }

  Future<bool> signOut() {
    return _run(() => ref.read(authRepositoryProvider).signOut());
  }

  void clearError() {
    if (state.hasError) {
      state = const AsyncData(null);
    }
  }

  Future<bool> _run(Future<void> Function() action) async {
    state = const AsyncLoading();
    try {
      await action();
      if (ref.mounted) {
        state = const AsyncData(null);
      }
      return true;
    } catch (error, stackTrace) {
      final failure = mapAuthException(error);
      if (ref.mounted) {
        state = AsyncError(failure, stackTrace);
      }
      return false;
    }
  }
}

final authControllerProvider =
    NotifierProvider<AuthController, AsyncValue<void>>(AuthController.new);
