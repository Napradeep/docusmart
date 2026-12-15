import 'dart:ui';

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/errors/app_failure.dart';
import '../../../../core/errors/result.dart';
import '../../../../core/services/app_logger.dart';
import '../../../../core/services/external_file_services.dart';
import '../../../../core/utils/cancel_token.dart';
import '../../data/file_picker_service.dart';
import '../../domain/file_models.dart';
import '../../domain/file_repository.dart';
import '../../../../shared/models/document_enums.dart';

part 'file_operations_event.dart';
part 'file_operations_state.dart';

/// Runs every change to the library and reports the outcome as a message.
/// Lives for the whole app session; lists refresh themselves by watching
/// the repository.
class FileOperationsBloc
    extends Bloc<FileOperationsEvent, FileOperationsState> {
  FileOperationsBloc({
    required this._repository,
    required this._picker,
    required this._share,
    required this._launcher,
    required this._logger,
  }) : super(const FileOperationsState()) {
    on<ImportRequested>(_onImport, transformer: droppable());
    on<ImportDuplicatesResolved>(
      _onDuplicatesResolved,
      transformer: droppable(),
    );
    on<OpenPdfRequested>(_onOpenPdf, transformer: droppable());
    on<ImportCancelRequested>(_onImportCancel);
    on<_ImportProgressed>(
      (event, emit) =>
          emit(state.copyWith(importProgress: () => event.progress)),
    );
    on<FileMutationEvent>(_onMutation, transformer: sequential());
  }

  final FileRepository _repository;
  final FilePickerService _picker;
  final ShareService _share;
  final ExternalAppLauncher _launcher;
  final AppLogger _logger;

  CancelToken? _importToken;
  int? _importFolderId;
  int _messageId = 0;
  int _openRequestId = 0;

  OperationMessage _message(String text, {bool isError = false}) =>
      OperationMessage(++_messageId, text, isError: isError);

  // ---------------------------------------------------------------- import

  Future<void> _onImport(
    ImportRequested event,
    Emitter<FileOperationsState> emit,
  ) async {
    if (state.importPhase != ImportPhase.idle) return;
    final List<ImportSource> sources;
    try {
      sources = await _picker.pickFiles();
    } on Object catch (error) {
      _logger.warning('File picker failed', error: error);
      emit(
        state.copyWith(
          message: _message(
            'The file picker could not be opened.',
            isError: true,
          ),
        ),
      );
      return;
    }
    if (sources.isEmpty) return;

    final token = CancelToken();
    _importToken = token;
    _importFolderId = event.folderId;
    emit(
      state.copyWith(
        importPhase: ImportPhase.copying,
        importProgress: () => ImportProgress(done: 0, total: sources.length),
      ),
    );
    final result = await _repository.stageImport(
      sources,
      cancelToken: token,
      onProgress: (progress) => add(_ImportProgressed(progress)),
    );
    _importToken = null;
    await _clearPickerCache();

    switch (result) {
      case Err(:final failure):
        _finishImport(
          emit,
          failure is CancelledFailure ? 'Import cancelled.' : failure.message,
          isError: failure is! CancelledFailure,
        );
      case Ok(:final value) when value.items.isEmpty:
        _finishImport(
          emit,
          'The selected files could not be read.',
          isError: true,
        );
      case Ok(:final value) when value.duplicateCount > 0:
        emit(
          state.copyWith(
            importPhase: ImportPhase.awaitingDecision,
            pendingImport: () => value,
          ),
        );
      case Ok(:final value):
        await _commit(emit, value, importDuplicates: false);
    }
  }

  Future<void> _onOpenPdf(
    OpenPdfRequested event,
    Emitter<FileOperationsState> emit,
  ) async {
    if (state.importPhase != ImportPhase.idle) return;
    final ImportSource? source;
    try {
      source = await _picker.pickPdf();
    } on Object catch (error) {
      _logger.warning('File picker failed', error: error);
      emit(
        state.copyWith(
          message: _message(
            'The file picker could not be opened.',
            isError: true,
          ),
        ),
      );
      return;
    }
    if (source == null || state.importPhase != ImportPhase.idle) return;

    final token = CancelToken();
    _importToken = token;
    emit(
      state.copyWith(
        importPhase: ImportPhase.copying,
        importProgress: () => const ImportProgress(done: 0, total: 1),
      ),
    );
    final staged = await _repository.stageImport(
      [source],
      cancelToken: token,
      onProgress: (progress) => add(_ImportProgressed(progress)),
    );
    _importToken = null;
    await _clearPickerCache();

    final StagedImport item;
    switch (staged) {
      case Err(:final failure):
        _finishImport(
          emit,
          failure is CancelledFailure ? 'Cancelled.' : failure.message,
          isError: failure is! CancelledFailure,
        );
        return;
      case Ok(:final value) when value.items.isEmpty:
        _finishImport(
          emit,
          'The selected file could not be read.',
          isError: true,
        );
        return;
      case Ok(:final value):
        item = value.items.first;
    }

    if (item.fileType != DocumentFileType.pdf) {
      await _repository.discardStaged([item]);
      _finishImport(emit, 'This file is not a valid PDF.', isError: true);
      return;
    }

    emit(state.copyWith(importPhase: ImportPhase.saving));
    if (item.isDuplicate) {
      // The same PDF is already in the library: open that copy.
      final existing = await _repository.documentIdWithChecksum(item.checksum);
      await _repository.discardStaged([item]);
      switch (existing) {
        case Ok(value: final int id):
          _finishOpen(emit, id, 'This PDF is already in DocuSmart.');
        case Ok():
          // Only a staged twin matched; cannot happen for a single file.
          _finishImport(emit, 'The PDF could not be opened.', isError: true);
        case Err(:final failure):
          _finishImport(emit, failure.message, isError: true);
      }
      return;
    }

    final committed = await _repository.commitImport([item]);
    switch (committed) {
      case Ok(:final value) when value.documentIds.isNotEmpty:
        _finishOpen(emit, value.documentIds.first, 'Added to your library.');
      case Ok():
        _finishImport(emit, 'The PDF could not be saved.', isError: true);
      case Err(:final failure):
        _finishImport(emit, failure.message, isError: true);
    }
  }

  void _finishOpen(
    Emitter<FileOperationsState> emit,
    int documentId,
    String text,
  ) {
    _importFolderId = null;
    emit(
      FileOperationsState(
        busy: state.busy,
        message: _message(text),
        openRequest: OpenDocumentRequest(++_openRequestId, documentId),
      ),
    );
  }

  Future<void> _onDuplicatesResolved(
    ImportDuplicatesResolved event,
    Emitter<FileOperationsState> emit,
  ) async {
    final batch = state.pendingImport;
    if (state.importPhase != ImportPhase.awaitingDecision || batch == null) {
      return;
    }
    await _commit(emit, batch, importDuplicates: event.importDuplicates);
  }

  Future<void> _onImportCancel(
    ImportCancelRequested event,
    Emitter<FileOperationsState> emit,
  ) async {
    switch (state.importPhase) {
      case ImportPhase.copying:
        _importToken?.cancel();
      case ImportPhase.awaitingDecision:
        final batch = state.pendingImport;
        if (batch != null) await _repository.discardStaged(batch.items);
        _finishImport(emit, 'Import cancelled.');
      case ImportPhase.idle || ImportPhase.saving:
        break;
    }
  }

  Future<void> _commit(
    Emitter<FileOperationsState> emit,
    StagedImportBatch batch, {
    required bool importDuplicates,
  }) async {
    emit(
      state.copyWith(
        importPhase: ImportPhase.saving,
        pendingImport: () => null,
      ),
    );
    final result = await _repository.commitImport(
      batch.items,
      folderId: _importFolderId,
      includeDuplicates: importDuplicates,
      previouslyFailed: batch.failed,
    );
    switch (result) {
      case Ok(:final value):
        _finishImport(emit, importSummary(value), isError: value.imported == 0);
      case Err(:final failure):
        _finishImport(emit, failure.message, isError: true);
    }
  }

  void _finishImport(
    Emitter<FileOperationsState> emit,
    String text, {
    bool isError = false,
  }) {
    _importFolderId = null;
    emit(
      FileOperationsState(
        busy: state.busy,
        message: _message(text, isError: isError),
      ),
    );
  }

  Future<void> _clearPickerCache() async {
    try {
      await _picker.clearTemporaryFiles();
    } on Object catch (error) {
      _logger.warning('Could not clear picker cache', error: error);
    }
  }

  /// User-facing summary, for example
  /// "Imported 3 files. 1 duplicate skipped."
  static String importSummary(ImportResult result) {
    String files(int n) => n == 1 ? '1 file' : '$n files';
    final parts = <String>[
      if (result.imported > 0) 'Imported ${files(result.imported)}.',
      if (result.imported == 0) 'No files were imported.',
      if (result.skippedDuplicates == 1) '1 duplicate skipped.',
      if (result.skippedDuplicates > 1)
        '${result.skippedDuplicates} duplicates skipped.',
      if (result.failed > 0) '${files(result.failed)} could not be imported.',
    ];
    return parts.join(' ');
  }

  // ------------------------------------------------------------ mutations

  Future<void> _onMutation(
    FileMutationEvent event,
    Emitter<FileOperationsState> emit,
  ) async {
    emit(state.copyWith(busy: true));
    final String? success;
    final AppFailure? failure;
    switch (event) {
      case FolderCreateRequested(:final name, :final parentId):
        (success, failure) = _outcome(
          await _repository.createFolder(name, parentId: parentId),
          'Folder created.',
        );
      case FolderRenameRequested(:final folderId, :final name):
        (success, failure) = _outcome(
          await _repository.renameFolder(folderId, name),
          'Folder renamed.',
        );
      case DocumentRenameRequested(:final documentId, :final baseName):
        (success, failure) = _outcome(
          await _repository.renameDocument(documentId, baseName),
          'File renamed.',
        );
      case ItemsMoveRequested(
        :final documentIds,
        :final folderIds,
        :final targetFolderId,
      ):
        (success, failure) = _outcome(
          await _repository.moveItems(
            documentIds: documentIds,
            folderIds: folderIds,
            targetFolderId: targetFolderId,
          ),
          'Moved.',
        );
      case DocumentsCopyRequested(:final documentIds, :final targetFolderId):
        final result = await _repository.copyDocuments(
          documentIds,
          targetFolderId: targetFolderId,
        );
        (success, failure) = _outcome(
          result,
          result is Ok<int> && result.value == 1
              ? 'Copied 1 file.'
              : 'Copied ${result is Ok<int> ? result.value : 0} files.',
        );
      case FavoriteSetRequested(:final documentIds, :final favorite):
        (success, failure) = _outcome(
          await _repository.setFavorite(documentIds, favorite: favorite),
          favorite ? 'Added to starred.' : 'Removed from starred.',
        );
      case ItemsRecycleRequested(:final documentIds, :final folderIds):
        (success, failure) = _outcome(
          await _repository.moveToRecycleBin(
            documentIds: documentIds,
            folderIds: folderIds,
          ),
          'Moved to the recycle bin.',
        );
      case ItemsRestoreRequested(:final documentIds, :final folderIds):
        (success, failure) = _outcome(
          await _repository.restore(
            documentIds: documentIds,
            folderIds: folderIds,
          ),
          'Restored.',
        );
      case ItemsDeleteForeverRequested(:final documentIds, :final folderIds):
        (success, failure) = _outcome(
          await _repository.deletePermanently(
            documentIds: documentIds,
            folderIds: folderIds,
          ),
          'Deleted permanently.',
        );
      case RecycleBinEmptyRequested():
        (success, failure) = _outcome(
          await _repository.emptyRecycleBin(),
          'Recycle bin emptied.',
        );
      case DocumentsShareRequested(:final documentIds, :final origin):
        (success, failure) = await _shareDocuments(documentIds, origin);
      case DocumentOpenExternallyRequested(:final documentId):
        (success, failure) = await _openExternally(documentId);
    }
    final text = failure?.message ?? success;
    emit(
      state.copyWith(
        busy: false,
        message: text == null ? null : _message(text, isError: failure != null),
      ),
    );
  }

  (String?, AppFailure?) _outcome<T>(Result<T> result, String successText) =>
      switch (result) {
        Ok() => (successText, null),
        Err(:final failure) => (null, failure),
      };

  Future<(String?, AppFailure?)> _shareDocuments(
    Set<int> ids,
    Rect? origin,
  ) async {
    final result = await _repository.prepareForSharing(ids);
    if (result case Err(:final failure)) return (null, failure);
    final files = (result as Ok<List<ExportedFile>>).value;
    try {
      await _share.shareFiles(
        [for (final f in files) f.file],
        mimeTypes: [for (final f in files) f.mimeType],
        origin: origin,
      );
      return (null, null);
    } on Object catch (error) {
      _logger.warning('Share sheet failed', error: error);
      return (
        null,
        const UnknownFailure('The share sheet could not be opened.'),
      );
    }
  }

  Future<(String?, AppFailure?)> _openExternally(int id) async {
    final result = await _repository.prepareForExternalOpen(id);
    if (result case Err(:final failure)) return (null, failure);
    final exported = (result as Ok<ExportedFile>).value;
    try {
      final outcome = await _launcher.open(
        exported.file,
        mimeType: exported.mimeType,
      );
      return switch (outcome) {
        ExternalOpenResult.opened => (null, null),
        ExternalOpenResult.noApp => (
          null,
          const UnsupportedFileFailure(
            'No app on this device can open this file.',
          ),
        ),
        ExternalOpenResult.failed => (
          null,
          const UnknownFailure('The file could not be opened.'),
        ),
      };
    } on Object catch (error) {
      _logger.warning('Open in another app failed', error: error);
      return (null, const UnknownFailure('The file could not be opened.'));
    }
  }

  @override
  Future<void> close() async {
    _importToken?.cancel();
    final pending = state.pendingImport;
    if (pending != null) await _repository.discardStaged(pending.items);
    return super.close();
  }
}
