import 'dart:io';

import 'package:docusmart/features/ocr/data/text_pdf_writer.dart';
import 'package:docusmart/features/ocr/domain/ocr_models.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('text_pdf_');
  });

  tearDown(() async {
    await dir.delete(recursive: true);
  });

  // Fonts must load inside runAsync: the asset channel does not answer in
  // fake time.
  var fontsLoaded = false;
  Future<void> loadFonts() async {
    if (fontsLoaded) return;
    final data = await rootBundle.load(FlutterTextPdfWriter.fontAsset);
    await (FontLoader(
      FlutterTextPdfWriter.fontFamily,
    )..addFont(Future.value(data))).load();
    fontsLoaded = true;
  }

  const tamil = 'கொண்டு கை பெண் கோவில் ஸ்ரீ க்ஷ';

  testWidgets('writes one PDF page per OCR page with the font embedded', (
    tester,
  ) async {
    final out = File('${dir.path}/out.pdf');
    await tester.runAsync(() async {
      await loadFonts();
      await FlutterTextPdfWriter().write(
        const [
          OcrPage(pageNumber: 1, text: '$tamil\nInvoice 2024 total ₹1,250'),
          OcrPage(pageNumber: 2, text: ''),
          OcrPage(pageNumber: 3, text: 'Third page'),
        ],
        out,
        title: 'Receipt',
      );
    });
    final bytes = (await tester.runAsync(out.readAsBytes))!;
    final raw = String.fromCharCodes(bytes);
    expect(raw.startsWith('%PDF-'), isTrue);
    expect(RegExp(r'/Type\s*/Page\b').allMatches(raw).length, 3);
    // The Tamil font is embedded for the invisible, selectable text layer.
    expect(raw, contains('NotoSansTamil'));
    expect(raw, contains('/ToUnicode'));
  });

  testWidgets('continues long text on extra pages', (tester) async {
    final out = File('${dir.path}/long.pdf');
    final text = List.generate(120, (i) => 'Line ${i + 1} $tamil').join('\n');
    await tester.runAsync(() async {
      await loadFonts();
      await FlutterTextPdfWriter().write(
        [OcrPage(pageNumber: 1, text: text)],
        out,
        title: 'Long',
      );
    });
    final raw = String.fromCharCodes((await tester.runAsync(out.readAsBytes))!);
    expect(
      RegExp(r'/Type\s*/Page\b').allMatches(raw).length,
      greaterThanOrEqualTo(3),
    );
  });

  testWidgets('draws Tamil text into the page image', (tester) async {
    final writerPages = await tester.runAsync(() async {
      await loadFonts();
      final out = File('${dir.path}/img.pdf');
      await FlutterTextPdfWriter().write(
        const [OcrPage(pageNumber: 1, text: tamil)],
        out,
        title: 'T',
      );
      return out.length();
    });
    expect(writerPages, greaterThan(1000));
  });
}
