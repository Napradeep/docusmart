import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../shared/models/library_models.dart';
import '../../domain/file_repository.dart';

sealed class FolderPickerEvent extends Equatable {
  const FolderPickerEvent();

  @override
  List<Object?> get props => [];
}

/// Shows the folders inside [folderId] (null = root).
final class FolderPickerOpened extends FolderPickerEvent {
  const FolderPickerOpened(this.folderId);

  final int? folderId;

  @override
  List<Object?> get props => [folderId];
}

enum FolderPickerStatus { loading, success, failure }

final class FolderPickerState extends Equatable {
  const FolderPickerState({
    this.status = FolderPickerStatus.loading,
    this.currentFolderId,
    this.path = const [],
    this.folders = const [],
    this.failure,
  });

  final FolderPickerStatus status;
  final int? currentFolderId;

  /// Folder chain down to the current folder; empty at the root.
  final List<Folder> path;
  final List<Folder> folders;
  final AppFailure? failure;

  @override
  List<Object?> get props => [status, currentFolderId, path, folders, failure];
}

/// Browses folders to choose a move or copy destination.
class FolderPickerBloc extends Bloc<FolderPickerEvent, FolderPickerState> {
  FolderPickerBloc(this._repository) : super(const FolderPickerState()) {
    on<FolderPickerOpened>(_onOpened, transformer: restartable());
  }

  final FileRepository _repository;

  Future<void> _onOpened(
    FolderPickerOpened event,
    Emitter<FolderPickerState> emit,
  ) async {
    emit(
      FolderPickerState(
        currentFolderId: event.folderId,
        path: state.path,
        folders: state.folders,
      ),
    );
    final folders = await _repository.childFolders(event.folderId);
    final path = await _repository.folderPath(event.folderId);
    switch ((folders, path)) {
      case (Ok(value: final f), Ok(value: final p)):
        emit(
          FolderPickerState(
            status: FolderPickerStatus.success,
            currentFolderId: event.folderId,
            path: p,
            folders: f,
          ),
        );
      case (Err(:final failure), _) || (_, Err(:final failure)):
        emit(
          FolderPickerState(
            status: FolderPickerStatus.failure,
            currentFolderId: event.folderId,
            failure: failure,
          ),
        );
    }
  }
}
