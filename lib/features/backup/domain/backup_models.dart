import 'package:equatable/equatable.dart';

import '../../../shared/models/document_enums.dart';

/// What a long backup or restore job is doing.
enum BackupStage {
  /// Collecting documents and settings.
  preparing,

  /// Writing the ZIP.
  packing,

  /// The system save dialog is open.
  saving,

  /// Copying the picked backup into the app.
  reading,

  /// Extracting and checking every file against its SHA-256.
  verifying,

  /// Adding documents, folders and the vault.
  restoring,
}

final class BackupProgress extends Equatable {
  const BackupProgress(this.stage, {this.done = 0, this.total = 0});

  final BackupStage stage;
  final int done;
  final int total;

  /// 0–1, or null when the amount of work is unknown.
  double? get fraction => total > 0 ? (done / total).clamp(0, 1) : null;

  @override
  List<Object?> get props => [stage, done, total];
}

/// Result of making a backup.
sealed class BackupOutcome extends Equatable {
  const BackupOutcome();
}

final class BackupSaved extends BackupOutcome {
  const BackupSaved({
    required this.fileName,
    required this.sizeBytes,
    required this.documentCount,
    required this.vaultFileCount,
    required this.missingFiles,
  });

  final String fileName;
  final int sizeBytes;
  final int documentCount;
  final int vaultFileCount;

  /// Library entries whose file was missing; they are not in the backup.
  final int missingFiles;

  @override
  List<Object?> get props => [
    fileName,
    sizeBytes,
    documentCount,
    vaultFileCount,
    missingFiles,
  ];
}

/// The user closed the save dialog. Nothing was kept.
final class BackupNotSaved extends BackupOutcome {
  const BackupNotSaved();

  @override
  List<Object?> get props => [];
}

/// How the vault in a backup relates to this device's vault.
enum VaultRestoreMode {
  /// The backup has no vault files.
  none,

  /// This device has no vault: the backup's vault is restored as it is,
  /// opened with the PIN or recovery key it had.
  restoreVault,

  /// Same vault as on this device: missing files are added.
  addToVault,

  /// This device has a different vault: vault files are not restored.
  differentVault,
}

/// A checked backup, ready to restore.
final class BackupPreview extends Equatable {
  const BackupPreview({
    required this.fileName,
    required this.createdAt,
    required this.documentCount,
    required this.folderCount,
    required this.ocrPageCount,
    required this.vaultFileCount,
    required this.totalBytes,
    required this.hasSettings,
    required this.vaultMode,
    required this.alreadyInLibrary,
  });

  final String fileName;
  final DateTime createdAt;
  final int documentCount;
  final int folderCount;
  final int ocrPageCount;
  final int vaultFileCount;
  final int totalBytes;
  final bool hasSettings;
  final VaultRestoreMode vaultMode;

  /// Documents identical to one already in the library; they are skipped.
  final int alreadyInLibrary;

  @override
  List<Object?> get props => [
    fileName,
    createdAt,
    documentCount,
    folderCount,
    ocrPageCount,
    vaultFileCount,
    totalBytes,
    hasSettings,
    vaultMode,
    alreadyInLibrary,
  ];
}

final class RestoreResult extends Equatable {
  const RestoreResult({
    required this.documentsRestored,
    required this.documentsSkipped,
    required this.foldersCreated,
    required this.vaultFilesRestored,
    required this.vaultSkipped,
    required this.settingsRestored,
  });

  final int documentsRestored;

  /// Already in the library.
  final int documentsSkipped;
  final int foldersCreated;
  final int vaultFilesRestored;

  /// Vault files not restored because this device has a different vault.
  final int vaultSkipped;
  final bool settingsRestored;

  @override
  List<Object?> get props => [
    documentsRestored,
    documentsSkipped,
    foldersCreated,
    vaultFilesRestored,
    vaultSkipped,
    settingsRestored,
  ];
}

final class BackupHistoryEntry extends Equatable {
  const BackupHistoryEntry({
    required this.id,
    required this.kind,
    required this.status,
    required this.fileName,
    required this.sizeBytes,
    required this.documentCount,
    required this.createdAt,
  });

  final int id;
  final BackupKind kind;
  final BackupStatus status;
  final String fileName;
  final int? sizeBytes;
  final int? documentCount;
  final DateTime createdAt;

  @override
  List<Object?> get props => [
    id,
    kind,
    status,
    fileName,
    sizeBytes,
    documentCount,
    createdAt,
  ];
}
