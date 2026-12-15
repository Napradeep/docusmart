import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import '../../shared/models/document_enums.dart';
import '../constants/app_constants.dart';
import 'app_database.steps.dart';
import 'tables/tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Folders,
    Documents,
    Bookmarks,
    DocumentHistory,
    OcrPages,
    SearchHistory,
    VaultDocuments,
    BackupHistory,
  ],
  include: {'search.drift'},
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Opens the on-device database in the private app support directory.
  /// drift_flutter runs SQLite on a background isolate.
  factory AppDatabase.open() {
    return AppDatabase(
      driftDatabase(
        name: AppConstants.databaseName,
        native: const DriftNativeOptions(
          databaseDirectory: getApplicationSupportDirectory,
        ),
      ),
    );
  }

  /// Increase when the schema changes, then run
  /// `dart run drift_dev make-migrations` and add a migration step.
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: stepByStep(
      from1To2: (m, schema) async {
        // v2: OCR text is mirrored into search_index by triggers.
        await m.create(schema.ocrPagesSearchInsert);
        await m.create(schema.ocrPagesSearchDelete);
        await m.create(schema.ocrPagesSearchUpdate);
        await m.database.customStatement('DELETE FROM search_index');
        await m.database.customStatement(
          'INSERT INTO search_index (rowid, title, body, document_id, page_no) '
          'SELECT id, \'\', "text", document_id, page_no FROM ocr_pages',
        );
      },
    ),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}
