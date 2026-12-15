import '../../../core/constants/app_constants.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/services/disk_space.dart';
import '../domain/storage_models.dart';
import '../domain/storage_repository.dart';

class StorageRepositoryImpl implements StorageRepository {
  StorageRepositoryImpl(this._storage, this._disk, this._errors);

  final AppStorageService _storage;
  final DiskSpace _disk;
  final ErrorMapper _errors;

  @override
  Future<Result<StorageReport>> report() =>
      _errors.guard('storageReport', () async {
        final results = await Future.wait<Object?>([
          _storage.usage(),
          _disk.totalBytes(),
          _disk.freeBytes(),
        ]);
        final usage = results[0]! as StorageUsage;
        int folder(StorageFolder f) => usage.folders[f] ?? 0;
        final categories = <(StorageCategory, int)>[
          (StorageCategory.documents, folder(StorageFolder.documents)),
          (StorageCategory.scanned, folder(StorageFolder.scanned)),
          (StorageCategory.converted, folder(StorageFolder.converted)),
          (StorageCategory.exports, folder(StorageFolder.exports)),
          (StorageCategory.vault, folder(StorageFolder.vault)),
          (StorageCategory.backups, folder(StorageFolder.backups)),
          (StorageCategory.database, usage.databaseBytes),
          (StorageCategory.temporary, usage.temporaryBytes),
        ]..sort((a, b) => b.$2.compareTo(a.$2));
        return StorageReport(
          categories: categories,
          deviceTotalBytes: results[1] as int?,
          deviceFreeBytes: results[2] as int?,
        );
      });

  @override
  Future<Result<int>> clearTemporaryFiles() =>
      _errors.guard('clearTemporaryFiles', _storage.clearTemporaryFiles);
}
