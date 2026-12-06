import 'dart:async';

import 'package:rafeeq/features/auth/data/auth_error_mapper.dart';
import 'package:rafeeq/features/auth/data/auth_repository.dart';

class FakeAuthRepository implements AuthRepository {
  FakeAuthRepository({AuthUser? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<AuthUser?>.broadcast();
  AuthUser? _currentUser;

  Object? signInError;
  Object? signUpError;
  Object? resetError;
  Object? signOutError;

  String? lastResetEmail;
  int signOutCalls = 0;

  @override
  Stream<AuthUser?> authStateChanges() async* {
    yield _currentUser;
    yield* _controller.stream;
  }

  @override
  AuthUser? get currentUser => _currentUser;

  void emitUser(AuthUser? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Future<void> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (signInError != null) {
      throw mapAuthException(signInError!);
    }
    emitUser(AuthUser(uid: 'uid-1', email: email));
  }

  @override
  Future<void> signUpWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    if (signUpError != null) {
      throw mapAuthException(signUpError!);
    }
    emitUser(AuthUser(uid: 'uid-new', email: email));
  }

  @override
  Future<void> sendPasswordResetEmail({required String email}) async {
    if (resetError != null) {
      throw mapAuthException(resetError!);
    }
    lastResetEmail = email;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (signOutError != null) {
      throw mapAuthException(signOutError!);
    }
    emitUser(null);
  }

  Future<void> dispose() => _controller.close();
}
