import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

import '../utils/cancel_token.dart';

/// Argon2id settings used to turn a PIN or recovery key into a key.
/// Stored with the vault so they can be raised later without breaking
/// existing vaults.
final class KdfParams {
  const KdfParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  /// OWASP's recommended Argon2id setting (46 MiB, 2 passes): about a
  /// second on a mid-range phone.
  static const KdfParams standard = KdfParams(
    memoryKiB: 47104,
    iterations: 2,
    parallelism: 1,
  );

  final int memoryKiB;
  final int iterations;
  final int parallelism;

  Map<String, Object> toJson() => {
    'alg': 'argon2id',
    'memoryKiB': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
  };

  static KdfParams fromJson(Map<String, Object?> json) {
    if (json['alg'] != 'argon2id') throw const FormatException('kdf');
    return KdfParams(
      memoryKiB: json['memoryKiB']! as int,
      iterations: json['iterations']! as int,
      parallelism: json['parallelism']! as int,
    );
  }
}

/// Thrown when a key, PIN or encrypted file does not authenticate: wrong
/// PIN or recovery key, or a damaged or tampered file.
final class VaultAuthenticationException implements Exception {
  const VaultAuthenticationException();

  @override
  String toString() => 'VaultAuthenticationException';
}

/// Encryption for the vault.
///
/// - Files and metadata: AES-256-GCM with the vault's random 256-bit data
///   key. Every chunk and every metadata blob gets its own random 96-bit
///   nonce.
/// - The data key is stored only wrapped (AES-256-GCM) with a key derived
///   from the PIN, and separately from the recovery key, using Argon2id.
///   Changing the PIN re-wraps the data key; files are not re-encrypted.
///
/// File format: `DSV1` | version (1 byte) | chunk size (4 bytes, BE), then
/// chunks of `nonce (12) | ciphertext | tag (16)`. Each chunk's associated
/// data is the header, its index and a "last chunk" flag, so chunks cannot
/// be reordered, swapped between files of different layout, or cut off.
class VaultCrypto {
  VaultCrypto({Cipher? aes, Random? random, this.chunkSize = defaultChunkSize})
    : _aes = aes ?? AesGcm.with256bits(),
      _random = random ?? Random.secure();

  static const int defaultChunkSize = 1024 * 1024;
  static const int keyLength = 32;
  static const int nonceLength = 12;
  static const int tagLength = 16;
  static const List<int> _magic = [0x44, 0x53, 0x56, 0x31]; // DSV1
  static const int _version = 1;
  static const int headerLength = 9;

  static final List<int> _wrapAad = utf8.encode('docusmart-vault-key-v1');
  static final List<int> _metaAad = utf8.encode('docusmart-vault-meta-v1');

  final Cipher _aes;
  final Random _random;
  final int chunkSize;

  Uint8List randomBytes(int length) => Uint8List.fromList(
    List<int>.generate(length, (_) => _random.nextInt(256)),
  );

  Uint8List newDataKey() => randomBytes(keyLength);

  /// Derives a 256-bit key from [secret] (PIN or recovery key) in a
  /// background isolate; Argon2id is deliberately slow.
  Future<Uint8List> deriveKey(String secret, List<int> salt, KdfParams params) {
    final secretBytes = utf8.encode(secret);
    final saltBytes = List<int>.of(salt);
    return Isolate.run(() async {
      final argon = DartArgon2id(
        parallelism: params.parallelism,
        memory: params.memoryKiB,
        iterations: params.iterations,
        hashLength: keyLength,
      );
      final key = await argon.deriveKey(
        secretKey: SecretKeyData(secretBytes),
        nonce: saltBytes,
      );
      return Uint8List.fromList(await key.extractBytes());
    });
  }

  /// Encrypts the data key with [wrappingKey].
  Future<Uint8List> wrapKey(List<int> dataKey, List<int> wrappingKey) =>
      _seal(dataKey, wrappingKey, _wrapAad);

  /// Throws [VaultAuthenticationException] for a wrong wrapping key.
  Future<Uint8List> unwrapKey(List<int> wrapped, List<int> wrappingKey) =>
      _open(wrapped, wrappingKey, _wrapAad);

  Future<Uint8List> encryptMetadata(List<int> clear, List<int> dataKey) =>
      _seal(clear, dataKey, _metaAad);

  Future<Uint8List> decryptMetadata(List<int> sealed, List<int> dataKey) =>
      _open(sealed, dataKey, _metaAad);

  Future<Uint8List> _seal(List<int> clear, List<int> key, List<int> aad) async {
    final box = await _aes.encrypt(
      clear,
      secretKey: SecretKeyData(key),
      nonce: randomBytes(nonceLength),
      aad: aad,
    );
    return Uint8List.fromList([
      ...box.nonce,
      ...box.cipherText,
      ...box.mac.bytes,
    ]);
  }

  Future<Uint8List> _open(
    List<int> sealed,
    List<int> key,
    List<int> aad,
  ) async {
    if (sealed.length < nonceLength + tagLength) {
      throw const VaultAuthenticationException();
    }
    final box = SecretBox(
      sealed.sublist(nonceLength, sealed.length - tagLength),
      nonce: sealed.sublist(0, nonceLength),
      mac: Mac(sealed.sublist(sealed.length - tagLength)),
    );
    try {
      return Uint8List.fromList(
        await _aes.decrypt(box, secretKey: SecretKeyData(key), aad: aad),
      );
    } on SecretBoxAuthenticationError {
      throw const VaultAuthenticationException();
    }
  }

  Uint8List _header() {
    final header = ByteData(headerLength);
    for (var i = 0; i < 4; i++) {
      header.setUint8(i, _magic[i]);
    }
    header
      ..setUint8(4, _version)
      ..setUint32(5, chunkSize);
    return header.buffer.asUint8List();
  }

  List<int> _chunkAad(List<int> header, int index, bool last) {
    final tail = ByteData(9)
      ..setUint64(0, index)
      ..setUint8(8, last ? 1 : 0);
    return [...header, ...tail.buffer.asUint8List()];
  }

  /// Encrypts [input] into [output]. Returns the number of clear bytes.
  Future<int> encryptStream(
    Stream<List<int>> input,
    File output,
    List<int> dataKey, {
    CancelToken? cancelToken,
    void Function(int clearBytes)? onProgress,
  }) async {
    final header = _header();
    final sink = await output.open(mode: FileMode.writeOnly);
    var total = 0;
    var index = 0;
    try {
      await sink.writeFrom(header);
      final buffer = BytesBuilder(copy: false);
      Uint8List? pending;

      Future<void> writeChunk(Uint8List clear, {required bool last}) async {
        cancelToken?.throwIfCancelled();
        final box = await _aes.encrypt(
          clear,
          secretKey: SecretKeyData(dataKey),
          nonce: randomBytes(nonceLength),
          aad: _chunkAad(header, index++, last),
        );
        await sink.writeFrom(box.nonce);
        await sink.writeFrom(box.cipherText);
        await sink.writeFrom(box.mac.bytes);
      }

      await for (final data in input) {
        buffer.add(data);
        while (buffer.length >= chunkSize) {
          final bytes = buffer.takeBytes();
          // Keep one chunk back: only the final chunk is flagged as last.
          if (pending != null) await writeChunk(pending, last: false);
          pending = Uint8List.sublistView(bytes, 0, chunkSize);
          total += chunkSize;
          if (bytes.length > chunkSize) {
            buffer.add(Uint8List.sublistView(bytes, chunkSize));
          }
          onProgress?.call(total);
        }
      }
      final rest = buffer.takeBytes();
      if (rest.isEmpty && pending != null) {
        await writeChunk(pending, last: true);
      } else {
        if (pending != null) await writeChunk(pending, last: false);
        await writeChunk(rest, last: true);
        total += rest.length;
      }
      onProgress?.call(total);
      await sink.flush();
      return total;
    } finally {
      await sink.close();
    }
  }

  /// Decrypts [input] chunk by chunk, emitting clear bytes. Throws
  /// [VaultAuthenticationException] if the file is damaged or tampered.
  Stream<Uint8List> decryptStream(
    File input,
    List<int> dataKey, {
    CancelToken? cancelToken,
  }) async* {
    final file = await input.open();
    try {
      final length = await file.length();
      if (length < headerLength) throw const VaultAuthenticationException();
      final header = await file.read(headerLength);
      final view = ByteData.sublistView(header);
      for (var i = 0; i < 4; i++) {
        if (header[i] != _magic[i]) throw const VaultAuthenticationException();
      }
      if (view.getUint8(4) != _version) {
        throw const VaultAuthenticationException();
      }
      final size = view.getUint32(5);
      if (size <= 0 || size > 64 * 1024 * 1024) {
        throw const VaultAuthenticationException();
      }
      final fullChunk = nonceLength + size + tagLength;
      var position = headerLength;
      var index = 0;
      if (position == length) throw const VaultAuthenticationException();
      while (position < length) {
        cancelToken?.throwIfCancelled();
        final remaining = length - position;
        final take = remaining < fullChunk ? remaining : fullChunk;
        final last = position + take == length;
        if (take < nonceLength + tagLength) {
          throw const VaultAuthenticationException();
        }
        final chunk = await file.read(take);
        position += take;
        final box = SecretBox(
          Uint8List.sublistView(chunk, nonceLength, take - tagLength),
          nonce: Uint8List.sublistView(chunk, 0, nonceLength),
          mac: Mac(Uint8List.sublistView(chunk, take - tagLength)),
        );
        try {
          final clear = await _aes.decrypt(
            box,
            secretKey: SecretKeyData(dataKey),
            aad: _chunkAad(header, index++, last),
          );
          yield clear is Uint8List ? clear : Uint8List.fromList(clear);
        } on SecretBoxAuthenticationError {
          throw const VaultAuthenticationException();
        }
      }
    } finally {
      await file.close();
    }
  }

  /// Decrypts a whole file into memory (for viewing without a clear copy
  /// on disk).
  Future<Uint8List> decryptToBytes(
    File input,
    List<int> dataKey, {
    CancelToken? cancelToken,
  }) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in decryptStream(
      input,
      dataKey,
      cancelToken: cancelToken,
    )) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  /// Decrypts into [output]; deletes the partial file on any failure.
  Future<void> decryptToFile(
    File input,
    File output,
    List<int> dataKey, {
    CancelToken? cancelToken,
  }) async {
    final sink = await output.open(mode: FileMode.writeOnly);
    var ok = false;
    try {
      await for (final chunk in decryptStream(
        input,
        dataKey,
        cancelToken: cancelToken,
      )) {
        await sink.writeFrom(chunk);
      }
      await sink.flush();
      ok = true;
    } finally {
      await sink.close();
      if (!ok && await output.exists()) await output.delete();
    }
  }
}

/// A recovery key: 160 random bits as 32 base32 characters in groups of
/// four, for example `K7QM-2XRA-…`. Easy to write down; letters that look
/// alike (0/O, 1/I, 8/B) are accepted for each other.
abstract final class RecoveryKey {
  static const String _alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

  static String generate(VaultCrypto crypto) {
    final bytes = crypto.randomBytes(20);
    var bits = 0;
    var value = 0;
    final out = StringBuffer();
    for (final b in bytes) {
      value = (value << 8) | b;
      bits += 8;
      while (bits >= 5) {
        out.write(_alphabet[(value >> (bits - 5)) & 31]);
        bits -= 5;
      }
    }
    return format(out.toString());
  }

  /// Upper-cases, removes separators and maps look-alike characters.
  /// Returns null unless exactly 32 valid characters remain.
  static String? normalize(String input) {
    final cleaned = input
        .toUpperCase()
        .replaceAll(RegExp(r'[\s-]'), '')
        .replaceAll('0', 'O')
        .replaceAll('1', 'I')
        .replaceAll('8', 'B');
    if (cleaned.length != 32) return null;
    for (final ch in cleaned.split('')) {
      if (!_alphabet.contains(ch)) return null;
    }
    return cleaned;
  }

  static String format(String normalized) => [
    for (var i = 0; i < normalized.length; i += 4)
      normalized.substring(i, min(i + 4, normalized.length)),
  ].join('-');
}

/// Clears key material held in [bytes].
void wipe(List<int>? bytes) {
  if (bytes == null) return;
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = 0;
  }
}

/// Raised by vault code when an operation needs the vault to be unlocked.
final class VaultLockedException implements Exception {
  const VaultLockedException();

  @override
  String toString() => 'VaultLockedException';
}
