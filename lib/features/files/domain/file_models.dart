import 'dart:io';

import 'package:equatable/equatable.dart';

import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';

/// One page of a folder's content.
final class FolderListing extends Equatable {
  const FolderListing({
    required this.folder,
    required this.breadcrumbs,
    required this.folders,
    required this.documents,
    required this.hasMore,
  });

  /// The open folder, or null for the root.
  final Folder? folder;

  /// Path from the root's first child down to [folder] (inclusive).
  final List<Folder> breadcrumbs;
  final List<Folder> folders;
  final List<Document> documents;

  /// More documents exist after [documents].
  final bool hasMore;

  @override
  List<Object?> get props => [folder, breadcrumbs, folders, documents, hasMore];
}

/// A file chosen in the system picker, readable as a byte stream.
final class ImportSource {
  const ImportSource({required this.name, required this.openRead});

  final String name;
  final Stream<List<int>> Function() openRead;
}

/// A picked file copied to temporary storage and checked, waiting to be
/// added to the library.
final class StagedImport extends Equatable {
  const StagedImport({
    required this.tempPath,
    required this.name,
    required this.extension,
    required this.mimeType,
    required this.fileType,
    required this.sizeBytes,
    required this.checksum,
    this.duplicateOfName,
  });

  final String tempPath;

  /// Sanitised display name.
  final String name;
  final String extension;
  final String mimeType;
  final DocumentFileType fileType;
  final int sizeBytes;
  final String checksum;

  /// Name of an identical file already in the library (or earlier in the
  /// same import), if any.
  final String? duplicateOfName;

  bool get isDuplicate => duplicateOfName != null;

  @override
  List<Object?> get props => [
    tempPath,
    name,
    extension,
    mimeType,
    fileType,
    sizeBytes,
    checksum,
    duplicateOfName,
  ];
}

/// Result of staging: the files ready to import and how many failed.
final class StagedImportBatch extends Equatable {
  const StagedImportBatch({required this.items, required this.failed});

  final List<StagedImport> items;
  final int failed;

  int get duplicateCount => items.where((i) => i.isDuplicate).length;

  @override
  List<Object?> get props => [items, failed];
}

/// A temporary copy of a document, named with its display name.
final class ExportedFile extends Equatable {
  const ExportedFile({required this.file, required this.mimeType});

  final File file;
  final String mimeType;

  @override
  List<Object?> get props => [file.path, mimeType];
}

final class ImportProgress extends Equatable {
  const ImportProgress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  List<Object?> get props => [done, total];
}

final class ImportResult extends Equatable {
  const ImportResult({
    required this.imported,
    required this.skippedDuplicates,
    required this.failed,
    this.documentIds = const [],
  });

  final int imported;
  final int skippedDuplicates;
  final int failed;

  /// Ids of the created documents, in import order.
  final List<int> documentIds;

  @override
  List<Object?> get props => [imported, skippedDuplicates, failed, documentIds];
}

/// Top-level items in the recycle bin. Items inside a deleted folder are
/// restored or removed together with that folder.
final class RecycleBinContents extends Equatable {
  const RecycleBinContents({required this.folders, required this.documents});

  final List<Folder> folders;
  final List<Document> documents;

  bool get isEmpty => folders.isEmpty && documents.isEmpty;

  @override
  List<Object?> get props => [folders, documents];
}

final class DocumentDetails extends Equatable {
  const DocumentDetails({
    required this.document,
    required this.location,
    required this.fileExists,
  });

  final Document document;

  /// Folder path, root first. Empty when the document is at the root.
  final List<Folder> location;

  /// False when the stored file is missing from disk.
  final bool fileExists;

  @override
  List<Object?> get props => [document, location, fileExists];
}
