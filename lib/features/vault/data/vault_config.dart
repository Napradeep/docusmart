import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../core/security/vault_crypto.dart';

/// What is stored about the vault keys, in `Vault/vault.json`.
///
/// Holds no secret in readable form: the data key appears only wrapped
/// (by the PIN-derived key and by the recovery-key-derived key), plus the
/// salts and Argon2id settings needed to derive those keys again.
final class VaultConfig {
  const VaultConfig({
    required this.kdf,
    required this.pinSalt,
    required this.pinWrappedKey,
    required this.recoverySalt,
    required this.recoveryWrappedKey,
    required this.keyCheck,
    this.failedAttempts = 0,
    this.lockedUntil,
    this.biometricsEnabled = false,
  });

  static const int formatVersion = 1;

  final KdfParams kdf;
  final Uint8List pinSalt;
  final Uint8List pinWrappedKey;
  final Uint8List recoverySalt;
  final Uint8List recoveryWrappedKey;

  /// A known value encrypted with the data key, to check a key that came
  /// from biometric storage.
  final Uint8List keyCheck;
  final int failedAttempts;
  final DateTime? lockedUntil;
  final bool biometricsEnabled;

  VaultConfig copyWith({
    Uint8List? pinSalt,
    Uint8List? pinWrappedKey,
    int? failedAttempts,
    DateTime? Function()? lockedUntil,
    bool? biometricsEnabled,
  }) => VaultConfig(
    kdf: kdf,
    pinSalt: pinSalt ?? this.pinSalt,
    pinWrappedKey: pinWrappedKey ?? this.pinWrappedKey,
    recoverySalt: recoverySalt,
    recoveryWrappedKey: recoveryWrappedKey,
    keyCheck: keyCheck,
    failedAttempts: failedAttempts ?? this.failedAttempts,
    lockedUntil: lockedUntil == null ? this.lockedUntil : lockedUntil(),
    biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
  );

  Map<String, Object?> toJson() => {
    'version': formatVersion,
    'kdf': kdf.toJson(),
    'pinSalt': base64Encode(pinSalt),
    'pinWrappedKey': base64Encode(pinWrappedKey),
    'recoverySalt': base64Encode(recoverySalt),
    'recoveryWrappedKey': base64Encode(recoveryWrappedKey),
    'keyCheck': base64Encode(keyCheck),
    'failedAttempts': failedAttempts,
    'lockedUntil': lockedUntil?.toUtc().toIso8601String(),
    'biometricsEnabled': biometricsEnabled,
  };

  /// Throws [FormatException] for a damaged or unknown file.
  static VaultConfig fromJson(Map<String, Object?> json) {
    if (json['version'] != formatVersion) {
      throw const FormatException('vault version');
    }
    Uint8List bytes(String key) => base64Decode(json[key]! as String);
    final until = json['lockedUntil'] as String?;
    return VaultConfig(
      kdf: KdfParams.fromJson((json['kdf']! as Map).cast<String, Object?>()),
      pinSalt: bytes('pinSalt'),
      pinWrappedKey: bytes('pinWrappedKey'),
      recoverySalt: bytes('recoverySalt'),
      recoveryWrappedKey: bytes('recoveryWrappedKey'),
      keyCheck: bytes('keyCheck'),
      failedAttempts: (json['failedAttempts'] as int?) ?? 0,
      lockedUntil: until == null ? null : DateTime.parse(until).toLocal(),
      biometricsEnabled: (json['biometricsEnabled'] as bool?) ?? false,
    );
  }
}

/// Reads and writes [VaultConfig] atomically (write to a temporary file,
/// then rename), so a crash never leaves a half-written key file.
class VaultConfigStore {
  VaultConfigStore(this._file);

  final File Function() _file;

  Future<VaultConfig?> read() async {
    final file = _file();
    if (!await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString());
      return VaultConfig.fromJson((json as Map).cast<String, Object?>());
    } on Object {
      throw const FormatException('vault config');
    }
  }

  Future<void> write(VaultConfig config) async {
    final file = _file();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(config.toJson()), flush: true);
    await temp.rename(file.path);
  }

  Future<void> delete() async {
    final file = _file();
    if (await file.exists()) await file.delete();
  }
}
