import 'package:drift/drift.dart';

import '../../../shared/models/document_enums.dart';

/// Nested folders. A folder is "in the recycle bin" when [isDeleted] is true.
@DataClassName('FolderRow')
@TableIndex(name: 'idx_folders_parent', columns: {#parentId, #isDeleted})
class Folders extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 255)();
  IntColumn get parentId => integer().nullable().references(
    Folders,
    #id,
    onDelete: KeyAction.restrict,
  )();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

/// Document metadata. File bytes live in the file system at [relativePath]
/// (relative to the DocuSmart storage root).
///
/// Favorites and recents are columns here ([isFavorite], [lastAccessedAt],
/// [openCount]); there are no separate favorites or recent tables.
@DataClassName('DocumentRow')
@TableIndex(name: 'idx_documents_folder', columns: {#folderId, #isDeleted})
@TableIndex(name: 'idx_documents_checksum', columns: {#checksum})
@TableIndex(name: 'idx_documents_type', columns: {#isDeleted, #fileType})
@TableIndex(
  name: 'idx_documents_recent',
  columns: {#isDeleted, #lastAccessedAt},
)
@TableIndex(name: 'idx_documents_favorite', columns: {#isDeleted, #isFavorite})
@TableIndex(name: 'idx_documents_opened', columns: {#isDeleted, #openCount})
@TableIndex(
  name: 'idx_documents_source',
  columns: {#isDeleted, #source, #createdAt},
)
class Documents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 255)();
  TextColumn get relativePath => text().unique()();
  IntColumn get folderId => integer().nullable().references(
    Folders,
    #id,
    onDelete: KeyAction.restrict,
  )();
  TextColumn get mimeType => text()();
  TextColumn get extension => text()();
  TextColumn get fileType => textEnum<DocumentFileType>()();
  TextColumn get source => textEnum<DocumentSource>()();
  IntColumn get sizeBytes => integer()();

  /// Lower-case hex SHA-256 of the file bytes, for duplicate detection.
  TextColumn get checksum => text().withLength(min: 64, max: 64)();
  IntColumn get pageCount => integer().nullable()();
  IntColumn get lastPage => integer().withDefault(const Constant(0))();
  IntColumn get openCount => integer().withDefault(const Constant(0))();
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();
  DateTimeColumn get deletedAt => dateTime().nullable()();
  DateTimeColumn get lastAccessedAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
}

@DataClassName('BookmarkRow')
class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get documentId =>
      integer().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageNo => integer()();
  TextColumn get label => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {documentId, pageNo},
  ];
}

@DataClassName('DocumentHistoryRow')
@TableIndex(name: 'idx_history_document', columns: {#documentId, #occurredAt})
class DocumentHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get documentId =>
      integer().references(Documents, #id, onDelete: KeyAction.cascade)();
  TextColumn get action => textEnum<DocumentAction>()();
  DateTimeColumn get occurredAt => dateTime()();
}

/// Recognised text, one row per page. Pages are numbered from 1.
@DataClassName('OcrPageRow')
class OcrPages extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get documentId =>
      integer().references(Documents, #id, onDelete: KeyAction.cascade)();
  IntColumn get pageNo => integer()();
  TextColumn get body => text().named('text')();

  /// Language code used for recognition, for example `eng`, `tam`.
  TextColumn get language => text()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {documentId, pageNo},
  ];
}

@DataClassName('SearchHistoryRow')
@TableIndex(name: 'idx_search_history_time', columns: {#searchedAt})
class SearchHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get query => text().unique()();
  DateTimeColumn get searchedAt => dateTime()();
}

/// Encrypted vault items. Kept apart from [Documents] so vault items can
/// never appear in normal lists, search or recents.
///
/// The original name, MIME type and size are inside [encryptedMetadata]
/// (AES-256-GCM, written in Phase 6), so nothing readable about a vault
/// file is stored in plain text.
@DataClassName('VaultDocumentRow')
class VaultDocuments extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Random file name inside the Vault folder; reveals nothing.
  TextColumn get storedFileName => text().unique()();
  BlobColumn get encryptedMetadata => blob()();
  IntColumn get encryptedSizeBytes => integer()();
  DateTimeColumn get createdAt => dateTime()();
}

@DataClassName('BackupHistoryRow')
class BackupHistory extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => textEnum<BackupKind>()();
  TextColumn get status => textEnum<BackupStatus>()();
  TextColumn get fileName => text()();
  IntColumn get sizeBytes => integer().nullable()();
  IntColumn get documentCount => integer().nullable()();
  IntColumn get formatVersion => integer()();
  DateTimeColumn get createdAt => dateTime()();
}
