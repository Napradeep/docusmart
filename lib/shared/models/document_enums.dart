/// File category used for filtering. Stored by name in the database:
/// never rename a value without a migration.
enum DocumentFileType {
  pdf,
  word,
  excel,
  powerPoint,
  image,
  text,
  audio,
  video,
  archive,
  other,
}

/// How a document entered the app. Stored by name in the database.
enum DocumentSource { imported, scanned, converted, exported, restored }

/// Actions recorded in `document_history`. Stored by name in the database.
enum DocumentAction {
  created,
  opened,
  renamed,
  moved,
  copied,
  starred,
  unstarred,
  deleted,
  restored,
  shared,
}

/// Kind of a `backup_history` entry. Stored by name in the database.
enum BackupKind { backup, restore }

/// Outcome of a backup or restore. Stored by name in the database.
enum BackupStatus { success, failed, cancelled }
