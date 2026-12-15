import 'dart:io';

import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/test_helpers.dart';

void main() {
  late TempStorageDirectories dirs;
  late RecordingBackupExclusion exclusion;
  late AppStorageService storage;

  setUp(() async {
    dirs = await TempStorageDirectories.create();
    exclusion = RecordingBackupExclusion();
    storage = AppStorageService(
      directories: dirs,
      backupExclusion: exclusion,
      logger: silentLogger(),
    );
    await storage.init();
  });

  tearDown(() => dirs.dispose());

  test('init creates the DocuSmart folder layout', () async {
    expect(p.basename(storage.root.path), 'DocuSmart');
    for (final folder in StorageFolder.values) {
      expect(
        await storage.folder(folder).exists(),
        isTrue,
        reason: folder.dirName,
      );
    }
    expect(await storage.tempDir.exists(), isTrue);
  });

  test(
    'init excludes the storage root and database folder from backup',
    () async {
      final dbDir = await dirs.databaseBase();
      expect(exclusion.excluded, [storage.root.path, dbDir.path]);
    },
  );

  test('a failing backup exclusion does not stop start-up', () async {
    final other = AppStorageService(
      directories: dirs,
      backupExclusion: RecordingBackupExclusion(fail: true),
      logger: silentLogger(),
    );
    await other.init();
    expect(other.isInitialized, isTrue);
  });

  test('init clears leftover temporary files but keeps documents', () async {
    final leftover = File(p.join(storage.tempDir.path, 'old.tmp'));
    await leftover.writeAsString('x');
    final doc = storage.resolve('Documents/keep.txt');
    await doc.writeAsString('keep');

    await storage.init();

    expect(await leftover.exists(), isFalse);
    expect(await doc.exists(), isTrue);
  });

  test('resolve and toRelative round-trip with forward slashes', () {
    final file = storage.resolve('Documents/sub/a.pdf');
    expect(file.path, p.join(storage.root.path, 'Documents', 'sub', 'a.pdf'));
    expect(storage.toRelative(file.path), 'Documents/sub/a.pdf');
    expect(
      storage.relativePathFor(StorageFolder.scanned, 'scan.pdf'),
      'Scanned/scan.pdf',
    );
  });

  test('resolve rejects paths that escape the storage root', () {
    for (final bad in [
      '../secret',
      'Documents/../../x',
      '/etc/passwd',
      '',
      '  ',
    ]) {
      expect(
        () => storage.resolve(bad),
        throwsA(isA<PathTraversalException>()),
        reason: bad,
      );
    }
    expect(
      () => storage.relativePathFor(StorageFolder.documents, '../../x'),
      throwsA(isA<PathTraversalException>()),
    );
  });

  test('toRelative rejects paths outside the root', () {
    expect(
      () => storage.toRelative(dirs.base.path),
      throwsA(isA<PathTraversalException>()),
    );
    expect(
      () => storage.toRelative(storage.root.path),
      throwsA(isA<PathTraversalException>()),
    );
  });

  test('usedBytes sums every file under the root', () async {
    expect(await storage.usedBytes(), 0);
    await storage.resolve('Documents/a.bin').writeAsBytes(List.filled(1000, 1));
    await storage.resolve('Vault/b.bin').writeAsBytes(List.filled(24, 1));
    expect(await storage.usedBytes(), 1024);
  });

  test('using the service before init throws StateError', () {
    final fresh = AppStorageService(
      directories: dirs,
      backupExclusion: exclusion,
      logger: silentLogger(),
    );
    expect(() => fresh.root, throwsStateError);
  });
}
