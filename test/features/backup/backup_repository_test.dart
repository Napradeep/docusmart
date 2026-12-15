import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/backup/data/backup_format.dart';
import 'package:docusmart/features/backup/domain/backup_models.dart';
import 'package:docusmart/features/vault/domain/vault_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/backup_fakes.dart';
import '../../helpers/test_helpers.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

AppFailure err<T>(Result<T> r) => switch (r) {
  Ok() => throw TestFailure('Expected Err'),
  Err(:final failure) => failure,
};

void main() {
  // Two simulated devices each open their own in-memory database.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory out;
  late File saved;
  late Device a;

  setUp(() async {
    out = await Directory.systemTemp.createTemp('backup-out');
    saved = File(p.join(out.path, 'saved.zip'));
    a = await Device.create(saved);
  });

  tearDown(() async {
    await a.dispose();
    await out.delete(recursive: true);
  });

  /// A library with a folder, a starred document with OCR text and a
  /// bookmark, another document at the root, a setting and a vault file.
  Future<String> fillLibrary(Device d) async {
    final folder = ok(await d.files.createFolder('Bills'));
    final [bill] = await d.import([
      ('water.txt', 'water bill paid'),
    ], folder: folder.id);
    await d.import([('notes.txt', 'plain notes')]);
    ok(await d.files.setFavorite({bill}, favorite: true));
    await d.db
        .into(d.db.ocrPages)
        .insert(
          OcrPagesCompanion.insert(
            documentId: bill,
            pageNo: 1,
            body: 'Electricity March',
            language: 'eng',
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
    await d.db
        .into(d.db.bookmarks)
        .insert(
          BookmarksCompanion.insert(
            documentId: bill,
            pageNo: 1,
            label: const Value('Total'),
            createdAt: DateTime(2026),
          ),
        );
    await d.prefs.setString(PreferenceKeys.themeMode, 'dark');
    final recovery = ok(await d.vault.setUp('135790'));
    ok(
      await d.vaultItems.add([textSource('passport.txt', 'TOP SECRET P<IND')]),
    );
    d.vault.lock();
    return recovery;
  }

  test(
    'round trip to a new device: everything restored, vault encrypted',
    () async {
      await fillLibrary(a);
      final outcome = ok(await a.backup.createBackup()) as BackupSaved;
      expect(outcome.documentCount, 2);
      expect(outcome.vaultFileCount, 1);
      expect(outcome.fileName, 'DocuSmart-backup-2026-12-13-1530.zip');
      expect(
        await a.backupsFolderEmpty(),
        isTrue,
        reason: 'work files removed',
      );

      // Manifest: versioned, SHA-256 per file.
      final input = InputFileStream(saved.path);
      final archive = ZipDecoder().decodeStream(input);
      final manifest = jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.readBytes()!),
      ) as Map<String, Object?>;
      expect(manifest['format'], 'docusmart-backup');
      expect(manifest['formatVersion'], 1);
      final files = (manifest['files']! as List).cast<Map<String, Object?>>();
      expect(files.map((f) => f['path']), contains('data/library.json'));
      expect(
        files.every(
          (f) => RegExp(r'^[0-9a-f]{64}$').hasMatch(f['sha256'] as String),
        ),
        isTrue,
      );
      input.closeSync();
      // The vault's content never appears in the backup in readable form.
      expect(
        latin1.decode(await saved.readAsBytes()),
        isNot(contains('TOP SECRET')),
      );
      expect(
        latin1.decode(await saved.readAsBytes()),
        isNot(contains('passport')),
      );

      final b = await Device.create(File(p.join(out.path, 'unused.zip')));
      addTearDown(b.dispose);
      await b.pickBackup(saved);
      final preview = ok(await b.backup.pickAndCheck())!;
      expect(preview.documentCount, 2);
      expect(preview.folderCount, 1);
      expect(preview.ocrPageCount, 1);
      expect(preview.vaultFileCount, 1);
      expect(preview.alreadyInLibrary, 0);
      expect(preview.hasSettings, isTrue);
      expect(preview.vaultMode, VaultRestoreMode.restoreVault);
      expect(b.picker.clearCalls, 1);

      final result = ok(await b.backup.restore(restoreSettings: true));
      expect(result.documentsRestored, 2);
      expect(result.foldersCreated, 1);
      expect(result.vaultFilesRestored, 1);
      expect(result.settingsRestored, isTrue);
      expect(b.prefs.getString(PreferenceKeys.themeMode), 'dark');
      expect(await b.backupsFolderEmpty(), isTrue);

      final docs = await b.db.select(b.db.documents).get();
      final water = docs.singleWhere((d) => d.name == 'water.txt');
      expect(water.isFavorite, isTrue);
      final folder = await (b.db.select(b.db.folders)).getSingle();
      expect(folder.name, 'Bills');
      expect(water.folderId, folder.id);
      expect(
        await b.storage.resolve(water.relativePath).readAsString(),
        'water bill paid',
      );
      expect((await b.db.select(b.db.bookmarks).getSingle()).label, 'Total');
      // OCR text is searchable again (index filled by triggers).
      final hits = await b.db
          .customSelect(
            "SELECT rowid FROM search_index WHERE body LIKE '%March%'",
          )
          .get();
      expect(hits, hasLength(1));

      // The vault opens with the original PIN; biometrics need setting up.
      final overview = ok(await b.vault.overview());
      expect(overview.status, VaultStatus.locked);
      expect(overview.biometricsEnabled, isFalse);
      expect(ok(await b.vault.unlockWithPin('135790')), isA<UnlockSucceeded>());
      final item = ok(await b.vaultItems.items()).single;
      final opened = ok(await b.vaultItems.open(item.id));
      expect(utf8.decode(opened.bytes), 'TOP SECRET P<IND');

      final history = await b.backup.watchHistory().first;
      expect(history.single.kind, BackupKind.restore);
      expect(history.single.status, BackupStatus.success);
    },
  );

  test(
    'restoring onto the same library adds nothing and overwrites nothing',
    () async {
      await fillLibrary(a);
      ok(await a.backup.createBackup());
      final before = await a.storedFileCount();
      final docsBefore = await a.db.select(a.db.documents).get();

      await a.pickBackup(saved);
      final preview = ok(await a.backup.pickAndCheck())!;
      expect(preview.alreadyInLibrary, 2);
      expect(preview.vaultMode, VaultRestoreMode.addToVault);
      final result = ok(await a.backup.restore(restoreSettings: false));
      expect(result.documentsRestored, 0);
      expect(result.documentsSkipped, 2);
      expect(result.foldersCreated, 0, reason: 'existing Bills folder reused');
      expect(result.vaultFilesRestored, 0);
      expect(await a.storedFileCount(), before);
      final docsAfter = await a.db.select(a.db.documents).get();
      expect(docsAfter, docsBefore);
    },
  );

  test(
    'a document changed since keeps both copies under unique names',
    () async {
      await a.import([('notes.txt', 'version one')]);
      ok(await a.backup.createBackup());
      final b = await Device.create(File(p.join(out.path, 'x.zip')));
      addTearDown(b.dispose);
      await b.import([('notes.txt', 'version two')]);
      await b.pickBackup(saved);
      ok(await b.backup.pickAndCheck());
      ok(await b.backup.restore(restoreSettings: false));
      final names = (await b.db.select(b.db.documents).get()).map(
        (d) => d.name,
      );
      expect(names, unorderedEquals(['notes.txt', 'notes (1).txt']));
    },
  );

  test('a different vault on this device is left alone', () async {
    await fillLibrary(a);
    ok(await a.backup.createBackup());
    final b = await Device.create(File(p.join(out.path, 'x.zip')));
    addTearDown(b.dispose);
    ok(await b.vault.setUp('246802'));
    await b.pickBackup(saved);
    final preview = ok(await b.backup.pickAndCheck())!;
    expect(preview.vaultMode, VaultRestoreMode.differentVault);
    final result = ok(await b.backup.restore(restoreSettings: false));
    expect(result.vaultSkipped, 1);
    expect(result.vaultFilesRestored, 0);
    expect(await b.db.select(b.db.vaultDocuments).get(), isEmpty);
    expect(result.settingsRestored, isFalse);
    expect(b.prefs.getString(PreferenceKeys.themeMode), isNull);
  });

  group('validation before restore', () {
    Future<AppFailure> checkFails(Device d, File file) async {
      await d.pickBackup(file);
      final failure = err(await d.backup.pickAndCheck());
      expect(await d.backupsFolderEmpty(), isTrue, reason: 'staging removed');
      expect(await d.db.select(d.db.documents).get(), isEmpty);
      return failure;
    }

    Future<Device> freshDevice() async {
      final b = await Device.create(File(p.join(out.path, 'x.zip')));
      addTearDown(b.dispose);
      return b;
    }

    /// Rewrites the saved archive, changing entries with [edit].
    Future<File> rewrite(
      List<int>? Function(String name, List<int> bytes) edit,
    ) async {
      final input = InputFileStream(saved.path);
      final archive = ZipDecoder().decodeStream(input);
      final target = File(p.join(out.path, 'edited.zip'));
      final encoder = ZipFileEncoder()..create(target.path);
      for (final f in archive.files) {
        final bytes = edit(f.name, f.readBytes()!);
        if (bytes != null) {
          encoder.addArchiveFile(ArchiveFile.bytes(f.name, bytes));
        }
      }
      encoder.closeSync();
      input.closeSync();
      return target;
    }

    test('a changed byte in any file is caught by its SHA-256', () async {
      await a.import([('a.txt', 'alpha content')]);
      ok(await a.backup.createBackup());
      final tampered = await rewrite(
        (name, bytes) =>
            name.startsWith('files/') ? (List.of(bytes)..[0] ^= 1) : bytes,
      );
      final failure = await checkFails(await freshDevice(), tampered);
      expect(failure, isA<BackupFailure>());
      expect(failure.message, contains('damaged'));
    });

    test('a missing file is caught', () async {
      await a.import([('a.txt', 'alpha content')]);
      ok(await a.backup.createBackup());
      final cut = await rewrite(
        (name, bytes) => name.startsWith('files/') ? null : bytes,
      );
      expect(
        (await checkFails(await freshDevice(), cut)).message,
        contains('damaged'),
      );
    });

    test('paths outside the backup layout are refused', () async {
      await a.import([('a.txt', 'alpha content')]);
      ok(await a.backup.createBackup());
      final evil = await rewrite((name, bytes) {
        if (name != 'manifest.json') return bytes;
        final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
        (m['files'] as List).add({
          'path': '../../evil.txt',
          'size': 1,
          'sha256': 'a' * 64,
        });
        return utf8.encode(jsonEncode(m));
      });
      expect(
        (await checkFails(await freshDevice(), evil)).message,
        contains('damaged'),
      );
      expect(BackupFormat.isAllowedPath('files/../x'), isFalse);
      expect(BackupFormat.isAllowedPath('/etc/passwd'), isFalse);
      expect(BackupFormat.isAllowedPath('files/ab12.pdf'), isTrue);
    });

    test(
      'a backup from a newer version is refused with a clear message',
      () async {
        await a.import([('a.txt', 'alpha content')]);
        ok(await a.backup.createBackup());
        final newer = await rewrite((name, bytes) {
          if (name != 'manifest.json') return bytes;
          final m = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
          m['formatVersion'] = 99;
          return utf8.encode(jsonEncode(m));
        });
        expect(
          (await checkFails(await freshDevice(), newer)).message,
          contains('newer version'),
        );
      },
    );

    test('a file that is not a backup is refused', () async {
      final junk = File(p.join(out.path, 'junk.zip'))
        ..writeAsStringSync('nope');
      expect(
        (await checkFails(await freshDevice(), junk)).message,
        'This file is not a DocuSmart backup.',
      );
      final otherZip = File(p.join(out.path, 'other.zip'));
      ZipFileEncoder()
        ..create(otherZip.path)
        ..addArchiveFile(ArchiveFile.string('readme.txt', 'hello'))
        ..closeSync();
      // An empty or foreign ZIP has no manifest.
      expect(
        (await checkFails(await freshDevice(), otherZip)).message,
        'This file is not a DocuSmart backup.',
      );
    });

    test('no file picked returns null and changes nothing', () async {
      final b = await freshDevice();
      expect(ok(await b.backup.pickAndCheck()), isNull);
      expect(
        err(await b.backup.restore(restoreSettings: false)),
        isA<InvalidInputFailure>(),
      );
    });
  });

  test('closing the save dialog keeps nothing and records it', () async {
    await a.import([('a.txt', 'alpha')]);
    a.destination.accept = false;
    expect(ok(await a.backup.createBackup()), isA<BackupNotSaved>());
    expect(saved.existsSync(), isFalse);
    expect(await a.backupsFolderEmpty(), isTrue);
    final history = await a.backup.watchHistory().first;
    expect(history.single.status, BackupStatus.cancelled);
  });

  test('not enough space stops before writing anything', () async {
    await a.import([('a.txt', 'alpha')]);
    (a.disk as FakeDiskSpace).free = 1024;
    expect(err(await a.backup.createBackup()), isA<LowStorageFailure>());
    expect(a.destination.calls, 0);
    expect(await a.backupsFolderEmpty(), isTrue);
  });

  test('cancel while packing stops and cleans up', () async {
    await a.import([
      for (var i = 0; i < 5; i++) ('f$i.txt', 'x' * 200000 + '$i'),
    ]);
    final token = CancelToken();
    final result = await a.backup.createBackup(
      cancelToken: token,
      onProgress: (progress) {
        if (progress.stage == BackupStage.packing) token.cancel();
      },
    );
    expect(err(result), isA<CancelledFailure>());
    expect(a.destination.calls, 0);
    expect(await a.backupsFolderEmpty(), isTrue);
  });

  test('missing library files are reported, not fatal', () async {
    final [id] = await a.import([('gone.txt', 'soon gone')]);
    await a.import([('kept.txt', 'kept')]);
    final row = await (a.db.select(
      a.db.documents,
    )..where((d) => d.id.equals(id))).getSingle();
    await a.storage.resolve(row.relativePath).delete();
    final outcome = ok(await a.backup.createBackup()) as BackupSaved;
    expect(outcome.documentCount, 1);
    expect(outcome.missingFiles, 1);
  });

  test('recycle bin items are not backed up', () async {
    final [id] = await a.import([('old.txt', 'old')]);
    await a.import([('new.txt', 'new')]);
    ok(await a.files.moveToRecycleBin(documentIds: {id}));
    final outcome = ok(await a.backup.createBackup()) as BackupSaved;
    expect(outcome.documentCount, 1);
  });
}
