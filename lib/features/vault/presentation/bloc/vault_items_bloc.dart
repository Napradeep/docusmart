import 'dart:ui';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/external_file_services.dart';
import '../../../../core/utils/cancel_token.dart';
import '../../domain/vault_models.dart';
import '../../domain/vault_repository.dart';

sealed class VaultItemsEvent extends Equatable {
  const VaultItemsEvent();

  @override
  List<Object?> get props => [];
}

final class VaultItemsStarted extends VaultItemsEvent {
  const VaultItemsStarted();
}

/// File operations; one runs at a time.
sealed class VaultItemsOperation extends VaultItemsEvent {
  const VaultItemsOperation();
}

final class VaultAddFilesRequested extends VaultItemsOperation {
  const VaultAddFilesRequested();
}

final class VaultMoveFromLibraryRequested extends VaultItemsOperation {
  const VaultMoveFromLibraryRequested(this.documentIds);

  final Set<int> documentIds;

  @override
  List<Object?> get props => [documentIds];
}

final class VaultItemShareRequested extends VaultItemsOperation {
  const VaultItemShareRequested(this.id, {this.origin});

  final int id;
  final Rect? origin;

  @override
  List<Object?> get props => [id, origin];
}

final class VaultItemMoveToLibraryRequested extends VaultItemsOperation {
  const VaultItemMoveToLibraryRequested(this.id);

  final int id;

  @override
  List<Object?> get props => [id];
}

final class VaultItemDeleteRequested extends VaultItemsOperation {
  const VaultItemDeleteRequested(this.id);

  final int id;

  @override
  List<Object?> get props => [id];
}

final class VaultAddCancelled extends VaultItemsEvent {
  const VaultAddCancelled();
}

final class _VaultAddProgressed extends VaultItemsEvent {
  const _VaultAddProgressed(this.progress);

  final VaultProgress progress;

  @override
  List<Object?> get props => [progress];
}

enum VaultItemsStatus { loading, failure, ready }

/// A long operation shown as an overlay.
enum VaultTask { adding, moving, sharing, restoring, deleting }

final class VaultItemsState extends Equatable {
  const VaultItemsState({
    this.status = VaultItemsStatus.loading,
    this.items = const [],
    this.failure,
    this.task,
    this.progress,
    this.message,
  });

  final VaultItemsStatus status;
  final List<VaultItem> items;
  final AppFailure? failure;
  final VaultTask? task;
  final VaultProgress? progress;
  final VaultMessageOut? message;

  bool get isBusy => task != null;

  VaultItemsState copyWith({
    VaultItemsStatus? status,
    List<VaultItem>? items,
    AppFailure? Function()? failure,
    VaultTask? Function()? task,
    VaultProgress? Function()? progress,
    VaultMessageOut? message,
  }) => VaultItemsState(
    status: status ?? this.status,
    items: items ?? this.items,
    failure: failure == null ? this.failure : failure(),
    task: task == null ? this.task : task(),
    progress: progress == null ? this.progress : progress(),
    message: message ?? this.message,
  );

  @override
  List<Object?> get props => [status, items, failure, task, progress, message];
}

/// A one-off message for a snackbar.
final class VaultMessageOut extends Equatable {
  const VaultMessageOut(this.id, this.text, {this.isError = false});

  final int id;
  final String text;
  final bool isError;

  @override
  List<Object?> get props => [id, text, isError];
}

/// The vault's file list. Created only while the vault is unlocked and
/// closed when it locks, so decrypted names leave memory with it.
class VaultItemsBloc extends Bloc<VaultItemsEvent, VaultItemsState> {
  VaultItemsBloc({required this._repository, required this._share})
    : super(const VaultItemsState()) {
    on<VaultItemsStarted>(_onStarted, transformer: droppable());
    on<_VaultAddProgressed>(
      (event, emit) => emit(state.copyWith(progress: () => event.progress)),
    );
    on<VaultAddCancelled>((event, emit) => _cancelToken?.cancel());
    // One file operation at a time.
    on<VaultItemsOperation>(_onOperation, transformer: droppable());
  }

  final VaultItemsRepository _repository;
  final ShareService _share;
  CancelToken? _cancelToken;
  int _messageId = 0;

  VaultMessageOut _message(String text, {bool isError = false}) =>
      VaultMessageOut(++_messageId, text, isError: isError);

  Future<void> _onStarted(
    VaultItemsStarted event,
    Emitter<VaultItemsState> emit,
  ) async {
    emit(state.copyWith(status: VaultItemsStatus.loading));
    await _reload(emit);
  }

  Future<void> _reload(Emitter<VaultItemsState> emit) async {
    final result = await _repository.items();
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: VaultItemsStatus.ready,
            items: value,
            failure: () => null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: state.status == VaultItemsStatus.ready
                ? VaultItemsStatus.ready
                : VaultItemsStatus.failure,
            failure: () => failure,
          ),
        );
    }
  }

  Future<void> _onOperation(
    VaultItemsOperation event,
    Emitter<VaultItemsState> emit,
  ) async {
    switch (event) {
      case VaultAddFilesRequested():
        await _add(emit);
      case VaultMoveFromLibraryRequested(:final documentIds):
        await _moveFromLibrary(emit, documentIds);
      case VaultItemShareRequested(:final id, :final origin):
        await _run(
          emit,
          VaultTask.sharing,
          () => _repository.share(
            id,
            (file, mimeType) => _share.shareFiles(
              [file],
              mimeTypes: [mimeType],
              origin: origin,
            ),
          ),
          reload: false,
        );
      case VaultItemMoveToLibraryRequested(:final id):
        await _run(
          emit,
          VaultTask.restoring,
          () => _repository.moveToLibrary(id),
          success: 'Moved to the library.',
        );
      case VaultItemDeleteRequested(:final id):
        await _run(
          emit,
          VaultTask.deleting,
          () => _repository.delete(id),
          success: 'Deleted from the vault.',
        );
    }
  }

  Future<void> _add(Emitter<VaultItemsState> emit) async {
    final token = _cancelToken = CancelToken();
    emit(state.copyWith(task: () => VaultTask.adding, progress: () => null));
    final result = await _repository.pickAndAdd(
      cancelToken: token,
      onProgress: (progress) {
        if (!isClosed) add(_VaultAddProgressed(progress));
      },
    );
    _cancelToken = null;
    emit(state.copyWith(task: () => null, progress: () => null));
    switch (result) {
      case Ok(value: null):
        return;
      case Ok(:final value?):
        emit(state.copyWith(message: _importMessage(value)));
      case Err(failure: CancelledFailure()):
        emit(state.copyWith(message: _message('Adding was cancelled.')));
      case Err(:final failure):
        emit(state.copyWith(message: _message(failure.message, isError: true)));
    }
    await _reload(emit);
  }

  Future<void> _moveFromLibrary(
    Emitter<VaultItemsState> emit,
    Set<int> ids,
  ) async {
    if (ids.isEmpty) return;
    emit(state.copyWith(task: () => VaultTask.moving));
    final result = await _repository.moveFromLibrary(ids);
    emit(state.copyWith(task: () => null));
    emit(
      state.copyWith(
        message: switch (result) {
          Ok(:final value) => _importMessage(value, moved: true),
          Err(:final failure) => _message(failure.message, isError: true),
        },
      ),
    );
    await _reload(emit);
  }

  VaultMessageOut _importMessage(
    VaultImportResult result, {
    bool moved = false,
  }) {
    final verb = moved ? 'Moved' : 'Added';
    final files = '${result.added} ${result.added == 1 ? 'file' : 'files'}';
    if (result.failed == 0) return _message('$verb $files to the vault.');
    final failed = result.failed == 1
        ? '1 file could not be ${moved ? 'moved' : 'added'}'
        : '${result.failed} files could not be ${moved ? 'moved' : 'added'}';
    if (result.added == 0) return _message('$failed.', isError: true);
    return _message('$verb $files. $failed.', isError: true);
  }

  Future<void> _run(
    Emitter<VaultItemsState> emit,
    VaultTask task,
    Future<Result<Object?>> Function() action, {
    String? success,
    bool reload = true,
  }) async {
    emit(state.copyWith(task: () => task));
    final result = await action();
    emit(state.copyWith(task: () => null));
    switch (result) {
      case Ok():
        if (success != null) emit(state.copyWith(message: _message(success)));
      case Err(:final failure):
        emit(state.copyWith(message: _message(failure.message, isError: true)));
    }
    if (reload) await _reload(emit);
  }

  @override
  Future<void> close() {
    _cancelToken?.cancel();
    return super.close();
  }
}
