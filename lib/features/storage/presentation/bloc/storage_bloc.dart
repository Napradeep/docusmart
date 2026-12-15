import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/storage_models.dart';
import '../../domain/storage_repository.dart';

sealed class StorageEvent extends Equatable {
  const StorageEvent();

  @override
  List<Object?> get props => [];
}

final class StorageLoadRequested extends StorageEvent {
  const StorageLoadRequested();
}

final class StorageClearTemporaryRequested extends StorageEvent {
  const StorageClearTemporaryRequested();
}

enum StorageStatus { loading, success, failure }

final class StorageState extends Equatable {
  const StorageState({
    this.status = StorageStatus.loading,
    this.report,
    this.failure,
    this.clearing = false,
    this.clearedBytes,
  });

  final StorageStatus status;
  final StorageReport? report;
  final AppFailure? failure;
  final bool clearing;

  /// Set once after clearing temporary files.
  final int? clearedBytes;

  StorageState copyWith({
    StorageStatus? status,
    StorageReport? report,
    AppFailure? Function()? failure,
    bool? clearing,
    int? Function()? clearedBytes,
  }) {
    return StorageState(
      status: status ?? this.status,
      report: report ?? this.report,
      failure: failure == null ? this.failure : failure(),
      clearing: clearing ?? this.clearing,
      clearedBytes: clearedBytes == null ? this.clearedBytes : clearedBytes(),
    );
  }

  @override
  List<Object?> get props => [status, report, failure, clearing, clearedBytes];
}

class StorageBloc extends Bloc<StorageEvent, StorageState> {
  StorageBloc(this._repository) : super(const StorageState()) {
    on<StorageLoadRequested>(_onLoad, transformer: restartable());
    on<StorageClearTemporaryRequested>(_onClear, transformer: droppable());
  }

  final StorageRepository _repository;

  Future<void> _onLoad(
    StorageLoadRequested event,
    Emitter<StorageState> emit,
  ) async {
    final result = await _repository.report();
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: StorageStatus.success,
            report: value,
            failure: () => null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: state.report == null
                ? StorageStatus.failure
                : StorageStatus.success,
            failure: () => failure,
          ),
        );
    }
  }

  Future<void> _onClear(
    StorageClearTemporaryRequested event,
    Emitter<StorageState> emit,
  ) async {
    emit(state.copyWith(clearing: true, clearedBytes: () => null));
    final result = await _repository.clearTemporaryFiles();
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(clearing: false, clearedBytes: () => value));
        add(const StorageLoadRequested());
      case Err(:final failure):
        emit(state.copyWith(clearing: false, failure: () => failure));
    }
  }
}
