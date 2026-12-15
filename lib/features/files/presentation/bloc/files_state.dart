part of 'files_bloc.dart';

enum FilesStatus { initial, loading, success, failure }

final class FilesState extends Equatable {
  const FilesState({
    this.status = FilesStatus.initial,
    this.folder,
    this.breadcrumbs = const [],
    this.folders = const [],
    this.documents = const [],
    this.hasMore = false,
    this.loadingMore = false,
    this.filter,
    this.sort = const FileSort(),
    this.viewMode = FileViewMode.list,
    this.selectedDocumentIds = const {},
    this.selectedFolderIds = const {},
    this.failure,
  });

  final FilesStatus status;

  /// Open folder; null at the root.
  final Folder? folder;
  final List<Folder> breadcrumbs;
  final List<Folder> folders;
  final List<Document> documents;
  final bool hasMore;
  final bool loadingMore;
  final DocumentFileType? filter;
  final FileSort sort;
  final FileViewMode viewMode;
  final Set<int> selectedDocumentIds;
  final Set<int> selectedFolderIds;
  final AppFailure? failure;

  bool get isSelecting =>
      selectedDocumentIds.isNotEmpty || selectedFolderIds.isNotEmpty;

  int get selectionCount =>
      selectedDocumentIds.length + selectedFolderIds.length;

  bool get isEmpty => folders.isEmpty && documents.isEmpty;

  /// Selected documents, in list order.
  List<Document> get selectedDocuments => [
    for (final d in documents)
      if (selectedDocumentIds.contains(d.id)) d,
  ];

  FilesState copyWith({
    FilesStatus? status,
    Folder? Function()? folder,
    List<Folder>? breadcrumbs,
    List<Folder>? folders,
    List<Document>? documents,
    bool? hasMore,
    bool? loadingMore,
    DocumentFileType? Function()? filter,
    FileSort? sort,
    FileViewMode? viewMode,
    Set<int>? selectedDocumentIds,
    Set<int>? selectedFolderIds,
    AppFailure? Function()? failure,
  }) {
    return FilesState(
      status: status ?? this.status,
      folder: folder == null ? this.folder : folder(),
      breadcrumbs: breadcrumbs ?? this.breadcrumbs,
      folders: folders ?? this.folders,
      documents: documents ?? this.documents,
      hasMore: hasMore ?? this.hasMore,
      loadingMore: loadingMore ?? this.loadingMore,
      filter: filter == null ? this.filter : filter(),
      sort: sort ?? this.sort,
      viewMode: viewMode ?? this.viewMode,
      selectedDocumentIds: selectedDocumentIds ?? this.selectedDocumentIds,
      selectedFolderIds: selectedFolderIds ?? this.selectedFolderIds,
      failure: failure == null ? this.failure : failure(),
    );
  }

  @override
  List<Object?> get props => [
    status,
    folder,
    breadcrumbs,
    folders,
    documents,
    hasMore,
    loadingMore,
    filter,
    sort,
    viewMode,
    selectedDocumentIds,
    selectedFolderIds,
    failure,
  ];
}
