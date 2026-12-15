import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/app_logger.dart';
import '../../../../core/utils/cancel_token.dart';
import '../../data/ocr_preferences.dart';
import '../../domain/ocr_models.dart';
import '../../domain/ocr_repository.dart';

sealed class OcrEvent extends Equatable {
  const OcrEvent();

  @override
  List<Object?> get props => [];
}

/// Loads the document name and any saved text.
final class OcrStarted extends OcrEvent {
  const OcrStarted();
}

final class OcrLanguageChanged extends OcrEvent {
  const OcrLanguageChanged(this.language);

  final OcrLanguage language;

  @override
  List<Object?> get props => [language];
}

final class OcrRecognizeRequested extends OcrEvent {
  const OcrRecognizeRequested();
}

final class OcrCancelRequested extends OcrEvent {
  const OcrCancelRequested();
}

final class OcrPageEdited extends OcrEvent {
  const OcrPageEdited(this.pageNumber, this.text);

  final int pageNumber;
  final String text;

  @override
  List<Object?> get props => [pageNumber, text];
}

/// Saves the text as the searchable text of the source document.
final class OcrSaveRequested extends OcrEvent {
  const OcrSaveRequested();
}

final class OcrExportRequested extends OcrEvent {
  const OcrExportRequested({required this.name, required this.format});

  final String name;
  final OcrExportFormat format;

  @override
  List<Object?> get props => [name, format];
}

enum OcrStatus {
  /// Loading the document name and saved text.
  loading,

  /// The document could not be loaded; see [OcrState.loadFailure].
  loadFailed,

  /// Waiting for the user to choose a language and start.
  idle,
  recognizing,

  /// Text is shown and can be edited.
  ready,
  saving,
  exporting,
}

/// A one-off message for a SnackBar. [id] makes repeats distinct.
final class OcrMessage extends Equatable {
  const OcrMessage(this.id, this.text, {this.isError = false});

  final int id;
  final String text;
  final bool isError;

  @override
  List<Object?> get props => [id, text, isError];
}

final class OcrState extends Equatable {
  const OcrState({
    required this.source,
    required this.language,
    this.status = OcrStatus.loading,
    this.documentName,
    this.pages = const [],
    this.savedPages = const [],
    this.progress,
    this.loadFailure,
    this.message,
    this.exportedDocumentId,
    this.exportedPages = const [],
  });

  final OcrSource source;
  final OcrLanguage language;
  final OcrStatus status;

  /// Name of the library document, or null for camera and picked images.
  final String? documentName;

  /// The text as currently shown (with the user's edits).
  final List<OcrPage> pages;

  /// The text as last saved, to detect unsaved edits.
  final List<OcrPage> savedPages;
  final OcrProgress? progress;
  final AppFailure? loadFailure;
  final OcrMessage? message;

  /// Set once after an export, so the screen can open the new file.
  final int? exportedDocumentId;

  /// The text as last exported.
  final List<OcrPage> exportedPages;

  bool get isDocument => source is OcrDocumentSource;

  bool get isBusy =>
      status == OcrStatus.loading ||
      status == OcrStatus.recognizing ||
      status == OcrStatus.saving ||
      status == OcrStatus.exporting;

  bool get hasText => pages.any((page) => page.text.trim().isNotEmpty);

  /// Text that would be lost when leaving: recognised or edited text that
  /// was neither saved to the document nor exported.
  bool get hasUnsavedText =>
      hasText &&
      !_sameText(pages, savedPages) &&
      !_sameText(pages, exportedPages);

  bool get usedEmbeddedText => pages.any((page) => page.fromEmbeddedText);

  static bool _sameText(List<OcrPage> a, List<OcrPage> b) {
    String join(List<OcrPage> pages) => [
      for (final page in pages)
        if (page.text.trim().isNotEmpty)
          '${page.pageNumber}:${page.text.trim()}',
    ].join('\u0000');
    return join(a) == join(b);
  }

  OcrState copyWith({
    OcrLanguage? language,
    OcrStatus? status,
    String? documentName,
    List<OcrPage>? pages,
    List<OcrPage>? savedPages,
    OcrProgress? Function()? progress,
    AppFailure? loadFailure,
    OcrMessage? message,
    int? exportedDocumentId,
    List<OcrPage>? exportedPages,
  }) => OcrState(
    source: source,
    language: language ?? this.language,
    status: status ?? this.status,
    documentName: documentName ?? this.documentName,
    pages: pages ?? this.pages,
    savedPages: savedPages ?? this.savedPages,
    progress: progress == null ? this.progress : progress(),
    loadFailure: loadFailure ?? this.loadFailure,
    message: message ?? this.message,
    exportedDocumentId: exportedDocumentId ?? this.exportedDocumentId,
    exportedPages: exportedPages ?? this.exportedPages,
  );

  @override
  List<Object?> get props => [
    source,
    language,
    status,
    documentName,
    pages,
    savedPages,
    progress,
    loadFailure,
    message,
    exportedDocumentId,
    exportedPages,
  ];
}

/// Runs text recognition for one source and holds the editable result.
class OcrBloc extends Bloc<OcrEvent, OcrState> {
  OcrBloc({
    required OcrSource source,
    required this._repository,
    required this._preferences,
    required this._logger,
  }) : super(OcrState(source: source, language: _preferences.language)) {
    on<OcrStarted>(_onStarted, transformer: droppable());
    on<OcrLanguageChanged>(_onLanguageChanged);
    on<OcrRecognizeRequested>(_onRecognize, transformer: droppable());
    on<OcrCancelRequested>((event, emit) => _cancelToken?.cancel());
    on<OcrPageEdited>(_onEdited);
    on<OcrSaveRequested>(_onSave, transformer: droppable());
    on<OcrExportRequested>(_onExport, transformer: droppable());
  }

  final OcrRepository _repository;
  final OcrPreferences _preferences;
  final AppLogger _logger;
  int _messageId = 0;
  CancelToken? _cancelToken;

  OcrMessage _message(String text, {bool isError = false}) =>
      OcrMessage(++_messageId, text, isError: isError);

  Future<void> _onStarted(OcrStarted event, Emitter<OcrState> emit) async {
    final source = state.source;
    if (source is! OcrDocumentSource) {
      emit(state.copyWith(status: OcrStatus.idle));
      return;
    }
    emit(state.copyWith(status: OcrStatus.loading));
    final result = await _repository.documentInfo(source.documentId);
    switch (result) {
      case Ok(:final value):
        final saved = value.savedPages;
        emit(
          state.copyWith(
            documentName: value.name,
            status: saved.isEmpty ? OcrStatus.idle : OcrStatus.ready,
            pages: saved,
            savedPages: saved,
            language: value.savedLanguage,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(status: OcrStatus.loadFailed, loadFailure: failure),
        );
    }
  }

  Future<void> _onLanguageChanged(
    OcrLanguageChanged event,
    Emitter<OcrState> emit,
  ) async {
    if (state.isBusy) return;
    emit(state.copyWith(language: event.language));
    try {
      await _preferences.saveLanguage(event.language);
    } on Object catch (error) {
      _logger.warning('OCR language was not remembered', error: error);
    }
  }

  Future<void> _onRecognize(
    OcrRecognizeRequested event,
    Emitter<OcrState> emit,
  ) async {
    if (state.isBusy) return;
    final previous = state.status;
    final token = _cancelToken = CancelToken();
    emit(
      state.copyWith(
        status: OcrStatus.recognizing,
        progress: () => const OcrProgress(0, 0),
      ),
    );
    final result = await _repository.recognize(
      source: state.source,
      language: state.language,
      cancelToken: token,
      onProgress: (progress) {
        if (!isClosed) emit(state.copyWith(progress: () => progress));
      },
    );
    _cancelToken = null;
    switch (result) {
      case Ok(:final value):
        final found = value.any((page) => page.text.trim().isNotEmpty);
        emit(
          state.copyWith(
            status: OcrStatus.ready,
            pages: value,
            progress: () => null,
            message: found
                ? null
                : _message(
                    'No text was found. Try a sharper, well-lit image or '
                    'another language.',
                  ),
          ),
        );
      case Err(failure: CancelledFailure()):
        emit(
          state.copyWith(
            status: previous == OcrStatus.ready
                ? OcrStatus.ready
                : OcrStatus.idle,
            progress: () => null,
            message: _message('Text recognition cancelled.'),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: previous == OcrStatus.ready
                ? OcrStatus.ready
                : OcrStatus.idle,
            progress: () => null,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  void _onEdited(OcrPageEdited event, Emitter<OcrState> emit) {
    if (state.status != OcrStatus.ready) return;
    emit(
      state.copyWith(
        pages: [
          for (final page in state.pages)
            page.pageNumber == event.pageNumber
                ? page.copyWith(text: event.text)
                : page,
        ],
      ),
    );
  }

  Future<void> _onSave(OcrSaveRequested event, Emitter<OcrState> emit) async {
    final source = state.source;
    if (source is! OcrDocumentSource || state.status != OcrStatus.ready) {
      return;
    }
    emit(state.copyWith(status: OcrStatus.saving));
    final pages = state.pages;
    final result = await _repository.saveText(
      documentId: source.documentId,
      pages: pages,
      language: state.language,
    );
    switch (result) {
      case Ok():
        emit(
          state.copyWith(
            status: OcrStatus.ready,
            savedPages: pages,
            message: _message('Text saved. It is now searchable.'),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: OcrStatus.ready,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  Future<void> _onExport(
    OcrExportRequested event,
    Emitter<OcrState> emit,
  ) async {
    if (state.status != OcrStatus.ready) return;
    emit(state.copyWith(status: OcrStatus.exporting));
    final pages = state.pages;
    final result = await _repository.export(
      pages: pages,
      name: event.name,
      format: event.format,
      language: state.language,
    );
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: OcrStatus.ready,
            exportedDocumentId: value,
            exportedPages: pages,
            message: _message('Saved as ${event.format.label} in Exports.'),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: OcrStatus.ready,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  @override
  Future<void> close() async {
    _cancelToken?.cancel();
    final source = state.source;
    if (source is OcrImagesSource) {
      await _repository.discardImages(source.paths);
    }
    return super.close();
  }
}
