// Runs the real OCR engines and PDF code on a device or simulator:
//   flutter test integration_test/ocr_device_test.dart -d <device>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:docusmart/features/ocr/data/ocr_engine.dart';
import 'package:docusmart/features/ocr/data/ocr_repository_impl.dart';
import 'package:docusmart/features/ocr/data/pdf_page_reader.dart';
import 'package:docusmart/features/ocr/data/text_pdf_writer.dart';
import 'package:docusmart/features/ocr/domain/ocr_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Draws [text] in black on white, large, like a clean scan.
Future<File> drawText(String text, String path) async {
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(fontFamily: 'NotoSansTamil', fontSize: 56),
        )
        ..pushStyle(
          ui.TextStyle(
            color: const ui.Color(0xff000000),
            fontFamily: 'NotoSansTamil',
            fontFamilyFallback: const ['Roboto'],
            fontSize: 56,
          ),
        )
        ..addText(text);
  final paragraph = builder.build()
    ..layout(const ui.ParagraphConstraints(width: 1500));
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder)
    ..drawRect(
      const ui.Rect.fromLTWH(0, 0, 1600, 900),
      ui.Paint()..color = const ui.Color(0xffffffff),
    )
    ..drawParagraph(paragraph, const ui.Offset(50, 50));
  final image = await recorder.endRecording().toImage(1600, 900);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  return File(path).writeAsBytes(png!.buffer.asUint8List());
}

String squash(String s) => normalizeOcrText(s).replaceAll(RegExp(r'\s+'), '');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory work;
  late PlatformOcrEngine engine;

  setUpAll(() async {
    work = await (await getTemporaryDirectory()).createTemp('ocr_device_');
    engine = PlatformOcrEngine(
      TessdataInstaller(getApplicationSupportDirectory),
    );
  });

  tearDownAll(() => work.delete(recursive: true));

  testWidgets('English (ML Kit / Vision)', (tester) async {
    final image = await drawText(
      'Electricity bill for March\nTotal amount 1250 rupees',
      p.join(work.path, 'eng.png'),
    );
    final text = await engine.recognize(image.path, OcrLanguage.english);
    // ignore: avoid_print
    print('ENGLISH => $text');
    expect(text.toLowerCase(), contains('electricity'));
    expect(text, contains('1250'));
  });

  testWidgets('Tamil (Tesseract)', (tester) async {
    final image = await drawText(
      'தமிழ் நாடு அரசு\nமின் கட்டணம்',
      p.join(work.path, 'tam.png'),
    );
    final text = await engine.recognize(image.path, OcrLanguage.tamil);
    // ignore: avoid_print
    print('TAMIL => $text');
    final s = squash(text);
    expect(s, contains('தமிழ்'));
    expect(s, contains('கட்டணம்'));
  });

  testWidgets('Tamil + English (Tesseract)', (tester) async {
    // Reliable when each line is in one language (lines that mix both
    // scripts are not; the app tells the user).
    final image = await drawText(
      'Invoice number 42\nமின் கட்டணம் மார்ச்',
      p.join(work.path, 'mixed.png'),
    );
    final text = await engine.recognize(image.path, OcrLanguage.tamilEnglish);
    // ignore: avoid_print
    print('MIXED => $text');
    expect(squash(text), contains('மின்கட்டணம்மார்ச்'));
    expect(text.toLowerCase(), contains('invoice number 42'));
  });

  testWidgets('unreadable image is reported, not a crash', (tester) async {
    final bad = File(p.join(work.path, 'bad.png'))..writeAsStringSync('nope');
    await expectLater(
      engine.recognize(bad.path, OcrLanguage.tamil),
      throwsA(anything),
    );
  });

  testWidgets('Tamil PDF export keeps selectable, correct text', (
    tester,
  ) async {
    const tamil = 'கொண்டு கை பெண் கோவில் ஸ்ரீ க்ஷ';
    final pdf = File(p.join(work.path, 'export.pdf'));
    await FlutterTextPdfWriter().write(
      const [
        OcrPage(pageNumber: 1, text: '$tamil\nInvoice 42'),
        OcrPage(pageNumber: 2, text: 'second page'),
      ],
      pdf,
      title: 'Test',
    );
    final opened = await const PdfiumPageReader().open(pdf.path);
    try {
      expect(opened.pageCount, 2);
      final page1 = await opened.embeddedText(1);
      // ignore: avoid_print
      print('PDF TEXT => $page1');
      expect(squash(page1), contains(squash(tamil)));
      expect(page1, contains('Invoice 42'));
      expect(await opened.embeddedText(2), contains('second page'));
      // The page image renders, and OCR reads the Tamil back from it.
      final png = File(p.join(work.path, 'page1.png'));
      await opened.renderPage(1, png);
      final text = await engine.recognize(png.path, OcrLanguage.tamil);
      // ignore: avoid_print
      print('PDF OCR => $text');
      expect(squash(text), contains('கோவில்'));
    } finally {
      await opened.close();
    }
  });
}
