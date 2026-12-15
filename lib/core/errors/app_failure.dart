import 'package:equatable/equatable.dart';

/// A failure that can be shown to the user.
///
/// [message] is user-facing text. It must never contain file paths,
/// document content, PINs or keys.
sealed class AppFailure extends Equatable {
  const AppFailure(this.message);

  final String message;

  @override
  List<Object?> get props => [runtimeType, message];
}

final class MissingFileFailure extends AppFailure {
  const MissingFileFailure([
    super.message =
        'The file could not be found. It may have been moved or deleted.',
  ]);
}

final class PermissionFailure extends AppFailure {
  const PermissionFailure([
    super.message = 'DocuSmart does not have permission to do this.',
  ]);
}

final class UnsupportedFileFailure extends AppFailure {
  const UnsupportedFileFailure([
    super.message = 'This file type is not supported.',
  ]);
}

final class CorruptedFileFailure extends AppFailure {
  const CorruptedFileFailure([
    super.message = 'The file appears to be damaged and cannot be opened.',
  ]);
}

final class LowStorageFailure extends AppFailure {
  const LowStorageFailure([
    super.message = 'There is not enough free storage on this device.',
  ]);
}

final class DatabaseFailure extends AppFailure {
  const DatabaseFailure([
    super.message = 'Your document library could not be read or updated.',
  ]);
}

final class ScannerFailure extends AppFailure {
  const ScannerFailure([
    super.message = 'The scanner is not available on this device.',
  ]);
}

final class OcrFailure extends AppFailure {
  const OcrFailure([super.message = 'Text could not be recognised.']);
}

final class VaultFailure extends AppFailure {
  const VaultFailure([super.message = 'The vault could not complete this.']);
}

final class BackupFailure extends AppFailure {
  const BackupFailure([super.message = 'The backup could not be completed.']);
}

final class InvalidInputFailure extends AppFailure {
  const InvalidInputFailure(super.message);
}

final class CancelledFailure extends AppFailure {
  const CancelledFailure([super.message = 'Cancelled.']);
}

final class NotFoundFailure extends AppFailure {
  const NotFoundFailure([super.message = 'This item no longer exists.']);
}

final class UnknownFailure extends AppFailure {
  const UnknownFailure([
    super.message = 'Something went wrong. Please try again.',
  ]);
}
