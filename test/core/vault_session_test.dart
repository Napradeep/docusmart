import 'dart:async';
import 'dart:typed_data';

import 'package:docusmart/core/security/vault_crypto.dart';
import 'package:docusmart/core/security/vault_session.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List key() => Uint8List.fromList(List.filled(32, 7));

  test('unlock, lock and the key is wiped', () async {
    final session = VaultSession(listenToLifecycle: false);
    final events = <bool>[];
    final sub = session.changes.listen(events.add);
    final k = key();
    session.unlock(k);
    expect(session.isUnlocked, isTrue);
    expect(session.key, same(k));
    session.lock();
    expect(session.isUnlocked, isFalse);
    expect(k.every((b) => b == 0), isTrue, reason: 'key bytes wiped');
    expect(() => session.key, throwsA(isA<VaultLockedException>()));
    await Future<void>.delayed(Duration.zero);
    expect(events, [true, false]);
    await sub.cancel();
    await session.dispose();
  });

  test('locks after the idle timeout; activity restarts the timer', () {
    fakeAsync((async) {
      final session = VaultSession(
        idleTimeout: const Duration(minutes: 2),
        listenToLifecycle: false,
      )..unlock(key());
      async.elapse(const Duration(seconds: 100));
      session.touch();
      async.elapse(const Duration(seconds: 100));
      expect(session.isUnlocked, isTrue);
      async.elapse(const Duration(seconds: 21));
      expect(session.isUnlocked, isFalse);
      unawaited(session.dispose());
    });
  });

  test('does not lock on timeout or background during a hold', () {
    fakeAsync((async) {
      final session = VaultSession(listenToLifecycle: true)..unlock(key());
      final done = Completer<void>();
      unawaited(session.keepUnlockedDuring(() => done.future));
      async.elapse(const Duration(minutes: 5));
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.paused,
      );
      async.flushMicrotasks();
      expect(session.isUnlocked, isTrue);

      done.complete();
      async.flushMicrotasks();
      WidgetsBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      );
      // After the hold, the idle timer starts again.
      async.elapse(const Duration(minutes: 2, seconds: 1));
      expect(session.isUnlocked, isFalse);
      unawaited(session.dispose());
    });
  });

  test('locks when the app goes to the background', () async {
    final session = VaultSession()..unlock(key());
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    expect(session.isUnlocked, isTrue, reason: 'inactive alone keeps it');
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.hidden,
    );
    expect(session.isUnlocked, isFalse);
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.inactive,
    );
    WidgetsBinding.instance.handleAppLifecycleStateChanged(
      AppLifecycleState.resumed,
    );
    await session.dispose();
  });
}
