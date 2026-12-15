import 'dart:convert';
import 'dart:io';

import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/security/vault_crypto.dart';
import 'package:docusmart/core/security/vault_session.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/vault/data/vault_items_repository_impl.dart';
import 'package:docusmart/features/vault/data/vault_security_repository_impl.dart';
import 'package:docusmart/features/vault/domain/vault_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_helpers.dart';
import '../../helpers/vault_fakes.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

AppFailure err<T>(Result<T> r) => switch (r) {
  Ok() => throw TestFailure('Expected Err'),
  Err(:final failure) => failure,
};

void main() {
  late AppDatabase db;
  late TempStorageDirectories dirs;
  late AppStorageService storage;
  late FileRepositoryImpl files;
  late FakeFilePickerService picker;
  late VaultSession session;
  late FakeBiometricKeyStore biometrics;
  late VaultSecurityRepositoryImpl security;
  late VaultItemsRepositoryImpl vault;
  late DateTime now;

  setUp(() async {
    db = inMemoryDatabase();
    dirs = await TempStorageDirectories.create();
    final logger = silentLogger();
    storage = AppStorageService(
      directories: dirs,
      backupExclusion: RecordingBackupExclusion(),
      logger: logger,
    );
    await storage.init();
    final errors = ErrorMapper(logger);
    files = FileRepositoryImpl(db, storage, errors, logger);
    picker = FakeFilePickerService();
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
    vault = VaultItemsRepositoryImpl(
      db: db,
      storage: storage,
      crypto: crypto,
      session: session,
      files: files,
      picker: picker,
      errors: errors,
      logger: logger,
      clock: () => now,
    );
  });

  tearDown(() async {
    await session.dispose();
    await db.close();
    await dirs.dispose();
  });

  Directory vaultDir() => storage.folder(StorageFolder.vault);

  /// Every byte stored in the Vault folder and the database, to check that
  /// no clear text leaks.
  Future<String> everythingStored() async {
    final buffer = StringBuffer();
    await for (final e in vaultDir().list(recursive: true)) {
      if (e is File) buffer.write(latin1.decode(await e.readAsBytes()));
    }
    for (final row in await db.select(db.vaultDocuments).get()) {
      buffer.write(latin1.decode(row.encryptedMetadata));
    }
    return buffer.toString();
  }

  Future<String> setUpVault([String pin = '135790']) async =>
      ok(await security.setUp(pin));

  group('setup and unlock', () {
    test(
      'starts not set up; setup unlocks and returns a recovery key',
      () async {
        expect(ok(await security.overview()).status, VaultStatus.notSetUp);
        final recovery = await setUpVault();
        expect(RecoveryKey.normalize(recovery), isNotNull);
        expect(security.isUnlocked, isTrue);
        expect(ok(await security.overview()).status, VaultStatus.unlocked);

        // The PIN and recovery key are not stored in readable form.
        final config = await File(p.join(vaultDir().path, 'vault.json'))
            .readAsString();
        expect(config, isNot(contains('135790')));
        expect(config, isNot(contains(RecoveryKey.normalize(recovery)!)));
        expect(config, contains('argon2id'));

        expect(err(await security.setUp('246802')), isA<VaultFailure>());
      },
    );

    test('PIN must be 6 to 12 digits', () async {
      for (final pin in ['12345', '1234567890123', '12ab56', '']) {
        expect(err(await security.setUp(pin)), isA<InvalidInputFailure>());
      }
    });

    test('lock, then unlock with the right PIN only', () async {
      await setUpVault();
      security.lock();
      expect(security.isUnlocked, isFalse);
      expect(ok(await security.overview()).status, VaultStatus.locked);
      expect(
        ok(await security.unlockWithPin('000000')),
        const UnlockRejected(attemptsLeft: 4),
      );
      expect(security.isUnlocked, isFalse);
      expect(
        ok(await security.unlockWithPin('135790')),
        const UnlockSucceeded(),
      );
      expect(security.isUnlocked, isTrue);
    });

    test(
      'wrong attempts add growing delays, and success resets them',
      () async {
        await setUpVault();
        security.lock();
        for (var i = 0; i < 4; i++) {
          expect(
            ok(await security.unlockWithPin('111111')),
            isA<UnlockRejected>(),
          );
        }
        final fifth =
            ok(await security.unlockWithPin('111111')) as UnlockRejected;
        expect(fifth.attemptsLeft, 0);
        expect(fifth.lockedUntil, now.add(const Duration(seconds: 30)));

        // Even the right PIN is refused while blocked.
        expect(
          ok(await security.unlockWithPin('135790')),
          UnlockBlocked(now.add(const Duration(seconds: 30))),
        );
        expect(ok(await security.overview()).lockedUntil, isNotNull);

        now = now.add(const Duration(seconds: 31));
        final sixth =
            ok(await security.unlockWithPin('111111')) as UnlockRejected;
        expect(sixth.lockedUntil, now.add(const Duration(minutes: 1)));

        now = now.add(const Duration(minutes: 2));
        expect(
          ok(await security.unlockWithPin('135790')),
          const UnlockSucceeded(),
        );
        security.lock();
        expect(
          ok(await security.unlockWithPin('111111')),
          const UnlockRejected(attemptsLeft: 4),
        );
      },
    );

    test('delay schedule caps at 15 minutes', () {
      expect(VaultSecurityRepositoryImpl.delayAfter(4), Duration.zero);
      expect(
        VaultSecurityRepositoryImpl.delayAfter(5),
        const Duration(seconds: 30),
      );
      expect(
        VaultSecurityRepositoryImpl.delayAfter(7),
        const Duration(minutes: 2),
      );
      expect(
        VaultSecurityRepositoryImpl.delayAfter(50),
        const Duration(minutes: 15),
      );
    });

    test('recovery key unlocks and sets a new PIN', () async {
      final recovery = await setUpVault();
      ok(await vault.add([textSource('secret.txt', 'keep me')]));
      security.lock();

      expect(
        ok(await security.unlockWithRecoveryKey('AAAA-BBBB', '222222')),
        isA<UnlockRejected>(),
      );
      expect(
        ok(
          await security.unlockWithRecoveryKey(
            recovery.toLowerCase(),
            '222222',
          ),
        ),
        const UnlockSucceeded(),
      );
      security.lock();
      expect(ok(await security.unlockWithPin('135790')), isA<UnlockRejected>());
      expect(
        ok(await security.unlockWithPin('222222')),
        const UnlockSucceeded(),
      );
      final item = ok(await vault.items()).single;
      expect(utf8.decode(ok(await vault.open(item.id)).bytes), 'keep me');
    });

    test('changing the PIN keeps files without re-encrypting them', () async {
      await setUpVault();
      ok(await vault.add([textSource('a.txt', 'alpha')]));
      final before = await vaultDir()
          .list()
          .where((e) => e.path.endsWith('.dsv'))
          .map((e) => (e as File).readAsBytesSync())
          .toList();

      expect(
        err(await security.changePin('999999', '444444')),
        isA<InvalidInputFailure>(),
      );
      ok(await security.changePin('135790', '444444'));

      final after = await vaultDir()
          .list()
          .where((e) => e.path.endsWith('.dsv'))
          .map((e) => (e as File).readAsBytesSync())
          .toList();
      expect(after, before);

      security.lock();
      expect(ok(await security.unlockWithPin('135790')), isA<UnlockRejected>());
      expect(
        ok(await security.unlockWithPin('444444')),
        const UnlockSucceeded(),
      );
      final item = ok(await vault.items()).single;
      expect(utf8.decode(ok(await vault.open(item.id)).bytes), 'alpha');
    });
  });

  group('biometrics', () {
    test('enable, unlock, cancel falls back to PIN, disable', () async {
      await setUpVault();
      ok(await security.setBiometricsEnabled(true));
      expect(ok(await security.overview()).biometricsEnabled, isTrue);
      security.lock();

      ok(await security.unlockWithBiometrics());
      expect(security.isUnlocked, isTrue);
      security.lock();

      biometrics.approve = false;
      expect(err(await security.unlockWithBiometrics()), isA<VaultFailure>());
      expect(security.isUnlocked, isFalse);
      biometrics.approve = true;

      ok(await security.unlockWithPin('135790'));
      ok(await security.setBiometricsEnabled(false));
      expect(biometrics.stored, isNull);
      security.lock();
      expect(err(await security.unlockWithBiometrics()), isA<VaultFailure>());
    });

    test('unsupported devices cannot turn it on', () async {
      await setUpVault();
      biometrics.supported = false;
      expect(
        err(await security.setBiometricsEnabled(true)),
        isA<VaultFailure>(),
      );
      expect(ok(await security.overview()).biometricsSupported, isFalse);
    });

    test('a stale biometric key is rejected and switched off', () async {
      await setUpVault();
      ok(await security.setBiometricsEnabled(true));
      biometrics.stored![0] ^= 0xff;
      security.lock();
      expect(err(await security.unlockWithBiometrics()), isA<VaultFailure>());
      expect(security.isUnlocked, isFalse);
      expect(ok(await security.overview()).biometricsEnabled, isFalse);
    });
  });

  group('items', () {
    test('add encrypts files and their names; list and open', () async {
      await setUpVault();
      final result = ok(
        await vault.add([
          textSource('Passport scan.txt', 'PASSPORT-NUMBER-K1234567'),
          imageSource('photo.png', pngBytes()),
        ]),
      );
      expect(result, const VaultImportResult(added: 2, failed: 0));

      final stored = await everythingStored();
      expect(stored, isNot(contains('PASSPORT')));
      expect(stored, isNot(contains('Passport scan')));

      final items = ok(await vault.items());
      expect(items.map((i) => i.name).toSet(), {
        'Passport scan.txt',
        'photo.png',
      });
      final photo = items.firstWhere((i) => i.name == 'photo.png');
      expect(photo.fileType, DocumentFileType.image);
      expect(photo.mimeType, 'image/png');
      final text = items.firstWhere((i) => i.name == 'Passport scan.txt');
      expect(
        utf8.decode(ok(await vault.open(text.id)).bytes),
        'PASSPORT-NUMBER-K1234567',
      );

      // Vault items never appear in the library.
      expect(await db.select(db.documents).get(), isEmpty);
    });

    test('nothing works while locked', () async {
      await setUpVault();
      ok(await vault.add([textSource('a.txt', 'a')]));
      final id = ok(await vault.items()).single.id;
      security.lock();
      expect(err(await vault.items()), isA<VaultFailure>());
      expect(err(await vault.open(id)), isA<VaultFailure>());
      expect(err(await vault.delete(id)), isA<VaultFailure>());
      expect(
        err(await vault.add([textSource('b.txt', 'b')])),
        isA<VaultFailure>(),
      );
    });

    test('pickAndAdd clears the picker copies; cancel adds nothing', () async {
      await setUpVault();
      expect(ok(await vault.pickAndAdd()), isNull);
      picker.next = [textSource('id.txt', 'x')];
      expect(ok(await vault.pickAndAdd())!.added, 1);
      expect(picker.clearCalls, greaterThanOrEqualTo(2));
    });

    test('move from library removes the original and its text', () async {
      await setUpVault();
      final staged = ok(
        await files.stageImport([textSource('bank.txt', 'IBAN')]),
      );
      final id = ok(await files.commitImport(staged.items)).documentIds.single;
      await db
          .into(db.ocrPages)
          .insert(
            OcrPagesCompanion.insert(
              documentId: id,
              pageNo: 1,
              body: 'IBAN text',
              language: 'eng',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final libraryFile = storage.resolve(
        (await db.select(db.documents).getSingle()).relativePath,
      );

      expect(
        ok(await vault.moveFromLibrary({id, 999})),
        const VaultImportResult(added: 1, failed: 1),
      );
      expect(await db.select(db.documents).get(), isEmpty);
      expect(await db.select(db.ocrPages).get(), isEmpty);
      expect(
        await db.customSelect('SELECT * FROM search_index').get(),
        isEmpty,
      );
      expect(libraryFile.existsSync(), isFalse);
      final item = ok(await vault.items()).single;
      expect(item.name, 'bank.txt');
      expect(utf8.decode(ok(await vault.open(item.id)).bytes), 'IBAN');
    });

    test('share copy is temporary; move back to library; delete', () async {
      await setUpVault();
      ok(
        await vault.add([
          textSource('a.txt', 'one'),
          textSource('b.txt', 'two'),
        ]),
      );
      final items = ok(await vault.items());
      final a = items.firstWhere((i) => i.name == 'a.txt');
      final b = items.firstWhere((i) => i.name == 'b.txt');

      final shared = ok(await vault.prepareShare(a.id));
      expect(p.basename(shared.path), 'a.txt');
      expect(shared.readAsStringSync(), 'one');
      expect(p.isWithin(storage.tempDir.path, shared.path), isTrue);
      await vault.discardShared(shared);
      expect(shared.existsSync(), isFalse);
      expect(shared.parent.existsSync(), isFalse);

      final docId = ok(await vault.moveToLibrary(a.id));
      final details = ok(await files.documentDetails(docId));
      expect(details.document.name, 'a.txt');
      expect(
        storage.resolve(details.document.relativePath).readAsStringSync(),
        'one',
      );
      // No clear copies left in temp.
      expect(
        storage.tempDir.listSync(recursive: true).whereType<File>(),
        isEmpty,
      );

      ok(await vault.delete(b.id));
      expect(ok(await vault.items()), isEmpty);
      expect(
        vaultDir().listSync().where((e) => e.path.endsWith('.dsv')),
        isEmpty,
      );
      expect(err(await vault.open(b.id)), isA<NotFoundFailure>());
    });

    test('a damaged vault file is reported, not shown as content', () async {
      await setUpVault();
      ok(await vault.add([textSource('a.txt', 'content here')]));
      final file = vaultDir().listSync().whereType<File>().firstWhere(
        (f) => f.path.endsWith('.dsv'),
      );
      final bytes = file.readAsBytesSync()..[20] ^= 1;
      file.writeAsBytesSync(bytes);
      final id = ok(await vault.items()).single.id;
      expect(err(await vault.open(id)), isA<VaultFailure>());
    });

    test('erase removes everything and allows a new setup', () async {
      await setUpVault();
      ok(await security.setBiometricsEnabled(true));
      ok(await vault.add([textSource('a.txt', 'a')]));
      ok(await security.erase());
      expect(security.isUnlocked, isFalse);
      expect(ok(await security.overview()).status, VaultStatus.notSetUp);
      expect(await db.select(db.vaultDocuments).get(), isEmpty);
      expect(vaultDir().listSync(), isEmpty);
      expect(biometrics.stored, isNull);
      await setUpVault('864200');
      expect(ok(await vault.items()), isEmpty);
    });

    test(
      'a lock during an operation never leaves a zeroed key in use',
      () async {
        await setUpVault();
        final source = ImportSource(
          name: 'slow.txt',
          openRead: () async* {
            yield utf8.encode('first part ');
            security.lock();
            yield utf8.encode('second part');
          },
        );
        ok(await vault.add([source]));
        ok(await security.unlockWithPin('135790'));
        final item = ok(await vault.items()).single;
        expect(
          utf8.decode(ok(await vault.open(item.id)).bytes),
          'first part second part',
        );
      },
    );
  });
}
