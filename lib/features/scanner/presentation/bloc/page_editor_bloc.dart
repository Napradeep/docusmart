import 'dart:async';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/utils/cancel_token.dart';
import '../../domain/page_edit.dart';
import '../../domain/page_models.dart';
import '../../domain/page_repository.dart';

sealed class PageEditorEvent extends Equatable {
  const PageEditorEvent();

  @override
  List<Object?> get props => [];
}

/// Adds pages from the scanner ([fromScanner]) or the image picker.
final class EditorAddPagesRequested extends PageEditorEvent {
  const EditorAddPagesRequested({required this.fromScanner});

  final bool fromScanner;

  @override
  List<Object?> get props => [fromScanner];
}

final class EditorPageMoved extends PageEditorEvent {
  const EditorPageMoved(this.oldIndex, this.newIndex);

  final int oldIndex;

  /// Final position of the page (after it was removed from [oldIndex]).
  final int newIndex;

  @override
  List<Object?> get props => [oldIndex, newIndex];
}

final class EditorPageRotated extends PageEditorEvent {
  const EditorPageRotated(this.pageId);

  final int pageId;

  @override
  List<Object?> get props => [pageId];
}

final class EditorPageDeleted extends PageEditorEvent {
  const EditorPageDeleted(this.pageId);

  final int pageId;

  @override
  List<Object?> get props => [pageId];
}

final class EditorPageEdited extends PageEditorEvent {
  const EditorPageEdited(this.pageId, this.edit);

  final int pageId;
  final PageEdit edit;

  @override
  List<Object?> get props => [pageId, edit];
}

/// Copies the colour settings of [edit] to every page (rotation is kept).
final class EditorEditAppliedToAll extends PageEditorEvent {
  const EditorEditAppliedToAll(this.edit);

  final PageEdit edit;

  @override
  List<Object?> get props => [edit];
}

final class EditorSaveRequested extends PageEditorEvent {
  const EditorSaveRequested({
    required this.name,
    required this.format,
    this.folderId,
  });

  final String name;
  final SaveFormat format;
  final int? folderId;

  @override
  List<Object?> get props => [name, format, folderId];
}

final class EditorSaveCancelled extends PageEditorEvent {
  const EditorSaveCancelled();
}

enum PageEditorStatus { editing, adding, saving, saved }

/// A one-off message for a SnackBar. [id] makes repeats distinct.
final class EditorMessage extends Equatable {
  const EditorMessage(this.id, this.text, {this.isError = false});

  final int id;
  final String text;
  final bool isError;

  @override
  List<Object?> get props => [id, text, isError];
}

final class PageEditorState extends Equatable {
  const PageEditorState({
    required this.workflow,
    this.status = PageEditorStatus.editing,
    this.pages = const [],
    this.progress,
    this.saved,
    this.message,
  });

  final PageWorkflow workflow;
  final PageEditorStatus status;
  final List<EditablePage> pages;
  final SaveProgress? progress;
  final SavedPages? saved;
  final EditorMessage? message;

  bool get isBusy =>
      status == PageEditorStatus.adding || status == PageEditorStatus.saving;

  PageEditorState copyWith({
    PageEditorStatus? status,
    List<EditablePage>? pages,
    SaveProgress? Function()? progress,
    SavedPages? saved,
    EditorMessage? message,
  }) => PageEditorState(
    workflow: workflow,
    status: status ?? this.status,
    pages: pages ?? this.pages,
    progress: progress == null ? this.progress : progress(),
    saved: saved ?? this.saved,
    message: message ?? this.message,
  );

  @override
  List<Object?> get props => [
    workflow,
    status,
    pages,
    progress,
    saved,
    message,
  ];
}

/// Holds the pages being prepared: order, rotation, filters, and saving.
class PageEditorBloc extends Bloc<PageEditorEvent, PageEditorState> {
  PageEditorBloc({
    required PageWorkflow workflow,
    required List<String> initialPaths,
    required this._repository,
  }) : _nextId = initialPaths.length,
       super(
         PageEditorState(
           workflow: workflow,
           pages: [
             for (final (i, path) in initialPaths.indexed)
               EditablePage(id: i, path: path),
           ],
         ),
       ) {
    on<EditorAddPagesRequested>(_onAdd, transformer: droppable());
    on<EditorPageMoved>(_onMoved);
    on<EditorPageRotated>(
      (e, emit) => _update(emit, e.pageId, (p) => p.edit.rotatedClockwise()),
    );
    on<EditorPageEdited>((e, emit) => _update(emit, e.pageId, (_) => e.edit));
    on<EditorEditAppliedToAll>(_onApplyAll);
    on<EditorPageDeleted>(_onDeleted);
    on<EditorSaveRequested>(_onSave, transformer: droppable());
    on<EditorSaveCancelled>((e, emit) => _cancelToken?.cancel());
  }

  final PageRepository _repository;
  int _nextId;
  int _messageId = 0;
  CancelToken? _cancelToken;

  List<EditablePage> _newPages(List<String> paths) => [
    for (final path in paths) EditablePage(id: _nextId++, path: path),
  ];

  EditorMessage _message(String text, {bool isError = false}) =>
      EditorMessage(++_messageId, text, isError: isError);

  Future<void> _onAdd(
    EditorAddPagesRequested event,
    Emitter<PageEditorState> emit,
  ) async {
    if (state.isBusy) return;
    emit(state.copyWith(status: PageEditorStatus.adding));
    final result = event.fromScanner
        ? await _repository.scan()
        : await _repository.pickImages();
    switch (result) {
      case Ok(value: null):
        emit(state.copyWith(status: PageEditorStatus.editing));
      case Ok(:final value?):
        emit(
          state.copyWith(
            status: PageEditorStatus.editing,
            pages: [...state.pages, ..._newPages(value.paths)],
            message: value.skipped > 0
                ? _message(_skippedText(value.skipped))
                : null,
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: PageEditorStatus.editing,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  static String _skippedText(int skipped) => skipped == 1
      ? '1 file was skipped because it is not a readable image.'
      : '$skipped files were skipped because they are not readable images.';

  void _onMoved(EditorPageMoved event, Emitter<PageEditorState> emit) {
    final pages = [...state.pages];
    if (event.oldIndex < 0 || event.oldIndex >= pages.length) return;
    final target = event.newIndex.clamp(0, pages.length - 1);
    final page = pages.removeAt(event.oldIndex);
    pages.insert(target, page);
    emit(state.copyWith(pages: pages));
  }

  void _update(
    Emitter<PageEditorState> emit,
    int pageId,
    PageEdit Function(EditablePage page) change,
  ) {
    emit(
      state.copyWith(
        pages: [
          for (final page in state.pages)
            page.id == pageId ? page.copyWith(edit: change(page)) : page,
        ],
      ),
    );
  }

  void _onApplyAll(
    EditorEditAppliedToAll event,
    Emitter<PageEditorState> emit,
  ) {
    emit(
      state.copyWith(
        pages: [
          for (final page in state.pages)
            page.copyWith(edit: event.edit.colorsOnto(page.edit)),
        ],
        message: _message('Applied to all pages.'),
      ),
    );
  }

  Future<void> _onDeleted(
    EditorPageDeleted event,
    Emitter<PageEditorState> emit,
  ) async {
    final page = state.pages.where((p) => p.id == event.pageId).firstOrNull;
    if (page == null) return;
    emit(
      state.copyWith(
        pages: [...state.pages]..removeWhere((p) => p.id == event.pageId),
      ),
    );
    await _repository.discard([page.path]);
  }

  Future<void> _onSave(
    EditorSaveRequested event,
    Emitter<PageEditorState> emit,
  ) async {
    if (state.isBusy || state.pages.isEmpty) return;
    final token = _cancelToken = CancelToken();
    emit(
      state.copyWith(
        status: PageEditorStatus.saving,
        progress: () => SaveProgress(0, state.pages.length),
      ),
    );
    final result = await _repository.save(
      pages: state.pages,
      name: event.name,
      format: event.format,
      workflow: state.workflow,
      folderId: event.folderId,
      cancelToken: token,
      onProgress: (progress) {
        if (!isClosed) emit(state.copyWith(progress: () => progress));
      },
    );
    _cancelToken = null;
    switch (result) {
      case Ok(:final value):
        emit(
          state.copyWith(
            status: PageEditorStatus.saved,
            saved: value,
            progress: () => null,
          ),
        );
      case Err(failure: CancelledFailure()):
        emit(
          state.copyWith(
            status: PageEditorStatus.editing,
            progress: () => null,
            message: _message('Saving cancelled.'),
          ),
        );
      case Err(:final failure):
        emit(
          state.copyWith(
            status: PageEditorStatus.editing,
            progress: () => null,
            message: _message(failure.message, isError: true),
          ),
        );
    }
  }

  @override
  Future<void> close() async {
    _cancelToken?.cancel();
    // Unsaved pages are temporary files: remove them when the editor goes.
    if (state.status != PageEditorStatus.saved) {
      await _repository.discard(state.pages.map((p) => p.path));
    }
    return super.close();
  }
}
