import 'dart:typed_data';

import 'package:equatable/equatable.dart';

import '../../../shared/models/document_enums.dart';

enum VaultStatus { notSetUp, locked, unlocked }

/// The vault's state as the lock screen needs it.
final class VaultOverview extends Equatable {
  const VaultOverview({
    required this.status,
    this.lockedUntil,
    this.biometricsSupported = false,
    this.biometricsEnabled = false,
  });

  final VaultStatus status;

  /// Set while further attempts are blocked after wrong PINs.
  final DateTime? lockedUntil;
  final bool biometricsSupported;
  final bool biometricsEnabled;

  @override
  List<Object?> get props => [
    status,
    lockedUntil,
    biometricsSupported,
    biometricsEnabled,
  ];
}

/// Outcome of a PIN or recovery-key attempt.
sealed class UnlockResult extends Equatable {
  const UnlockResult();

  @override
  List<Object?> get props => [];
}

final class UnlockSucceeded extends UnlockResult {
  const UnlockSucceeded();
}

/// Wrong PIN or recovery key. [attemptsLeft] before a delay starts
/// (0 when every further attempt adds a delay).
final class UnlockRejected extends UnlockResult {
  const UnlockRejected({required this.attemptsLeft, this.lockedUntil});

  final int attemptsLeft;
  final DateTime? lockedUntil;

  @override
  List<Object?> get props => [attemptsLeft, lockedUntil];
}

/// Too many wrong attempts; try again after [until].
final class UnlockBlocked extends UnlockResult {
  const UnlockBlocked(this.until);

  final DateTime until;

  @override
  List<Object?> get props => [until];
}

/// A file in the vault. Its details are stored encrypted and only
/// decrypted in memory while the vault is unlocked.
final class VaultItem extends Equatable {
  const VaultItem({
    required this.id,
    required this.name,
    required this.extension,
    required this.mimeType,
    required this.fileType,
    required this.sizeBytes,
    required this.addedAt,
  });

  final int id;
  final String name;
  final String extension;
  final String mimeType;
  final DocumentFileType fileType;
  final int sizeBytes;
  final DateTime addedAt;

  @override
  List<Object?> get props => [
    id,
    name,
    extension,
    mimeType,
    fileType,
    sizeBytes,
    addedAt,
  ];
}

/// A decrypted file, held in memory only.
final class OpenedVaultItem {
  const OpenedVaultItem({required this.item, required this.bytes});

  final VaultItem item;
  final Uint8List bytes;
}

final class VaultImportResult extends Equatable {
  const VaultImportResult({required this.added, required this.failed});

  final int added;
  final int failed;

  @override
  List<Object?> get props => [added, failed];
}

/// Progress of adding files: [done] of [total].
final class VaultProgress extends Equatable {
  const VaultProgress(this.done, this.total);

  final int done;
  final int total;

  @override
  List<Object?> get props => [done, total];
}

/// What a vault PIN must look like.
abstract final class VaultPinRules {
  static const int minLength = 6;
  static const int maxLength = 12;

  /// Null when [pin] is acceptable, otherwise a message for the user.
  static String? check(String pin) {
    if (pin.isEmpty) return 'Enter a PIN.';
    if (!RegExp(r'^[0-9]+$').hasMatch(pin)) return 'Use digits only.';
    if (pin.length < minLength || pin.length > maxLength) {
      return 'Use $minLength to $maxLength digits.';
    }
    return null;
  }
}

/// What to do with a vault file, chosen in the vault viewer.
enum VaultItemAction { share, moveToLibrary, delete }

/// Library documents to move into the vault once it is unlocked.
final class VaultMoveRequest {
  const VaultMoveRequest(this.documentIds);

  final Set<int> documentIds;
}
