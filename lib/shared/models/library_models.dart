import 'package:equatable/equatable.dart';

import 'document_enums.dart';

/// A document in the library (never a vault item).
final class Document extends Equatable {
  const Document({
    required this.id,
    required this.name,
    required this.relativePath,
    required this.folderId,
    required this.mimeType,
    required this.extension,
    required this.fileType,
    required this.source,
    required this.sizeBytes,
    required this.checksum,
    required this.lastPage,
    required this.openCount,
    required this.isFavorite,
    required this.isDeleted,
    required this.createdAt,
    required this.updatedAt,
    this.pageCount,
    this.deletedAt,
    this.lastAccessedAt,
  });

  final int id;

  /// User-visible name including extension.
  final String name;

  /// Path of the stored file, relative to the storage root.
  final String relativePath;
  final int? folderId;
  final String mimeType;
  final String extension;
  final DocumentFileType fileType;
  final DocumentSource source;
  final int sizeBytes;
  final String checksum;
  final int? pageCount;
  final int lastPage;
  final int openCount;
  final bool isFavorite;
  final bool isDeleted;
  final DateTime? deletedAt;
  final DateTime? lastAccessedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Name without extension, for renaming.
  String get baseName {
    if (extension.isEmpty) return name;
    final suffix = '.$extension';
    return name.toLowerCase().endsWith(suffix)
        ? name.substring(0, name.length - suffix.length)
        : name;
  }

  @override
  List<Object?> get props => [
    id,
    name,
    relativePath,
    folderId,
    mimeType,
    extension,
    fileType,
    source,
    sizeBytes,
    checksum,
    pageCount,
    lastPage,
    openCount,
    isFavorite,
    isDeleted,
    deletedAt,
    lastAccessedAt,
    createdAt,
    updatedAt,
  ];
}

final class Folder extends Equatable {
  const Folder({
    required this.id,
    required this.name,
    required this.parentId,
    required this.isDeleted,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.itemCount = 0,
  });

  final int id;
  final String name;
  final int? parentId;
  final bool isDeleted;
  final DateTime? deletedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Direct children (folders + documents) that are not deleted.
  final int itemCount;

  Folder withItemCount(int count) => Folder(
    id: id,
    name: name,
    parentId: parentId,
    isDeleted: isDeleted,
    deletedAt: deletedAt,
    createdAt: createdAt,
    updatedAt: updatedAt,
    itemCount: count,
  );

  @override
  List<Object?> get props => [
    id,
    name,
    parentId,
    isDeleted,
    deletedAt,
    createdAt,
    updatedAt,
    itemCount,
  ];
}

enum SortField { name, date, size, type }

final class FileSort extends Equatable {
  const FileSort({this.field = SortField.name, this.ascending = true});

  final SortField field;
  final bool ascending;

  @override
  List<Object?> get props => [field, ascending];
}

enum FileViewMode { list, grid }
