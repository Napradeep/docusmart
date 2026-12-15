import 'dart:io';

import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/security/vault_crypto.dart';
import 'package:docusmart/core/security/vault_session.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/services/disk_space.dart';
import 'package:docusmart/features/backup/data/backup_archiver.dart';
import 'package:docusmart/features/backup/data/backup_destination.dart';
import 'package:docusmart/features/backup/data/backup_repository_impl.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/vault/data/vault_items_repository_impl.dart';
import 'package:docusmart/features/vault/data/vault_security_repository_impl.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'test_helpers.dart';
import 'vault_fakes.dart';

T _ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

/// Copies the "saved" backup to [savedTo], like the system save dialog.
class FakeBackupDestination implements BackupDestination {
  FakeBackupDestination(this.savedTo);

  final File savedTo;
  bool accept = true;
  int calls = 0;

  @override
  Future<bool> save(File file) async {
    calls++;
    if (!accept) return false;
    await file.copy(savedTo.path);
    return true;
  }
}

class FakeDiskSpace implements DiskSpace {
  int? free;
  int? total;

  @override
  Future<int?> freeBytes() async => free;

  @override
  Future<int?> totalBytes() async => total;
}

/// One simulated device: database, storage, library, vault and backup.
class Device {
  Device._(this.dirs, this.db, this.storage);

  final TempStorageDirectories dirs;
  final AppDatabase db;
  final AppStorageService storage;
  late final FileRepositoryImpl files;
  late final VaultSession session;
  late final VaultSecurityRepositoryImpl vault;
  late final VaultItemsRepositoryImpl vaultItems;
  late final BackupRepositoryImpl backup;
  late final FakeFilePickerService picker;
  late final InMemoryPreferencesStore prefs;
  late final FakeBackupDestination destination;
  late final DiskSpace disk;

  static Future<Device> create(File savedTo, {DiskSpace? disk}) async {
    final dirs = await TempStorageDirectories.create();
    final logger = silentLogger();
    final storage = AppStorageService(
      directories: dirs,
      backupExclusion: RecordingBackupExclusion(),
      logger: logger,
    );
    await storage.init();
    final d = Device._(dirs, inMemoryDatabase(), storage);
    final errors = ErrorMapper(logger);
    final crypto = VaultCrypto(chunkSize: 64);
    d
      ..files = FileRepositoryImpl(d.db, storage, errors, logger)
      ..session = VaultSession(listenToLifecycle: false)
      ..picker = FakeFilePickerService()
      ..prefs = InMemoryPreferencesStore()
      ..destination = FakeBackupDestination(savedTo)
      ..disk = disk ?? FakeDiskSpace();
    d
      ..vault = VaultSecurityRepositoryImpl(
        db: d.db,
        storage: storage,
        crypto: crypto,
        session: d.session,
        biometrics: FakeBiometricKeyStore(),
        errors: errors,
        logger: logger,
        kdf: testKdf,
      )
      ..vaultItems = VaultItemsRepositoryImpl(
        db: d.db,
        storage: storage,
        crypto: crypto,
        session: d.session,
        files: d.files,
        picker: d.picker,
        errors: errors,
        logger: logger,
      )
      ..backup = BackupRepositoryImpl(
        db: d.db,
        storage: storage,
        archiver: const BackupArchiver(),
        destination: d.destination,
        picker: d.picker,
        disk: d.disk,
        preferences: d.prefs,
        errors: errors,
        logger: logger,
        clock: () => DateTime(2026, 12, 13, 15, 30),
      );
    return d;
  }

  Future<List<int>> import(List<(String, String)> files, {int? folder}) async {
    final staged = _ok(
      await this.files.stageImport([
        for (final (name, content) in files) textSource(name, content),
      ]),
    );
    final result = _ok(
      await this.files.commitImport(staged.items, folderId: folder),
    );
    return result.documentIds;
  }

  Future<void> pickBackup(File file) async {
    picker.nextBackup = textSourceFromFile(file);
  }

  /// Files under the DocuSmart folders, excluding the Backups work area.
  Future<int> storedFileCount() async {
    var count = 0;
    for (final folder in StorageFolder.values) {
      if (folder == StorageFolder.backups) continue;
      final dir = storage.folder(folder);
      if (!await dir.exists()) continue;
      count += await dir.list(recursive: true).where((e) => e is File).length;
    }
    return count;
  }

  Future<bool> backupsFolderEmpty() async {
    final dir = storage.folder(StorageFolder.backups);
    return !await dir.exists() || await dir.list().isEmpty;
  }

  Future<void> dispose() async {
    await session.dispose();
    await db.close();
    await dirs.dispose();
  }
}

ImportSource textSourceFromFile(File file) =>
    ImportSource(name: p.basename(file.path), openRead: file.openRead);
