import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/utils/cancel_token.dart';
import '../../domain/backup_models.dart';
import '../../domain/backup_repository.dart';

sealed class BackupEvent extends Equatable {
  const BackupEvent();

  @override
  List<Object?> get props => [];
}

final class BackupStarted extends BackupEvent {
  const BackupStarted();
}

/// Long jobs; one at a time.
sealed class BackupJobEvent extends BackupEvent {
  const BackupJobEvent();
}

final class BackupCreateRequested extends BackupJobEvent {
  const BackupCreateRequested();
}

final class RestorePickRequested extends BackupJobEvent {
  const RestorePickRequested();
}

final class RestoreConfirmed extends BackupJobEvent {
  const RestoreConfirmed();
}

final class RestoreSettingsToggled extends BackupEvent {
  const RestoreSettingsToggled(this.value);

  final bool value;

  @override
  List<Object?> get props => [value];
}

/// The user closed the checked backup without restoring.
final class RestorePreviewDismissed extends BackupEvent {
  const RestorePreviewDismissed();
}

final class BackupCancelRequested extends BackupEvent {
  const BackupCancelRequested();
}

final class _HistoryChanged extends BackupEvent {
  const _HistoryChanged(this.history);

  final List<BackupHistoryEntry> history;

  @override
  List<Object?> get props => [history];
}

final class _HistoryFailed extends BackupEvent {
  const _HistoryFailed();
}

final class _Progressed extends BackupEvent {
  const _Progressed(this.progress);

  final BackupProgress progress;

  @override
  List<Object?> get props => [progress];
}

enum HistoryStatus { loading, ready, failure }

/// A one-off result for the screen to show.
sealed class BackupNotice extends Equatable {
  const BackupNotice(this.id);

  final int id;

  @override
  List<Object?> get props => [id];
}

final class BackupMessage extends BackupNotice {
  const BackupMessage(super.id, this.text, {this.isError = false});

  final String text;
  final bool isError;

  @override
  List<Object?> get props => [id, text, isError];
}

final class RestoreFinished extends BackupNotice {
  const RestoreFinished(super.id, this.result);

  final RestoreResult result;

  @override
  List<Object?> get props => [id, result];
}

final class BackupState extends Equatable {
  const BackupState({
    this.historyStatus = HistoryStatus.loading,
    this.history = const [],
    this.progress,
    this.preview,
    this.restoreSettings = false,
    this.notice,
  });

  final HistoryStatus historyStatus;
  final List<BackupHistoryEntry> history;

  /// Set while a job runs.
  final BackupProgress? progress;

  /// A checked backup waiting for the user to restore it.
  final BackupPreview? preview;
  final bool restoreSettings;
  final BackupNotice? notice;

  bool get isBusy => progress != null;

  /// Restoring writes to the library; it is not stopped halfway.
  bool get canCancel => switch (progress?.stage) {
    BackupStage.preparing ||
    BackupStage.packing ||
    BackupStage.reading ||
    BackupStage.verifying => true,
    _ => false,
  };

  BackupState copyWith({
    HistoryStatus? historyStatus,
    List<BackupHistoryEntry>? history,
    BackupProgress? Function()? progress,
    BackupPreview? Function()? preview,
    bool? restoreSettings,
    BackupNotice? notice,
  }) => BackupState(
    historyStatus: historyStatus ?? this.historyStatus,
    history: history ?? this.history,
    progress: progress == null ? this.progress : progress(),
    preview: preview == null ? this.preview : preview(),
    restoreSettings: restoreSettings ?? this.restoreSettings,
    notice: notice ?? this.notice,
  );

  @override
  List<Object?> get props => [
    historyStatus,
    history,
    progress,
    preview,
    restoreSettings,
    notice,
  ];
}

class BackupBloc extends Bloc<BackupEvent, BackupState> {
  BackupBloc(this._repository) : super(const BackupState()) {
    on<BackupStarted>(_onStarted, transformer: droppable());
    on<_HistoryChanged>(
      (event, emit) => emit(
        state.copyWith(
          historyStatus: HistoryStatus.ready,
          history: event.history,
        ),
      ),
    );
    on<_HistoryFailed>(
      (event, emit) =>
          emit(state.copyWith(historyStatus: HistoryStatus.failure)),
    );
    on<_Progressed>((event, emit) {
      if (state.isBusy) emit(state.copyWith(progress: () => event.progress));
    });
    on<RestoreSettingsToggled>(
      (event, emit) => emit(state.copyWith(restoreSettings: event.value)),
    );
    on<RestorePreviewDismissed>((event, emit) async {
      if (state.isBusy) return;
      emit(state.copyWith(preview: () => null));
      await _repository.discardPending();
    });
    on<BackupCancelRequested>((event, emit) {
      if (state.canCancel) _token?.cancel();
    });
    on<BackupJobEvent>(_onJob, transformer: droppable());
  }

  final BackupRepository _repository;
  StreamSubscription<List<BackupHistoryEntry>>? _history;
  CancelToken? _token;
  int _noticeId = 0;

  BackupMessage _message(String text, {bool isError = false}) =>
      BackupMessage(++_noticeId, text, isError: isError);

  void _report(BackupProgress progress) {
    if (!isClosed) add(_Progressed(progress));
  }

  Future<void> _onStarted(
    BackupStarted event,
    Emitter<BackupState> emit,
  ) async {
    await _history?.cancel();
    emit(state.copyWith(historyStatus: HistoryStatus.loading));
    _history = _repository.watchHistory().listen(
      (h) => add(_HistoryChanged(h)),
      onError: (Object _) => add(const _HistoryFailed()),
    );
  }

  Future<void> _onJob(BackupJobEvent event, Emitter<BackupState> emit) async {
    final token = _token = CancelToken();
    try {
      switch (event) {
        case BackupCreateRequested():
          await _create(emit, token);
        case RestorePickRequested():
          await _check(emit, token);
        case RestoreConfirmed():
          await _restore(emit);
      }
    } finally {
      _token = null;
    }
  }

  Future<void> _create(Emitter<BackupState> emit, CancelToken token) async {
    emit(
      state.copyWith(
        progress: () => const BackupProgress(BackupStage.preparing),
        preview: () => null,
      ),
    );
    await _repository.discardPending();
    final result = await _repository.createBackup(
      cancelToken: token,
      onProgress: _report,
    );
    emit(
      state.copyWith(
        progress: () => null,
        notice: switch (result) {
          Ok(
            value: BackupSaved(
              :final documentCount,
              :final vaultFileCount,
              :final missingFiles,
            ),
          ) =>
            _message(
              _savedText(documentCount, vaultFileCount, missingFiles),
              isError: missingFiles > 0,
            ),
          Ok(value: BackupNotSaved()) => _message('Backup not saved.'),
          Err(failure: CancelledFailure()) => _message('Backup stopped.'),
          Err(:final failure) => _message(failure.message, isError: true),
        },
      ),
    );
  }

  static String _savedText(int documents, int vaultFiles, int missing) {
    final buffer = StringBuffer(
      'Backup saved: $documents ${documents == 1 ? 'document' : 'documents'}',
    );
    if (vaultFiles > 0) {
      buffer.write(
        ' and $vaultFiles vault ${vaultFiles == 1 ? 'file' : 'files'}',
      );
    }
    buffer.write('.');
    if (missing > 0) {
      buffer.write(
        ' $missing ${missing == 1 ? 'file was' : 'files were'} missing and '
        'not included.',
      );
    }
    return buffer.toString();
  }

  Future<void> _check(Emitter<BackupState> emit, CancelToken token) async {
    emit(
      state.copyWith(
        progress: () => const BackupProgress(BackupStage.reading),
        preview: () => null,
      ),
    );
    final result = await _repository.pickAndCheck(
      cancelToken: token,
      onProgress: _report,
    );
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            progress: () => null,
            preview: () => value,
            restoreSettings: false,
          ),
        );
      case Err(failure: CancelledFailure()):
        emit(
          state.copyWith(
            progress: () => null,
            notice: _message('Check stopped. Nothing was restored.'),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            progress: () => null,
            notice: _message(failure.message, isError: true),
          ),
        );
    }
  }

  Future<void> _restore(Emitter<BackupState> emit) async {
    if (state.preview == null) return;
    emit(
      state.copyWith(
        progress: () => const BackupProgress(BackupStage.restoring),
      ),
    );
    final result = await _repository.restore(
      restoreSettings: state.restoreSettings,
      onProgress: _report,
    );
    emit(
      state.copyWith(
        progress: () => null,
        preview: () => null,
        notice: switch (result) {
          Ok(:final value) => RestoreFinished(++_noticeId, value),
          Err(:final failure) => _message(failure.message, isError: true),
        },
      ),
    );
  }

  @override
  Future<void> close() async {
    _token?.cancel();
    await _history?.cancel();
    // A running restore removes its own files when it ends.
    if (state.progress?.stage != BackupStage.restoring) {
      await _repository.discardPending();
    }
    return super.close();
  }
}
