import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:pdfrx/pdfrx.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../../pdf_tools/domain/table_extractor.dart';

/// Opens PDFs page by page for text recognition.
abstract interface class PdfPageReader {
  /// Throws [FailureException] for password-protected or damaged PDFs.
  Future<OpenedPdf> open(String path);
}

abstract interface class OpenedPdf {
  int get pageCount;

  /// Text stored in page [pageNumber] (1-based), or an empty string.
  Future<String> embeddedText(int pageNumber);

  /// Words stored in page [pageNumber] (1-based) with their boxes, in
  /// points from the top-left corner. Empty for scanned pages.
  Future<List<WordBox>> words(int pageNumber);

  /// Renders page [pageNumber] (1-based) to a PNG file for OCR.
  Future<void> renderPage(int pageNumber, File output);

  Future<void> close();
}

/// Uses PDFium through pdfrx. Pages are rendered at 300 dpi, capped so the
/// long side is at most [maxSide] pixels.
class PdfiumPageReader implements PdfPageReader {
  const PdfiumPageReader({this.maxSide = 3000});

  final int maxSide;

  @override
  Future<OpenedPdf> open(String path) async {
    await pdfrxFlutterInitialize();
    try {
      final document = await PdfDocument.openFile(path);
      return _PdfiumDocument(document, maxSide);
    } on PdfPasswordException {
      throw const FailureException(
        UnsupportedFileFailure(
          'This PDF is password-protected. Text recognition cannot open it.',
        ),
      );
    } on PdfException {
      throw const FailureException(CorruptedFileFailure());
    }
  }
}

class _PdfiumDocument implements OpenedPdf {
  _PdfiumDocument(this._document, this._maxSide);

  final PdfDocument _document;
  final int _maxSide;

  @override
  int get pageCount => _document.pages.length;

  @override
  Future<String> embeddedText(int pageNumber) async {
    final text = await _document.pages[pageNumber - 1].loadText();
    return text?.fullText ?? '';
  }

  @override
  Future<List<WordBox>> words(int pageNumber) async {
    final page = _document.pages[pageNumber - 1];
    final text = await page.loadText();
    if (text == null) return const [];
    return wordsFromChars(text.fullText, text.charRects, page.height);
  }

  @override
  Future<void> renderPage(int pageNumber, File output) async {
    final page = _document.pages[pageNumber - 1];
    const dpiScale = 300 / 72;
    final longest = math.max(page.width, page.height);
    final scale = math.min(dpiScale, _maxSide / longest);
    final width = (page.width * scale).round();
    final height = (page.height * scale).round();
    final image = await page.render(
      width: width,
      height: height,
      fullWidth: width.toDouble(),
      fullHeight: height.toDouble(),
      backgroundColor: 0xffffffff,
    );
    if (image == null) throw const FailureException(CorruptedFileFailure());
    try {
      final job = (
        pixels: image.pixels,
        width: image.width,
        height: image.height,
      );
      final png = await Isolate.run(() => encodeBgraAsPng(job));
      await output.writeAsBytes(png, flush: true);
    } finally {
      image.dispose();
    }
  }

  @override
  Future<void> close() => _document.dispose();
}

/// Joins characters into words. [rects] are in PDF points with the origin
/// at the bottom-left; the result is measured from the top of a page
/// [pageHeight] points tall. A word ends at white space, at a wide gap
/// (text placed in columns without spaces) or where the line changes.
List<WordBox> wordsFromChars(
  String text,
  List<PdfRect> rects,
  double pageHeight,
) {
  final words = <WordBox>[];
  final buffer = StringBuffer();
  double left = 0, top = 0, right = 0, bottom = 0;
  void flush() {
    if (buffer.isNotEmpty) {
      words.add(WordBox(buffer.toString(), left, top, right, bottom));
      buffer.clear();
    }
  }

  final count = math.min(text.length, rects.length);
  for (var i = 0; i < count; i++) {
    final char = text[i];
    final rect = rects[i];
    if (char.trim().isEmpty || rect.isEmpty) {
      flush();
      continue;
    }
    final charTop = pageHeight - rect.top;
    final charBottom = pageHeight - rect.bottom;
    if (buffer.isNotEmpty) {
      // Boxes hug each glyph: a comma is small and low, so compare with
      // the taller of the word and the character, and use overlap.
      final height = math.max(
        1.0,
        math.max(bottom - top, charBottom - charTop),
      );
      final overlap = math.min(bottom, charBottom) - math.max(top, charTop);
      final sameLine = overlap > -height * 0.2;
      final gap = rect.left - right;
      if (!sameLine || gap > height * 0.6 || gap < -height) flush();
    }
    if (buffer.isEmpty) {
      left = rect.left;
      top = charTop;
      right = rect.right;
      bottom = charBottom;
    } else {
      left = math.min(left, rect.left);
      top = math.min(top, charTop);
      right = math.max(right, rect.right);
      bottom = math.max(bottom, charBottom);
    }
    buffer.write(char);
  }
  flush();
  return words;
}

/// Encodes BGRA8888 pixels as a PNG. Top level so it can run in an isolate.
Uint8List encodeBgraAsPng(({Uint8List pixels, int width, int height}) job) {
  final image = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: job.pixels.buffer,
    bytesOffset: job.pixels.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return img.encodePng(img.grayscale(image), level: 1);
}
