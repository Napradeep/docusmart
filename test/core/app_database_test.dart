import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

void main() {
  late AppDatabase db;
  final now = DateTime(2026, 12, 12);

  setUp(() => db = inMemoryDatabase());
  tearDown(() => db.close());

  DocumentsCompanion doc(String name, {int? folderId}) =>
      DocumentsCompanion.insert(
        name: name,
        relativePath: 'Documents/$name',
        folderId: Value(folderId),
        mimeType: 'application/pdf',
        extension: 'pdf',
        fileType: DocumentFileType.pdf,
        source: DocumentSource.imported,
        sizeBytes: 10,
        checksum: 'a' * 64,
        createdAt: now,
        updatedAt: now,
      );

  test('creates every table from the spec', () async {
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type IN ('table')")
        .get();
    final names = rows.map((r) => r.read<String>('name')).toSet();
    expect(
      names,
      containsAll([
        'folders',
        'documents',
        'bookmarks',
        'document_history',
        'ocr_pages',
        'search_history',
        'vault_documents',
        'backup_history',
        'search_index',
      ]),
    );
    expect(
      names.any((n) => n.contains('favorite') || n.contains('recent')),
      isFalse,
    );
  });

  test('foreign keys are enforced', () async {
    final enabled = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(enabled.read<int>('foreign_keys'), 1);
    expect(
      () => db.into(db.documents).insert(doc('x.pdf', folderId: 999)),
      throwsA(anything),
    );
  });

  test('a folder that still holds documents cannot be hard-deleted', () async {
    final folderId = await db
        .into(db.folders)
        .insert(
          FoldersCompanion.insert(
            name: 'Bills',
            createdAt: now,
            updatedAt: now,
          ),
        );
    await db.into(db.documents).insert(doc('bill.pdf', folderId: folderId));
    expect(
      () => (db.delete(db.folders)..where((f) => f.id.equals(folderId))).go(),
      throwsA(anything),
    );
  });

  test('deleting a document cascades to bookmarks, history and OCR', () async {
    final id = await db.into(db.documents).insert(doc('a.pdf'));
    await db
        .into(db.bookmarks)
        .insert(
          BookmarksCompanion.insert(documentId: id, pageNo: 3, createdAt: now),
        );
    await db
        .into(db.documentHistory)
        .insert(
          DocumentHistoryCompanion.insert(
            documentId: id,
            action: DocumentAction.opened,
            occurredAt: now,
          ),
        );
    await db
        .into(db.ocrPages)
        .insert(
          OcrPagesCompanion.insert(
            documentId: id,
            pageNo: 1,
            body: 'hello',
            language: 'eng',
            createdAt: now,
            updatedAt: now,
          ),
        );

    await (db.delete(db.documents)..where((d) => d.id.equals(id))).go();

    expect(await db.select(db.bookmarks).get(), isEmpty);
    expect(await db.select(db.documentHistory).get(), isEmpty);
    expect(await db.select(db.ocrPages).get(), isEmpty);
  });

  test('document defaults are set and paths are unique', () async {
    final id = await db.into(db.documents).insert(doc('a.pdf'));
    final row = await (db.select(
      db.documents,
    )..where((d) => d.id.equals(id))).getSingle();
    expect(row.isFavorite, isFalse);
    expect(row.isDeleted, isFalse);
    expect(row.openCount, 0);
    expect(row.lastPage, 0);
    expect(row.lastAccessedAt, isNull);
    expect(() => db.into(db.documents).insert(doc('a.pdf')), throwsA(anything));
  });

  test('a page has only one OCR row', () async {
    final id = await db.into(db.documents).insert(doc('a.pdf'));
    OcrPagesCompanion page() => OcrPagesCompanion.insert(
      documentId: id,
      pageNo: 1,
      body: 't',
      language: 'eng',
      createdAt: now,
      updatedAt: now,
    );
    await db.into(db.ocrPages).insert(page());
    expect(() => db.into(db.ocrPages).insert(page()), throwsA(anything));
  });

  test('FTS5 trigram index finds substrings in English and Tamil', () async {
    Future<void> add(int docId, String title, String body) =>
        db.customStatement(
          'INSERT INTO search_index (title, body, document_id, page_no) VALUES (?, ?, ?, 1)',
          [title, body, docId],
        );
    await add(1, 'Electricity bill', 'Amount due by December');
    await add(2, 'தமிழ் ஆவணம்', 'இது ஒரு சோதனை கடிதம்');

    Future<List<int>> search(String q) async {
      final rows = await db
          .customSelect(
            'SELECT document_id FROM search_index WHERE search_index MATCH ? ORDER BY rank',
            variables: [Variable.withString('"$q"')],
          )
          .get();
      return rows.map((r) => r.read<int>('document_id')).toList();
    }

    expect(await search('tricity'), [1]);
    expect(await search('DECEMBER'), [1]);
    expect(await search('ஆவண'), [2]);
    expect(await search('சோதனை'), [2]);
    expect(await search('nothing here'), isEmpty);
  });
}
