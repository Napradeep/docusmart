import 'dart:typed_data';

import 'package:docusmart/core/security/biometric_key_store.dart';
import 'package:docusmart/core/security/secure_window.dart';
import 'package:docusmart/core/security/vault_crypto.dart';

/// Fast Argon2id settings for tests only.
const KdfParams testKdf = KdfParams(
  memoryKiB: 64,
  iterations: 1,
  parallelism: 1,
);

class FakeBiometricKeyStore implements BiometricKeyStore {
  bool supported = true;

  /// When false, the next prompt is "cancelled".
  bool approve = true;
  Uint8List? stored;
  int prompts = 0;

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<void> save(List<int> key) async {
    if (!supported || !approve) throw const BiometricUnavailableException();
    stored = Uint8List.fromList(key);
  }

  @override
  Future<Uint8List> read() async {
    prompts++;
    final key = stored;
    if (!approve || key == null) throw const BiometricUnavailableException();
    return Uint8List.fromList(key);
  }

  @override
  Future<void> delete() async => stored = null;
}

class FakeSecureWindow implements SecureWindow {
  int protections = 0;
  int sdk = 34;

  bool get isProtected => protections > 0;

  @override
  Future<void> protect() async => protections++;

  @override
  Future<void> release() async {
    if (protections > 0) protections--;
  }

  @override
  Future<int?> androidSdkInt() async => sdk;
}
