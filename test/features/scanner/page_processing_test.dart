import 'dart:io';
import 'dart:typed_data';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/features/scanner/data/page_renderer.dart';
import 'package:docusmart/features/scanner/data/pdf_builder.dart';
import 'package:docusmart/features/scanner/domain/page_edit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../helpers/test_helpers.dart';

/// Applies a 4x5 matrix to one opaque RGB colour, like the encoder does.
List<int> applyMatrix(List<double> m, int r, int g, int b) {
  int c(double v) => v.clamp(0, 255).round();
  return [
    c(m[0] * r + m[1] * g + m[2] * b + m[3] * 255 + m[4]),
    c(m[5] * r + m[6] * g + m[7] * b + m[8] * 255 + m[9]),
    c(m[10] * r + m[11] * g + m[12] * b + m[13] * 255 + m[14]),
  ];
}

/// Opaque RGBA pixels (premultiplied alpha = straight when opaque).
Uint8List solidRgba(int w, int h, int r, int g, int b, [int a = 255]) {
  final bytes = Uint8List(w * h * 4);
  for (var i = 0; i < bytes.length; i += 4) {
    bytes
      ..[i] = r * a ~/ 255
      ..[i + 1] = g * a ~/ 255
      ..[i + 2] = b * a ~/ 255
      ..[i + 3] = a;
  }
  return bytes;
}

PageJob job(Uint8List rgba, int w, int h, {PageEdit edit = const PageEdit()}) =>
    PageJob(
      rgba: rgba,
      width: w,
      height: h,
      matrix: edit.hasColorChanges ? edit.colorMatrix : null,
      quarterTurns: edit.quarterTurns,
      jpegQuality: 95,
    );

void main() {
  group('PageEdit', () {
    test('original keeps colours', () {
      expect(const PageEdit().hasColorChanges, isFalse);
      expect(applyMatrix(const PageEdit().colorMatrix, 10, 120, 250), [
        10,
        120,
        250,
      ]);
    });

    test('grayscale makes the channels equal', () {
      final out = applyMatrix(
        const PageEdit(filter: PageFilter.grayscale).colorMatrix,
        200,
        100,
        50,
      );
      expect(out[0], out[1]);
      expect(out[1], out[2]);
    });

    test('black & white pushes greys to black or white', () {
      final m = const PageEdit(filter: PageFilter.blackWhite).colorMatrix;
      expect(applyMatrix(m, 200, 200, 200), [255, 255, 255]);
      expect(applyMatrix(m, 60, 60, 60), [0, 0, 0]);
    });

    test('brightness and contrast move values the expected way', () {
      final brighter = applyMatrix(
        const PageEdit(brightness: 0.5).colorMatrix,
        100,
        100,
        100,
      );
      expect(brighter.first, greaterThan(100));
      final stronger = const PageEdit(contrast: 0.5).colorMatrix;
      expect(applyMatrix(stronger, 200, 200, 200).first, greaterThan(200));
      expect(applyMatrix(stronger, 50, 50, 50).first, lessThan(50));
    });

    test('rotation cycles and colours copy without rotation', () {
      var edit = const PageEdit();
      for (var i = 0; i < 4; i++) {
        edit = edit.rotatedClockwise();
      }
      expect(edit.quarterTurns, 0);
      const source = PageEdit(filter: PageFilter.grayscale, quarterTurns: 1);
      final copied = source.colorsOnto(const PageEdit(quarterTurns: 3));
      expect(copied.filter, PageFilter.grayscale);
      expect(copied.quarterTurns, 3);
    });
  });

  group('encodePage', () {
    test('encodes a JPEG of the same size', () {
      final jpeg = encodePage(job(solidRgba(30, 20, 255, 0, 0), 30, 20));
      final decoded = img.decodeJpg(jpeg)!;
      expect(decoded.width, 30);
      expect(decoded.height, 20);
      final pixel = decoded.getPixel(15, 10);
      expect(pixel.r, greaterThan(230));
      expect(pixel.g, lessThan(30));
    });

    test('rotates a quarter turn', () {
      final jpeg = encodePage(
        job(
          solidRgba(30, 20, 0, 0, 255),
          30,
          20,
          edit: const PageEdit(quarterTurns: 1),
        ),
      );
      final decoded = img.decodeJpg(jpeg)!;
      expect(decoded.width, 20);
      expect(decoded.height, 30);
    });

    test('applies the filter the preview shows', () {
      final jpeg = encodePage(
        job(
          solidRgba(8, 8, 200, 100, 50),
          8,
          8,
          edit: const PageEdit(filter: PageFilter.grayscale),
        ),
      );
      final p = img.decodeJpg(jpeg)!.getPixel(4, 4);
      expect((p.r - p.g).abs(), lessThan(4));
      expect((p.g - p.b).abs(), lessThan(4));
    });

    test('transparent pixels become white', () {
      final jpeg = encodePage(job(solidRgba(8, 8, 0, 0, 0, 0), 8, 8));
      final p = img.decodeJpg(jpeg)!.getPixel(4, 4);
      expect(p.r, greaterThan(250));
      expect(p.b, greaterThan(250));
    });
  });

  group('buildImagePdf', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('pdf'));
    tearDown(() => dir.delete(recursive: true));

    test('writes one page per image', () async {
      final paths = <String>[];
      for (var i = 0; i < 2; i++) {
        final f = File('${dir.path}/p$i.jpg');
        await f.writeAsBytes(
          encodePage(job(solidRgba(20, 30, 10, 10, 10), 20, 30)),
        );
        paths.add(f.path);
      }
      final out = File('${dir.path}/out.pdf');
      await buildImagePdf(paths, out.path, title: 'Test');
      final bytes = await out.readAsBytes();
      final text = String.fromCharCodes(bytes);
      expect(text, startsWith('%PDF-'));
      expect(text, contains('/Count 2'));
    });
  });

  group('EnginePageRenderer', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('render'));
    tearDown(() => dir.delete(recursive: true));

    testWidgets('decodes, shrinks large images and writes a JPEG', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final src = File('${dir.path}/in.png');
        await src.writeAsBytes(pngBytes(width: 300, height: 200));
        const renderer = EnginePageRenderer(maxSide: 150);
        expect(await renderer.canRead(src.path), isTrue);

        final out = File('${dir.path}/out.jpg');
        await renderer.render(src.path, const PageEdit(quarterTurns: 1), out);
        final decoded = img.decodeJpg(await out.readAsBytes())!;
        // 300x200 shrunk to 150x100, then rotated.
        expect(decoded.width, 100);
        expect(decoded.height, 150);
      });
    });

    testWidgets('rejects files that are not images', (tester) async {
      await tester.runAsync(() async {
        final src = File('${dir.path}/bad.png');
        await src.writeAsString('not an image');
        const renderer = EnginePageRenderer();
        expect(await renderer.canRead(src.path), isFalse);
        await expectLater(
          renderer.render(src.path, const PageEdit(), File('${dir.path}/o')),
          throwsA(isA<UnreadableImageException>()),
        );
      });
    });
  });
}
