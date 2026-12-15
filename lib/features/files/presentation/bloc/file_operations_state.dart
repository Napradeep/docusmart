part of 'file_operations_bloc.dart';

enum ImportPhase { idle, copying, awaitingDecision, saving }

/// A one-off message for the user. [id] makes repeated texts distinct.
final class OperationMessage extends Equatable {
  const OperationMessage(this.id, this.text, {this.isError = false});

  final int id;
  final String text;
  final bool isError;

  @override
  List<Object?> get props => [id, text, isError];
}

/// A one-off request to open a document in the viewer.
final class OpenDocumentRequest extends Equatable {
  const OpenDocumentRequest(this.id, this.documentId);

  final int id;
  final int documentId;

  @override
  List<Object?> get props => [id, documentId];
}

final class FileOperationsState extends Equatable {
  const FileOperationsState({
    this.importPhase = ImportPhase.idle,
    this.importProgress,
    this.pendingImport,
    this.busy = false,
    this.message,
    this.openRequest,
  });

  final ImportPhase importPhase;
  final ImportProgress? importProgress;

  /// Staged files waiting for the duplicate decision.
  final StagedImportBatch? pendingImport;

  /// A library change is running.
  final bool busy;
  final OperationMessage? message;

  /// Set when a document should be opened (for example after Open PDF).
  final OpenDocumentRequest? openRequest;

  FileOperationsState copyWith({
    ImportPhase? importPhase,
    ImportProgress? Function()? importProgress,
    StagedImportBatch? Function()? pendingImport,
    bool? busy,
    OperationMessage? message,
    OpenDocumentRequest? openRequest,
  }) {
    return FileOperationsState(
      importPhase: importPhase ?? this.importPhase,
      importProgress: importProgress == null
          ? this.importProgress
          : importProgress(),
      pendingImport: pendingImport == null
          ? this.pendingImport
          : pendingImport(),
      busy: busy ?? this.busy,
      message: message ?? this.message,
      openRequest: openRequest ?? this.openRequest,
    );
  }

  @override
  List<Object?> get props => [
    importPhase,
    importProgress,
    pendingImport,
    busy,
    message,
    openRequest,
  ];
}
