import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/database/mappers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/services/thumbnail_cache.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../core/utils/file_ingest.dart';
import '../../../core/utils/file_name_utils.dart';
import '../../../core/utils/file_type_detector.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';
import '../domain/file_models.dart';
import '../domain/file_repository.dart';

class FileRepositoryImpl implements FileRepository {
  FileRepositoryImpl(
    this._db,
    this._storage,
    this._errors,
    this._logger, {
    DateTime Function()? clock,
    this._thumbnails,
  }) : _now = clock ?? DateTime.now;

  final AppDatabase _db;
  final AppStorageService _storage;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final DateTime Function() _now;

  /// Thumbnails of files that leave the library are deleted with them.
  final ThumbnailCache? _thumbnails;

  static const _maxFolderDepth = 128;

  // ---------------------------------------------------------------- reads

  @override
  Stream<void> watchChanges() => _db
      .tableUpdates(TableUpdateQuery.onAllTables([_db.documents, _db.folders]))
      .map((_) {});

  @override
  Future<Result<FolderListing>> listFolder({
    int? folderId,
    DocumentFileType? filter,
    FileSort sort = const FileSort(),
    int offset = 0,
    int limit = AppConstants.pageSize,
  }) => _errors.guard('listFolder', () async {
    final folder = folderId == null ? null : await _requireFolder(folderId);
    final breadcrumbs = await _path(folderId);
    final folders = offset == 0 && filter == null
        ? await _childFolders(folderId, sort)
        : <Folder>[];

    final query = _db.select(_db.documents)
      ..where(
        (d) =>
            d.isDeleted.equals(false) &
            _inFolder(d.folderId, folderId) &
            (filter == null
                ? const Constant(true)
                : d.fileType.equalsValue(filter)),
      )
      ..orderBy(_documentOrder(sort))
      ..limit(limit + 1, offset: offset);
    final rows = await query.get();

    return FolderListing(
      folder: folder?.toEntity(),
      breadcrumbs: breadcrumbs,
      folders: folders,
      documents: [for (final r in rows.take(limit)) r.toEntity()],
      hasMore: rows.length > limit,
    );
  });

  @override
  Future<Result<List<Folder>>> childFolders(int? parentId) =>
      _errors.guard('childFolders', () async {
        if (parentId != null) await _requireFolder(parentId);
        return _childFolders(parentId, const FileSort());
      });

  @override
  Future<Result<List<Folder>>> folderPath(int? folderId) =>
      _errors.guard('folderPath', () => _path(folderId));

  @override
  Future<Result<DocumentDetails>> documentDetails(int id) =>
      _errors.guard('documentDetails', () async {
        final row = await _documentRow(id);
        if (row == null) throw const ItemNotFoundException();
        final location = row.isDeleted ? <Folder>[] : await _path(row.folderId);
        return DocumentDetails(
          document: row.toEntity(),
          location: location,
          fileExists: await _fileFor(row).exists(),
        );
      });

  @override
  Future<Result<int?>> documentIdWithChecksum(String checksum) =>
      _errors.guard('documentIdWithChecksum', () async {
        final row =
            await (_db.select(_db.documents)
                  ..where(
                    (d) =>
                        d.checksum.equals(checksum) & d.isDeleted.equals(false),
                  )
                  ..orderBy([(d) => OrderingTerm.asc(d.id)])
                  ..limit(1))
                .getSingleOrNull();
        return row?.id;
      });

  // --------------------------------------------------------------- import

  @override
  Future<Result<StagedImportBatch>> stageImport(
    List<ImportSource> sources, {
    CancelToken? cancelToken,
    void Function(ImportProgress progress)? onProgress,
  }) => _errors.guard('stageImport', () async {
    final dir = await _storage.createTempSubdir('import');
    final staged = <StagedImport>[];
    final seenInBatch = <String, String>{};
    var failed = 0;
    try {
      for (var i = 0; i < sources.length; i++) {
        cancelToken?.throwIfCancelled();
        final source = sources[i];
        final name = _safeImportName(source.name);
        final extension = FileNameUtils.extensionOf(name);
        final temp = File(p.join(dir.path, 'f$i'));
        try {
          final ingest = await FileIngest.writeStream(
            source.openRead(),
            temp,
            cancelToken: cancelToken,
          );
          final type = FileTypeDetector.detect(extension, ingest.header);
          final existing =
              await (_db.select(_db.documents)
                    ..where(
                      (d) =>
                          d.checksum.equals(ingest.sha256) &
                          d.isDeleted.equals(false),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          final duplicateOf = existing?.name ?? seenInBatch[ingest.sha256];
          seenInBatch.putIfAbsent(ingest.sha256, () => name);
          staged.add(
            StagedImport(
              tempPath: temp.path,
              name: name,
              extension: extension,
              mimeType: type.mimeType,
              fileType: type.fileType,
              sizeBytes: ingest.sizeBytes,
              checksum: ingest.sha256,
              duplicateOfName: duplicateOf,
            ),
          );
        } on OperationCancelledException {
          rethrow;
        } on Object catch (error) {
          failed++;
          _logger.warning('A picked file could not be read', error: error);
        }
        onProgress?.call(ImportProgress(done: i + 1, total: sources.length));
      }
    } on Object {
      await _deleteQuietly(dir);
      rethrow;
    }
    return StagedImportBatch(items: staged, failed: failed);
  });

  @override
  Future<Result<ImportResult>> commitImport(
    List<StagedImport> staged, {
    int? folderId,
    bool includeDuplicates = false,
    int previouslyFailed = 0,
    DocumentSource source = DocumentSource.imported,
  }) => _errors.guard('commitImport', () async {
    try {
      if (folderId != null) await _requireFolder(folderId);
      final storageFolder = switch (source) {
        DocumentSource.scanned => StorageFolder.scanned,
        DocumentSource.converted => StorageFolder.converted,
        DocumentSource.exported => StorageFolder.exports,
        _ => StorageFolder.documents,
      };
      final ids = <int>[];
      var skipped = 0;
      var failed = previouslyFailed;
      Object? lastError;

      for (final item in staged) {
        if (item.isDuplicate && !includeDuplicates) {
          skipped++;
          continue;
        }
        final relative = _storage.relativePathFor(
          storageFolder,
          _storage.newStorageFileName(item.extension),
        );
        final destination = _storage.resolve(relative);
        try {
          await _moveFile(File(item.tempPath), destination);
          try {
            final id = await _db.transaction(() async {
              final now = _now();
              final name = await _uniqueDocumentName(item.name, folderId);
              final id = await _db
                  .into(_db.documents)
                  .insert(
                    DocumentsCompanion.insert(
                      name: name,
                      relativePath: relative,
                      folderId: Value(folderId),
                      mimeType: item.mimeType,
                      extension: item.extension,
                      fileType: item.fileType,
                      source: source,
                      sizeBytes: item.sizeBytes,
                      checksum: item.checksum,
                      createdAt: now,
                      updatedAt: now,
                    ),
                  );
              await _addHistory(id, DocumentAction.created, now);
              return id;
            });
            ids.add(id);
          } on Object {
            await _deleteQuietly(destination);
            rethrow;
          }
        } on Object catch (error) {
          failed++;
          lastError = error;
          _logger.warning('A file could not be imported', error: error);
        }
      }
      // If nothing worked, report why (for example low storage).
      if (ids.isEmpty && lastError != null) throw lastError;
      return ImportResult(
        imported: ids.length,
        skippedDuplicates: skipped,
        failed: failed,
        documentIds: ids,
      );
    } finally {
      await discardStaged(staged);
    }
  });

  @override
  Future<void> discardStaged(List<StagedImport> staged) async {
    final dirs = <String>{};
    for (final item in staged) {
      dirs.add(p.dirname(item.tempPath));
      await _deleteQuietly(File(item.tempPath));
    }
    for (final dir in dirs) {
      await _deleteQuietly(Directory(dir));
    }
  }

  // -------------------------------------------------------------- folders

  @override
  Future<Result<Folder>> createFolder(String name, {int? parentId}) =>
      _errors.guard('createFolder', () async {
        final safe = FileNameUtils.sanitize(name);
        return _db.transaction(() async {
          if (parentId != null) await _requireFolder(parentId);
          if (await _folderNameTaken(safe, parentId)) {
            throw const InvalidInputException(
              'A folder with this name already exists here.',
            );
          }
          final now = _now();
          final id = await _db
              .into(_db.folders)
              .insert(
                FoldersCompanion.insert(
                  name: safe,
                  parentId: Value(parentId),
                  createdAt: now,
                  updatedAt: now,
                ),
              );
          return (await _requireFolder(id)).toEntity();
        });
      });

  @override
  Future<Result<void>> renameFolder(int id, String name) =>
      _errors.guard('renameFolder', () async {
        final safe = FileNameUtils.sanitize(name);
        await _db.transaction(() async {
          final folder = await _requireFolder(id);
          if (folder.name == safe) return;
          if (await _folderNameTaken(safe, folder.parentId, excludeId: id)) {
            throw const InvalidInputException(
              'A folder with this name already exists here.',
            );
          }
          await (_db.update(_db.folders)..where((f) => f.id.equals(id))).write(
            FoldersCompanion(name: Value(safe), updatedAt: Value(_now())),
          );
        });
      });

  // ------------------------------------------------------------ documents

  @override
  Future<Result<void>> renameDocument(int id, String baseName) => _errors.guard(
    'renameDocument',
    () async {
      await _db.transaction(() async {
        final doc = await _requireDocument(id);
        final base = FileNameUtils.sanitize(baseName);
        final name = FileNameUtils.sanitize(
          doc.extension.isEmpty ? base : '$base.${doc.extension}',
        );
        if (name == doc.name) return;
        if (await _documentNameTaken(name, doc.folderId, excludeId: id)) {
          throw const InvalidInputException(
            'A file with this name already exists here.',
          );
        }
        final now = _now();
        await (_db.update(_db.documents)..where((d) => d.id.equals(id))).write(
          DocumentsCompanion(name: Value(name), updatedAt: Value(now)),
        );
        await _addHistory(id, DocumentAction.renamed, now);
      });
    },
  );

  @override
  Future<Result<void>> moveItems({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
    int? targetFolderId,
  }) => _errors.guard('moveItems', () async {
    await _db.transaction(() async {
      if (targetFolderId != null) await _requireFolder(targetFolderId);
      final now = _now();

      for (final id in folderIds) {
        final folder = await _requireFolder(id);
        if (folder.parentId == targetFolderId) continue;
        if (targetFolderId != null &&
            (await _subtreeFolderIds(id)).contains(targetFolderId)) {
          throw const InvalidInputException(
            'A folder cannot be moved into itself.',
          );
        }
        final name = await _uniqueFolderName(folder.name, targetFolderId);
        await (_db.update(_db.folders)..where((f) => f.id.equals(id))).write(
          FoldersCompanion(
            name: Value(name),
            parentId: Value(targetFolderId),
            updatedAt: Value(now),
          ),
        );
      }

      for (final id in documentIds) {
        final doc = await _requireDocument(id);
        if (doc.folderId == targetFolderId) continue;
        final name = await _uniqueDocumentName(doc.name, targetFolderId);
        await (_db.update(_db.documents)..where((d) => d.id.equals(id))).write(
          DocumentsCompanion(
            name: Value(name),
            folderId: Value(targetFolderId),
            updatedAt: Value(now),
          ),
        );
        await _addHistory(id, DocumentAction.moved, now);
      }
    });
  });

  @override
  Future<Result<int>> copyDocuments(Set<int> ids, {int? targetFolderId}) =>
      _errors.guard('copyDocuments', () async {
        if (targetFolderId != null) await _requireFolder(targetFolderId);
        var copied = 0;
        for (final id in ids) {
          final doc = await _requireDocument(id);
          final source = _fileFor(doc);
          if (!await source.exists()) throw const MissingFileException();
          final folder = _storageFolderOf(doc.relativePath);
          final relative = _storage.relativePathFor(
            folder,
            _storage.newStorageFileName(doc.extension),
          );
          final destination = _storage.resolve(relative);
          await source.copy(destination.path);
          try {
            await _db.transaction(() async {
              final now = _now();
              final name = await _uniqueDocumentName(doc.name, targetFolderId);
              final newId = await _db
                  .into(_db.documents)
                  .insert(
                    DocumentsCompanion.insert(
                      name: name,
                      relativePath: relative,
                      folderId: Value(targetFolderId),
                      mimeType: doc.mimeType,
                      extension: doc.extension,
                      fileType: doc.fileType,
                      source: doc.source,
                      sizeBytes: doc.sizeBytes,
                      checksum: doc.checksum,
                      pageCount: Value(doc.pageCount),
                      createdAt: now,
                      updatedAt: now,
                    ),
                  );
              await _addHistory(newId, DocumentAction.created, now);
              await _addHistory(id, DocumentAction.copied, now);
            });
          } on Object {
            await _deleteQuietly(destination);
            rethrow;
          }
          copied++;
        }
        return copied;
      });

  @override
  Future<Result<void>> setFavorite(Set<int> ids, {required bool favorite}) =>
      _errors.guard('setFavorite', () async {
        await _db.transaction(() async {
          final now = _now();
          final changed =
              await (_db.select(_db.documents)..where(
                    (d) =>
                        d.id.isIn(ids) &
                        d.isDeleted.equals(false) &
                        d.isFavorite.equals(!favorite),
                  ))
                  .map((d) => d.id)
                  .get();
          if (changed.isEmpty) return;
          await (_db.update(_db.documents)..where((d) => d.id.isIn(changed)))
              .write(DocumentsCompanion(isFavorite: Value(favorite)));
          final action = favorite
              ? DocumentAction.starred
              : DocumentAction.unstarred;
          for (final id in changed) {
            await _addHistory(id, action, now);
          }
        });
      });

  // --------------------------------------------------------- recycle bin

  @override
  Future<Result<void>> moveToRecycleBin({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  }) => _errors.guard('moveToRecycleBin', () async {
    await _db.transaction(() async {
      final now = _now();
      final trashedDocIds = <int>{...documentIds};
      for (final id in folderIds) {
        await _requireFolder(id);
        final subtree = await _subtreeFolderIds(id);
        await (_db.update(
          _db.folders,
        )..where((f) => f.id.isIn(subtree) & f.isDeleted.equals(false))).write(
          FoldersCompanion(isDeleted: const Value(true), deletedAt: Value(now)),
        );
        trashedDocIds.addAll(
          await (_db.select(_db.documents)..where(
                (d) => d.folderId.isIn(subtree) & d.isDeleted.equals(false),
              ))
              .map((d) => d.id)
              .get(),
        );
      }
      final active =
          await (_db.select(_db.documents)..where(
                (d) => d.id.isIn(trashedDocIds) & d.isDeleted.equals(false),
              ))
              .map((d) => d.id)
              .get();
      await (_db.update(_db.documents)..where((d) => d.id.isIn(active))).write(
        DocumentsCompanion(isDeleted: const Value(true), deletedAt: Value(now)),
      );
      for (final id in active) {
        await _addHistory(id, DocumentAction.deleted, now);
      }
    });
  });

  @override
  Future<Result<RecycleBinContents>> recycleBin() =>
      _errors.guard('recycleBin', () async {
        final deletedFolders = await (_db.select(
          _db.folders,
        )..where((f) => f.isDeleted.equals(true))).get();
        final deletedIds = {for (final f in deletedFolders) f.id};
        final docs =
            await (_db.select(_db.documents)
                  ..where((d) => d.isDeleted.equals(true))
                  ..orderBy([(d) => OrderingTerm.desc(d.deletedAt)]))
                .get();
        final topFolders =
            deletedFolders
                .where(
                  (f) => f.parentId == null || !deletedIds.contains(f.parentId),
                )
                .toList()
              ..sort(
                (a, b) => (b.deletedAt ?? b.updatedAt).compareTo(
                  a.deletedAt ?? a.updatedAt,
                ),
              );
        return RecycleBinContents(
          folders: [for (final f in topFolders) f.toEntity()],
          documents: [
            for (final d in docs)
              if (d.folderId == null || !deletedIds.contains(d.folderId))
                d.toEntity(),
          ],
        );
      });

  @override
  Future<Result<void>> restore({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  }) => _errors.guard('restore', () async {
    await _db.transaction(() async {
      final now = _now();
      for (final id in folderIds) {
        final folder = await _folderRow(id);
        if (folder == null || !folder.isDeleted) continue;
        final parentId = await _activeFolderOrNull(folder.parentId);
        final name = await _uniqueFolderName(folder.name, parentId);
        final stamp = folder.deletedAt;
        final subtree = await _subtreeFolderIds(id);
        final deletedTogether = stamp == null
            ? const Constant(true)
            : _db.folders.deletedAt.equals(stamp);
        await (_db.update(_db.folders)..where(
              (f) =>
                  f.id.isIn(subtree) &
                  f.isDeleted.equals(true) &
                  deletedTogether,
            ))
            .write(
              const FoldersCompanion(
                isDeleted: Value(false),
                deletedAt: Value(null),
              ),
            );
        await (_db.update(_db.folders)..where((f) => f.id.equals(id))).write(
          FoldersCompanion(
            name: Value(name),
            parentId: Value(parentId),
            updatedAt: Value(now),
          ),
        );
        final docIds =
            await (_db.select(_db.documents)..where(
                  (d) =>
                      d.folderId.isIn(subtree) &
                      d.isDeleted.equals(true) &
                      (stamp == null
                          ? const Constant(true)
                          : d.deletedAt.equals(stamp)),
                ))
                .map((d) => d.id)
                .get();
        await (_db.update(
          _db.documents,
        )..where((d) => d.id.isIn(docIds))).write(
          const DocumentsCompanion(
            isDeleted: Value(false),
            deletedAt: Value(null),
          ),
        );
        for (final docId in docIds) {
          await _addHistory(docId, DocumentAction.restored, now);
        }
      }

      for (final id in documentIds) {
        final doc = await _documentRow(id);
        if (doc == null || !doc.isDeleted) continue;
        final folderId = await _activeFolderOrNull(doc.folderId);
        final name = await _uniqueDocumentName(doc.name, folderId);
        await (_db.update(_db.documents)..where((d) => d.id.equals(id))).write(
          DocumentsCompanion(
            name: Value(name),
            folderId: Value(folderId),
            isDeleted: const Value(false),
            deletedAt: const Value(null),
          ),
        );
        await _addHistory(id, DocumentAction.restored, now);
      }
    });
  });

  @override
  Future<Result<void>> deletePermanently({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  }) => _errors.guard('deletePermanently', () async {
    final removed = await _db.transaction(
      () => _deleteRows(documentIds, folderIds),
    );
    await _deleteStoredFiles(removed);
  });

  @override
  Future<Result<void>> emptyRecycleBin() =>
      _errors.guard('emptyRecycleBin', () async {
        final removed = await _db.transaction(() async {
          final folderIds = await (_db.select(
            _db.folders,
          )..where((f) => f.isDeleted.equals(true))).map((f) => f.id).get();
          final docIds = await (_db.select(
            _db.documents,
          )..where((d) => d.isDeleted.equals(true))).map((d) => d.id).get();
          return _deleteRows(docIds.toSet(), folderIds.toSet());
        });
        await _deleteStoredFiles(removed);
      });

  // -------------------------------------------------------------- export

  @override
  Future<Result<List<ExportedFile>>> prepareForSharing(Set<int> ids) =>
      _errors.guard('prepareForSharing', () async {
        final dir = await _storage.createTempSubdir('share');
        final used = <String>{};
        final result = <ExportedFile>[];
        final now = _now();
        for (final id in ids) {
          final doc = await _requireDocument(id);
          final name = await FileNameUtils.uniqueName(
            doc.name,
            (c) async => used.contains(c.toLowerCase()),
          );
          used.add(name.toLowerCase());
          result.add(
            ExportedFile(
              file: await _copyOut(doc, File(p.join(dir.path, name))),
              mimeType: doc.mimeType,
            ),
          );
          await _addHistory(id, DocumentAction.shared, now);
        }
        return result;
      });

  @override
  Future<Result<ExportedFile>> prepareForExternalOpen(int id) =>
      _errors.guard('prepareForExternalOpen', () async {
        final doc = await _requireDocument(id);
        final dir = await _storage.createTempSubdir('open');
        final file = await _copyOut(doc, File(p.join(dir.path, doc.name)));
        await _markOpened(id);
        return ExportedFile(file: file, mimeType: doc.mimeType);
      });

  // ------------------------------------------------------------- helpers

  Expression<bool> _inFolder(GeneratedColumn<int> column, int? folderId) =>
      folderId == null ? column.isNull() : column.equals(folderId);

  List<OrderClauseGenerator<$DocumentsTable>> _documentOrder(FileSort sort) {
    final mode = sort.ascending ? OrderingMode.asc : OrderingMode.desc;
    OrderingTerm byName($DocumentsTable d) => OrderingTerm(
      expression: d.name.collate(Collate.noCase),
      mode: sort.field == SortField.name ? mode : OrderingMode.asc,
    );
    return switch (sort.field) {
      SortField.name => [byName, (d) => OrderingTerm.asc(d.id)],
      SortField.date => [
        (d) => OrderingTerm(expression: d.createdAt, mode: mode),
        (d) => OrderingTerm(expression: d.id, mode: mode),
      ],
      SortField.size => [
        (d) => OrderingTerm(expression: d.sizeBytes, mode: mode),
        byName,
      ],
      SortField.type => [
        (d) => OrderingTerm(expression: d.extension, mode: mode),
        byName,
      ],
    };
  }

  Future<List<Folder>> _childFolders(int? parentId, FileSort sort) async {
    final mode = sort.ascending ? OrderingMode.asc : OrderingMode.desc;
    final rows =
        await (_db.select(_db.folders)
              ..where(
                (f) =>
                    f.isDeleted.equals(false) & _inFolder(f.parentId, parentId),
              )
              ..orderBy([
                sort.field == SortField.date
                    ? (f) => OrderingTerm(expression: f.createdAt, mode: mode)
                    : (f) => OrderingTerm(
                        expression: f.name.collate(Collate.noCase),
                        mode: sort.field == SortField.name
                            ? mode
                            : OrderingMode.asc,
                      ),
                (f) => OrderingTerm.asc(f.id),
              ]))
            .get();
    if (rows.isEmpty) return [];
    final ids = [for (final r in rows) r.id];

    final docCount = _db.documents.id.count();
    final docCounts = {
      for (final row
          in await (_db.selectOnly(_db.documents)
                ..addColumns([_db.documents.folderId, docCount])
                ..where(
                  _db.documents.folderId.isIn(ids) &
                      _db.documents.isDeleted.equals(false),
                )
                ..groupBy([_db.documents.folderId]))
              .get())
        row.read(_db.documents.folderId)!: row.read(docCount) ?? 0,
    };
    final folderCount = _db.folders.id.count();
    final folderCounts = {
      for (final row
          in await (_db.selectOnly(_db.folders)
                ..addColumns([_db.folders.parentId, folderCount])
                ..where(
                  _db.folders.parentId.isIn(ids) &
                      _db.folders.isDeleted.equals(false),
                )
                ..groupBy([_db.folders.parentId]))
              .get())
        row.read(_db.folders.parentId)!: row.read(folderCount) ?? 0,
    };
    return [
      for (final r in rows)
        r.toEntity(
          itemCount: (docCounts[r.id] ?? 0) + (folderCounts[r.id] ?? 0),
        ),
    ];
  }

  /// Folder chain from the top level down to [folderId].
  Future<List<Folder>> _path(int? folderId) async {
    final path = <Folder>[];
    final visited = <int>{};
    var current = folderId;
    while (current != null && visited.add(current)) {
      if (visited.length > _maxFolderDepth) break;
      final row = await _folderRow(current);
      if (row == null) break;
      path.insert(0, row.toEntity());
      current = row.parentId;
    }
    return path;
  }

  /// [folderId] and every folder below it, deleted or not, deepest first.
  Future<List<int>> _subtreeFolderIds(int folderId) async {
    final rows = await _db
        .customSelect(
          'WITH RECURSIVE sub(id, depth) AS (SELECT ?, 0 '
          'UNION SELECT f.id, sub.depth + 1 FROM folders f '
          'JOIN sub ON f.parent_id = sub.id WHERE sub.depth < $_maxFolderDepth) '
          'SELECT id FROM sub ORDER BY depth DESC',
          variables: [Variable.withInt(folderId)],
          readsFrom: {_db.folders},
        )
        .get();
    return [for (final r in rows) r.read<int>('id')];
  }

  Future<FolderRow?> _folderRow(int id) => (_db.select(
    _db.folders,
  )..where((f) => f.id.equals(id))).getSingleOrNull();

  Future<DocumentRow?> _documentRow(int id) => (_db.select(
    _db.documents,
  )..where((d) => d.id.equals(id))).getSingleOrNull();

  /// The folder, if it exists and is not in the recycle bin.
  Future<FolderRow> _requireFolder(int id) async {
    final row = await _folderRow(id);
    if (row == null || row.isDeleted) throw const ItemNotFoundException();
    return row;
  }

  /// The document, if it exists and is not in the recycle bin.
  Future<DocumentRow> _requireDocument(int id) async {
    final row = await _documentRow(id);
    if (row == null || row.isDeleted) throw const ItemNotFoundException();
    return row;
  }

  /// [folderId] if that folder still exists outside the recycle bin,
  /// otherwise null (the root).
  Future<int?> _activeFolderOrNull(int? folderId) async {
    if (folderId == null) return null;
    final row = await _folderRow(folderId);
    return row == null || row.isDeleted ? null : row.id;
  }

  Future<bool> _folderNameTaken(
    String name,
    int? parentId, {
    int? excludeId,
  }) async {
    final row =
        await (_db.select(_db.folders)
              ..where(
                (f) =>
                    f.isDeleted.equals(false) &
                    _inFolder(f.parentId, parentId) &
                    f.name.collate(Collate.noCase).equals(name) &
                    (excludeId == null
                        ? const Constant(true)
                        : f.id.equals(excludeId).not()),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<bool> _documentNameTaken(
    String name,
    int? folderId, {
    int? excludeId,
  }) async {
    final row =
        await (_db.select(_db.documents)
              ..where(
                (d) =>
                    d.isDeleted.equals(false) &
                    _inFolder(d.folderId, folderId) &
                    d.name.collate(Collate.noCase).equals(name) &
                    (excludeId == null
                        ? const Constant(true)
                        : d.id.equals(excludeId).not()),
              )
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<String> _uniqueDocumentName(String name, int? folderId) =>
      FileNameUtils.uniqueName(name, (c) => _documentNameTaken(c, folderId));

  Future<String> _uniqueFolderName(String name, int? parentId) =>
      FileNameUtils.uniqueName(name, (c) => _folderNameTaken(c, parentId));

  Future<void> _addHistory(
    int documentId,
    DocumentAction action,
    DateTime at,
  ) => _db
      .into(_db.documentHistory)
      .insert(
        DocumentHistoryCompanion.insert(
          documentId: documentId,
          action: action,
          occurredAt: at,
        ),
      );

  Future<void> _markOpened(int id) async {
    final now = _now();
    await _db.transaction(() async {
      await _db.customUpdate(
        'UPDATE documents SET open_count = open_count + 1, '
        'last_accessed_at = ? WHERE id = ?',
        variables: [Variable.withDateTime(now), Variable.withInt(id)],
        updates: {_db.documents},
      );
      await _addHistory(id, DocumentAction.opened, now);
    });
  }

  /// Deletes rows (cascading to bookmarks, OCR and history) and returns
  /// the relative paths of the files to remove afterwards.
  Future<List<DocumentRow>> _deleteRows(
    Set<int> documentIds,
    Set<int> folderIds,
  ) async {
    // Deepest first: the parent foreign key is RESTRICT, which SQLite
    // checks row by row, so children must go before their parents.
    final allFolderIds = <int>[];
    for (final id in folderIds) {
      final folder = await _folderRow(id);
      if (folder == null || !folder.isDeleted) continue;
      for (final subId in await _subtreeFolderIds(id)) {
        if (!allFolderIds.contains(subId)) allFolderIds.add(subId);
      }
    }
    final docs =
        await (_db.select(_db.documents)..where(
              (d) =>
                  (d.id.isIn(documentIds) & d.isDeleted.equals(true)) |
                  d.folderId.isIn(allFolderIds),
            ))
            .get();
    await (_db.delete(
      _db.documents,
    )..where((d) => d.id.isIn([for (final d in docs) d.id]))).go();
    for (final id in allFolderIds) {
      await (_db.delete(_db.folders)..where((f) => f.id.equals(id))).go();
    }
    return docs;
  }

  Future<void> _deleteStoredFiles(List<DocumentRow> docs) async {
    for (final doc in docs) {
      try {
        await _deleteQuietly(_storage.resolve(doc.relativePath));
      } on PathTraversalException catch (error) {
        _logger.warning('Skipped deleting an invalid path', error: error);
      }
    }
    // A copy with the same content may still be in the library: its
    // thumbnail is simply drawn again when it is shown.
    await _thumbnails?.remove({for (final doc in docs) doc.checksum});
  }

  File _fileFor(DocumentRow row) => _storage.resolve(row.relativePath);

  Future<File> _copyOut(DocumentRow doc, File destination) async {
    final source = _fileFor(doc);
    if (!await source.exists()) throw const MissingFileException();
    return source.copy(destination.path);
  }

  StorageFolder _storageFolderOf(String relativePath) {
    final top = p.posix.split(relativePath).first;
    return StorageFolder.values.firstWhere(
      (f) => f.dirName == top && f != StorageFolder.vault,
      orElse: () => StorageFolder.documents,
    );
  }

  String _safeImportName(String name) {
    try {
      return FileNameUtils.sanitize(name);
    } on InvalidInputException {
      return 'Imported file';
    }
  }

  Future<void> _moveFile(File source, File destination) async {
    try {
      await source.rename(destination.path);
    } on FileSystemException {
      // Different volume: copy, then remove the original.
      await source.copy(destination.path);
      await _deleteQuietly(source);
    }
  }

  Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException catch (error) {
      _logger.warning('Could not delete a file', error: error);
    }
  }
}
