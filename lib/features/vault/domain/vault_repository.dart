import 'dart:io';

import '../../../core/errors/result.dart';
import '../../../core/utils/cancel_token.dart';
import '../../files/domain/file_models.dart';
import 'vault_models.dart';

/// PIN, recovery key, biometrics and locking.
abstract interface class VaultSecurityRepository {
  Future<Result<VaultOverview>> overview();

  /// Emits true on unlock, false on lock.
  Stream<bool> get lockChanges;

  bool get isUnlocked;

  /// Creates the vault with [pin] and unlocks it. Returns the recovery key,
  /// which is shown once and never stored in readable form.
  Future<Result<String>> setUp(String pin);

  Future<Result<UnlockResult>> unlockWithPin(String pin);

  /// Unlocks with the recovery key and sets [newPin].
  Future<Result<UnlockResult>> unlockWithRecoveryKey(
    String recoveryKey,
    String newPin,
  );

  Future<Result<void>> unlockWithBiometrics();

  /// Re-wraps the data key; files are not re-encrypted. Fails with
  /// InvalidInput for a wrong [currentPin].
  Future<Result<void>> changePin(String currentPin, String newPin);

  /// Turns biometric unlock on (may show a biometric prompt) or off.
  /// Requires the vault to be unlocked.
  Future<Result<void>> setBiometricsEnabled(bool enabled);

  /// Deletes every vault file and the keys. Cannot be undone.
  Future<Result<void>> erase();

  void lock();

  /// Records activity so the vault does not lock while in use.
  void touch();
}

/// Files in the vault. Every method needs the vault to be unlocked.
abstract interface class VaultItemsRepository {
  Future<Result<List<VaultItem>>> items();

  /// Encrypts [sources] into the vault. Temporary clear copies are deleted.
  Future<Result<VaultImportResult>> add(
    List<ImportSource> sources, {
    CancelToken? cancelToken,
    void Function(VaultProgress progress)? onProgress,
  });

  /// Lets the user pick files on the device and adds them.
  Future<Result<VaultImportResult?>> pickAndAdd({
    CancelToken? cancelToken,
    void Function(VaultProgress progress)? onProgress,
  });

  /// Encrypts library documents into the vault, then removes them from the
  /// library (with their recognised text and history).
  Future<Result<VaultImportResult>> moveFromLibrary(Set<int> documentIds);

  /// Decrypts in memory for viewing.
  Future<Result<OpenedVaultItem>> open(int id);

  /// Decrypts a temporary copy for sharing. Call [discardShared] as soon as
  /// sharing ends.
  Future<Result<File>> prepareShare(int id);

  Future<void> discardShared(File file);

  /// Decrypts a temporary copy, passes it to [present] (the share sheet)
  /// without auto-locking meanwhile, and deletes the copy afterwards.
  Future<Result<void>> share(
    int id,
    Future<void> Function(File file, String mimeType) present,
  );

  /// Decrypts the file back into the library and removes it from the vault.
  /// Returns the new document id.
  Future<Result<int>> moveToLibrary(int id);

  Future<Result<void>> delete(int id);
}
