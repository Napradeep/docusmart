import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/services/thumbnail_cache.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:docusmart/shared/models/library_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_helpers.dart';

ImportSource source(String name, String content) => ImportSource(
  name: name,
  openRead: () => Stream.value(utf8.encode(content)),
);

T ok<T>(Result<T> result) => switch (result) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

AppFailure err<T>(Result<T> result) => switch (result) {
  Ok() => throw TestFailure('Expected Err, got Ok'),
  Err(:final failure) => failure,
};

void main() {
  late AppDatabase db;
  late TempStorageDirectories dirs;
  late AppStorageService storage;
  late FileRepositoryImpl repo;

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
    repo = FileRepositoryImpl(db, storage, ErrorMapper(logger), logger);
  });

  tearDown(() async {
    await db.close();
    await dirs.dispose();
  });

  /// Imports files and returns the created documents in import order.
  Future<List<Document>> importFiles(
    Map<String, String> files, {
    int? folderId,
    bool includeDuplicates = false,
  }) async {
    final batch = ok(
      await repo.stageImport([
        for (final e in files.entries) source(e.key, e.value),
      ]),
    );
    ok(
      await repo.commitImport(
        batch.items,
        folderId: folderId,
        includeDuplicates: includeDuplicates,
      ),
    );
    final listing = ok(
      await repo.listFolder(
        folderId: folderId,
        sort: const FileSort(field: SortField.date),
      ),
    );
    return listing.documents;
  }

  group('import', () {
    test('copies files into app storage with metadata and checksum', () async {
      final docs = await importFiles({'Report.PDF': '%PDF-1.4 hello'});
      final doc = docs.single;
      expect(doc.name, 'Report.PDF');
      expect(doc.extension, 'pdf');
      expect(doc.fileType, DocumentFileType.pdf);
      expect(doc.mimeType, 'application/pdf');
      expect(doc.sizeBytes, 14);
      expect(doc.checksum, hasLength(64));
      expect(doc.source, DocumentSource.imported);
      expect(doc.relativePath, startsWith('Documents/'));
      // Stored under a random name, not the display name.
      expect(doc.relativePath.contains('Report'), isFalse);
      expect(
        await storage.resolve(doc.relativePath).readAsString(),
        '%PDF-1.4 hello',
      );
    });

    test(
      'detects duplicates by checksum, in the library and in the batch',
      () async {
        await importFiles({'a.txt': 'same'});
        final batch = ok(
          await repo.stageImport([
            source('b.txt', 'same'),
            source('c.txt', 'other'),
            source('d.txt', 'other'),
          ]),
        );
        expect(batch.items.map((i) => i.duplicateOfName), [
          'a.txt',
          null,
          'c.txt',
        ]);
        expect(batch.duplicateCount, 2);

        final result = ok(await repo.commitImport(batch.items));
        expect(result.imported, 1);
        expect(result.skippedDuplicates, 2);
        expect(result.failed, 0);
        expect(result.documentIds, hasLength(1));
      },
    );

    test('imports duplicates when the user asks to', () async {
      await importFiles({'a.txt': 'same'});
      final docs = await importFiles({
        'a.txt': 'same',
      }, includeDuplicates: true);
      expect(docs.map((d) => d.name), ['a.txt', 'a (1).txt']);
    });

    test('a file deleted to the recycle bin is not a duplicate', () async {
      final doc = (await importFiles({'a.txt': 'x'})).single;
      ok(await repo.moveToRecycleBin(documentIds: {doc.id}));
      final batch = ok(await repo.stageImport([source('a.txt', 'x')]));
      expect(batch.items.single.isDuplicate, isFalse);
    });

    test(
      'an unreadable file is counted as failed, others still import',
      () async {
        final batch = ok(
          await repo.stageImport([
            source('good.txt', 'ok'),
            ImportSource(
              name: 'bad.txt',
              openRead: () => Stream.error(const FileSystemException('denied')),
            ),
          ]),
        );
        expect(batch.items, hasLength(1));
        expect(batch.failed, 1);
        final result = ok(
          await repo.commitImport(batch.items, previouslyFailed: batch.failed),
        );
        expect(result.imported, 1);
        expect(result.failed, 1);
      },
    );

    test('cancelling removes temporary files', () async {
      final token = CancelToken()..cancel();
      final result = await repo.stageImport([
        source('a.txt', 'x'),
      ], cancelToken: token);
      expect(err(result), isA<CancelledFailure>());
      expect(storage.tempDir.listSync(), isEmpty);
    });

    test('temporary files are removed after commit', () async {
      await importFiles({'a.txt': '1', 'b.txt': '2'});
      expect(storage.tempDir.listSync(), isEmpty);
    });

    test('unsafe names are sanitised', () async {
      final docs = await importFiles({'../../evil:name.txt': 'x'});
      expect(docs.single.name, '_.._evil_name.txt');
    });
  });

  group('folders', () {
    test('create, nest and list with item counts', () async {
      final bills = ok(await repo.createFolder('Bills'));
      final y2026 = ok(await repo.createFolder('2026', parentId: bills.id));
      await importFiles({'a.txt': 'a'}, folderId: bills.id);

      final root = ok(await repo.listFolder());
      expect(root.folders.single.name, 'Bills');
      expect(root.folders.single.itemCount, 2);

      final inner = ok(await repo.listFolder(folderId: y2026.id));
      expect(inner.breadcrumbs.map((f) => f.name), ['Bills', '2026']);
    });

    test('rejects duplicate sibling names, ignoring case', () async {
      ok(await repo.createFolder('Bills'));
      expect(err(await repo.createFolder('bills')), isA<InvalidInputFailure>());
      expect(err(await repo.createFolder('   ')), isA<InvalidInputFailure>());
    });

    test('rename checks for conflicts', () async {
      final a = ok(await repo.createFolder('A'));
      ok(await repo.createFolder('B'));
      expect(
        err(await repo.renameFolder(a.id, 'B')),
        isA<InvalidInputFailure>(),
      );
      ok(await repo.renameFolder(a.id, 'C'));
      expect(ok(await repo.listFolder()).folders.map((f) => f.name), [
        'B',
        'C',
      ]);
    });

    test('a folder cannot be moved into itself or a subfolder', () async {
      final a = ok(await repo.createFolder('A'));
      final b = ok(await repo.createFolder('B', parentId: a.id));
      expect(
        err(await repo.moveItems(folderIds: {a.id}, targetFolderId: b.id)),
        isA<InvalidInputFailure>(),
      );
      expect(
        err(await repo.moveItems(folderIds: {a.id}, targetFolderId: a.id)),
        isA<InvalidInputFailure>(),
      );
    });

    test('moving renames on conflict', () async {
      final a = ok(await repo.createFolder('A'));
      final target = ok(await repo.createFolder('T'));
      ok(await repo.createFolder('A', parentId: target.id));
      ok(await repo.moveItems(folderIds: {a.id}, targetFolderId: target.id));
      final inner = ok(await repo.listFolder(folderId: target.id));
      expect(inner.folders.map((f) => f.name), ['A', 'A (1)']);
    });

    test('listing a missing folder fails with NotFound', () async {
      expect(err(await repo.listFolder(folderId: 999)), isA<NotFoundFailure>());
    });
  });

  group('documents', () {
    test('rename keeps the extension and checks conflicts', () async {
      final docs = await importFiles({'a.pdf': '1', 'b.pdf': '2'});
      ok(await repo.renameDocument(docs[0].id, 'Invoice'));
      expect(
        err(await repo.renameDocument(docs[1].id, 'invoice')),
        isA<InvalidInputFailure>(),
      );
      final details = ok(await repo.documentDetails(docs[0].id));
      expect(details.document.name, 'Invoice.pdf');
    });

    test('move and copy between folders', () async {
      final folder = ok(await repo.createFolder('F'));
      final doc = (await importFiles({'a.txt': 'hello'})).single;

      expect(
        ok(await repo.copyDocuments({doc.id}, targetFolderId: folder.id)),
        1,
      );
      ok(
        await repo.moveItems(documentIds: {doc.id}, targetFolderId: folder.id),
      );

      final inside = ok(await repo.listFolder(folderId: folder.id)).documents;
      expect(inside.map((d) => d.name), ['a (1).txt', 'a.txt']);
      expect(inside[0].relativePath, isNot(inside[1].relativePath));
      expect(
        await storage.resolve(inside[0].relativePath).readAsString(),
        'hello',
      );
      expect(ok(await repo.listFolder()).documents, isEmpty);
    });

    test('star and unstar', () async {
      final doc = (await importFiles({'a.txt': '1'})).single;
      ok(await repo.setFavorite({doc.id}, favorite: true));
      expect(
        ok(await repo.documentDetails(doc.id)).document.isFavorite,
        isTrue,
      );
      ok(await repo.setFavorite({doc.id}, favorite: false));
      expect(
        ok(await repo.documentDetails(doc.id)).document.isFavorite,
        isFalse,
      );
    });

    test('filter and sort', () async {
      await importFiles({'b.pdf': '22', 'a.txt': '1', 'c.png': '333'});
      final pdfs = ok(await repo.listFolder(filter: DocumentFileType.pdf));
      expect(pdfs.documents.map((d) => d.name), ['b.pdf']);
      expect(pdfs.folders, isEmpty);

      Future<List<String>> names(SortField field, bool asc) async => ok(
        await repo.listFolder(
          sort: FileSort(field: field, ascending: asc),
        ),
      ).documents.map((d) => d.name).toList();

      expect(await names(SortField.name, true), ['a.txt', 'b.pdf', 'c.png']);
      expect(await names(SortField.name, false), ['c.png', 'b.pdf', 'a.txt']);
      expect(await names(SortField.size, false), ['c.png', 'b.pdf', 'a.txt']);
      expect(await names(SortField.type, true), ['b.pdf', 'c.png', 'a.txt']);
    });

    test('pagination returns pages and hasMore', () async {
      await importFiles({for (var i = 0; i < 5; i++) 'f$i.txt': '$i'});
      final first = ok(await repo.listFolder(limit: 2));
      expect(first.documents.map((d) => d.name), ['f0.txt', 'f1.txt']);
      expect(first.hasMore, isTrue);
      final last = ok(await repo.listFolder(offset: 4, limit: 2));
      expect(last.documents.map((d) => d.name), ['f4.txt']);
      expect(last.hasMore, isFalse);
    });

    test('details report a missing file', () async {
      final doc = (await importFiles({'a.txt': '1'})).single;
      await storage.resolve(doc.relativePath).delete();
      expect(ok(await repo.documentDetails(doc.id)).fileExists, isFalse);
      expect(
        err(await repo.prepareForSharing({doc.id})),
        isA<MissingFileFailure>(),
      );
    });

    test(
      'external open copies with the display name and counts the open',
      () async {
        final doc = (await importFiles({'My Notes.txt': 'n'})).single;
        final exported = ok(await repo.prepareForExternalOpen(doc.id));
        expect(exported.file.path, endsWith('My Notes.txt'));
        expect(exported.mimeType, 'text/plain');
        final after = ok(await repo.documentDetails(doc.id)).document;
        expect(after.openCount, 1);
        expect(after.lastAccessedAt, isNotNull);
      },
    );

    test('sharing uses display names and keeps them unique', () async {
      final folder = ok(await repo.createFolder('F'));
      final a = (await importFiles({'x.txt': '1'})).single;
      final b = (await importFiles({'x.txt': '2'}, folderId: folder.id)).single;
      final files = ok(await repo.prepareForSharing({a.id, b.id}));
      expect(files.map((f) => f.file.uri.pathSegments.last), [
        'x.txt',
        'x (1).txt',
      ]);
    });
  });

  group('recycle bin', () {
    test('deleting a folder moves its whole subtree to the bin', () async {
      final a = ok(await repo.createFolder('A'));
      final b = ok(await repo.createFolder('B', parentId: a.id));
      await importFiles({'in-b.txt': '1'}, folderId: b.id);
      await importFiles({'root.txt': '2'});

      ok(await repo.moveToRecycleBin(folderIds: {a.id}));

      final root = ok(await repo.listFolder());
      expect(root.folders, isEmpty);
      expect(root.documents.map((d) => d.name), ['root.txt']);
      final bin = ok(await repo.recycleBin());
      expect(bin.folders.map((f) => f.name), ['A']);
      expect(bin.documents, isEmpty, reason: 'nested items stay inside A');
    });

    test('restoring a folder brings back what was deleted with it', () async {
      final a = ok(await repo.createFolder('A'));
      final docs = await importFiles({
        '1.txt': '1',
        '2.txt': '2',
      }, folderId: a.id);
      ok(await repo.moveToRecycleBin(documentIds: {docs[0].id}));
      // Different timestamp for the folder deletion.
      repo = FileRepositoryImpl(
        db,
        storage,
        ErrorMapper(silentLogger()),
        silentLogger(),
        clock: () => DateTime.now().add(const Duration(minutes: 1)),
      );
      ok(await repo.moveToRecycleBin(folderIds: {a.id}));
      ok(await repo.restore(folderIds: {a.id}));

      final inside = ok(await repo.listFolder(folderId: a.id)).documents;
      expect(inside.map((d) => d.name), ['2.txt']);
      expect(ok(await repo.recycleBin()).documents.map((d) => d.name), [
        '1.txt',
      ]);
    });

    test(
      'a document restored while its folder is in the bin goes to the root',
      () async {
        final a = ok(await repo.createFolder('A'));
        final doc = (await importFiles({'x.txt': '1'}, folderId: a.id)).single;
        ok(await repo.moveToRecycleBin(documentIds: {doc.id}));
        ok(await repo.moveToRecycleBin(folderIds: {a.id}));
        ok(await repo.restore(documentIds: {doc.id}));
        expect(ok(await repo.listFolder()).documents.single.folderId, isNull);
      },
    );

    test('permanently deleting a folder deletes what is inside it', () async {
      final a = ok(await repo.createFolder('A'));
      final doc = (await importFiles({'x.txt': '1'}, folderId: a.id)).single;
      ok(await repo.moveToRecycleBin(documentIds: {doc.id}));
      ok(await repo.moveToRecycleBin(folderIds: {a.id}));
      ok(await repo.deletePermanently(folderIds: {a.id}));
      expect(err(await repo.documentDetails(doc.id)), isA<NotFoundFailure>());
    });

    test('thumbnails go when their files leave the library', () async {
      final logger = silentLogger();
      final renderer = FakeThumbnailRenderer()
        ..result = Uint8List.fromList([1]);
      final thumbs = ThumbnailCache(
        Directory(p.join(dirs.base.path, 'thumbs')),
        renderer,
        logger,
      );
      repo = FileRepositoryImpl(
        db,
        storage,
        ErrorMapper(logger),
        logger,
        thumbnails: thumbs,
      );
      final docs = await importFiles({'a.pdf': '%PDF-1.4 a', 'b.pdf': 'b'});
      File thumbOf(Document d) =>
          File(p.join(dirs.base.path, 'thumbs', '${d.checksum}.png'));
      for (final d in docs) {
        await thumbs.load(
          checksum: d.checksum,
          path: storage.resolve(d.relativePath).path,
          type: DocumentFileType.pdf,
        );
        expect(thumbOf(d).existsSync(), isTrue);
      }

      // In the recycle bin it is still the user's file: kept.
      ok(await repo.moveToRecycleBin(documentIds: {docs[0].id}));
      expect(thumbOf(docs[0]).existsSync(), isTrue);
      // Deleted for good (also how Move to vault removes it): gone.
      ok(await repo.deletePermanently(documentIds: {docs[0].id}));
      expect(thumbOf(docs[0]).existsSync(), isFalse);
      expect(thumbOf(docs[1]).existsSync(), isTrue);

      ok(await repo.moveToRecycleBin(documentIds: {docs[1].id}));
      ok(await repo.emptyRecycleBin());
      expect(thumbOf(docs[1]).existsSync(), isFalse);
    });

    test('restore renames on a name conflict', () async {
      final doc = (await importFiles({'x.txt': '1'})).single;
      ok(await repo.moveToRecycleBin(documentIds: {doc.id}));
      await importFiles({'x.txt': '2'});
      ok(await repo.restore(documentIds: {doc.id}));
      expect(ok(await repo.listFolder()).documents.map((d) => d.name).toSet(), {
        'x.txt',
        'x (1).txt',
      });
    });

    test(
      'permanent delete removes rows and files, only from the bin',
      () async {
        final doc = (await importFiles({'x.txt': '1'})).single;
        final file = storage.resolve(doc.relativePath);

        ok(await repo.deletePermanently(documentIds: {doc.id}));
        expect(await file.exists(), isTrue, reason: 'not in the bin yet');

        ok(await repo.moveToRecycleBin(documentIds: {doc.id}));
        ok(await repo.deletePermanently(documentIds: {doc.id}));
        expect(await file.exists(), isFalse);
        expect(err(await repo.documentDetails(doc.id)), isA<NotFoundFailure>());
      },
    );

    test('emptying the bin removes nested folders and their files', () async {
      final a = ok(await repo.createFolder('A'));
      final b = ok(await repo.createFolder('B', parentId: a.id));
      final doc = (await importFiles({'x.txt': '1'}, folderId: b.id)).single;
      final file = storage.resolve(doc.relativePath);
      ok(await repo.moveToRecycleBin(folderIds: {a.id}));

      ok(await repo.emptyRecycleBin());

      expect(ok(await repo.recycleBin()).isEmpty, isTrue);
      expect(await db.select(db.folders).get(), isEmpty);
      expect(await db.select(db.documents).get(), isEmpty);
      expect(await file.exists(), isFalse);
    });
  });

  test('watchChanges emits when the library changes', () async {
    final events = <void>[];
    final sub = repo.watchChanges().listen(events.add);
    ok(await repo.createFolder('A'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(events, isNotEmpty);
    await sub.cancel();
  });
}
