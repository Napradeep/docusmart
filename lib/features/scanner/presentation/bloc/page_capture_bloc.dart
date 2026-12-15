import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../domain/page_models.dart';
import '../../domain/page_repository.dart';

sealed class PageCaptureEvent extends Equatable {
  const PageCaptureEvent();

  @override
  List<Object?> get props => [];
}

/// Opens the camera scanner.
final class CaptureScanRequested extends PageCaptureEvent {
  const CaptureScanRequested([this.workflow = PageWorkflow.scan]);

  final PageWorkflow workflow;

  @override
  List<Object?> get props => [workflow];
}

/// Opens the system image picker.
final class CapturePickRequested extends PageCaptureEvent {
  const CapturePickRequested(this.workflow);

  final PageWorkflow workflow;

  @override
  List<Object?> get props => [workflow];
}

/// The screen has opened the editor with the captured pages.
final class CaptureHandled extends PageCaptureEvent {
  const CaptureHandled();
}

enum PageCaptureStatus { idle, busy, captured, failure }

final class PageCaptureState extends Equatable {
  const PageCaptureState({
    this.status = PageCaptureStatus.idle,
    this.captured,
    this.workflow = PageWorkflow.scan,
    this.failure,
  });

  final PageCaptureStatus status;
  final CapturedPages? captured;
  final PageWorkflow workflow;
  final AppFailure? failure;

  @override
  List<Object?> get props => [status, captured, workflow, failure];
}

/// Starts a scan or an image pick from the Scanner and Tools tabs.
class PageCaptureBloc extends Bloc<PageCaptureEvent, PageCaptureState> {
  PageCaptureBloc(this._repository) : super(const PageCaptureState()) {
    on<CaptureScanRequested>(
      (event, emit) => _capture(emit, event.workflow, _repository.scan),
      transformer: droppable(),
    );
    on<CapturePickRequested>(
      (event, emit) => _capture(emit, event.workflow, _repository.pickImages),
      transformer: droppable(),
    );
    on<CaptureHandled>((event, emit) => emit(const PageCaptureState()));
  }

  final PageRepository _repository;

  Future<void> _capture(
    Emitter<PageCaptureState> emit,
    PageWorkflow workflow,
    Future<Result<CapturedPages?>> Function() capture,
  ) async {
    if (state.status == PageCaptureStatus.busy) return;
    emit(PageCaptureState(status: PageCaptureStatus.busy, workflow: workflow));
    final result = await capture();
    switch (result) {
      case Ok(value: null):
        emit(PageCaptureState(workflow: workflow));
      case Ok(:final value?):
        emit(
          PageCaptureState(
            status: PageCaptureStatus.captured,
            captured: value,
            workflow: workflow,
          ),
        );
      case Err(:final failure):
        emit(
          PageCaptureState(
            status: PageCaptureStatus.failure,
            failure: failure,
            workflow: workflow,
          ),
        );
    }
  }
}
