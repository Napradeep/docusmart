import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'secure_window.dart';

/// Thrown when biometric unlock is cancelled, fails, or is no longer valid
/// (for example after fingerprints or Face ID were changed).
final class BiometricUnavailableException implements Exception {
  const BiometricUnavailableException();

  @override
  String toString() => 'BiometricUnavailableException';
}

/// Keeps a copy of the vault data key that only the platform's biometric
/// check can release.
abstract interface class BiometricKeyStore {
  /// Whether this device can protect a key with biometrics at all.
  Future<bool> isSupported();

  /// Stores [key]; may show a biometric prompt. Throws
  /// [BiometricUnavailableException] if biometrics are not set up.
  Future<void> save(List<int> key);

  /// Shows the biometric prompt and returns the key. Throws
  /// [BiometricUnavailableException] if cancelled or invalid.
  Future<Uint8List> read();

  Future<void> delete();
}

/// Android: a hardware-backed Keystore key that requires a strong
/// biometric for every use (BiometricPrompt with a crypto object); the
/// device PIN is not accepted, the vault PIN is the fallback. Only on
/// Android 9+, because on older versions the plugin stores the key without
/// biometric protection.
///
/// iOS: a Keychain item bound to the currently enrolled Face ID/Touch ID,
/// on this device only; it becomes unreadable if biometrics change.
class PlatformBiometricKeyStore implements BiometricKeyStore {
  PlatformBiometricKeyStore(this._window);

  final SecureWindow _window;

  static const String _key = 'vault_data_key';

  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions.biometric(
      enforceBiometrics: true,
      requireBiometricsPerOperation: true,
      biometricType: AndroidBiometricType.strongBiometricOnly,
      // Never wipe silently: on errors the PIN still works.
      resetOnError: false,
      storageNamespace: 'docusmart_vault_biometric',
      biometricPromptTitle: 'Unlock vault',
      biometricPromptSubtitle: 'Use your fingerprint or face',
      biometricPromptNegativeButton: 'Use PIN',
    ),
    iOptions: IOSOptions(
      accountName: 'docusmart_vault_biometric',
      accessibility: KeychainAccessibility.passcode,
      synchronizable: false,
      accessControlFlags: [AccessControlFlag.biometryCurrentSet],
    ),
  );

  @override
  Future<bool> isSupported() async {
    if (Platform.isIOS) return true;
    if (Platform.isAndroid) {
      final sdk = await _window.androidSdkInt();
      return sdk != null && sdk >= 28;
    }
    return false;
  }

  @override
  Future<void> save(List<int> key) async {
    if (!await isSupported()) throw const BiometricUnavailableException();
    try {
      await _storage.write(key: _key, value: base64Encode(key));
    } on Object {
      throw const BiometricUnavailableException();
    }
    // On iOS writing does not ask for Face ID / Touch ID; reading back
    // does, which confirms biometrics work before the option turns on.
    // (Android already showed the prompt while writing.)
    if (Platform.isIOS) {
      try {
        await read();
      } on BiometricUnavailableException {
        await delete();
        rethrow;
      }
    }
  }

  @override
  Future<Uint8List> read() async {
    if (!await isSupported()) throw const BiometricUnavailableException();
    try {
      final value = await _storage.read(key: _key);
      if (value == null) throw const BiometricUnavailableException();
      return base64Decode(value);
    } on BiometricUnavailableException {
      rethrow;
    } on Object {
      throw const BiometricUnavailableException();
    }
  }

  @override
  Future<void> delete() async {
    try {
      await _storage.delete(key: _key);
    } on Object {
      // Nothing stored, or storage unavailable: nothing to remove.
    }
  }
}
