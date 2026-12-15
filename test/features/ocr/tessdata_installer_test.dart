import 'dart:convert';
import 'dart:io';

import 'package:docusmart/features/ocr/data/ocr_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

class CountingBundle extends CachingAssetBundle {
  final Map<String, int> loads = {};
  bool fail = false;

  @override
  Future<ByteData> load(String key) async {
    if (fail) throw StateError('missing asset');
    loads[key] = (loads[key] ?? 0) + 1;
    return ByteData.sublistView(Uint8List.fromList(utf8.encode('data $key')));
  }
}

void main() {
  late Directory base;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('tessdata_');
  });

  tearDown(() async {
    await base.delete(recursive: true);
  });

  test('copies language data once and reuses it', () async {
    final bundle = CountingBundle();
    final dir = await TessdataInstaller(
      () async => base,
      bundle: bundle,
    ).ensureInstalled();
    expect(dir, p.join(base.path, 'ocr'));
    for (final lang in TessdataInstaller.languages) {
      final file = File(p.join(dir, 'tessdata', '$lang.traineddata'));
      expect(file.readAsStringSync(), 'data assets/tessdata/$lang.traineddata');
    }
    // A new app session finds the files and does not copy again.
    await TessdataInstaller(() async => base, bundle: bundle).ensureInstalled();
    expect(bundle.loads.values.toSet(), {1});
  });

  test(
    'recopies when a file is missing, and can retry after a failure',
    () async {
      final bundle = CountingBundle()..fail = true;
      final installer = TessdataInstaller(() async => base, bundle: bundle);
      await expectLater(
        installer.ensureInstalled(),
        throwsA(isA<StateError>()),
      );
      bundle.fail = false;
      final dir = await installer.ensureInstalled();

      File(p.join(dir, 'tessdata', 'tam.traineddata')).deleteSync();
      await TessdataInstaller(
        () async => base,
        bundle: bundle,
      ).ensureInstalled();
      expect(
        File(p.join(dir, 'tessdata', 'tam.traineddata')).existsSync(),
        isTrue,
      );
    },
  );

  test('the bundled language data and Tamil font are real assets', () {
    // Guards against shipping placeholder files.
    expect(File('assets/tessdata/tam.traineddata').lengthSync(), 6023201);
    expect(File('assets/tessdata/eng.traineddata').lengthSync(), 4113088);
    expect(File('assets/fonts/NotoSansTamil-Regular.ttf').lengthSync(), 73992);
  });
}
