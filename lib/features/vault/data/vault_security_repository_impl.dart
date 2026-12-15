import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/security/biometric_key_store.dart';
import '../../../core/security/vault_crypto.dart';
import '../../../core/security/vault_session.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../domain/vault_models.dart';
import '../domain/vault_repository.dart';
import 'vault_config.dart';

class VaultSecurityRepositoryImpl implements VaultSecurityRepository {
  VaultSecurityRepositoryImpl({
    required this._db,
    required this._storage,
    required this._crypto,
    required this._session,
    required this._biometrics,
    required this._errors,
    required this._logger,
    this._kdf = KdfParams.standard,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now,
       _config = VaultConfigStore(
         () =>
             File(p.join(_storage.folder(StorageFolder.vault).path, fileName)),
       );

  static const String fileName = 'vault.json';
  static const int minPinLength = VaultPinRules.minLength;
  static const int maxPinLength = VaultPinRules.maxLength;

  /// Wrong attempts allowed before delays start.
  static const int freeAttempts = 5;
  static const Duration firstDelay = Duration(seconds: 30);
  static const Duration maxDelay = Duration(minutes: 15);

  static final List<int> _keyCheckValue = utf8.encode('docusmart-vault');

  final AppDatabase _db;
  final AppStorageService _storage;
  final VaultCrypto _crypto;
  final VaultSession _session;
  final BiometricKeyStore _biometrics;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final KdfParams _kdf;
  final DateTime Function() _now;
  final VaultConfigStore _config;

  /// Delay after [failures] wrong attempts: none for the first
  /// [freeAttempts], then 30 s doubling up to 15 minutes.
  static Duration delayAfter(int failures) {
    if (failures < freeAttempts) return Duration.zero;
    final factor = math.pow(2, math.min(failures - freeAttempts, 10)).toInt();
    final delay = firstDelay * factor;
    return delay > maxDelay ? maxDelay : delay;
  }

  /// Throws [InvalidInputException] unless [pin] is 6–12 digits.
  static void validatePin(String pin) {
    if (!RegExp('^[0-9]{$minPinLength,$maxPinLength}\$').hasMatch(pin)) {
      throw const InvalidInputException(
        'Use $minPinLength to $maxPinLength digits for your PIN.',
      );
    }
  }

  @override
  Stream<bool> get lockChanges => _session.changes;

  @override
  bool get isUnlocked => _session.isUnlocked;

  @override
  void lock() => _session.lock();

  @override
  void touch() => _session.touch();

  Future<VaultConfig> _requireConfig() async {
    final config = await _config.read();
    if (config == null) {
      throw const FailureException(VaultFailure('Set up the vault first.'));
    }
    return config;
  }

  @override
  Future<Result<VaultOverview>> overview() => _errors.guard(
    'vaultOverview',
    () async {
      final config = await _config.read();
      final supported = await _biometrics.isSupported();
      if (config == null) {
        return VaultOverview(
          status: VaultStatus.notSetUp,
          biometricsSupported: supported,
        );
      }
      final until = config.lockedUntil;
      return VaultOverview(
        status: _session.isUnlocked ? VaultStatus.unlocked : VaultStatus.locked,
        lockedUntil: until != null && until.isAfter(_now()) ? until : null,
        biometricsSupported: supported,
        biometricsEnabled: supported && config.biometricsEnabled,
      );
    },
  );

  @override
  Future<Result<String>> setUp(String pin) =>
      _errors.guard('vaultSetUp', () async {
        validatePin(pin);
        if (await _config.read() != null) {
          throw const FailureException(
            VaultFailure('The vault is already set up.'),
          );
        }
        final dataKey = _crypto.newDataKey();
        final recovery = RecoveryKey.generate(_crypto);
        final pinSalt = _crypto.randomBytes(16);
        final recoverySalt = _crypto.randomBytes(16);
        final pinKey = await _crypto.deriveKey(pin, pinSalt, _kdf);
        final recoveryKey = await _crypto.deriveKey(
          RecoveryKey.normalize(recovery)!,
          recoverySalt,
          _kdf,
        );
        try {
          await _config.write(
            VaultConfig(
              kdf: _kdf,
              pinSalt: pinSalt,
              pinWrappedKey: await _crypto.wrapKey(dataKey, pinKey),
              recoverySalt: recoverySalt,
              recoveryWrappedKey: await _crypto.wrapKey(dataKey, recoveryKey),
              keyCheck: await _crypto.encryptMetadata(_keyCheckValue, dataKey),
            ),
          );
        } finally {
          wipe(pinKey);
          wipe(recoveryKey);
        }
        _session.unlock(dataKey);
        return recovery;
      });

  @override
  Future<Result<UnlockResult>> unlockWithPin(String pin) =>
      _errors.guard('vaultUnlockPin', () async {
        final config = await _requireConfig();
        return _attempt(config, () async {
          final key = await _crypto.deriveKey(pin, config.pinSalt, config.kdf);
          try {
            return await _crypto.unwrapKey(config.pinWrappedKey, key);
          } finally {
            wipe(key);
          }
        });
      });

  @override
  Future<Result<UnlockResult>> unlockWithRecoveryKey(
    String recoveryKey,
    String newPin,
  ) => _errors.guard('vaultUnlockRecovery', () async {
    validatePin(newPin);
    final config = await _requireConfig();
    final normalized = RecoveryKey.normalize(recoveryKey);
    final result = await _attempt(config, () async {
      if (normalized == null) throw const VaultAuthenticationException();
      final key = await _crypto.deriveKey(
        normalized,
        config.recoverySalt,
        config.kdf,
      );
      try {
        return await _crypto.unwrapKey(config.recoveryWrappedKey, key);
      } finally {
        wipe(key);
      }
    });
    if (result is UnlockSucceeded) {
      await _rewrapPin(await _requireConfig(), _session.key, newPin);
    }
    return result;
  });

  /// Applies the wrong-attempt delay around [unwrap], then unlocks.
  Future<UnlockResult> _attempt(
    VaultConfig config,
    Future<Uint8List> Function() unwrap,
  ) async {
    final now = _now();
    final until = config.lockedUntil;
    if (until != null && until.isAfter(now)) return UnlockBlocked(until);
    try {
      final dataKey = await unwrap();
      await _config.write(
        config.copyWith(failedAttempts: 0, lockedUntil: () => null),
      );
      _session.unlock(dataKey);
      return const UnlockSucceeded();
    } on VaultAuthenticationException {
      final failures = config.failedAttempts + 1;
      final delay = delayAfter(failures);
      final lockedUntil = delay == Duration.zero ? null : now.add(delay);
      await _config.write(
        config.copyWith(
          failedAttempts: failures,
          lockedUntil: () => lockedUntil,
        ),
      );
      return UnlockRejected(
        attemptsLeft: math.max(0, freeAttempts - failures),
        lockedUntil: lockedUntil,
      );
    }
  }

  Future<void> _rewrapPin(
    VaultConfig config,
    Uint8List dataKey,
    String pin,
  ) async {
    final salt = _crypto.randomBytes(16);
    final key = await _crypto.deriveKey(pin, salt, config.kdf);
    try {
      await _config.write(
        config.copyWith(
          pinSalt: salt,
          pinWrappedKey: await _crypto.wrapKey(dataKey, key),
        ),
      );
    } finally {
      wipe(key);
    }
  }

  @override
  Future<Result<void>> unlockWithBiometrics() =>
      _errors.guard('vaultUnlockBiometric', () async {
        final config = await _requireConfig();
        if (!config.biometricsEnabled) {
          throw const FailureException(
            VaultFailure('Biometric unlock is turned off. Use your PIN.'),
          );
        }
        final until = config.lockedUntil;
        if (until != null && until.isAfter(_now())) {
          throw const FailureException(
            VaultFailure('Too many wrong attempts. Wait, then try again.'),
          );
        }
        final key = await _biometrics.read();
        try {
          await _crypto.decryptMetadata(config.keyCheck, key);
        } on VaultAuthenticationException {
          // A stale key (for example from before the vault was erased).
          wipe(key);
          await _biometrics.delete();
          await _config.write(config.copyWith(biometricsEnabled: false));
          throw const BiometricUnavailableException();
        }
        _session.unlock(key);
      });

  @override
  Future<Result<void>> changePin(String currentPin, String newPin) =>
      _errors.guard('vaultChangePin', () async {
        validatePin(newPin);
        final config = await _requireConfig();
        final dataKey = _session.key;
        final key = await _crypto.deriveKey(
          currentPin,
          config.pinSalt,
          config.kdf,
        );
        try {
          final unwrapped = await _crypto.unwrapKey(config.pinWrappedKey, key);
          wipe(unwrapped);
        } on VaultAuthenticationException {
          throw const InvalidInputException('Your current PIN is not correct.');
        } finally {
          wipe(key);
        }
        await _rewrapPin(config, dataKey, newPin);
      });

  @override
  Future<Result<void>> setBiometricsEnabled(bool enabled) =>
      _errors.guard('vaultBiometrics', () async {
        final config = await _requireConfig();
        if (enabled) {
          final dataKey = _session.key;
          if (!await _biometrics.isSupported()) {
            throw const FailureException(
              VaultFailure('Biometric unlock is not available on this device.'),
            );
          }
          await _session.keepUnlockedDuring(() => _biometrics.save(dataKey));
        } else {
          await _biometrics.delete();
        }
        await _config.write(config.copyWith(biometricsEnabled: enabled));
      });

  @override
  Future<Result<void>> erase() => _errors.guard('vaultErase', () async {
    _session.lock();
    await _biometrics.delete();
    await _db.delete(_db.vaultDocuments).go();
    final dir = _storage.folder(StorageFolder.vault);
    if (await dir.exists()) {
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } on FileSystemException catch (error) {
          _logger.warning('A vault file was not deleted', error: error);
        }
      }
    }
    await _config.delete();
  });
}
