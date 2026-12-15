import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'vault_crypto.dart';

/// Holds the vault data key in memory while the vault is unlocked, and
/// locks it again: on request, after [idleTimeout] without activity, and
/// when the app goes to the background.
///
/// The key never leaves memory in clear form and is wiped on lock.
class VaultSession {
  VaultSession({
    this.idleTimeout = const Duration(minutes: 2),
    bool listenToLifecycle = true,
  }) {
    if (listenToLifecycle) {
      _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    }
  }

  final Duration idleTimeout;
  final StreamController<bool> _changes = StreamController<bool>.broadcast();
  AppLifecycleListener? _lifecycle;
  Uint8List? _key;
  Timer? _idle;
  int _holds = 0;

  bool get isUnlocked => _key != null;

  /// Emits true on unlock and false on lock.
  Stream<bool> get changes => _changes.stream;

  /// The data key. Throws [VaultLockedException] when locked.
  Uint8List get key {
    final key = _key;
    if (key == null) throw const VaultLockedException();
    return key;
  }

  void unlock(Uint8List key) {
    final wasLocked = _key == null;
    wipe(_key);
    _key = key;
    touch();
    if (wasLocked) _changes.add(true);
  }

  void lock() {
    _idle?.cancel();
    _idle = null;
    if (_key == null) return;
    wipe(_key);
    _key = null;
    _changes.add(false);
  }

  /// Records activity, restarting the idle timer.
  void touch() {
    if (_key == null) return;
    _idle?.cancel();
    _idle = Timer(idleTimeout, () {
      // Do not lock in the middle of an import or export.
      if (_holds > 0) {
        touch();
      } else {
        lock();
      }
    });
  }

  /// Runs [action] (for example a file picker or share sheet, which send
  /// the app to the background) without locking on background.
  Future<T> keepUnlockedDuring<T>(Future<T> Function() action) async {
    _holds++;
    try {
      return await action();
    } finally {
      _holds--;
      touch();
    }
  }

  void _onLifecycle(AppLifecycleState state) {
    if (_holds > 0) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      lock();
    }
  }

  Future<void> dispose() async {
    lock();
    _lifecycle?.dispose();
    await _changes.close();
  }
}
