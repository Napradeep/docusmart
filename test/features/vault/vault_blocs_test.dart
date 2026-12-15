import 'dart:io';
import 'dart:ui';

import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/security/vault_crypto.dart';
import 'package:docusmart/core/security/vault_session.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/vault/data/vault_items_repository_impl.dart';
import 'package:docusmart/features/vault/data/vault_security_repository_impl.dart';
import 'package:docusmart/features/vault/presentation/bloc/vault_gate_bloc.dart';
import 'package:docusmart/features/vault/presentation/bloc/vault_items_bloc.dart';
import 'package:docusmart/features/vault/presentation/bloc/vault_viewer_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';
import '../../helpers/vault_fakes.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

void main() {
  late AppDatabase db;
  late TempStorageDirectories dirs;
  late FakeFilePickerService picker;
  late FakeShareService share;
  late VaultSession session;
  late FakeBiometricKeyStore biometrics;
  late VaultSecurityRepositoryImpl security;
  late VaultItemsRepositoryImpl items;
  late DateTime now;

  setUp(() async {
    db = inMemoryDatabase();
    dirs = await TempStorageDirectories.create();
    final logger = silentLogger();
    final storage = AppStorageService(
      directories: dirs,
      backupExclusion: RecordingBackupExclusion(),
      logger: logger,
    );
    await storage.init();
    final errors = ErrorMapper(logger);
    picker = FakeFilePickerService();
    share = FakeShareService();
    session = VaultSession(listenToLifecycle: false);
    biometrics = FakeBiometricKeyStore();
    now = DateTime(2026, 6, 1, 12);
    final crypto = VaultCrypto(chunkSize: 64);
    security = VaultSecurityRepositoryImpl(
      db: db,
      storage: storage,
      crypto: crypto,
      session: session,
      biometrics: biometrics,
      errors: errors,
      logger: logger,
      kdf: testKdf,
      clock: () => now,
    );
    items = VaultItemsRepositoryImpl(
      db: db,
      storage: storage,
      crypto: crypto,
      session: session,
      files: FileRepositoryImpl(db, storage, errors, logger),
      picker: picker,
      errors: errors,
      logger: logger,
    );
  });

  tearDown(() async {
    await session.dispose();
    await db.close();
    await dirs.dispose();
  });

  Future<VaultGateState> next(
    VaultGateBloc bloc,
    bool Function(VaultGateState) test,
  ) => bloc.stream.firstWhere(test).timeout(const Duration(seconds: 10));

  group('VaultGateBloc', () {
    test('setup shows the recovery key once, then unlocks', () async {
      final bloc = VaultGateBloc(security)..add(const VaultGateStarted());
      await next(bloc, (s) => s.status == VaultGateStatus.notSetUp);

      bloc.add(const VaultSetupRequested('123456'));
      final shown = await next(
        bloc,
        (s) => s.status == VaultGateStatus.showRecoveryKey,
      );
      expect(shown.recoveryKey, isNotNull);

      bloc.add(const VaultRecoveryKeySaved());
      final done = await next(
        bloc,
        (s) => s.status == VaultGateStatus.unlocked,
      );
      expect(done.recoveryKey, isNull, reason: 'not kept after confirming');
      await bloc.close();
    });

    test('wrong PINs count down, then a delay blocks attempts', () async {
      ok(await security.setUp('123456'));
      security.lock();
      final bloc = VaultGateBloc(security)..add(const VaultGateStarted());
      await next(bloc, (s) => s.status == VaultGateStatus.locked);

      for (var i = 0; i < 3; i++) {
        bloc.add(const VaultPinSubmitted('000000'));
        await next(bloc, (s) => !s.busy && s.pinError != null);
      }
      bloc.add(const VaultPinSubmitted('000000'));
      final warned = await next(bloc, (s) => !s.busy && s.attemptsLeft == 1);
      expect(warned.pinError, contains('1 try left'));

      bloc.add(const VaultPinSubmitted('000000'));
      final blocked = await next(bloc, (s) => !s.busy && s.lockedUntil != null);
      expect(blocked.lockedUntil, now.add(const Duration(seconds: 30)));

      // The right PIN is refused during the delay.
      bloc.add(const VaultPinSubmitted('123456'));
      await next(bloc, (s) => !s.busy && s.pinError!.contains('Too many'));
      expect(security.isUnlocked, isFalse);

      now = now.add(const Duration(seconds: 31));
      bloc.add(const VaultPinSubmitted('123456'));
      await next(bloc, (s) => s.status == VaultGateStatus.unlocked);
      await bloc.close();
    });

    test('locking anywhere returns to the lock screen', () async {
      ok(await security.setUp('123456'));
      final bloc = VaultGateBloc(security)..add(const VaultGateStarted());
      await next(bloc, (s) => s.status == VaultGateStatus.unlocked);
      session.lock();
      await next(bloc, (s) => s.status == VaultGateStatus.locked);
      await bloc.close();
    });

    test('biometrics: turn on, unlock, and a cancelled prompt', () async {
      ok(await security.setUp('123456'));
      final bloc = VaultGateBloc(security)..add(const VaultGateStarted());
      await next(bloc, (s) => s.status == VaultGateStatus.unlocked);
      bloc.add(const VaultBiometricsToggled(true));
      await next(bloc, (s) => s.biometricsEnabled);

      bloc.add(const VaultLockRequested());
      await next(bloc, (s) => s.status == VaultGateStatus.locked);
      biometrics.approve = false;
      bloc.add(const VaultBiometricUnlockRequested());
      final cancelled = await next(bloc, (s) => s.message?.isError ?? false);
      expect(cancelled.status, VaultGateStatus.locked);

      biometrics.approve = true;
      bloc.add(const VaultBiometricUnlockRequested());
      await next(bloc, (s) => s.status == VaultGateStatus.unlocked);
      await bloc.close();
    });

    test('change PIN reports a wrong current PIN', () async {
      ok(await security.setUp('123456'));
      final bloc = VaultGateBloc(security)..add(const VaultGateStarted());
      await next(bloc, (s) => s.status == VaultGateStatus.unlocked);
      bloc.add(
        const VaultPinChangeRequested(currentPin: '999999', newPin: '654321'),
      );
      final wrong = await next(bloc, (s) => s.message != null);
      expect(wrong.message!.text, 'Your current PIN is not correct.');
      bloc.add(
        const VaultPinChangeRequested(currentPin: '123456', newPin: '654321'),
      );
      final changed = await next(
        bloc,
        (s) => s.message?.text == 'PIN changed.',
      );
      expect(changed.message!.isError, isFalse);
      await bloc.close();
    });
  });

  group('VaultItemsBloc and VaultViewerBloc', () {
    test('add, share (copy deleted), open, and close on lock', () async {
      ok(await security.setUp('123456'));
      final bloc = VaultItemsBloc(repository: items, share: share)
        ..add(const VaultItemsStarted());
      await bloc.stream.firstWhere((s) => s.status == VaultItemsStatus.ready);

      picker.next = [textSource('id.txt', 'secret')];
      bloc.add(const VaultAddFilesRequested());
      final added = await bloc.stream.firstWhere((s) => s.items.length == 1);
      final id = added.items.single.id;

      bloc.add(VaultItemShareRequested(id, origin: Rect.zero));
      await bloc.stream.firstWhere((s) => s.task == VaultTask.sharing);
      await bloc.stream.firstWhere((s) => s.task == null);
      expect(String.fromCharCodes(share.sharedBytes.single), 'secret');
      expect(share.sharedMimeTypes.single, 'text/plain');
      expect(File(share.shared.single.single.path).existsSync(), isFalse);

      final viewer = VaultViewerBloc(
        itemId: id,
        items: items,
        security: security,
      )..add(const VaultViewerStarted());
      final opened = await viewer.stream.firstWhere(
        (s) => s.status == VaultViewerStatus.ready,
      );
      final bytes = opened.opened!.bytes;
      expect(String.fromCharCodes(bytes), 'secret');

      security.lock();
      await viewer.stream.firstWhere(
        (s) => s.status == VaultViewerStatus.locked,
      );
      expect(bytes.every((b) => b == 0), isTrue, reason: 'bytes wiped');
      await viewer.close();
      await bloc.close();
    });

    test('picking nothing changes nothing and clears picker files', () async {
      ok(await security.setUp('123456'));
      final bloc = VaultItemsBloc(repository: items, share: share)
        ..add(const VaultItemsStarted());
      await bloc.stream.firstWhere((s) => s.status == VaultItemsStatus.ready);
      picker.next = [];
      bloc.add(const VaultAddFilesRequested());
      await bloc.stream.firstWhere((s) => s.task == VaultTask.adding);
      final idle = await bloc.stream.firstWhere((s) => s.task == null);
      expect(idle.items, isEmpty);
      expect(picker.clearCalls, 1);
      await bloc.close();
    });
  });
}
