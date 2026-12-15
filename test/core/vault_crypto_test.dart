import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/security/vault_crypto.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory dir;
  // A tiny chunk size exercises multi-chunk files quickly.
  final crypto = VaultCrypto(chunkSize: 16);
  const fastKdf = KdfParams(memoryKiB: 256, iterations: 1, parallelism: 1);

  setUp(() async => dir = await Directory.systemTemp.createTemp('vault_'));
  tearDown(() => dir.delete(recursive: true));

  Uint8List bytes(int n) =>
      Uint8List.fromList(List<int>.generate(n, (i) => (i * 7 + 3) % 256));

  Future<File> encrypt(
    List<int> clear,
    List<int> key, [
    String name = 'f',
  ]) async {
    final out = File('${dir.path}/$name.enc');
    // Feed in odd-sized pieces to test re-chunking.
    final pieces = <List<int>>[];
    for (var i = 0; i < clear.length; i += 5) {
      pieces.add(clear.sublist(i, i + 5 > clear.length ? clear.length : i + 5));
    }
    await crypto.encryptStream(Stream.fromIterable(pieces), out, key);
    return out;
  }

  group('files', () {
    for (final size in [0, 1, 15, 16, 17, 32, 100]) {
      test('round trip of $size bytes', () async {
        final key = crypto.newDataKey();
        final clear = bytes(size);
        final file = await encrypt(clear, key);
        expect(await file.readAsBytes(), isNot(equals(clear)));
        expect(await crypto.decryptToBytes(file, key), clear);
      });
    }

    test('ciphertext never contains the clear text', () async {
      final key = crypto.newDataKey();
      final clear = utf8.encode('SECRET-PASSPORT-NUMBER-' * 20);
      final file = await encrypt(clear, key);
      expect(
        latin1.decode(await file.readAsBytes()),
        isNot(contains('SECRET')),
      );
    });

    test('same content encrypts differently (unique nonces)', () async {
      final key = crypto.newDataKey();
      final a = await (await encrypt(bytes(40), key, 'a')).readAsBytes();
      final b = await (await encrypt(bytes(40), key, 'b')).readAsBytes();
      expect(a, isNot(equals(b)));
    });

    test(
      'wrong key, tampering, truncation and reordering are detected',
      () async {
        final key = crypto.newDataKey();
        final file = await encrypt(bytes(50), key);
        final original = await file.readAsBytes();

        await expectLater(
          crypto.decryptToBytes(file, crypto.newDataKey()),
          throwsA(isA<VaultAuthenticationException>()),
        );

        Future<void> expectRejected(List<int> data) async {
          await file.writeAsBytes(data);
          await expectLater(
            crypto.decryptToBytes(file, key),
            throwsA(isA<VaultAuthenticationException>()),
          );
        }

        // Flip one bit in the ciphertext.
        await expectRejected([...original]..[20] ^= 1);
        // Drop the last chunk (12 + 2 + 16 bytes for 50 = 3*16 + 2).
        await expectRejected(original.sublist(0, original.length - 30));
        // Swap the first two full chunks.
        const header = VaultCrypto.headerLength;
        const chunk = 12 + 16 + 16;
        await expectRejected([
          ...original.sublist(0, header),
          ...original.sublist(header + chunk, header + 2 * chunk),
          ...original.sublist(header, header + chunk),
          ...original.sublist(header + 2 * chunk),
        ]);
        // Header only, or garbage.
        await expectRejected(original.sublist(0, header));
        await expectRejected(utf8.encode('not a vault file at all'));
      },
    );

    test('decryptToFile removes the partial output on failure', () async {
      final key = crypto.newDataKey();
      final file = await encrypt(bytes(50), key);
      final out = File('${dir.path}/out');
      await expectLater(
        crypto.decryptToFile(file, out, crypto.newDataKey()),
        throwsA(isA<VaultAuthenticationException>()),
      );
      expect(out.existsSync(), isFalse);
      await crypto.decryptToFile(file, out, key);
      expect(out.readAsBytesSync(), bytes(50));
    });

    test('encryption can be cancelled', () async {
      final token = CancelToken()..cancel();
      await expectLater(
        crypto.encryptStream(
          Stream.value(bytes(40)),
          File('${dir.path}/c'),
          crypto.newDataKey(),
          cancelToken: token,
        ),
        throwsA(isA<OperationCancelledException>()),
      );
    });

    test('default 1 MiB chunks round trip a 2.5 MiB file', () async {
      final big = VaultCrypto();
      final key = big.newDataKey();
      final clear = Uint8List(2621440)..fillRange(0, 2621440, 9);
      final out = File('${dir.path}/big');
      expect(
        await big.encryptStream(Stream.value(clear), out, key),
        clear.length,
      );
      expect(
        out.lengthSync(),
        VaultCrypto.headerLength + clear.length + 3 * (12 + 16),
      );
      expect(await big.decryptToBytes(out, key), clear);
    });
  });

  group('keys', () {
    test('PIN-derived key wraps the data key; wrong PIN fails', () async {
      final salt = crypto.randomBytes(16);
      final dataKey = crypto.newDataKey();
      final kek = await crypto.deriveKey('482913', salt, fastKdf);
      expect(kek, hasLength(32));
      expect(await crypto.deriveKey('482913', salt, fastKdf), kek);
      final wrapped = await crypto.wrapKey(dataKey, kek);
      expect(await crypto.unwrapKey(wrapped, kek), dataKey);

      final wrong = await crypto.deriveKey('482914', salt, fastKdf);
      await expectLater(
        crypto.unwrapKey(wrapped, wrong),
        throwsA(isA<VaultAuthenticationException>()),
      );
      // Different salt, different key.
      expect(
        await crypto.deriveKey('482913', crypto.randomBytes(16), fastKdf),
        isNot(kek),
      );
    });

    test('metadata cannot be opened as a wrapped key and vice versa', () async {
      final key = crypto.newDataKey();
      final sealed = await crypto.encryptMetadata(utf8.encode('{}'), key);
      expect(utf8.decode(await crypto.decryptMetadata(sealed, key)), '{}');
      await expectLater(
        crypto.unwrapKey(sealed, key),
        throwsA(isA<VaultAuthenticationException>()),
      );
    });

    test('recovery keys: format, look-alikes, validation', () {
      final key = RecoveryKey.generate(crypto);
      expect(key, matches(RegExp(r'^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$')));
      expect(RecoveryKey.generate(crypto), isNot(key));
      final plain = RecoveryKey.normalize(key)!;
      expect(
        RecoveryKey.normalize(key.toLowerCase().replaceAll('-', ' ')),
        plain,
      );
      expect(RecoveryKey.normalize('${'O' * 31}0'), 'O' * 32);
      expect(RecoveryKey.normalize('ABC'), isNull);
      expect(RecoveryKey.normalize('${'A' * 31}9'), isNull);
    });

    test('standard Argon2id parameters', () {
      expect(KdfParams.standard.memoryKiB, 47104);
      final json = KdfParams.standard.toJson();
      expect(KdfParams.fromJson(json).iterations, 2);
      expect(
        () => KdfParams.fromJson({...json, 'alg': 'pbkdf2'}),
        throwsFormatException,
      );
    });
  });
}
