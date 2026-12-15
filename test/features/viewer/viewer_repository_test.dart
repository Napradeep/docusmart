import 'dart:convert';

import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/viewer/data/viewer_repository_impl.dart';
import 'package:docusmart/features/viewer/domain/viewer_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:docusmart/shared/models/library_models.dart';
import 'package:drift/drift.dart' show TableUpdate;
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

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
  late FileRepositoryImpl files;
  late ViewerRepositoryImpl viewer;
  final now = DateTime(2026, 12, 1, 9, 30);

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
    viewer = ViewerRepositoryImpl(
      db,
      storage,
      errors,
      logger,
      clock: () => now,
    );
  });

  tearDown(() async {
    await db.close();
    await dirs.dispose();
  });

  Future<Document> importOne(String name, [String? content]) async {
    final batch = ok(
      await files.stageImport([
        ImportSource(
          name: name,
          openRead: () => Stream.value(utf8.encode(content ?? name)),
        ),
      ]),
    );
    ok(await files.commitImport(batch.items));
    final listing = ok(
      await files.listFolder(
        folderId: null,
        sort: const FileSort(field: SortField.date),
      ),
    );
    return listing.documents.firstWhere((d) => d.name == name);
  }

  Future<DocumentRow> row(int id) =>
      (db.select(db.documents)..where((d) => d.id.equals(id))).getSingle();

  group('ViewerKind', () {
    test('picks the viewer by extension', () async {
      expect(
        ViewerKind.of(await importOne('a.pdf', '%PDF-1.4')),
        ViewerKind.pdf,
      );
      expect(ViewerKind.of(await importOne('b.JPG')), ViewerKind.image);
      expect(ViewerKind.of(await importOne('c.webp')), ViewerKind.image);
      expect(ViewerKind.of(await importOne('d.md')), ViewerKind.text);
      expect(ViewerKind.of(await importOne('e.csv')), ViewerKind.text);
      expect(ViewerKind.of(await importOne('f.docx')), ViewerKind.external);
      expect(ViewerKind.of(await importOne('g.pptx')), ViewerKind.external);
      expect(ViewerKind.of(await importOne('h.zip')), ViewerKind.external);
    });
  });

  group('open', () {
    test('returns the file and records the open', () async {
      final doc = await importOne('notes.txt', 'hello');
      final opened = ok(await viewer.open(doc.id));

      expect(opened.kind, ViewerKind.text);
      expect(await opened.file.readAsString(), 'hello');
      final updated = await row(doc.id);
      expect(updated.openCount, 1);
      expect(updated.lastAccessedAt, now);
      final history = await (db.select(
        db.documentHistory,
      )..where((h) => h.documentId.equals(doc.id))).get();
      expect(history.map((h) => h.action), contains(DocumentAction.opened));
    });

    test('notifies library watchers so Recent updates', () async {
      final doc = await importOne('notes.txt');
      final updates = <Set<TableUpdate>>[];
      final sub = db.tableUpdates().listen(updates.add);
      ok(await viewer.open(doc.id));
      await pumpEventQueue();
      await sub.cancel();
      expect(
        updates.expand((u) => u).map((u) => u.table),
        contains('documents'),
      );
    });

    test('fails for unknown and recycled documents', () async {
      expect(err(await viewer.open(999)), isA<NotFoundFailure>());
      final doc = await importOne('old.txt');
      ok(await files.moveToRecycleBin(documentIds: {doc.id}));
      expect(err(await viewer.open(doc.id)), isA<NotFoundFailure>());
    });

    test('fails with MissingFile when the stored file is gone', () async {
      final doc = await importOne('gone.txt');
      await storage.resolve(doc.relativePath).delete();
      expect(err(await viewer.open(doc.id)), isA<MissingFileFailure>());
      expect((await row(doc.id)).openCount, 0);
    });
  });

  group('reading position', () {
    test('saves last page and page count', () async {
      final doc = await importOne('book.pdf', '%PDF-1.4');
      await viewer.saveLastPage(doc.id, 7);
      await viewer.savePageCount(doc.id, 12);
      final updated = await row(doc.id);
      expect(updated.lastPage, 7);
      expect(updated.pageCount, 12);
    });

    test('does not throw when the database fails', () async {
      final doc = await importOne('book.pdf', '%PDF-1.4');
      await db.customStatement('DROP TABLE documents');
      await viewer.saveLastPage(doc.id, 3);
      await viewer.savePageCount(doc.id, 3);
    });
  });

  group('bookmarks', () {
    test('add, list in page order, ignore duplicates, remove', () async {
      final doc = await importOne('book.pdf', '%PDF-1.4');
      ok(await viewer.addBookmark(doc.id, 9));
      ok(await viewer.addBookmark(doc.id, 2));
      ok(await viewer.addBookmark(doc.id, 9));

      var list = ok(await viewer.bookmarks(doc.id));
      expect(list.map((b) => b.pageNumber), [2, 9]);
      expect(list.first.createdAt, now);

      ok(await viewer.removeBookmark(doc.id, 2));
      list = ok(await viewer.bookmarks(doc.id));
      expect(list.map((b) => b.pageNumber), [9]);
    });

    test('are removed with the document', () async {
      final doc = await importOne('book.pdf', '%PDF-1.4');
      ok(await viewer.addBookmark(doc.id, 1));
      ok(await files.moveToRecycleBin(documentIds: {doc.id}));
      ok(await files.deletePermanently(documentIds: {doc.id}));
      expect(await db.select(db.bookmarks).get(), isEmpty);
    });
  });
}
