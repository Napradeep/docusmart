part of 'file_operations_bloc.dart';

sealed class FileOperationsEvent extends Equatable {
  const FileOperationsEvent();

  @override
  List<Object?> get props => [];
}

// ---------------------------------------------------------------- import

/// Opens the system picker and imports into [folderId] (null = root).
final class ImportRequested extends FileOperationsEvent {
  const ImportRequested({this.folderId});

  final int? folderId;

  @override
  List<Object?> get props => [folderId];
}

/// The user's answer to the duplicate question.
final class ImportDuplicatesResolved extends FileOperationsEvent {
  const ImportDuplicatesResolved({required this.importDuplicates});

  final bool importDuplicates;

  @override
  List<Object?> get props => [importDuplicates];
}

/// Picks one PDF, adds it to the library (or finds the copy already
/// there) and asks the UI to open it.
final class OpenPdfRequested extends FileOperationsEvent {
  const OpenPdfRequested();
}

final class ImportCancelRequested extends FileOperationsEvent {
  const ImportCancelRequested();
}

final class _ImportProgressed extends FileOperationsEvent {
  const _ImportProgressed(this.progress);

  final ImportProgress progress;

  @override
  List<Object?> get props => [progress];
}

// -------------------------------------------------------------- mutations

/// Changes to the library. They run one at a time, in order.
sealed class FileMutationEvent extends FileOperationsEvent {
  const FileMutationEvent();
}

final class FolderCreateRequested extends FileMutationEvent {
  const FolderCreateRequested(this.name, {this.parentId});

  final String name;
  final int? parentId;

  @override
  List<Object?> get props => [name, parentId];
}

final class FolderRenameRequested extends FileMutationEvent {
  const FolderRenameRequested(this.folderId, this.name);

  final int folderId;
  final String name;

  @override
  List<Object?> get props => [folderId, name];
}

final class DocumentRenameRequested extends FileMutationEvent {
  const DocumentRenameRequested(this.documentId, this.baseName);

  final int documentId;
  final String baseName;

  @override
  List<Object?> get props => [documentId, baseName];
}

final class ItemsMoveRequested extends FileMutationEvent {
  const ItemsMoveRequested({
    this.documentIds = const {},
    this.folderIds = const {},
    this.targetFolderId,
  });

  final Set<int> documentIds;
  final Set<int> folderIds;
  final int? targetFolderId;

  @override
  List<Object?> get props => [documentIds, folderIds, targetFolderId];
}

final class DocumentsCopyRequested extends FileMutationEvent {
  const DocumentsCopyRequested(this.documentIds, {this.targetFolderId});

  final Set<int> documentIds;
  final int? targetFolderId;

  @override
  List<Object?> get props => [documentIds, targetFolderId];
}

final class FavoriteSetRequested extends FileMutationEvent {
  const FavoriteSetRequested(this.documentIds, {required this.favorite});

  final Set<int> documentIds;
  final bool favorite;

  @override
  List<Object?> get props => [documentIds, favorite];
}

final class ItemsRecycleRequested extends FileMutationEvent {
  const ItemsRecycleRequested({
    this.documentIds = const {},
    this.folderIds = const {},
  });

  final Set<int> documentIds;
  final Set<int> folderIds;

  @override
  List<Object?> get props => [documentIds, folderIds];
}

final class ItemsRestoreRequested extends FileMutationEvent {
  const ItemsRestoreRequested({
    this.documentIds = const {},
    this.folderIds = const {},
  });

  final Set<int> documentIds;
  final Set<int> folderIds;

  @override
  List<Object?> get props => [documentIds, folderIds];
}

final class ItemsDeleteForeverRequested extends FileMutationEvent {
  const ItemsDeleteForeverRequested({
    this.documentIds = const {},
    this.folderIds = const {},
  });

  final Set<int> documentIds;
  final Set<int> folderIds;

  @override
  List<Object?> get props => [documentIds, folderIds];
}

final class RecycleBinEmptyRequested extends FileMutationEvent {
  const RecycleBinEmptyRequested();
}

final class DocumentsShareRequested extends FileMutationEvent {
  const DocumentsShareRequested(this.documentIds, {this.origin});

  final Set<int> documentIds;

  /// Anchor of the share popover on iPad.
  final Rect? origin;

  @override
  List<Object?> get props => [documentIds, origin];
}

final class DocumentOpenExternallyRequested extends FileMutationEvent {
  const DocumentOpenExternallyRequested(this.documentId);

  final int documentId;

  @override
  List<Object?> get props => [documentId];
}
