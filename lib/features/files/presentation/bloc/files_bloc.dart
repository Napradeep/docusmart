import 'dart:async';
import 'dart:math' as math;

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../shared/models/document_enums.dart';
import '../../../../shared/models/library_models.dart';
import '../../data/files_view_preferences.dart';
import '../../domain/file_repository.dart';

part 'files_event.dart';
part 'files_state.dart';

/// Contents of one folder (null = root) with filter, sort, paging and
/// selection. Changes themselves go through FileOperationsBloc.
class FilesBloc extends Bloc<FilesEvent, FilesState> {
  FilesBloc({
    required this.folderId,
    required this._repository,
    required FilesViewPreferences preferences,
  }) : _preferences = preferences,
       super(
         FilesState(sort: preferences.sort, viewMode: preferences.viewMode),
       ) {
    on<FilesReloadEvent>(_onReloadEvent, transformer: restartable());
    on<FilesNextPageRequested>(_onNextPage, transformer: droppable());
    on<FilesViewModeChanged>(_onViewModeChanged);
    on<FilesDocumentSelectionToggled>(_onDocumentToggled);
    on<FilesFolderSelectionToggled>(_onFolderToggled);
    on<FilesSelectAllRequested>(_onSelectAll);
    on<FilesSelectionCleared>(
      (_, emit) =>
          emit(state.copyWith(selectedDocumentIds: {}, selectedFolderIds: {})),
    );
  }

  final int? folderId;
  final FileRepository _repository;
  final FilesViewPreferences _preferences;
  StreamSubscription<void>? _changes;

  Future<void> _onReloadEvent(
    FilesReloadEvent event,
    Emitter<FilesState> emit,
  ) => switch (event) {
    FilesStarted() => _onStarted(emit),
    FilesFilterChanged() => _onFilterChanged(event, emit),
    FilesSortChanged() => _onSortChanged(event, emit),
    _FilesLibraryChanged() => _reload(emit, keepLoaded: true),
  };

  Future<void> _onStarted(Emitter<FilesState> emit) async {
    _changes ??= _repository.watchChanges().listen(
      (_) => add(const _FilesLibraryChanged()),
    );
    emit(state.copyWith(status: FilesStatus.loading, failure: () => null));
    await _reload(emit);
  }

  Future<void> _onFilterChanged(
    FilesFilterChanged event,
    Emitter<FilesState> emit,
  ) async {
    if (event.filter == state.filter) return;
    emit(
      state.copyWith(
        filter: () => event.filter,
        status: FilesStatus.loading,
        selectedDocumentIds: {},
        selectedFolderIds: {},
      ),
    );
    await _reload(emit);
  }

  Future<void> _onSortChanged(
    FilesSortChanged event,
    Emitter<FilesState> emit,
  ) async {
    if (event.sort == state.sort) return;
    emit(state.copyWith(sort: event.sort));
    await _preferences.saveSort(event.sort);
    await _reload(emit);
  }

  Future<void> _onViewModeChanged(
    FilesViewModeChanged event,
    Emitter<FilesState> emit,
  ) async {
    emit(state.copyWith(viewMode: event.mode));
    await _preferences.saveViewMode(event.mode);
  }

  Future<void> _onNextPage(
    FilesNextPageRequested event,
    Emitter<FilesState> emit,
  ) async {
    if (!state.hasMore || state.status != FilesStatus.success) return;
    emit(state.copyWith(loadingMore: true));
    final filter = state.filter;
    final sort = state.sort;
    final loaded = state.documents.length;
    final result = await _repository.listFolder(
      folderId: folderId,
      filter: state.filter,
      sort: state.sort,
      offset: state.documents.length,
      limit: AppConstants.pageSize,
    );
    // Drop the page if the list was reloaded or re-sorted meanwhile.
    if (state.filter != filter ||
        state.sort != sort ||
        state.documents.length != loaded) {
      emit(state.copyWith(loadingMore: false));
      return;
    }
    switch (result) {
      case Ok(:final value):
        final known = {for (final d in state.documents) d.id};
        emit(
          state.copyWith(
            documents: [
              ...state.documents,
              ...value.documents.where((d) => !known.contains(d.id)),
            ],
            hasMore: value.hasMore,
            loadingMore: false,
          ),
        );
      case Err(:final failure):
        emit(state.copyWith(loadingMore: false, failure: () => failure));
    }
  }

  /// Reloads from the first page. With [keepLoaded], reloads as many
  /// documents as are currently shown so the scroll position survives.
  Future<void> _reload(
    Emitter<FilesState> emit, {
    bool keepLoaded = false,
  }) async {
    final limit = keepLoaded
        ? math.max(AppConstants.pageSize, state.documents.length)
        : AppConstants.pageSize;
    final result = await _repository.listFolder(
      folderId: folderId,
      filter: state.filter,
      sort: state.sort,
      limit: limit,
    );
    switch (result) {
      case Ok(:final value):
        final docIds = {for (final d in value.documents) d.id};
        final folderIds = {for (final f in value.folders) f.id};
        emit(
          state.copyWith(
            status: FilesStatus.success,
            folder: () => value.folder,
            breadcrumbs: value.breadcrumbs,
            folders: value.folders,
            documents: value.documents,
            hasMore: value.hasMore,
            loadingMore: false,
            failure: () => null,
            selectedDocumentIds: state.selectedDocumentIds.intersection(docIds),
            selectedFolderIds: state.selectedFolderIds.intersection(folderIds),
          ),
        );
      case Err(:final failure):
        // A failed background refresh keeps the current list, unless the
        // folder itself is gone.
        final keepContent =
            state.status == FilesStatus.success && failure is! NotFoundFailure;
        emit(
          state.copyWith(
            status: keepContent ? FilesStatus.success : FilesStatus.failure,
            failure: () => failure,
          ),
        );
    }
  }

  void _onDocumentToggled(
    FilesDocumentSelectionToggled event,
    Emitter<FilesState> emit,
  ) {
    final selected = {...state.selectedDocumentIds};
    if (!selected.remove(event.documentId)) selected.add(event.documentId);
    emit(state.copyWith(selectedDocumentIds: selected));
  }

  void _onFolderToggled(
    FilesFolderSelectionToggled event,
    Emitter<FilesState> emit,
  ) {
    final selected = {...state.selectedFolderIds};
    if (!selected.remove(event.folderId)) selected.add(event.folderId);
    emit(state.copyWith(selectedFolderIds: selected));
  }

  void _onSelectAll(FilesSelectAllRequested event, Emitter<FilesState> emit) {
    emit(
      state.copyWith(
        selectedDocumentIds: {for (final d in state.documents) d.id},
        selectedFolderIds: {for (final f in state.folders) f.id},
      ),
    );
  }

  @override
  Future<void> close() async {
    await _changes?.cancel();
    return super.close();
  }
}
