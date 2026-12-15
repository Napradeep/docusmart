import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/mappers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../shared/models/document_enums.dart';
import '../domain/viewer_models.dart';
import '../domain/viewer_repository.dart';

class ViewerRepositoryImpl implements ViewerRepository {
  ViewerRepositoryImpl(
    this._db,
    this._storage,
    this._errors,
    this._logger, {
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final AppStorageService _storage;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final DateTime Function() _now;

  @override
  Future<Result<ViewerDocument>> open(int documentId) => _errors.guard(
    'openViewer',
    () async {
      final row = await (_db.select(
        _db.documents,
      )..where((d) => d.id.equals(documentId))).getSingleOrNull();
      if (row == null || row.isDeleted) throw const ItemNotFoundException();
      final file = _storage.resolve(row.relativePath);
      if (!await file.exists()) throw const MissingFileException();

      final now = _now();
      await _db.transaction(() async {
        await _db.customUpdate(
          'UPDATE documents SET open_count = open_count + 1, '
          'last_accessed_at = ? WHERE id = ?',
          variables: [Variable.withDateTime(now), Variable.withInt(documentId)],
          updates: {_db.documents},
        );
        await _db
            .into(_db.documentHistory)
            .insert(
              DocumentHistoryCompanion.insert(
                documentId: documentId,
                action: DocumentAction.opened,
                occurredAt: now,
              ),
            );
      });
      final document = row.toEntity();
      return ViewerDocument(
        document: document,
        file: file,
        kind: ViewerKind.of(document),
      );
    },
  );

  // Reading position changes often; customStatement does not notify list
  // watchers, so Home and Files do not reload on every page turn.
  @override
  Future<void> saveLastPage(int documentId, int pageNumber) async {
    try {
      await _db.customStatement(
        'UPDATE documents SET last_page = ? WHERE id = ?',
        [pageNumber, documentId],
      );
    } on Object catch (error) {
      _logger.warning('Could not save the reading position', error: error);
    }
  }

  @override
  Future<void> savePageCount(int documentId, int pageCount) async {
    try {
      await _db.customStatement(
        'UPDATE documents SET page_count = ? WHERE id = ? '
        'AND (page_count IS NULL OR page_count != ?)',
        [pageCount, documentId, pageCount],
      );
    } on Object catch (error) {
      _logger.warning('Could not save the page count', error: error);
    }
  }

  @override
  Future<Result<List<PdfBookmark>>> bookmarks(int documentId) =>
      _errors.guard('bookmarks', () async {
        final rows =
            await (_db.select(_db.bookmarks)
                  ..where((b) => b.documentId.equals(documentId))
                  ..orderBy([(b) => OrderingTerm.asc(b.pageNo)]))
                .get();
        return [
          for (final r in rows)
            PdfBookmark(
              id: r.id,
              pageNumber: r.pageNo,
              label: r.label,
              createdAt: r.createdAt,
            ),
        ];
      });

  @override
  Future<Result<void>> addBookmark(int documentId, int pageNumber) =>
      _errors.guard('addBookmark', () async {
        await _db
            .into(_db.bookmarks)
            .insert(
              BookmarksCompanion.insert(
                documentId: documentId,
                pageNo: pageNumber,
                createdAt: _now(),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      });

  @override
  Future<Result<void>> removeBookmark(int documentId, int pageNumber) =>
      _errors.guard('removeBookmark', () async {
        await (_db.delete(_db.bookmarks)..where(
              (b) =>
                  b.documentId.equals(documentId) & b.pageNo.equals(pageNumber),
            ))
            .go();
      });
}
