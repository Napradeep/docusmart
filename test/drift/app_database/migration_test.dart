// ignore_for_file: unused_import
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:docusmart/core/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';
import 'generated/schema_v1.dart' as v1;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('schema migrations', () {
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('from $fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('to $toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test('v1 to v2 indexes existing OCR text and keeps it in step', () async {
    final schema = await verifier.schemaAt(1);
    final oldDb = v1.DatabaseAtV1(schema.newConnection());
    await oldDb
        .into(oldDb.documents)
        .insert(
          const v1.DocumentsData(
            id: 1,
            name: 'Letter',
            relativePath: 'documents/a.pdf',
            mimeType: 'application/pdf',
            extension: 'pdf',
            fileType: 'pdf',
            source: 'imported',
            sizeBytes: 10,
            checksum: '0000000000000000000000000000000000000000000000000000000000000000',
            lastPage: 0,
            openCount: 0,
            isFavorite: 0,
            isDeleted: 0,
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await oldDb
        .into(oldDb.ocrPages)
        .insert(
          const v1.OcrPagesData(
            id: 7,
            documentId: 1,
            pageNo: 2,
            text$: 'Electricity bill for March',
            language: 'eng',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    await oldDb.close();

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 2);

    Future<List<String>> matches(String term) async {
      final rows = await db
          .customSelect(
            'SELECT body FROM search_index WHERE body LIKE ?',
            variables: [Variable.withString('%$term%')],
          )
          .get();
      return [for (final r in rows) r.read<String>('body')];
    }

    expect(await matches('bill'), ['Electricity bill for March']);

    await db.customStatement(
      'UPDATE ocr_pages SET "text" = \'கோவில் receipt\' WHERE id = 7',
    );
    expect(await matches('bill'), isEmpty);
    expect(await matches('கோவில்'), ['கோவில் receipt']);

    await db.customStatement('DELETE FROM documents WHERE id = 1');
    expect(await matches('receipt'), isEmpty);
    await db.close();
  });
}
