// Real PDFium (loaded from pdfium_dart's native asset) and the real
// Flutter overlay renderer: checks where things land on the page.
import 'dart:convert';
import 'dart:io';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/features/pdf_tools/data/overlay_renderer.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_editor.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_stamper.dart';
import 'package:docusmart/features/pdf_tools/domain/pdf_tool_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// Two pages, RC4 40-bit, user password "docu123".
const _lockedPdf =
    'JVBERi0xLjQKJeLjz9MKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoKPDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFszIDAgUiA1IDAgUl0gL0NvdW50IDIgPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvUmVzb3VyY2VzIDw8IC9Gb250IDw8IC9GMSA3IDAgUiA+PiA+PiAvQ29udGVudHMgNCAwIFIgPj4KZW5kb2JqCjQgMCBvYmoKPDwgL0xlbmd0aCA0NCA+PgpzdHJlYW0KgVSOg1YKiASgPytfZ32rqkbcJursmz826lgNdxpSQ1Tv8XwV1zP/0Liz8IQKZW5kc3RyZWFtCmVuZG9iago1IDAgb2JqCjw8IC9UeXBlIC9QYWdlIC9QYXJlbnQgMiAwIFIgL01lZGlhQm94IFswIDAgNjEyIDc5Ml0gL1Jlc291cmNlcyA8PCAvRm9udCA8PCAvRjEgNyAwIFIgPj4gPj4gL0NvbnRlbnRzIDYgMCBSID4+CmVuZG9iago2IDAgb2JqCjw8IC9MZW5ndGggNDQgPj4Kc3RyZWFtCgqxWMepU/0/Kbou2MWdbq7Hb8yJJLH2e0XwSqu/OScKZ4+bMy8zx+I0E4G9CmVuZHN0cmVhbQplbmRvYmoKNyAwIG9iago8PCAvVHlwZSAvRm9udCAvU3VidHlwZSAvVHlwZTEgL0Jhc2VGb250IC9IZWx2ZXRpY2EgPj4KZW5kb2JqCjggMCBvYmoKPDwgL0ZpbHRlciAvU3RhbmRhcmQgL1YgMSAvUiAyIC9PIDw5OGJhMmJlMWQzOWM3ZmFlMTkyZDJlMTNhMWU0YTA4MWM1NjAzNGI2MDJiMTA5NTZiOTkyMGMyMmVmMzAwOWIxPiAvVSA8MzYwZjZjNWUwNGQ2Mzc5N2JmZmNkODVkNzVhYmI1NGIwZmFmZGNhZmMwNzgxZDMxN2FlOTI3ZTFjNDkzN2IyNz4gL1AgLTQ0ID4+CmVuZG9iagp4cmVmCjAgOQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA2NCAwMDAwMCBuIAowMDAwMDAwMTI3IDAwMDAwIG4gCjAwMDAwMDAyNTMgMDAwMDAgbiAKMDAwMDAwMDM0NyAwMDAwMCBuIAowMDAwMDAwNDczIDAwMDAwIG4gCjAwMDAwMDA1NjcgMDAwMDAgbiAKMDAwMDAwMDYzNyAwMDAwMCBuIAp0cmFpbGVyCjw8IC9TaXplIDkgL1Jvb3QgMSAwIFIgL0VuY3J5cHQgOCAwIFIgL0lEIFs8MTIyNjBhNjhhYjQxNDlhYmZkNjVjZDNlNTU3N2JiYTM+IDwxMjI2MGE2OGFiNDE0OWFiZmQ2NWNkM2U1NTc3YmJhMz5dID4+CnN0YXJ0eHJlZgo4MzMKJSVFT0YK';

/// Blank pages (portrait A4 unless [landscape]).
Future<String> _blankPdf(
  String path,
  int pages, {
  bool landscape = false,
}) async {
  final doc = pw.Document();
  for (var i = 0; i < pages; i++) {
    doc.addPage(
      pw.Page(
        pageFormat: landscape
            ? pdf.PdfPageFormat.a4.landscape
            : pdf.PdfPageFormat.a4,
        build: (_) => pw.SizedBox(),
      ),
    );
  }
  await File(path).writeAsBytes(await doc.save());
  return path;
}

/// The page as shown, as a grid of "ink" flags (not white).
class _Raster {
  _Raster(this.width, this.height, this.bgra);

  final int width;
  final int height;
  final Uint8List bgra;

  bool inkAt(int x, int y) {
    final i = (y * width + x) * 4;
    return bgra[i] < 200 || bgra[i + 1] < 200 || bgra[i + 2] < 200;
  }

  bool redAt(int x, int y) {
    final i = (y * width + x) * 4;
    return bgra[i + 2] > bgra[i + 1] + 25;
  }

  /// Share of pixels with ink in the box given as fractions of the page.
  double ink(double l, double t, double r, double b, {bool red = false}) {
    var hits = 0;
    var total = 0;
    for (var y = (t * height).floor(); y < (b * height).ceil(); y++) {
      for (var x = (l * width).floor(); x < (r * width).ceil(); x++) {
        total++;
        if (red ? redAt(x, y) : inkAt(x, y)) hits++;
      }
    }
    return total == 0 ? 0 : hits / total;
  }
}

Future<_Raster> _render(String path, int pageIndex) async {
  final doc = await PdfDocument.openFile(path);
  try {
    final page = doc.pages[pageIndex];
    final w = (page.width).round();
    final h = (page.height).round();
    final image = await page.render(
      width: w,
      height: h,
      fullWidth: w.toDouble(),
      fullHeight: h.toDouble(),
      backgroundColor: 0xffffffff,
    );
    try {
      return _Raster(w, h, Uint8List.fromList(image!.pixels));
    } finally {
      image?.dispose();
    }
  } finally {
    await doc.dispose();
  }
}

Future<List<String>> _texts(String path) async {
  final doc = await PdfDocument.openFile(path);
  try {
    return [for (final page in doc.pages) (await page.loadText())!.fullText];
  } finally {
    await doc.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  const editor = PdfiumEditor();
  const renderer = FlutterOverlayRenderer();

  setUpAll(() async {
    Pdfrx.cacheDirectoryPath ??= Directory.systemTemp.path;
    await pdfrxFlutterInitialize();
    // Tests do not load app fonts by themselves.
    final tamil = File('assets/fonts/NotoSansTamil-Regular.ttf').readAsBytes();
    await (FontLoader(
      'NotoSansTamil',
    )..addFont(tamil.then(ByteData.sublistView))).load();
  });
  setUp(() async => dir = await Directory.systemTemp.createTemp('stamp'));
  tearDown(() => dir.delete(recursive: true));

  String at(String name) => p.join(dir.path, name);

  test(
    'page numbers: right text, right corner, also on rotated pages',
    () async {
      final src = await _blankPdf(at('src.pdf'), 2);
      // Page 2 turned a quarter clockwise: numbers must still sit at the
      // bottom of the page as it is shown.
      await editor.extract(src, const [
        PageSpec(0),
        PageSpec(1, quarterTurns: 1),
      ], at('mixed.pdf'));
      const options = PageNumberOptions(format: PageNumberFormat.pageOfTotal);
      await editor.stamp(at('mixed.pdf'), at('out.pdf'), [
        PageLabelOverlay(options.labels(2), PageNumberPosition.bottomRight),
      ]);

      final texts = await _texts(at('out.pdf'));
      expect(texts[0], contains('Page 1 of 2'));
      expect(texts[1], contains('Page 2 of 2'));

      for (final index in [0, 1]) {
        final r = await _render(at('out.pdf'), index);
        expect(
          r.ink(0.6, 0.9, 1, 1),
          greaterThan(0.002),
          reason: 'page $index',
        );
        expect(r.ink(0, 0, 0.5, 0.85), 0, reason: 'page $index');
      }
      final rotated = await _render(at('out.pdf'), 1);
      expect(rotated.width, greaterThan(rotated.height));
    },
  );

  test('watermark: drawn in the middle, in colour, on every page', () async {
    final src = await _blankPdf(at('src.pdf'), 2, landscape: true);
    final image = await renderer.watermark(
      const WatermarkOptions(
        text: 'DRAFT',
        color: WatermarkColor.red,
        opacity: 0.5,
      ),
    );
    await editor.stamp(src, at('out.pdf'), [
      CenteredImageOverlay(image, pageFraction: 0.7, diagonal: true),
    ]);
    for (final index in [0, 1]) {
      final r = await _render(at('out.pdf'), index);
      expect(r.ink(0.3, 0.3, 0.7, 0.7, red: true), greaterThan(0.05));
      expect(r.ink(0, 0, 0.08, 0.08), 0, reason: 'corners stay clean');
    }
    expect((await editor.inspect(at('out.pdf'))).pageCount, 2);
  });

  test('watermark text in Tamil is drawn too', () async {
    final src = await _blankPdf(at('src.pdf'), 1);
    final image = await renderer.watermark(
      const WatermarkOptions(text: 'ரகசியம்', diagonal: false, opacity: 0.6),
    );
    expect(image.width, greaterThan(image.height));
    await editor.stamp(src, at('out.pdf'), [
      CenteredImageOverlay(image, pageFraction: 0.7, diagonal: false),
    ]);
    final r = await _render(at('out.pdf'), 0);
    expect(r.ink(0.2, 0.4, 0.8, 0.6), greaterThan(0.02));
  });

  test('signature: only in its box, only on its page', () async {
    final src = await _blankPdf(at('src.pdf'), 2);
    final image = await renderer.signature(
      const Signature([
        [(x: 0, y: 30), (x: 40, y: 0), (x: 80, y: 30), (x: 120, y: 0)],
      ]),
      SignatureInk.black,
    );
    const placement = PagePlacement(
      pageIndex: 1,
      left: 0.55,
      top: 0.8,
      width: 0.35,
      height: 0.08,
    );
    await editor.stamp(src, at('out.pdf'), [
      PlacedImageOverlay(image, placement),
    ]);

    final first = await _render(at('out.pdf'), 0);
    expect(first.ink(0, 0, 1, 1), 0);
    final second = await _render(at('out.pdf'), 1);
    expect(second.ink(0.55, 0.8, 0.9, 0.88), greaterThan(0.01));
    expect(second.ink(0, 0, 0.5, 0.75), 0);
  });

  test('a signature for a missing page or a locked PDF is refused', () async {
    final src = await _blankPdf(at('src.pdf'), 1);
    final image = OverlayImage(Uint8List(4), 1, 1);
    await expectLater(
      editor.stamp(src, at('a.pdf'), [
        PlacedImageOverlay(
          image,
          const PagePlacement(
            pageIndex: 3,
            left: 0,
            top: 0,
            width: 0.1,
            height: 0.1,
          ),
        ),
      ]),
      throwsA(isA<FailureException>()),
    );
    final locked = await File(at('locked.pdf'))
        .writeAsBytes(base64Decode(_lockedPdf));
    await expectLater(
      editor.stamp(locked.path, at('b.pdf'), const [
        PageLabelOverlay(['1', '2'], PageNumberPosition.bottomCenter),
      ]),
      throwsA(
        isA<FailureException>().having(
          (e) => e.failure.message,
          'message',
          contains('Unlock PDF'),
        ),
      ),
    );
  });
  test(
    'compress: a photo-heavy PDF gets smaller, pages keep their size',
    () async {
      // A noisy 1600x1600 picture compresses poorly as PNG, like a photo.
      final noise = img.Image(width: 1600, height: 1600);
      var seed = 7;
      for (final px in noise) {
        seed = (seed * 1103515245 + 12345) & 0x7fffffff;
        px
          ..r = seed & 0xff
          ..g = (seed >> 8) & 0xff
          ..b = (seed >> 16) & 0xff;
      }
      final doc = pw.Document();
      for (var i = 0; i < 2; i++) {
        doc.addPage(
          pw.Page(build: (_) => pw.Image(pw.MemoryImage(img.encodePng(noise)))),
        );
      }
      final src = at('photo.pdf');
      await File(src).writeAsBytes(await doc.save());

      await editor.compress(src, at('small.pdf'), dpi: 72, quality: 50);

      final before = File(src).lengthSync();
      final after = File(at('small.pdf')).lengthSync();
      expect(after, lessThan(before ~/ 3));
      final original = await PdfDocument.openFile(src);
      final small = await PdfDocument.openFile(at('small.pdf'));
      try {
        expect(small.pages, hasLength(2));
        expect(small.pages[0].width, closeTo(original.pages[0].width, 1));
        expect(small.pages[0].height, closeTo(original.pages[0].height, 1));
      } finally {
        await original.dispose();
        await small.dispose();
      }
      final r = await _render(at('small.pdf'), 1);
      expect(r.ink(0.3, 0.3, 0.7, 0.7), greaterThan(0.5));
    },
  );

  group('Edit PDF', () {
    test('a white cover hides text on screen, but the text stays', () async {
      final doc = pw.Document()
        ..addPage(
          pw.Page(
            pageFormat: pdf.PdfPageFormat.a4,
            margin: pw.EdgeInsets.zero,
            build: (_) => pw.Padding(
              padding: const pw.EdgeInsets.all(40),
              child: pw.Text(
                'Account 12345678',
                style: const pw.TextStyle(fontSize: 30),
              ),
            ),
          ),
        );
      await File(at('src.pdf')).writeAsBytes(await doc.save());
      final before = await _render(at('src.pdf'), 0);
      expect(before.ink(0, 0, 1, 0.15), greaterThan(0.005));

      await editor.stamp(at('src.pdf'), at('out.pdf'), const [
        FilledBoxOverlay(
          PagePlacement(pageIndex: 0, left: 0, top: 0, width: 1, height: 0.15),
          0xFFFFFFFF,
        ),
      ]);
      final after = await _render(at('out.pdf'), 0);
      expect(after.ink(0, 0, 1, 0.15), 0);
      // Not a redaction: the words are still in the file.
      expect((await _texts(at('out.pdf'))).single, contains('12345678'));
    });

    test('a black cover fills exactly its box, on a rotated page', () async {
      final src = await _blankPdf(at('src.pdf'), 1);
      await editor.extract(src, const [
        PageSpec(0, quarterTurns: 1),
      ], at('turned.pdf'));
      const box = PagePlacement(
        pageIndex: 0,
        left: 0.1,
        top: 0.6,
        width: 0.3,
        height: 0.2,
      );
      await editor.stamp(at('turned.pdf'), at('out.pdf'), const [
        FilledBoxOverlay(box, 0xFF000000),
      ]);
      final r = await _render(at('out.pdf'), 0);
      // Shown landscape after the turn.
      expect(r.width, greaterThan(r.height));
      expect(r.ink(0.12, 0.62, 0.38, 0.78), greaterThan(0.99));
      expect(r.ink(0.45, 0, 1, 1), 0);
      expect(r.ink(0, 0, 1, 0.55), 0);
    });

    test('text is drawn in colour inside its box', () async {
      final src = await _blankPdf(at('src.pdf'), 1);
      final image = await renderer.text(
        const TextEdit(
          PagePlacement(pageIndex: 0, left: 0, top: 0, width: 1, height: 1),
          text: 'Paid 18 Feb',
          color: EditTextColor.red,
          bold: true,
        ),
      );
      expect(image.width, greaterThan(image.height * 3));
      final height = 0.3 * image.height / image.width * 595 / 842;
      await editor.stamp(src, at('out.pdf'), [
        PlacedImageOverlay(
          image,
          PagePlacement(
            pageIndex: 0,
            left: 0.5,
            top: 0.1,
            width: 0.3,
            height: height,
          ),
        ),
      ]);
      final r = await _render(at('out.pdf'), 0);
      expect(r.ink(0.5, 0.1, 0.8, 0.1 + height, red: true), greaterThan(0.05));
      expect(r.ink(0, 0, 0.48, 1), 0);
      expect(r.ink(0, 0.1 + height + 0.01, 1, 1), 0);
    });

    test('a picture keeps its shape inside a box of another shape', () async {
      final src = await _blankPdf(at('src.pdf'), 1);
      final png = img.encodePng(
        img.Image(width: 400, height: 100)..clear(img.ColorRgb8(220, 30, 30)),
      );
      final image = await renderer.picture(png);
      expect((image.width, image.height), (400, 100));
      // A box as tall as it is wide on the page (A4 is 595 x 842 pt).
      const box = PagePlacement(
        pageIndex: 0,
        left: 0.2,
        top: 0.2,
        width: 0.4,
        height: 0.4 * 595 / 842,
      );
      await editor.stamp(src, at('out.pdf'), [PlacedImageOverlay(image, box)]);
      final r = await _render(at('out.pdf'), 0);
      final top = box.top;
      final h = box.height;
      // 4:1 picture in a square: a band across the middle quarter.
      expect(
        r.ink(0.21, top + h * 0.4, 0.59, top + h * 0.6, red: true),
        greaterThan(0.95),
      );
      expect(r.ink(0.2, top, 0.6, top + h * 0.3), 0);
      expect(r.ink(0.2, top + h * 0.7, 0.6, top + h), 0);
      expect(await File(at('out.pdf')).length(), lessThan(200 * 1024));
    });

    test('a large photo is scaled down; a broken file is refused', () async {
      final big = img.encodeJpg(
        img.Image(width: 3200, height: 2400)..clear(img.ColorRgb8(0, 90, 200)),
      );
      final image = await renderer.picture(big);
      expect((image.width, image.height), (1600, 1200));
      await expectLater(
        renderer.picture(Uint8List.fromList(utf8.encode('not a picture'))),
        throwsA(isA<FailureException>()),
      );
    });
  });
}
