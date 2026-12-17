// Real PDFium (pdfium_dart's native asset) and the engine's image codecs.
import 'dart:io';
import 'dart:typed_data';

import 'package:docusmart/core/services/thumbnail_cache.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const renderer = EngineThumbnailRenderer();
  late Directory dir;

  setUpAll(() async {
    Pdfrx.cacheDirectoryPath ??= Directory.systemTemp.path;
    await pdfrxFlutterInitialize();
  });
  setUp(() async => dir = await Directory.systemTemp.createTemp('thumb'));
  tearDown(() => dir.delete(recursive: true));

  img.Image decode(Uint8List? png) {
    expect(png, isNotNull, reason: 'expected a thumbnail');
    return img.decodePng(png!)!;
  }

  test('page 1 of a PDF, upright, longest side 192', () async {
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: pdf.PdfPageFormat.a4,
          build: (_) => pw.Container(color: pdf.PdfColors.black),
        ),
      )
      ..addPage(pw.Page(build: (_) => pw.Text('Second')));
    final path = p.join(dir.path, 'a.pdf');
    await File(path).writeAsBytes(await doc.save());

    final png = await renderer.render(path, DocumentFileType.pdf, 192);
    final image = decode(png);
    expect(image.height, 192);
    expect(image.width, closeTo(192 * 210 / 297, 1));
    // The page is black, so the middle of the thumbnail is dark.
    final middle = image.getPixel(image.width ~/ 2, image.height ~/ 2);
    expect(middle.r, lessThan(60));
  });

  test('a wide picture keeps its shape; a small one is not enlarged', () async {
    final wide = p.join(dir.path, 'wide.png');
    await File(wide)
        .writeAsBytes(img.encodePng(img.Image(width: 800, height: 400)));
    final big = decode(
      await renderer.render(wide, DocumentFileType.image, 192),
    );
    expect((big.width, big.height), (192, 96));

    final small = p.join(dir.path, 'small.jpg');
    await File(small)
        .writeAsBytes(img.encodeJpg(img.Image(width: 40, height: 30)));
    final kept = decode(
      await renderer.render(small, DocumentFileType.image, 192),
    );
    expect((kept.width, kept.height), (40, 30));
  });

  test('damaged files and other types give no thumbnail', () async {
    final broken = p.join(dir.path, 'broken.pdf');
    await File(broken).writeAsString('%PDF-1.4 not really');
    expect(await renderer.render(broken, DocumentFileType.pdf, 192), isNull);

    final notPicture = p.join(dir.path, 'x.png');
    await File(notPicture).writeAsString('hello');
    expect(
      await renderer.render(notPicture, DocumentFileType.image, 192),
      isNull,
    );

    expect(await renderer.render(broken, DocumentFileType.word, 192), isNull);
    expect(
      await renderer.render(
        p.join(dir.path, 'gone.pdf'),
        DocumentFileType.pdf,
        192,
      ),
      isNull,
    );
  });
}
