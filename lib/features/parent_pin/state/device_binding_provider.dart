import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/data/auth_repository.dart';
import '../../auth/state/auth_providers.dart';
import '../../children/data/child_profile.dart';
import '../../children/state/children_providers.dart';
import '../data/device_binding_storage.dart';

/// Storage provider for persisted child-mode lock and selected child ID.
final deviceBindingStorageProvider = Provider<DeviceBindingStorage>((ref) {
  return SharedPreferencesDeviceBindingStorage();
});

/// Maximum duration to wait for auth or children streams on startup before
/// proceeding with persisted values (so offline cold launches never hang).
final startupValidationTimeoutProvider = Provider<Duration>((ref) {
  return const Duration(seconds: 5);
});

/// Whether startup has finished reading persisted state and validating it
/// against auth/children (or hit the offline startup timeout).
enum StartupResolution {
  loading,
  ready,
}

@immutable
class DeviceBindingState {
  const DeviceBindingState({
    this.prefsLoaded = false,
    this.childModeActive = false,
    this.deviceChildId,
    this.deviceChildUid,
    this.selectedChildId,
    this.needsChildValidation = false,
    this.startupTimedOut = false,
  });

  final bool prefsLoaded;
  final bool childModeActive;
  final String? deviceChildId;
  final String? deviceChildUid;
  final String? selectedChildId;

  /// True while a persisted `deviceChildId` or `selectedChildId` is waiting
  /// for its first validation against `childrenStreamProvider`.
  final bool needsChildValidation;

  /// True if the startup timeout elapsed while auth or children streams were
  /// still loading; persisted values are kept without clearing.
  final bool startupTimedOut;

  /// Non-null only when this device is locked in child mode for a child.
  String? get boundChildId => childModeActive ? deviceChildId : null;

  DeviceBindingState copyWith({
    bool? prefsLoaded,
    bool? childModeActive,
    Object? deviceChildId = _sentinel,
    Object? deviceChildUid = _sentinel,
    Object? selectedChildId = _sentinel,
    bool? needsChildValidation,
    bool? startupTimedOut,
  }) {
    return DeviceBindingState(
      prefsLoaded: prefsLoaded ?? this.prefsLoaded,
      childModeActive: childModeActive ?? this.childModeActive,
      deviceChildId: identical(deviceChildId, _sentinel)
          ? this.deviceChildId
          : deviceChildId as String?,
      deviceChildUid: identical(deviceChildUid, _sentinel)
          ? this.deviceChildUid
          : deviceChildUid as String?,
      selectedChildId: identical(selectedChildId, _sentinel)
          ? this.selectedChildId
          : selectedChildId as String?,
      needsChildValidation: needsChildValidation ?? this.needsChildValidation,
      startupTimedOut: startupTimedOut ?? this.startupTimedOut,
    );
  }

  static const Object _sentinel = Object();

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is DeviceBindingState &&
            other.prefsLoaded == prefsLoaded &&
            other.childModeActive == childModeActive &&
            other.deviceChildId == deviceChildId &&
            other.deviceChildUid == deviceChildUid &&
            other.selectedChildId == selectedChildId &&
            other.needsChildValidation == needsChildValidation &&
            other.startupTimedOut == startupTimedOut);
  }

  @override
  int get hashCode => Object.hash(
        prefsLoaded,
        childModeActive,
        deviceChildId,
        deviceChildUid,
        selectedChildId,
        needsChildValidation,
        startupTimedOut,
      );
}

/// Single source of truth for persisted child-mode device locking and
/// persisted caregiver selected child ID.
class DeviceBindingNotifier extends Notifier<DeviceBindingState> {
  Timer? _startupTimeoutTimer;
  bool _hasExplicitSelectionWrite = false;
  bool _hasExplicitChildModeWrite = false;

  @override
  DeviceBindingState build() {
    _hasExplicitSelectionWrite = false;
    _hasExplicitChildModeWrite = false;
    _cancelStartupTimer();

    ref.onDispose(_cancelStartupTimer);

    ref.listen<AsyncValue<AuthUser?>>(
      authStateChangesProvider,
      (_, _) => _reconcile(),
    );
    ref.listen<AsyncValue<List<ChildProfile>>>(
      childrenStreamProvider,
      (_, _) => _reconcile(),
      onError: (_, _) {},
    );

    _startStartupTimer();
    Future<void>.microtask(_loadFromStorage);
    return const DeviceBindingState();
  }

  void _startStartupTimer() {
    _cancelStartupTimer();
    final timeout = ref.read(startupValidationTimeoutProvider);
    _startupTimeoutTimer = Timer(timeout, _onStartupTimeout);
  }

  void _cancelStartupTimer() {
    _startupTimeoutTimer?.cancel();
    _startupTimeoutTimer = null;
  }

  void _onStartupTimeout() {
    _startupTimeoutTimer = null;
    if (!ref.mounted) return;
    if (!state.startupTimedOut || state.needsChildValidation) {
      state = state.copyWith(
        startupTimedOut: true,
        needsChildValidation: false,
      );
    }
  }

  Future<void> _loadFromStorage() async {
    final storage = ref.read(deviceBindingStorageProvider);
    PersistedDeviceBinding persisted;
    try {
      persisted = await storage.read();
    } catch (error) {
      debugPrint('Failed to read device binding: $error');
      persisted = const PersistedDeviceBinding();
    }

    if (!ref.mounted) return;

    final nextChildModeActive = _hasExplicitChildModeWrite
        ? state.childModeActive
        : persisted.hasCompleteChildModeLock;
    final nextDeviceChildId = _hasExplicitChildModeWrite
        ? state.deviceChildId
        : (persisted.hasCompleteChildModeLock ? persisted.deviceChildId : null);
    final nextDeviceChildUid = _hasExplicitChildModeWrite
        ? state.deviceChildUid
        : (persisted.hasCompleteChildModeLock ? persisted.deviceChildUid : null);

    final nextSelectedChildId = nextChildModeActive
        ? nextDeviceChildId
        : (_hasExplicitSelectionWrite
            ? state.selectedChildId
            : persisted.selectedChildId);

    final hasChildToValidate =
        (nextChildModeActive && nextDeviceChildId != null) ||
            (!nextChildModeActive &&
                nextSelectedChildId != null &&
                nextSelectedChildId.isNotEmpty);

    state = state.copyWith(
      prefsLoaded: true,
      childModeActive: nextChildModeActive,
      deviceChildId: nextDeviceChildId,
      deviceChildUid: nextDeviceChildUid,
      selectedChildId: nextSelectedChildId,
      needsChildValidation: hasChildToValidate && !state.startupTimedOut,
    );

    _reconcile();
  }

  void _reconcile() {
    if (!ref.mounted || !state.prefsLoaded) {
      return;
    }

    final authState = ref.read(authStateChangesProvider);
    if (authState.isLoading) {
      // Never clear persisted bindings while auth is still initializing.
      return;
    }

    final user = authState.asData?.value;
    if (authState.hasError || user == null) {
      final hadPersistedState = state.childModeActive ||
          state.deviceChildId != null ||
          state.deviceChildUid != null ||
          state.selectedChildId != null;

      _cancelStartupTimer();
      state = DeviceBindingState(
        prefsLoaded: true,
        childModeActive: false,
        deviceChildId: null,
        deviceChildUid: null,
        selectedChildId: null,
        needsChildValidation: false,
        startupTimedOut: state.startupTimedOut,
      );

      if (hadPersistedState) {
        unawaited(
          ref
              .read(deviceBindingStorageProvider)
              .clearChildModeLock(clearSelectedChild: true),
        );
      }
      return;
    }

    final uid = user.uid;

    // 1. Validate stored UID against the logged-in user.
    if (state.childModeActive && state.deviceChildUid != uid) {
      _cancelStartupTimer();
      state = DeviceBindingState(
        prefsLoaded: true,
        childModeActive: false,
        deviceChildId: null,
        deviceChildUid: null,
        selectedChildId: null,
        needsChildValidation: false,
        startupTimedOut: state.startupTimedOut,
      );
      unawaited(
        ref
            .read(deviceBindingStorageProvider)
            .clearChildModeLock(clearSelectedChild: true),
      );
      return;
    }

    // 2. Validate stored child ID (deviceChildId in child mode, or
    //    selectedChildId in caregiver mode) against the account's children.
    final targetChildId =
        state.childModeActive ? state.deviceChildId : state.selectedChildId;
    if (targetChildId == null || targetChildId.isEmpty) {
      _cancelStartupTimer();
      if (state.needsChildValidation) {
        state = state.copyWith(needsChildValidation: false);
      }
      return;
    }

    final childrenAsync = ref.read(childrenStreamProvider);
    if (childrenAsync.isLoading) {
      return;
    }

    _cancelStartupTimer();

    if (childrenAsync.hasError) {
      // Never clear persisted bindings on a transient stream error.
      if (state.needsChildValidation) {
        state = state.copyWith(needsChildValidation: false);
      }
      return;
    }

    final children = childrenAsync.asData?.value;
    if (children == null) {
      return;
    }

    final exists = children.any((child) => child.id == targetChildId);
    if (exists) {
      if (state.needsChildValidation ||
          (state.childModeActive && state.selectedChildId != targetChildId)) {
        state = state.copyWith(
          selectedChildId:
              state.childModeActive ? targetChildId : state.selectedChildId,
          needsChildValidation: false,
        );
      }
      return;
    }

    // Stored child no longer exists -> clear it.
    if (state.childModeActive) {
      state = DeviceBindingState(
        prefsLoaded: true,
        childModeActive: false,
        deviceChildId: null,
        deviceChildUid: null,
        selectedChildId: null,
        needsChildValidation: false,
        startupTimedOut: state.startupTimedOut,
      );
      unawaited(
        ref
            .read(deviceBindingStorageProvider)
            .clearChildModeLock(clearSelectedChild: true),
      );
    } else {
      state = state.copyWith(
        selectedChildId: null,
        needsChildValidation: false,
      );
      unawaited(
        ref.read(deviceBindingStorageProvider).writeSelectedChildId(null),
      );
    }
  }

  /// Locks this device into child mode for the currently logged-in user and
  /// selected child, persisting all three lock keys together.
  ///
  /// Returns `false` if no user is signed in or no child is selected.
  Future<bool> enterChildMode() async {
    final uid = ref.read(currentUidProvider);
    final childId = state.selectedChildId;
    if (uid == null || uid.isEmpty || childId == null || childId.isEmpty) {
      return false;
    }

    _hasExplicitChildModeWrite = true;
    _hasExplicitSelectionWrite = true;
    await ref.read(deviceBindingStorageProvider).writeChildModeLock(
          uid: uid,
          childId: childId,
        );
    if (!ref.mounted) return false;

    _cancelStartupTimer();
    state = state.copyWith(
      prefsLoaded: true,
      childModeActive: true,
      deviceChildId: childId,
      deviceChildUid: uid,
      selectedChildId: childId,
      needsChildValidation: false,
    );
    return true;
  }

  /// Unlocks child mode and clears `childModeActive`, `deviceChildId`, and
  /// `deviceChildUid` while keeping `selectedChildId` for caregiver mode.
  Future<void> exitChildMode() async {
    _hasExplicitChildModeWrite = true;
    await ref
        .read(deviceBindingStorageProvider)
        .clearChildModeLock(clearSelectedChild: false);
    if (!ref.mounted) return;

    state = state.copyWith(
      prefsLoaded: true,
      childModeActive: false,
      deviceChildId: null,
      deviceChildUid: null,
      needsChildValidation: false,
    );
  }

  /// Selects a child in caregiver mode and persists `selectedChildId`.
  /// Ignored while locked in child mode for a different child.
  void selectChild(String childId) {
    final trimmed = childId.trim();
    if (trimmed.isEmpty) return;
    if (state.childModeActive && trimmed != state.deviceChildId) {
      return;
    }

    _hasExplicitSelectionWrite = true;
    state = state.copyWith(
      selectedChildId: trimmed,
      needsChildValidation: false,
    );
    unawaited(
      ref.read(deviceBindingStorageProvider).writeSelectedChildId(trimmed),
    );
  }

  /// Clears the selected child in caregiver mode. Ignored while locked in
  /// child mode.
  void clearSelectedChild() {
    if (state.childModeActive) {
      return;
    }

    _hasExplicitSelectionWrite = true;
    state = state.copyWith(
      selectedChildId: null,
      needsChildValidation: false,
    );
    unawaited(
      ref.read(deviceBindingStorageProvider).writeSelectedChildId(null),
    );
  }
}

final deviceBindingProvider =
    NotifierProvider<DeviceBindingNotifier, DeviceBindingState>(
  DeviceBindingNotifier.new,
);

/// Resolves whether startup is still loading persisted state / validating
/// auth & child existence, or ready to route cleanly.
final startupResolutionProvider = Provider<StartupResolution>((ref) {
  final binding = ref.watch(deviceBindingProvider);
  if (binding.startupTimedOut) {
    return StartupResolution.ready;
  }
  if (!binding.prefsLoaded) {
    return StartupResolution.loading;
  }

  final authState = ref.watch(authStateChangesProvider);
  if (authState.isLoading) {
    return StartupResolution.loading;
  }

  if (binding.needsChildValidation) {
    return StartupResolution.loading;
  }

  return StartupResolution.ready;
});

/// Returns the child ID this device is locked to while child mode is active,
/// or `null` when the device is not bound to a single child.
final boundDeviceChildIdProvider = Provider<String?>((ref) {
  return ref.watch(deviceBindingProvider.select((s) => s.boundChildId));
});
