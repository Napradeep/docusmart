// Runs on a device or simulator: flutter test integration_test/vault_device_test.dart
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:cryptography_flutter/cryptography_flutter.dart';
import 'package:docusmart/core/security/secure_window.dart';
import 'package:docusmart/core/security/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('vault-dev'));
  tearDown(() => dir.delete(recursive: true));

  Uint8List data(int size) =>
      Uint8List.fromList(List.generate(size, (i) => (i * 31 + 7) & 0xff));

  testWidgets('native AES-GCM is used and matches the Dart implementation', (
    tester,
  ) async {
    expect(FlutterCryptography.isPluginPresent, isTrue);
    expect(FlutterAesGcm.with256bits().isSupportedPlatform, isTrue);

    final native = VaultCrypto(aes: FlutterAesGcm.with256bits());
    final dart = VaultCrypto(aes: DartAesGcm.with256bits());
    final key = native.newDataKey();
    final clear = data(3 * 1024 * 1024 + 123);
    final source = File('${dir.path}/clear.bin')..writeAsBytesSync(clear);
    final encrypted = File('${dir.path}/enc.dsv');

    final sw = Stopwatch()..start();
    await native.encryptStream(source.openRead(), encrypted, key);
    final encryptMs = sw.elapsedMilliseconds;
    sw.reset();
    final viaNative = await native.decryptToBytes(encrypted, key);
    final decryptMs = sw.elapsedMilliseconds;
    // Files written natively can be read by the pure-Dart fallback.
    final viaDart = await dart.decryptToBytes(encrypted, key);
    expect(viaNative, clear);
    expect(viaDart, clear);
    // ignore: avoid_print
    print('VAULT 3 MB encrypt ${encryptMs}ms, decrypt ${decryptMs}ms');

    // A flipped byte is rejected.
    final bytes = encrypted.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 1;
    encrypted.writeAsBytesSync(bytes);
    await expectLater(
      native.decryptToBytes(encrypted, key),
      throwsA(isA<VaultAuthenticationException>()),
    );
  });

  testWidgets('Argon2id with the real settings takes a usable time', (
    tester,
  ) async {
    final crypto = VaultCrypto(aes: FlutterAesGcm.with256bits());
    final salt = crypto.randomBytes(16);
    final sw = Stopwatch()..start();
    final a = await crypto.deriveKey('246810', salt, KdfParams.standard);
    final ms = sw.elapsedMilliseconds;
    final b = await crypto.deriveKey('246810', salt, KdfParams.standard);
    expect(a, b);
    // ignore: avoid_print
    print('VAULT Argon2id standard ${ms}ms');
    expect(ms, lessThan(5000));
  });

  testWidgets('screen protection channel is wired', (tester) async {
    final window = PlatformSecureWindow();
    await window.protect();
    await window.release();
    final sdk = await window.androidSdkInt();
    if (Platform.isAndroid) {
      expect(sdk, greaterThan(20));
    } else {
      expect(sdk, isNull);
    }
  });
}
