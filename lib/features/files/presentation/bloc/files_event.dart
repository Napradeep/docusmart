part of 'files_bloc.dart';

sealed class FilesEvent extends Equatable {
  const FilesEvent();

  @override
  List<Object?> get props => [];
}

/// Events that reload the list. They share one handler, so a newer one
/// cancels an older load and stale results are never shown.
sealed class FilesReloadEvent extends FilesEvent {
  const FilesReloadEvent();
}

/// First load or retry. Also starts watching for library changes.
final class FilesStarted extends FilesReloadEvent {
  const FilesStarted();
}

final class FilesNextPageRequested extends FilesEvent {
  const FilesNextPageRequested();
}

final class FilesFilterChanged extends FilesReloadEvent {
  const FilesFilterChanged(this.filter);

  /// Null shows all types.
  final DocumentFileType? filter;

  @override
  List<Object?> get props => [filter];
}

final class FilesSortChanged extends FilesReloadEvent {
  const FilesSortChanged(this.sort);

  final FileSort sort;

  @override
  List<Object?> get props => [sort];
}

final class FilesViewModeChanged extends FilesEvent {
  const FilesViewModeChanged(this.mode);

  final FileViewMode mode;

  @override
  List<Object?> get props => [mode];
}

final class FilesDocumentSelectionToggled extends FilesEvent {
  const FilesDocumentSelectionToggled(this.documentId);

  final int documentId;

  @override
  List<Object?> get props => [documentId];
}

final class FilesFolderSelectionToggled extends FilesEvent {
  const FilesFolderSelectionToggled(this.folderId);

  final int folderId;

  @override
  List<Object?> get props => [folderId];
}

final class FilesSelectAllRequested extends FilesEvent {
  const FilesSelectAllRequested();
}

final class FilesSelectionCleared extends FilesEvent {
  const FilesSelectionCleared();
}

final class _FilesLibraryChanged extends FilesReloadEvent {
  const _FilesLibraryChanged();
}
