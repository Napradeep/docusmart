import 'dart:convert';
import 'dart:io';

import 'package:docusmart/features/viewer/data/text_file_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('reader_'));
  tearDown(() => dir.delete(recursive: true));

  Future<File> write(List<int> bytes) async =>
      File(p.join(dir.path, 'f.txt'))..writeAsBytesSync(bytes);

  Future<List<String>> readAll(File file, {int chunkSize = 64 * 1024}) async {
    final reader = TextFileReader(file, chunkSize: chunkSize);
    final lines = <String>[];
    var guard = 0;
    while (true) {
      final chunk = await reader.readNext();
      lines.addAll(chunk.lines);
      if (chunk.isLast) break;
      if (++guard > 100000) fail('reader did not finish');
    }
    return lines;
  }

  test('reads lines with mixed line endings', () async {
    final file = await write(utf8.encode('one\r\ntwo\nthree\rfour\n'));
    expect(await readAll(file), ['one', 'two', 'three', 'four']);
  });

  test('keeps multi-byte characters split across tiny chunks', () async {
    const text = 'தமிழ் ஆவணம்\nhello é 😀\nend';
    final file = await write(utf8.encode(text));
    for (final size in [1, 2, 3, 5, 7]) {
      expect(await readAll(file, chunkSize: size), [
        'தமிழ் ஆவணம்',
        'hello é 😀',
        'end',
      ], reason: 'chunk size $size');
    }
  });

  test('strips a UTF-8 BOM', () async {
    final file = await write([0xEF, 0xBB, 0xBF, ...utf8.encode('a\nb')]);
    expect(await readAll(file, chunkSize: 2), ['a', 'b']);
  });

  test('reads UTF-16 LE and BE with BOM, including surrogate pairs', () async {
    const text = 'Hi 😀\nதமிழ்';
    List<int> encode(bool little) {
      final out = <int>[little ? 0xFF : 0xFE, little ? 0xFE : 0xFF];
      for (final unit in text.codeUnits) {
        final lo = unit & 0xFF, hi = unit >> 8;
        out.addAll(little ? [lo, hi] : [hi, lo]);
      }
      return out;
    }

    for (final little in [true, false]) {
      final file = await write(encode(little));
      for (final size in [3, 5, 64]) {
        expect(await readAll(file, chunkSize: size), ['Hi 😀', 'தமிழ்']);
      }
    }
  });

  test('splits very long lines for display', () async {
    final file = await write(utf8.encode('x' * 4500));
    final lines = await readAll(file, chunkSize: 1000);
    expect(lines.map((l) => l.length), [2000, 2000, 500]);
  });

  test('rejects binary files', () async {
    final file = await write([0x50, 0x4B, 0x03, 0x04, 0, 0, 1, 2]);
    expect(TextFileReader(file).readNext(), throwsA(isA<NotTextException>()));
  });

  test('empty file gives no lines', () async {
    final file = await write([]);
    expect(await readAll(file), isEmpty);
  });

  test('reads a large file in chunks', () async {
    final content = List.generate(50000, (i) => 'line $i').join('\n');
    final file = await write(utf8.encode(content));
    final reader = TextFileReader(file, chunkSize: 16 * 1024);
    final first = await reader.readNext();
    expect(first.isLast, isFalse);
    expect(first.lines.first, 'line 0');
    expect(first.lines.length, lessThan(50000));
    await reader.close();
    expect(await readAll(file, chunkSize: 16 * 1024), hasLength(50000));
  });
}
