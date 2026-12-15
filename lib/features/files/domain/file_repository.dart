import '../../../core/errors/result.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';
import 'file_models.dart';

/// Documents and folders of the library. Vault items are never returned.
abstract interface class FileRepository {
  /// Emits whenever documents or folders change.
  Stream<void> watchChanges();

  /// Lists [folderId] (null = root). Folders are only included in the
  /// first page and only without a [filter].
  Future<Result<FolderListing>> listFolder({
    int? folderId,
    DocumentFileType? filter,
    FileSort sort = const FileSort(),
    int offset = 0,
    int limit = 50,
  });

  /// Folders directly inside [parentId] (null = root), sorted by name.
  Future<Result<List<Folder>>> childFolders(int? parentId);

  Future<Result<List<Folder>>> folderPath(int? folderId);

  Future<Result<DocumentDetails>> documentDetails(int id);

  /// The id of a library document (not in the recycle bin) with exactly
  /// this content, or null.
  Future<Result<int?>> documentIdWithChecksum(String checksum);

  /// Copies picked files to temporary storage, hashing them and checking
  /// for duplicates. Files that fail to copy are left out.
  Future<Result<StagedImportBatch>> stageImport(
    List<ImportSource> sources, {
    CancelToken? cancelToken,
    void Function(ImportProgress progress)? onProgress,
  });

  /// Adds staged files to [folderId]. Duplicates are skipped unless
  /// [includeDuplicates]. Temporary files are always removed.
  /// [previouslyFailed] (from staging) is added to the result's failures.
  Future<Result<ImportResult>> commitImport(
    List<StagedImport> staged, {
    int? folderId,
    bool includeDuplicates = false,
    int previouslyFailed = 0,
    DocumentSource source = DocumentSource.imported,
  });

  Future<void> discardStaged(List<StagedImport> staged);

  Future<Result<Folder>> createFolder(String name, {int? parentId});

  Future<Result<void>> renameFolder(int id, String name);

  /// Renames a document; [baseName] excludes the extension, which is kept.
  Future<Result<void>> renameDocument(int id, String baseName);

  Future<Result<void>> moveItems({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
    int? targetFolderId,
  });

  /// Copies documents (file and metadata). Returns how many were copied.
  Future<Result<int>> copyDocuments(Set<int> ids, {int? targetFolderId});

  Future<Result<void>> setFavorite(Set<int> ids, {required bool favorite});

  Future<Result<void>> moveToRecycleBin({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  });

  Future<Result<RecycleBinContents>> recycleBin();

  Future<Result<void>> restore({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  });

  Future<Result<void>> deletePermanently({
    Set<int> documentIds = const {},
    Set<int> folderIds = const {},
  });

  Future<Result<void>> emptyRecycleBin();

  /// Temporary copies named with the documents' display names, for sharing.
  Future<Result<List<ExportedFile>>> prepareForSharing(Set<int> ids);

  /// A temporary copy for opening in another app; counts as opened.
  Future<Result<ExportedFile>> prepareForExternalOpen(int id);
}
