import 'dart:io';

import 'package:drift/drift.dart';

import '../security/biometric_key_store.dart';
import '../security/vault_crypto.dart';
import '../services/app_logger.dart';
import 'app_exception.dart';
import 'app_failure.dart';
import 'result.dart';

/// Converts exceptions into user-facing [AppFailure]s and logs them safely.
class ErrorMapper {
  const ErrorMapper(this._logger);

  final AppLogger _logger;

  // POSIX errno values reported by both Android (Linux) and iOS (Darwin).
  static const int _enoent = 2;
  static const int _eacces = 13;
  static const int _enospc = 28;
  static const int _eperm = 1;

  AppFailure map(Object error) {
    return switch (error) {
      InvalidInputException(:final message) => InvalidInputFailure(message),
      OperationCancelledException() => const CancelledFailure(),
      ItemNotFoundException() => const NotFoundFailure(),
      MissingFileException() => const MissingFileFailure(),
      ScannerException(:final message) => ScannerFailure(message),
      FailureException(:final failure) => failure,
      VaultLockedException() => const VaultFailure(
        'The vault is locked. Unlock it and try again.',
      ),
      VaultAuthenticationException() => const VaultFailure(
        'A vault file could not be decrypted. It may be damaged.',
      ),
      BiometricUnavailableException() => const VaultFailure(
        'Biometric unlock did not complete. Use your PIN.',
      ),
      UnreadableImageException() => const CorruptedFileFailure(
        'An image could not be read. It may be damaged or in an '
        'unsupported format.',
      ),
      PathTraversalException() => const UnsupportedFileFailure(
        'This file location is not allowed.',
      ),
      PathNotFoundException() => const MissingFileFailure(),
      FileSystemException(:final osError) => _mapOsError(osError),
      DriftWrappedException() ||
      InvalidDataException() ||
      CouldNotRollBackException() => const DatabaseFailure(),
      BackupFormatException(:final message) => BackupFailure(message),
      FormatException() => const CorruptedFileFailure(),
      _ =>
        _isSqliteError(error)
            ? const DatabaseFailure()
            : const UnknownFailure(),
    };
  }

  AppFailure _mapOsError(OSError? osError) {
    return switch (osError?.errorCode) {
      _enoent => const MissingFileFailure(),
      _eacces || _eperm => const PermissionFailure(),
      _enospc => const LowStorageFailure(),
      _ => const UnknownFailure(),
    };
  }

  // SqliteException lives in package:sqlite3, which is a transitive
  // dependency only; match by type name to avoid importing it directly.
  bool _isSqliteError(Object error) =>
      error.runtimeType.toString() == 'SqliteException';

  /// Runs [action], returning [Ok] or a mapped [Err]. [operation] is a fixed
  /// developer label used in logs (never include user data in it).
  Future<Result<T>> guard<T>(
    String operation,
    Future<T> Function() action,
  ) async {
    try {
      return Ok(await action());
    } on Object catch (error, stackTrace) {
      final failure = map(error);
      _logger.error('$operation failed', error: error, stackTrace: stackTrace);
      return Err(failure);
    }
  }
}
