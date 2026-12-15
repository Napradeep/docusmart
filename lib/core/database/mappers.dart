import '../../shared/models/library_models.dart';
import 'app_database.dart';

extension DocumentRowMapper on DocumentRow {
  Document toEntity() => Document(
    id: id,
    name: name,
    relativePath: relativePath,
    folderId: folderId,
    mimeType: mimeType,
    extension: extension,
    fileType: fileType,
    source: source,
    sizeBytes: sizeBytes,
    checksum: checksum,
    pageCount: pageCount,
    lastPage: lastPage,
    openCount: openCount,
    isFavorite: isFavorite,
    isDeleted: isDeleted,
    deletedAt: deletedAt,
    lastAccessedAt: lastAccessedAt,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

extension FolderRowMapper on FolderRow {
  Folder toEntity({int itemCount = 0}) => Folder(
    id: id,
    name: name,
    parentId: parentId,
    isDeleted: isDeleted,
    deletedAt: deletedAt,
    createdAt: createdAt,
    updatedAt: updatedAt,
    itemCount: itemCount,
  );
}
