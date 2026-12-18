import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// SharedPreferences key for the child ID locked to this device in child mode.
const String kDeviceChildIdKey = 'deviceChildId';

/// SharedPreferences key for the parent UID locked to this device in child mode.
const String kDeviceChildUidKey = 'deviceChildUid';

/// SharedPreferences key indicating whether child mode lock is currently active.
const String kChildModeActiveKey = 'childModeActive';

/// SharedPreferences key for the last selected child in caregiver mode.
const String kSelectedChildIdKey = 'selectedChildId';

/// Snapshot of device child-mode binding and selected-child keys read from
/// local storage.
@immutable
class PersistedDeviceBinding {
  const PersistedDeviceBinding({
    this.deviceChildId,
    this.deviceChildUid,
    this.childModeActive = false,
    this.selectedChildId,
  });

  final String? deviceChildId;
  final String? deviceChildUid;
  final bool childModeActive;
  final String? selectedChildId;

  /// Returns `true` only when all three child-mode lock keys are present and
  /// non-empty, protecting against half-written or corrupt storage.
  bool get hasCompleteChildModeLock =>
      childModeActive &&
      deviceChildId != null &&
      deviceChildId!.isNotEmpty &&
      deviceChildUid != null &&
      deviceChildUid!.isNotEmpty;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is PersistedDeviceBinding &&
            other.deviceChildId == deviceChildId &&
            other.deviceChildUid == deviceChildUid &&
            other.childModeActive == childModeActive &&
            other.selectedChildId == selectedChildId);
  }

  @override
  int get hashCode => Object.hash(
        deviceChildId,
        deviceChildUid,
        childModeActive,
        selectedChildId,
      );
}

/// Contract for persisting device child-mode lock state and selected child ID.
abstract class DeviceBindingStorage {
  Future<PersistedDeviceBinding> read();

  Future<void> writeChildModeLock({
    required String uid,
    required String childId,
  });

  Future<void> clearChildModeLock({bool clearSelectedChild = false});

  Future<void> writeSelectedChildId(String? childId);
}

/// `SharedPreferences`-backed implementation of [DeviceBindingStorage].
///
/// All mutations are serialized through an internal queue and ordered so a
/// crash or force-close can never leave `childModeActive == true` with missing
/// `deviceChildId` or `deviceChildUid`:
/// - Locking writes `deviceChildId`, `deviceChildUid`, and `selectedChildId`
///   together before setting `childModeActive = true`.
/// - Clearing removes `childModeActive` first, then removes `deviceChildId`
///   and `deviceChildUid` (and `selectedChildId` when requested).
class SharedPreferencesDeviceBindingStorage implements DeviceBindingStorage {
  Future<void> _writeQueue = Future<void>.value();
  bool _storageUnavailable = false;

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _writeQueue = _writeQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  Future<SharedPreferences?> _getPrefs() async {
    if (_storageUnavailable) {
      return null;
    }
    try {
      return await SharedPreferences.getInstance();
    } catch (error) {
      _storageUnavailable = true;
      debugPrint('Failed to access SharedPreferences for device binding: $error');
      return null;
    }
  }

  @override
  Future<PersistedDeviceBinding> read() {
    return _enqueue(() async {
      final prefs = await _getPrefs();
      if (prefs == null) {
        return const PersistedDeviceBinding();
      }

      final rawDeviceChildId = prefs.getString(kDeviceChildIdKey)?.trim();
      final rawDeviceChildUid = prefs.getString(kDeviceChildUidKey)?.trim();
      final rawChildModeActive = prefs.getBool(kChildModeActiveKey) ?? false;
      final rawSelectedChildId = prefs.getString(kSelectedChildIdKey)?.trim();

      final deviceChildId =
          rawDeviceChildId != null && rawDeviceChildId.isNotEmpty
              ? rawDeviceChildId
              : null;
      final deviceChildUid =
          rawDeviceChildUid != null && rawDeviceChildUid.isNotEmpty
              ? rawDeviceChildUid
              : null;
      final selectedChildId =
          rawSelectedChildId != null && rawSelectedChildId.isNotEmpty
              ? rawSelectedChildId
              : null;

      final hasCompleteLock = rawChildModeActive &&
          deviceChildId != null &&
          deviceChildUid != null;

      // Clean up any half-written or orphan lock keys left behind by a crash.
      if (!hasCompleteLock &&
          (rawChildModeActive ||
              deviceChildId != null ||
              deviceChildUid != null)) {
        await prefs.remove(kChildModeActiveKey);
        await Future.wait<bool>([
          prefs.remove(kDeviceChildIdKey),
          prefs.remove(kDeviceChildUidKey),
        ]);
        return PersistedDeviceBinding(
          deviceChildId: null,
          deviceChildUid: null,
          childModeActive: false,
          selectedChildId: selectedChildId,
        );
      }

      return PersistedDeviceBinding(
        deviceChildId: deviceChildId,
        deviceChildUid: deviceChildUid,
        childModeActive: hasCompleteLock,
        selectedChildId: hasCompleteLock ? deviceChildId : selectedChildId,
      );
    });
  }

  @override
  Future<void> writeChildModeLock({
    required String uid,
    required String childId,
  }) {
    final trimmedUid = uid.trim();
    final trimmedChildId = childId.trim();
    if (trimmedUid.isEmpty || trimmedChildId.isEmpty) {
      return Future<void>.value();
    }

    return _enqueue(() async {
      final prefs = await _getPrefs();
      if (prefs == null) return;

      // Write both identifiers (and selectedChildId) together before enabling
      // childModeActive so a crash mid-write can never leave an active lock
      // with missing IDs.
      await Future.wait<bool>([
        prefs.setString(kDeviceChildIdKey, trimmedChildId),
        prefs.setString(kDeviceChildUidKey, trimmedUid),
        prefs.setString(kSelectedChildIdKey, trimmedChildId),
      ]);
      await prefs.setBool(kChildModeActiveKey, true);
    });
  }

  @override
  Future<void> clearChildModeLock({bool clearSelectedChild = false}) {
    return _enqueue(() async {
      final prefs = await _getPrefs();
      if (prefs == null) return;

      // Clear childModeActive first so a crash mid-clear never leaves an
      // active lock with missing IDs.
      await prefs.remove(kChildModeActiveKey);
      await Future.wait<bool>([
        prefs.remove(kDeviceChildIdKey),
        prefs.remove(kDeviceChildUidKey),
        if (clearSelectedChild) prefs.remove(kSelectedChildIdKey),
      ]);
    });
  }

  @override
  Future<void> writeSelectedChildId(String? childId) {
    final trimmed = childId?.trim();
    return _enqueue(() async {
      final prefs = await _getPrefs();
      if (prefs == null) return;

      if (trimmed == null || trimmed.isEmpty) {
        await prefs.remove(kSelectedChildIdKey);
      } else {
        await prefs.setString(kSelectedChildIdKey, trimmed);
      }
    });
  }
}
