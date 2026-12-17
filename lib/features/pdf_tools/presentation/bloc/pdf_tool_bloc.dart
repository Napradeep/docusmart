import 'dart:async';

import 'dart:isolate';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/utils/cancel_token.dart';
import '../../../../shared/models/library_models.dart';
import '../../domain/pdf_tool_models.dart';
import '../../domain/text_insights.dart';
import '../../domain/pdf_tools_repository.dart';
import '../../domain/table_extractor.dart';

sealed class PdfToolEvent extends Equatable {
  const PdfToolEvent();

  @override
  List<Object?> get props => [];
}

/// Loads the library's PDFs, or its Word and text files when
/// [wordFiles] is true.
final class PdfToolStarted extends PdfToolEvent {
  const PdfToolStarted({this.wordFiles = false});

  final bool wordFiles;

  @override
  List<Object?> get props => [wordFiles];
}

/// Merge: adds or removes a PDF from the ordered selection.
final class PdfToolDocumentToggled extends PdfToolEvent {
  const PdfToolDocumentToggled(this.documentId);

  final int documentId;

  @override
  List<Object?> get props => [documentId];
}

/// Merge: moves a selected PDF.
final class PdfToolSelectionReordered extends PdfToolEvent {
  const PdfToolSelectionReordered(this.oldIndex, this.newIndex);

  final int oldIndex;
  final int newIndex;

  @override
  List<Object?> get props => [oldIndex, newIndex];
}

/// Single-PDF tools: chooses the PDF to work on (null clears it).
final class PdfToolDocumentPicked extends PdfToolEvent {
  const PdfToolDocumentPicked(this.documentId);

  final int? documentId;

  @override
  List<Object?> get props => [documentId];
}

final class PdfToolPageRotated extends PdfToolEvent {
  const PdfToolPageRotated(this.index);

  final int index;

  @override
  List<Object?> get props => [index];
}

final class PdfToolPageRemoved extends PdfToolEvent {
  const PdfToolPageRemoved(this.index);

  final int index;

  @override
  List<Object?> get props => [index];
}

final class PdfToolPageMoved extends PdfToolEvent {
  const PdfToolPageMoved(this.oldIndex, this.newIndex);

  final int oldIndex;
  final int newIndex;

  @override
  List<Object?> get props => [oldIndex, newIndex];
}

final class PdfToolMergeRequested extends PdfToolEvent {
  const PdfToolMergeRequested(this.name);

  final String name;

  @override
  List<Object?> get props => [name];
}

/// Split: [ranges] text such as `1-3, 5`, or every page when [everyPage].
final class PdfToolSplitRequested extends PdfToolEvent {
  const PdfToolSplitRequested({required this.everyPage, this.ranges = ''});

  final bool everyPage;
  final String ranges;

  @override
  List<Object?> get props => [everyPage, ranges];
}

final class PdfToolOrganizeRequested extends PdfToolEvent {
  const PdfToolOrganizeRequested();
}

final class PdfToolImagesRequested extends PdfToolEvent {
  const PdfToolImagesRequested(this.quality);

  final ImageQuality quality;

  @override
  List<Object?> get props => [quality];
}

final class PdfToolUnlockRequested extends PdfToolEvent {
  const PdfToolUnlockRequested(this.password);

  final String password;

  @override
  List<Object?> get props => [password];
}

final class PdfToolWatermarkRequested extends PdfToolEvent {
  const PdfToolWatermarkRequested(this.options);

  final WatermarkOptions options;

  @override
  List<Object?> get props => [options];
}

final class PdfToolPageNumbersRequested extends PdfToolEvent {
  const PdfToolPageNumbersRequested(this.options);

  final PageNumberOptions options;

  @override
  List<Object?> get props => [options];
}

final class PdfToolSignRequested extends PdfToolEvent {
  const PdfToolSignRequested(this.signature, this.ink, this.placement);

  final Signature signature;
  final SignatureInk ink;
  final PagePlacement placement;

  @override
  List<Object?> get props => [signature, ink, placement];
}

final class PdfToolToWordRequested extends PdfToolEvent {
  const PdfToolToWordRequested();
}

final class PdfToolCompressRequested extends PdfToolEvent {
  const PdfToolCompressRequested(this.level);

  final CompressionLevel level;

  @override
  List<Object?> get props => [level];
}

/// Word to PDF: converts the one chosen Word or text file.
final class PdfToolFromWordRequested extends PdfToolEvent {
  const PdfToolFromWordRequested();
}

/// Key points: picks the main sentences of the chosen PDF.
final class PdfToolKeyPointsRequested extends PdfToolEvent {
  const PdfToolKeyPointsRequested();
}

/// Ask the PDF: finds passages for [question].
final class PdfToolQuestionAsked extends PdfToolEvent {
  const PdfToolQuestionAsked(this.question);

  final String question;

  @override
  List<Object?> get props => [question];
}

/// Saves [text] as a .txt file named [name] next to the chosen PDF.
final class PdfToolTextSaveRequested extends PdfToolEvent {
  const PdfToolTextSaveRequested(this.name, this.text);

  final String name;
  final String text;

  @override
  List<Object?> get props => [name, text];
}

/// Edit PDF: loads the library's pictures into [PdfToolState.pictures].
final class PdfToolPicturesRequested extends PdfToolEvent {
  const PdfToolPicturesRequested();
}

/// Edit PDF: saves a copy of the chosen PDF with [edits] drawn on it.
final class PdfToolEditRequested extends PdfToolEvent {
  const PdfToolEditRequested(this.edits);

  final List<PdfEdit> edits;

  @override
  List<Object?> get props => [edits];
}

/// PDF to Excel: finds the rows and columns of each page.
final class PdfToolTablesRequested extends PdfToolEvent {
  const PdfToolTablesRequested();
}

/// PDF to Excel: saves the found tables as .xlsx.
final class PdfToolExcelSaveRequested extends PdfToolEvent {
  const PdfToolExcelSaveRequested({required this.oneSheet});

  final bool oneSheet;

  @override
  List<Object?> get props => [oneSheet];
}

/// Stops the running job at its next step. Nothing is saved.
final class PdfToolCancelRequested extends PdfToolEvent {
  const PdfToolCancelRequested();
}

/// One question and the passages found for it.
final class PdfAnswer extends Equatable {
  const PdfAnswer(this.question, this.matches);

  final String question;
  final List<PassageMatch> matches;

  @override
  List<Object?> get props => [question, matches];
}

enum PdfToolStatus { loading, ready, inspecting, working }

final class PdfToolState extends Equatable {
  const PdfToolState({
    this.status = PdfToolStatus.loading,
    this.documents = const [],
    this.selectedIds = const [],
    this.info,
    this.pages = const [],
    this.result,
    this.failure,
    this.inputError,
    this.keyPoints,
    this.passageIndex,
    this.answers = const [],
    this.pictures,
    this.tables,
  });

  final PdfToolStatus status;
  final List<Document> documents;

  /// Merge selection in merge order; for other tools, at most one id.
  final List<int> selectedIds;
  final PdfInfo? info;

  /// Organize: the pages to keep, in order.
  final List<PageSpec> pages;

  /// Set once per finished job.
  final PdfToolResult? result;

  /// Set once per failed job or failed load.
  final AppFailure? failure;

  /// A problem with what the user typed, shown next to the field.
  final String? inputError;

  /// Key points of the chosen PDF, once found.
  final KeyPoints? keyPoints;

  /// Ask the PDF: built on the first question, reused for later ones.
  final PassageIndex? passageIndex;

  /// Ask the PDF: questions so far, oldest first.
  final List<PdfAnswer> answers;

  /// Edit PDF: pictures that can be added, once loaded.
  final List<EditPicture>? pictures;

  /// PDF to Excel: the tables of the chosen PDF, once found.
  final List<PageTable>? tables;

  bool get busy =>
      status == PdfToolStatus.working || status == PdfToolStatus.inspecting;

  Document? documentById(int id) {
    for (final doc in documents) {
      if (doc.id == id) return doc;
    }
    return null;
  }

  PdfToolState copyWith({
    PdfToolStatus? status,
    List<Document>? documents,
    List<int>? selectedIds,
    PdfInfo? Function()? info,
    List<PageSpec>? pages,
    PdfToolResult? Function()? result,
    AppFailure? Function()? failure,
    String? Function()? inputError,
    KeyPoints? Function()? keyPoints,
    PassageIndex? Function()? passageIndex,
    List<PdfAnswer>? answers,
    List<EditPicture>? pictures,
    List<PageTable>? Function()? tables,
  }) {
    return PdfToolState(
      status: status ?? this.status,
      documents: documents ?? this.documents,
      selectedIds: selectedIds ?? this.selectedIds,
      info: info == null ? this.info : info(),
      pages: pages ?? this.pages,
      result: result == null ? this.result : result(),
      failure: failure == null ? this.failure : failure(),
      inputError: inputError == null ? this.inputError : inputError(),
      keyPoints: keyPoints == null ? this.keyPoints : keyPoints(),
      passageIndex: passageIndex == null ? this.passageIndex : passageIndex(),
      answers: answers ?? this.answers,
      pictures: pictures ?? this.pictures,
      tables: tables == null ? this.tables : tables(),
    );
  }

  @override
  List<Object?> get props => [
    status,
    documents,
    selectedIds,
    info,
    pages,
    result,
    failure,
    inputError,
    keyPoints,
    passageIndex,
    answers,
    pictures,
    tables,
  ];
}

/// Runs one PDF tool: choosing the input, its options and the job.
class PdfToolBloc extends Bloc<PdfToolEvent, PdfToolState> {
  PdfToolBloc(this._repository) : super(const PdfToolState()) {
    on<PdfToolStarted>(_onStarted, transformer: droppable());
    on<PdfToolDocumentToggled>(_onToggled);
    on<PdfToolSelectionReordered>(_onReordered);
    on<PdfToolDocumentPicked>(_onPicked, transformer: restartable());
    on<PdfToolPageRotated>(_onPageRotated);
    on<PdfToolPageRemoved>(_onPageRemoved);
    on<PdfToolPageMoved>(_onPageMoved);
    on<PdfToolMergeRequested>(_onMerge, transformer: droppable());
    on<PdfToolSplitRequested>(_onSplit, transformer: droppable());
    on<PdfToolOrganizeRequested>(_onOrganize, transformer: droppable());
    on<PdfToolImagesRequested>(_onImages, transformer: droppable());
    on<PdfToolUnlockRequested>(_onUnlock, transformer: droppable());
    on<PdfToolWatermarkRequested>(_onWatermark, transformer: droppable());
    on<PdfToolPageNumbersRequested>(_onPageNumbers, transformer: droppable());
    on<PdfToolSignRequested>(_onSign, transformer: droppable());
    on<PdfToolToWordRequested>(_onToWord, transformer: droppable());
    on<PdfToolCompressRequested>(_onCompress, transformer: droppable());
    on<PdfToolFromWordRequested>(_onFromWord, transformer: droppable());
    on<PdfToolKeyPointsRequested>(_onKeyPoints, transformer: droppable());
    on<PdfToolQuestionAsked>(_onQuestion, transformer: droppable());
    on<PdfToolTextSaveRequested>(_onSaveText, transformer: droppable());
    on<PdfToolPicturesRequested>(_onPictures, transformer: droppable());
    on<PdfToolEditRequested>(_onEdit, transformer: droppable());
    on<PdfToolTablesRequested>(_onTables, transformer: droppable());
    on<PdfToolExcelSaveRequested>(_onSaveExcel, transformer: droppable());
    // Not queued behind the job it stops.
    on<PdfToolCancelRequested>((event, emit) => _cancel?.cancel());
  }

  /// The running job's token, for [PdfToolCancelRequested].
  CancelToken? _cancel;

  @override
  Future<void> close() {
    _cancel?.cancel();
    return super.close();
  }

  /// Which list [PdfToolStarted] loaded, for refreshing it after a run.
  bool _wordFiles = false;

  final PdfToolsRepository _repository;

  Future<void> _onStarted(
    PdfToolStarted event,
    Emitter<PdfToolState> emit,
  ) async {
    emit(state.copyWith(status: PdfToolStatus.loading));
    _wordFiles = event.wordFiles;
    final result = await _documents();
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(status: PdfToolStatus.ready, documents: value));
      case Err(:final failure):
        emit(
          state.copyWith(status: PdfToolStatus.ready, failure: () => failure),
        );
    }
  }

  void _onToggled(PdfToolDocumentToggled event, Emitter<PdfToolState> emit) {
    if (state.busy) return;
    final ids = [...state.selectedIds];
    if (!ids.remove(event.documentId)) ids.add(event.documentId);
    emit(state.copyWith(selectedIds: ids, failure: () => null));
  }

  void _onReordered(
    PdfToolSelectionReordered event,
    Emitter<PdfToolState> emit,
  ) {
    if (state.busy) return;
    final ids = [...state.selectedIds];
    emit(
      state.copyWith(selectedIds: _move(ids, event.oldIndex, event.newIndex)),
    );
  }

  Future<void> _onPicked(
    PdfToolDocumentPicked event,
    Emitter<PdfToolState> emit,
  ) async {
    final id = event.documentId;
    if (id == null) {
      emit(
        state.copyWith(
          status: PdfToolStatus.ready,
          selectedIds: const [],
          info: () => null,
          pages: const [],
          inputError: () => null,
          keyPoints: () => null,
          passageIndex: () => null,
          answers: const [],
          tables: () => null,
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        status: PdfToolStatus.inspecting,
        selectedIds: [id],
        info: () => null,
        pages: const [],
        failure: () => null,
        inputError: () => null,
        keyPoints: () => null,
        passageIndex: () => null,
        answers: const [],
        tables: () => null,
      ),
    );
    final result = await _repository.inspect(id);
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: PdfToolStatus.ready,
            info: () => value,
            pages: [for (var i = 0; i < value.pageCount; i++) PageSpec(i)],
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: PdfToolStatus.ready,
            selectedIds: const [],
            failure: () => failure,
          ),
        );
    }
  }

  void _onPageRotated(PdfToolPageRotated event, Emitter<PdfToolState> emit) {
    if (state.busy || event.index >= state.pages.length) return;
    final pages = [...state.pages];
    pages[event.index] = pages[event.index].rotatedClockwise();
    emit(state.copyWith(pages: pages));
  }

  void _onPageRemoved(PdfToolPageRemoved event, Emitter<PdfToolState> emit) {
    if (state.busy || event.index >= state.pages.length) return;
    if (state.pages.length == 1) {
      emit(
        state.copyWith(
          failure: () => const InvalidInputFailure('Keep at least one page.'),
        ),
      );
      return;
    }
    final pages = [...state.pages]..removeAt(event.index);
    emit(state.copyWith(pages: pages));
  }

  void _onPageMoved(PdfToolPageMoved event, Emitter<PdfToolState> emit) {
    if (state.busy) return;
    emit(
      state.copyWith(
        pages: _move([...state.pages], event.oldIndex, event.newIndex),
      ),
    );
  }

  Future<void> _onMerge(
    PdfToolMergeRequested event,
    Emitter<PdfToolState> emit,
  ) => _run(
    emit,
    (cancel) =>
        _repository.merge(state.selectedIds, event.name, cancel: cancel),
  );

  Future<void> _onSplit(
    PdfToolSplitRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null || info.pageCount == 0) return;
    final List<PageRange> ranges;
    if (event.everyPage) {
      ranges = [for (var i = 1; i <= info.pageCount; i++) PageRange(i, i)];
    } else {
      try {
        ranges = parsePageRanges(event.ranges, info.pageCount);
      } on PageRangeError catch (error) {
        emit(state.copyWith(inputError: () => error.message));
        return;
      }
    }
    emit(state.copyWith(inputError: () => null));
    await _run(
      emit,
      (cancel) => _repository.split(info.documentId, ranges, cancel: cancel),
    );
  }

  Future<void> _onOrganize(
    PdfToolOrganizeRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) =>
          _repository.organize(info.documentId, state.pages, cancel: cancel),
    );
  }

  Future<void> _onImages(
    PdfToolImagesRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) =>
          _repository.toImages(info.documentId, event.quality, cancel: cancel),
    );
  }

  Future<void> _onWatermark(
    PdfToolWatermarkRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    // Text mistakes belong next to the field.
    final problem = event.options.problem;
    emit(state.copyWith(inputError: () => problem));
    if (problem != null) return;
    await _run(
      emit,
      (cancel) =>
          _repository.watermark(info.documentId, event.options, cancel: cancel),
    );
  }

  Future<void> _onPageNumbers(
    PdfToolPageNumbersRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) => _repository.addPageNumbers(
        info.documentId,
        event.options,
        cancel: cancel,
      ),
    );
  }

  Future<void> _onSign(
    PdfToolSignRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) => _repository.sign(
        info.documentId,
        event.signature,
        event.ink,
        event.placement,
        cancel: cancel,
      ),
    );
  }

  Future<Result<List<Document>>> _documents() =>
      _wordFiles ? _repository.wordDocuments() : _repository.pdfDocuments();

  Future<void> _onToWord(
    PdfToolToWordRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) => _repository.pdfToWord(info.documentId, cancel: cancel),
    );
  }

  Future<void> _onCompress(
    PdfToolCompressRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) =>
          _repository.compress(info.documentId, event.level, cancel: cancel),
    );
  }

  Future<void> _onFromWord(
    PdfToolFromWordRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    if (state.selectedIds.length != 1) return;
    final id = state.selectedIds.single;
    await _run(emit, (cancel) => _repository.wordToPdf(id, cancel: cancel));
  }

  Future<void> _onKeyPoints(
    PdfToolKeyPointsRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null || state.busy) return;
    emit(state.copyWith(status: PdfToolStatus.working, failure: () => null));
    final texts = await _repository.pageTexts(info.documentId);
    switch (texts) {
      case Err(:final failure):
        emit(
          state.copyWith(status: PdfToolStatus.ready, failure: () => failure),
        );
      case Ok(:final value):
        final points = await _findKeyPoints(value);
        emit(
          state.copyWith(
            status: PdfToolStatus.ready,
            keyPoints: () => points,
            failure: () => points.points.isEmpty
                ? const InvalidInputFailure(
                    'No full sentences were found in this PDF.',
                  )
                : null,
          ),
        );
    }
  }

  Future<void> _onQuestion(
    PdfToolQuestionAsked event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null || state.busy) return;
    final question = event.question.trim();
    if (question.isEmpty) {
      emit(state.copyWith(inputError: () => 'Type a question.'));
      return;
    }
    if (TextInsights.terms(question).isEmpty) {
      emit(
        state.copyWith(
          inputError: () => 'Use a few words that could appear in the PDF.',
        ),
      );
      return;
    }
    emit(
      state.copyWith(
        status: PdfToolStatus.working,
        inputError: () => null,
        failure: () => null,
      ),
    );
    var index = state.passageIndex;
    if (index == null) {
      final texts = await _repository.pageTexts(info.documentId);
      switch (texts) {
        case Err(:final failure):
          emit(
            state.copyWith(status: PdfToolStatus.ready, failure: () => failure),
          );
          return;
        case Ok(:final value):
          index = await _buildIndex(value);
      }
    }
    final matches = index.search(question);
    emit(
      state.copyWith(
        status: PdfToolStatus.ready,
        passageIndex: () => index,
        answers: [...state.answers, PdfAnswer(question, matches)],
      ),
    );
  }

  Future<void> _onSaveText(
    PdfToolTextSaveRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) => _repository.saveText(
        info.documentId,
        event.name,
        event.text,
        cancel: cancel,
      ),
    );
  }

  Future<void> _onPictures(
    PdfToolPicturesRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final result = await _repository.pictures();
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(pictures: value));
      case Err(:final failure):
        emit(state.copyWith(pictures: const [], failure: () => failure));
    }
  }

  Future<void> _onEdit(
    PdfToolEditRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    await _run(
      emit,
      (cancel) =>
          _repository.edit(info.documentId, event.edits, cancel: cancel),
    );
  }

  Future<void> _onTables(
    PdfToolTablesRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null || state.busy) return;
    emit(state.copyWith(status: PdfToolStatus.working, failure: () => null));
    final cancel = _cancel = CancelToken();
    final result = await _repository.pageTables(
      info.documentId,
      cancel: cancel,
    );
    if (identical(_cancel, cancel)) _cancel = null;
    switch (result) {
      case Ok(:final value):
        emit(state.copyWith(status: PdfToolStatus.ready, tables: () => value));
      case Err(:final failure):
        emit(
          state.copyWith(status: PdfToolStatus.ready, failure: () => failure),
        );
    }
  }

  Future<void> _onSaveExcel(
    PdfToolExcelSaveRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    final tables = state.tables;
    if (info == null || tables == null) return;
    await _run(
      emit,
      (cancel) => _repository.saveExcel(
        info.documentId,
        tables,
        oneSheet: event.oneSheet,
        cancel: cancel,
      ),
    );
  }

  Future<void> _onUnlock(
    PdfToolUnlockRequested event,
    Emitter<PdfToolState> emit,
  ) async {
    final info = state.info;
    if (info == null) return;
    if (event.password.isEmpty) {
      emit(state.copyWith(inputError: () => 'Enter the PDF password.'));
      return;
    }
    emit(state.copyWith(inputError: () => null));
    final result = await _runRaw(
      emit,
      (cancel) =>
          _repository.unlock(info.documentId, event.password, cancel: cancel),
    );
    // A wrong password belongs next to the field, not in a message.
    if (result case Err(failure: InvalidInputFailure(:final message))) {
      emit(state.copyWith(failure: () => null, inputError: () => message));
    }
  }

  Future<void> _run(
    Emitter<PdfToolState> emit,
    Future<Result<PdfToolResult>> Function(CancelToken cancel) job,
  ) async {
    await _runRaw(emit, job);
  }

  Future<Result<PdfToolResult>> _runRaw(
    Emitter<PdfToolState> emit,
    Future<Result<PdfToolResult>> Function(CancelToken cancel) job,
  ) async {
    if (state.busy) return const Err(InvalidInputFailure('Please wait.'));
    final cancel = _cancel = CancelToken();
    emit(
      state.copyWith(
        status: PdfToolStatus.working,
        result: () => null,
        failure: () => null,
      ),
    );
    final result = await job(cancel);
    if (identical(_cancel, cancel)) _cancel = null;
    switch (result) {
      case Ok(:final value):
        // New PDFs can be used right away, so refresh the list.
        final refreshed = await _documents();
        emit(
          state.copyWith(
            status: PdfToolStatus.ready,
            result: () => value,
            documents: switch (refreshed) {
              Ok(value: final documents) => documents,
              Err() => null,
            },
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(status: PdfToolStatus.ready, failure: () => failure),
        );
    }
    return result;
  }

  static List<T> _move<T>(List<T> items, int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= items.length) return items;
    // [newIndex] is the final position (onReorderItem already adjusts it).
    final item = items.removeAt(oldIndex);
    items.insert(newIndex.clamp(0, items.length), item);
    return items;
  }
}

// Top level, so the isolate closures carry only the page texts (a closure
// made inside the bloc would also carry the bloc).
Future<KeyPoints> _findKeyPoints(List<String> pages) =>
    Isolate.run(() => TextInsights.keyPoints(pages));

Future<PassageIndex> _buildIndex(List<String> pages) =>
    Isolate.run(() => PassageIndex.build(pages));
