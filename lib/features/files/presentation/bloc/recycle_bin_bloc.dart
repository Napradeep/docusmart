import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/file_models.dart';
import '../../domain/file_repository.dart';

sealed class RecycleBinEvent extends Equatable {
  const RecycleBinEvent();

  @override
  List<Object?> get props => [];
}

final class RecycleBinStarted extends RecycleBinEvent {
  const RecycleBinStarted();
}

final class _RecycleBinChanged extends RecycleBinEvent {
  const _RecycleBinChanged();
}

enum RecycleBinStatus { initial, loading, success, failure }

final class RecycleBinState extends Equatable {
  const RecycleBinState({
    this.status = RecycleBinStatus.initial,
    this.contents = const RecycleBinContents(folders: [], documents: []),
    this.failure,
  });

  final RecycleBinStatus status;
  final RecycleBinContents contents;
  final AppFailure? failure;

  @override
  List<Object?> get props => [status, contents, failure];
}

class RecycleBinBloc extends Bloc<RecycleBinEvent, RecycleBinState> {
  RecycleBinBloc(this._repository) : super(const RecycleBinState()) {
    on<RecycleBinStarted>(_onStarted, transformer: droppable());
    on<_RecycleBinChanged>(
      (_, emit) => _load(emit),
      transformer: restartable(),
    );
  }

  final FileRepository _repository;
  StreamSubscription<void>? _changes;

  Future<void> _onStarted(
    RecycleBinStarted event,
    Emitter<RecycleBinState> emit,
  ) async {
    _changes ??= _repository.watchChanges().listen(
      (_) => add(const _RecycleBinChanged()),
    );
    emit(
      RecycleBinState(
        status: RecycleBinStatus.loading,
        contents: state.contents,
      ),
    );
    await _load(emit);
  }

  Future<void> _load(Emitter<RecycleBinState> emit) async {
    final result = await _repository.recycleBin();
    switch (result) {
      case Ok(:final value):
        emit(
          RecycleBinState(status: RecycleBinStatus.success, contents: value),
        );
      case Err(:final failure):
        emit(
          RecycleBinState(
            status: state.status == RecycleBinStatus.success
                ? RecycleBinStatus.success
                : RecycleBinStatus.failure,
            contents: state.contents,
            failure: failure,
          ),
        );
    }
  }

  @override
  Future<void> close() async {
    await _changes?.cancel();
    return super.close();
  }
}
