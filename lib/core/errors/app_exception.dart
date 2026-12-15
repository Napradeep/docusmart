import 'app_failure.dart';

/// Thrown when a path would resolve outside the app's storage root.
final class PathTraversalException implements Exception {
  const PathTraversalException();

  @override
  String toString() => 'PathTraversalException';
}

/// Thrown when user-supplied input (for example a file name) is invalid.
final class InvalidInputException implements Exception {
  const InvalidInputException(this.message);

  /// User-facing explanation.
  final String message;

  @override
  String toString() => 'InvalidInputException';
}

/// Thrown when the user cancels a long-running operation.
final class OperationCancelledException implements Exception {
  const OperationCancelledException();

  @override
  String toString() => 'OperationCancelledException';
}

/// Thrown when a referenced document or folder no longer exists.
final class ItemNotFoundException implements Exception {
  const ItemNotFoundException();

  @override
  String toString() => 'ItemNotFoundException';
}

/// Thrown when a document's stored file is missing from disk.
final class MissingFileException implements Exception {
  const MissingFileException();

  @override
  String toString() => 'MissingFileException';
}

/// Thrown when the document scanner cannot run. [message] is user-facing.
final class ScannerException implements Exception {
  const ScannerException(this.message);

  final String message;

  @override
  String toString() => 'ScannerException';
}

/// Thrown when an image cannot be decoded.
final class UnreadableImageException implements Exception {
  const UnreadableImageException();

  @override
  String toString() => 'UnreadableImageException';
}

/// Carries an [AppFailure] already produced by another repository through
/// code that reports errors by throwing.
final class FailureException implements Exception {
  const FailureException(this.failure);

  final AppFailure failure;

  @override
  String toString() => 'FailureException(${failure.runtimeType})';
}

/// Why a backup file cannot be restored.
enum BackupProblem { notABackup, damaged, newerVersion }

/// The archive is not a DocuSmart backup this version can read.
final class BackupFormatException implements Exception {
  const BackupFormatException(this.problem);

  final BackupProblem problem;

  String get message => switch (problem) {
    BackupProblem.notABackup => 'This file is not a DocuSmart backup.',
    BackupProblem.damaged =>
      'This backup is damaged or incomplete. Nothing was restored.',
    BackupProblem.newerVersion =>
      'This backup was made by a newer version of DocuSmart. Update the app '
          'to restore it.',
  };

  @override
  String toString() => 'BackupFormatException($problem)';
}
