import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/mappers.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';
import '../domain/home_repository.dart';
import '../domain/home_stats.dart';

class HomeRepositoryImpl implements HomeRepository {
  const HomeRepositoryImpl(this._db, this._storage, this._errors);

  final AppDatabase _db;
  final AppStorageService _storage;
  final ErrorMapper _errors;

  static const int sectionSize = 10;

  @override
  Stream<void> watchChanges() => _db
      .tableUpdates(TableUpdateQuery.onAllTables([_db.documents, _db.folders]))
      .map((_) {});

  @override
  Future<Result<HomeDashboard>> loadDashboard() =>
      _errors.guard('loadDashboard', () async {
        final stats = await _stats();
        final sections = await Future.wait([
          _documents(
            where: (d) => d.lastAccessedAt.isNotNull(),
            orderBy: (d) => OrderingTerm.desc(d.lastAccessedAt),
          ),
          _documents(
            where: (d) => d.isFavorite.equals(true),
            orderBy: (d) => OrderingTerm.asc(d.name.collate(Collate.noCase)),
          ),
          _documents(
            where: (d) => d.source.equalsValue(DocumentSource.scanned),
            orderBy: (d) => OrderingTerm.desc(d.createdAt),
          ),
          _documents(
            where: (d) => d.openCount.isBiggerThanValue(0),
            orderBy: (d) => OrderingTerm.desc(d.openCount),
          ),
        ]);
        return HomeDashboard(
          stats: stats,
          recent: sections[0],
          starred: sections[1],
          recentlyScanned: sections[2],
          mostOpened: sections[3],
        );
      });

  Future<List<Document>> _documents({
    required Expression<bool> Function($DocumentsTable d) where,
    required OrderingTerm Function($DocumentsTable d) orderBy,
  }) async {
    final rows =
        await (_db.select(_db.documents)
              ..where((d) => d.isDeleted.equals(false) & where(d))
              ..orderBy([orderBy, (d) => OrderingTerm.desc(d.id)])
              ..limit(sectionSize))
            .get();
    return [for (final r in rows) r.toEntity()];
  }

  Future<HomeStats> _stats() async {
    final docCount = _db.documents.id.count();
    final docQuery = _db.selectOnly(_db.documents)
      ..addColumns([docCount])
      ..where(_db.documents.isDeleted.equals(false));

    final folderCount = _db.folders.id.count();
    final folderQuery = _db.selectOnly(_db.folders)
      ..addColumns([folderCount])
      ..where(_db.folders.isDeleted.equals(false));

    final results = await Future.wait([
      docQuery.map((row) => row.read(docCount) ?? 0).getSingle(),
      folderQuery.map((row) => row.read(folderCount) ?? 0).getSingle(),
      _storage.usedBytes(),
    ]);
    return HomeStats(
      documentCount: results[0],
      folderCount: results[1],
      usedBytes: results[2],
    );
  }
}
