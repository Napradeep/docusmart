import '../../../core/errors/result.dart';
import 'storage_models.dart';

abstract interface class StorageRepository {
  /// Device storage and DocuSmart's use of it, by category.
  Future<Result<StorageReport>> report();

  /// Removes old temporary files. Returns the bytes freed.
  Future<Result<int>> clearTemporaryFiles();
}
