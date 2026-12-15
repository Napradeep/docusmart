// Runs on a device or simulator: flutter test integration_test/backup_device_test.dart
//
// Uses real storage, the real ZIP worker isolate and the native free-space
// channel. The system save dialog cannot be driven by a test, so a stand-in
// copies the finished file instead.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/disk_space.dart';
import 'package:docusmart/features/backup/domain/backup_models.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/vault/domain/vault_models.dart';
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

import '../test/helpers/backup_fakes.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('free space is reported by the platform', (tester) async {
    final free = await const PlatformDiskSpace().freeBytes();
    // ignore: avoid_print
    print(
      'BACKUP free space ${free == null ? 'unknown' : '${free ~/ (1 << 20)} MB'}',
    );
    expect(free, isNotNull);
    expect(free, greaterThan(0));
  });

  testWidgets('back up 8 MB with a vault, restore on a fresh library', (
    tester,
  ) async {
    final out = await Directory.systemTemp.createTemp('backup-device');
    final saved = File(p.join(out.path, 'saved.zip'));
    const disk = PlatformDiskSpace();
    final a = await Device.create(saved, disk: disk);
    final b = await Device.create(File(p.join(out.path, 'x.zip')), disk: disk);
    try {
      final random = Random(7);
      final big = List.generate(8 << 20, (_) => random.nextInt(256));
      final staged = ok(
        await a.files.stageImport([
          ImportSource(name: 'scan.pdf', openRead: () => Stream.value(big)),
          ImportSource(
            name: 'தமிழ் குறிப்பு.txt',
            openRead: () => Stream.value(utf8.encode('வணக்கம்')),
          ),
        ]),
      );
      ok(await a.files.commitImport(staged.items));
      ok(await a.vault.setUp('135790'));
      ok(
        await a.vaultItems.add([
          ImportSource(
            name: 'id.txt',
            openRead: () => Stream.value(utf8.encode('SECRET')),
          ),
        ]),
      );
      a.vault.lock();

      final sw = Stopwatch()..start();
      final outcome = ok(await a.backup.createBackup()) as BackupSaved;
      final backupMs = sw.elapsedMilliseconds;
      expect(outcome.documentCount, 2);
      expect(outcome.vaultFileCount, 1);
      expect(latin1.decode(saved.readAsBytesSync()), isNot(contains('SECRET')));

      b.picker.nextBackup = ImportSource(
        name: 'saved.zip',
        openRead: saved.openRead,
      );
      sw.reset();
      final preview = ok(await b.backup.pickAndCheck())!;
      final checkMs = sw.elapsedMilliseconds;
      expect(preview.vaultMode, VaultRestoreMode.restoreVault);
      sw.reset();
      final result = ok(await b.backup.restore(restoreSettings: false));
      final restoreMs = sw.elapsedMilliseconds;
      expect(result.documentsRestored, 2);
      expect(result.vaultFilesRestored, 1);
      // ignore: avoid_print
      print(
        'BACKUP ${outcome.sizeBytes ~/ 1024} KB: backup ${backupMs}ms, '
        'check ${checkMs}ms, restore ${restoreMs}ms',
      );

      final docs = await b.db.select(b.db.documents).get();
      final pdf = docs.singleWhere((d) => d.name == 'scan.pdf');
      expect(await b.storage.resolve(pdf.relativePath).readAsBytes(), big);
      expect(docs.map((d) => d.name), contains('தமிழ் குறிப்பு.txt'));
      expect(ok(await b.vault.unlockWithPin('135790')), isA<UnlockSucceeded>());
      final item = ok(await b.vaultItems.items()).single;
      expect(utf8.decode(ok(await b.vaultItems.open(item.id)).bytes), 'SECRET');
    } finally {
      await a.dispose();
      await b.dispose();
      await out.delete(recursive: true);
    }
  });
}
