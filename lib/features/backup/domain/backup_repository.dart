import '../../../core/errors/result.dart';
import '../../../core/utils/cancel_token.dart';
import 'backup_models.dart';

abstract interface class BackupRepository {
  /// Most recent first.
  Stream<List<BackupHistoryEntry>> watchHistory();

  /// Builds a backup ZIP, then lets the user choose where to save it. The
  /// temporary ZIP is deleted afterwards either way.
  Future<Result<BackupOutcome>> createBackup({
    CancelToken? cancelToken,
    void Function(BackupProgress progress)? onProgress,
  });

  /// Lets the user pick a backup and checks it completely (every file's
  /// size and SHA-256) without changing anything. Null if no file was
  /// picked. The checked files are kept until [restore] or [discardPending].
  Future<Result<BackupPreview?>> pickAndCheck({
    CancelToken? cancelToken,
    void Function(BackupProgress progress)? onProgress,
  });

  /// Restores the backup checked by [pickAndCheck]. Never overwrites a
  /// file: documents already in the library are skipped and everything
  /// else is added. Settings are replaced only when [restoreSettings].
  Future<Result<RestoreResult>> restore({
    required bool restoreSettings,
    void Function(BackupProgress progress)? onProgress,
  });

  /// Deletes the checked backup's temporary files.
  Future<void> discardPending();
}
