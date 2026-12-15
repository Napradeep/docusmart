import 'dart:io';

import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/storage/data/storage_repository_impl.dart';
import 'package:docusmart/features/storage/domain/storage_models.dart';
import 'package:docusmart/features/storage/presentation/bloc/storage_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/backup_fakes.dart';
import '../../helpers/test_helpers.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

void main() {
  late TempStorageDirectories dirs;
  late AppStorageService storage;
  late FakeDiskSpace disk;
  late StorageRepositoryImpl repo;

  setUp(() async {
    dirs = await TempStorageDirectories.create();
    final logger = silentLogger();
    storage = AppStorageService(
      directories: dirs,
      backupExclusion: RecordingBackupExclusion(),
      logger: logger,
    );
    await storage.init();
    disk = FakeDiskSpace()
      ..total = 64000
      ..free = 24000;
    repo = StorageRepositoryImpl(storage, disk, ErrorMapper(logger));
  });

  tearDown(() => dirs.dispose());

  Future<File> write(Directory dir, String name, int bytes) async {
    final file = File(p.join(dir.path, name));
    await file.parent.create(recursive: true);
    return file.writeAsBytes(List.filled(bytes, 1));
  }

  test('reports each area, largest first, and the phone totals', () async {
    await write(storage.folder(StorageFolder.documents), 'a.pdf', 300);
    await write(storage.folder(StorageFolder.scanned), 'nested/s.jpg', 500);
    await write(storage.folder(StorageFolder.vault), 'v.bin', 100);
    await write(storage.tempDir, 'job/x.tmp', 50);

    final report = ok(await repo.report());

    expect(report.categories.first, (StorageCategory.scanned, 500));
    expect(report.categories, hasLength(StorageCategory.values.length));
    expect(report.bytesOf(StorageCategory.documents), 300);
    expect(report.bytesOf(StorageCategory.vault), 100);
    expect(report.bytesOf(StorageCategory.temporary), 50);
    expect(report.bytesOf(StorageCategory.converted), 0);
    expect(report.appBytes, greaterThanOrEqualTo(950));
    expect(report.deviceTotalBytes, 64000);
    expect(report.deviceFreeBytes, 24000);
    expect(report.deviceUsedBytes, 40000);
  });

  test('works when the phone does not report its totals', () async {
    disk
      ..total = null
      ..free = null;
    final report = ok(await repo.report());
    expect(report.deviceTotalBytes, isNull);
    expect(report.deviceUsedBytes, isNull);
  });

  test('clearing removes only old temporary files', () async {
    final old = await write(storage.tempDir, 'old/a.tmp', 400);
    // Dart cannot set a folder's modified time, so use touch.
    await Process.run('touch', ['-t', '202001010000', old.parent.path]);
    final fresh = await write(storage.tempDir, 'fresh.tmp', 70);
    final kept = await write(storage.folder(StorageFolder.documents), 'k', 9);

    final freed = ok(await repo.clearTemporaryFiles());

    expect(freed, 400);
    expect(old.parent.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(kept.existsSync(), isTrue);
  });

  test('bloc loads, clears and reloads the report', () async {
    final old = await write(storage.tempDir, 'old.tmp', 200);
    await old.setLastModified(DateTime.now().subtract(const Duration(days: 1)));
    final bloc = StorageBloc(repo)..add(const StorageLoadRequested());
    addTearDown(bloc.close);

    final loaded = await bloc.stream.firstWhere(
      (s) => s.status == StorageStatus.success,
    );
    expect(loaded.report!.bytesOf(StorageCategory.temporary), 200);

    bloc.add(const StorageClearTemporaryRequested());
    final cleared = await bloc.stream.firstWhere(
      (s) => s.clearedBytes == 200 && !s.clearing,
    );
    expect(cleared.clearedBytes, 200);
    final reloaded = await bloc.stream.firstWhere(
      (s) => s.report!.bytesOf(StorageCategory.temporary) == 0,
    );
    expect(reloaded.failure, isNull);
  });
}
