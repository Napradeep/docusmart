import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/app_logger.dart';
import '../../../../core/services/external_file_services.dart';
import '../../domain/viewer_models.dart';
import '../../domain/viewer_repository.dart';

sealed class ViewerEvent extends Equatable {
  const ViewerEvent();

  @override
  List<Object?> get props => [];
}

/// Loads the document and records the open.
final class ViewerStarted extends ViewerEvent {
  const ViewerStarted();
}

/// The PDF finished loading.
final class ViewerPdfLoaded extends ViewerEvent {
  const ViewerPdfLoaded(this.pageCount);

  final int pageCount;

  @override
  List<Object?> get props => [pageCount];
}

final class ViewerPageChanged extends ViewerEvent {
  const ViewerPageChanged(this.pageNumber);

  final int pageNumber;

  @override
  List<Object?> get props => [pageNumber];
}

final class ViewerBookmarkToggled extends ViewerEvent {
  const ViewerBookmarkToggled(this.pageNumber);

  final int pageNumber;

  @override
  List<Object?> get props => [pageNumber];
}

/// Sends the PDF to the system print dialog.
final class ViewerPrintRequested extends ViewerEvent {
  const ViewerPrintRequested();
}

final class _ViewerSavePosition extends ViewerEvent {
  const _ViewerSavePosition();
}

enum ViewerStatus { loading, ready, failure }

final class ViewerState extends Equatable {
  const ViewerState({
    this.status = ViewerStatus.loading,
    this.document,
    this.failure,
    this.initialPage = 1,
    this.currentPage = 1,
    this.pageCount,
    this.bookmarks = const [],
    this.message,
    this.printing = false,
  });

  final ViewerStatus status;
  final ViewerDocument? document;
  final AppFailure? failure;

  /// Page to open the PDF at (the saved reading position).
  final int initialPage;
  final int currentPage;
  final int? pageCount;
  final List<PdfBookmark> bookmarks;

  /// One-off error text, for example when a bookmark could not be saved.
  final String? message;

  /// The print dialog is being prepared or shown.
  final bool printing;

  bool isBookmarked(int page) => bookmarks.any((b) => b.pageNumber == page);

  ViewerState copyWith({
    ViewerStatus? status,
    ViewerDocument? document,
    AppFailure? failure,
    int? initialPage,
    int? currentPage,
    int? pageCount,
    List<PdfBookmark>? bookmarks,
    String? Function()? message,
    bool? printing,
  }) {
    return ViewerState(
      status: status ?? this.status,
      document: document ?? this.document,
      failure: failure ?? this.failure,
      initialPage: initialPage ?? this.initialPage,
      currentPage: currentPage ?? this.currentPage,
      pageCount: pageCount ?? this.pageCount,
      bookmarks: bookmarks ?? this.bookmarks,
      message: message == null ? this.message : message(),
      printing: printing ?? this.printing,
    );
  }

  @override
  List<Object?> get props => [
    status,
    document,
    failure,
    initialPage,
    currentPage,
    pageCount,
    bookmarks,
    message,
    printing,
  ];
}

class ViewerBloc extends Bloc<ViewerEvent, ViewerState> {
  ViewerBloc({
    required this.documentId,
    required this._repository,
    required this._printer,
    required this._logger,
    this.requestedPage,
    this.saveDelay = const Duration(milliseconds: 800),
  }) : super(const ViewerState()) {
    on<ViewerStarted>(_onStarted, transformer: droppable());
    on<ViewerPdfLoaded>(_onPdfLoaded);
    on<ViewerPageChanged>(_onPageChanged);
    on<ViewerBookmarkToggled>(_onBookmarkToggled, transformer: sequential());
    on<ViewerPrintRequested>(_onPrintRequested, transformer: droppable());
    // restartable + delay = save only after the reader stops turning pages.
    on<_ViewerSavePosition>(_onSavePosition, transformer: restartable());
  }

  final int documentId;

  /// Page to open at (1-based), for example a search hit; otherwise the
  /// viewer resumes at the last page read.
  final int? requestedPage;
  final ViewerRepository _repository;
  final PrintService _printer;
  final AppLogger _logger;
  final Duration saveDelay;
  int? _savedPage;

  Future<void> _onStarted(
    ViewerStarted event,
    Emitter<ViewerState> emit,
  ) async {
    if (state.status != ViewerStatus.loading) emit(const ViewerState());
    final result = await _repository.open(documentId);
    switch (result) {
      case Ok(:final value):
        final saved = value.document.lastPage;
        final requested = requestedPage;
        final initial = requested != null && requested > 0
            ? requested
            : (saved > 0 ? saved : 1);
        _savedPage = saved > 0 ? saved : null;
        var bookmarks = const <PdfBookmark>[];
        if (value.kind == ViewerKind.pdf) {
          final loaded = await _repository.bookmarks(documentId);
          if (loaded case Ok(value: final list)) bookmarks = list;
        }
        emit(
          ViewerState(
            status: ViewerStatus.ready,
            document: value,
            initialPage: initial,
            currentPage: initial,
            pageCount: value.document.pageCount,
            bookmarks: bookmarks,
          ),
        );
      case Err(:final failure):
        emit(ViewerState(status: ViewerStatus.failure, failure: failure));
    }
  }

  Future<void> _onPdfLoaded(
    ViewerPdfLoaded event,
    Emitter<ViewerState> emit,
  ) async {
    emit(
      state.copyWith(
        pageCount: event.pageCount,
        // A saved page beyond the end (file replaced) falls back to 1.
        currentPage: state.currentPage > event.pageCount ? 1 : null,
      ),
    );
    await _repository.savePageCount(documentId, event.pageCount);
  }

  void _onPageChanged(ViewerPageChanged event, Emitter<ViewerState> emit) {
    if (event.pageNumber == state.currentPage) return;
    emit(state.copyWith(currentPage: event.pageNumber));
    add(const _ViewerSavePosition());
  }

  Future<void> _onSavePosition(
    _ViewerSavePosition event,
    Emitter<ViewerState> emit,
  ) async {
    await Future<void>.delayed(saveDelay);
    await _savePosition();
  }

  Future<void> _savePosition() async {
    final page = state.currentPage;
    if (state.document?.kind != ViewerKind.pdf || page == _savedPage) return;
    _savedPage = page;
    await _repository.saveLastPage(documentId, page);
  }

  Future<void> _onBookmarkToggled(
    ViewerBookmarkToggled event,
    Emitter<ViewerState> emit,
  ) async {
    final page = event.pageNumber;
    final result = state.isBookmarked(page)
        ? await _repository.removeBookmark(documentId, page)
        : await _repository.addBookmark(documentId, page);
    if (result case Err(:final failure)) {
      emit(state.copyWith(message: () => failure.message));
      return;
    }
    final reloaded = await _repository.bookmarks(documentId);
    switch (reloaded) {
      case Ok(:final value):
        emit(state.copyWith(bookmarks: value, message: () => null));
      case Err(:final failure):
        emit(state.copyWith(message: () => failure.message));
    }
  }

  Future<void> _onPrintRequested(
    ViewerPrintRequested event,
    Emitter<ViewerState> emit,
  ) async {
    final document = state.document;
    if (document == null || document.kind != ViewerKind.pdf) return;
    emit(state.copyWith(printing: true, message: () => null));
    try {
      await _printer.printPdf(document.file, jobName: document.document.name);
      emit(state.copyWith(printing: false));
    } on Object catch (error, stackTrace) {
      _logger.error('Printing failed', error: error, stackTrace: stackTrace);
      emit(
        state.copyWith(
          printing: false,
          message: () => 'This file could not be printed.',
        ),
      );
    }
  }

  @override
  Future<void> close() async {
    // Save the final position immediately when the viewer closes.
    await _savePosition();
    return super.close();
  }
}
