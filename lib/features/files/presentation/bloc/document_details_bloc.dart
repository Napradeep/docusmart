import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/file_models.dart';
import '../../domain/file_repository.dart';

sealed class DocumentDetailsEvent extends Equatable {
  const DocumentDetailsEvent();

  @override
  List<Object?> get props => [];
}

final class DocumentDetailsStarted extends DocumentDetailsEvent {
  const DocumentDetailsStarted();
}

final class _DocumentDetailsChanged extends DocumentDetailsEvent {
  const _DocumentDetailsChanged();
}

enum DocumentDetailsStatus { loading, success, failure }

final class DocumentDetailsState extends Equatable {
  const DocumentDetailsState({
    this.status = DocumentDetailsStatus.loading,
    this.details,
    this.failure,
  });

  final DocumentDetailsStatus status;
  final DocumentDetails? details;
  final AppFailure? failure;

  @override
  List<Object?> get props => [status, details, failure];
}

/// One document's metadata, kept up to date while the screen is open.
class DocumentDetailsBloc
    extends Bloc<DocumentDetailsEvent, DocumentDetailsState> {
  DocumentDetailsBloc({required this.documentId, required this._repository})
    : super(const DocumentDetailsState()) {
    on<DocumentDetailsStarted>(_onStarted, transformer: droppable());
    on<_DocumentDetailsChanged>(
      (_, emit) => _load(emit),
      transformer: restartable(),
    );
  }

  final int documentId;
  final FileRepository _repository;
  StreamSubscription<void>? _changes;

  Future<void> _onStarted(
    DocumentDetailsStarted event,
    Emitter<DocumentDetailsState> emit,
  ) async {
    _changes ??= _repository.watchChanges().listen(
      (_) => add(const _DocumentDetailsChanged()),
    );
    emit(const DocumentDetailsState());
    await _load(emit);
  }

  Future<void> _load(Emitter<DocumentDetailsState> emit) async {
    final result = await _repository.documentDetails(documentId);
    switch (result) {
      case Ok(:final value):
        emit(
          DocumentDetailsState(
            status: DocumentDetailsStatus.success,
            details: value,
          ),
        );
      case Err(:final failure):
        emit(
          DocumentDetailsState(
            status: DocumentDetailsStatus.failure,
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
