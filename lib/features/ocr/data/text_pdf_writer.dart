import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';

import '../domain/ocr_models.dart';

/// Writes recognised text to a PDF.
abstract interface class TextPdfWriter {
  /// Each OCR page starts a new PDF page; long pages continue on more pages.
  Future<void> write(List<OcrPage> pages, File output, {required String title});
}

/// Draws the text with Flutter's own text engine, which shapes Tamil
/// correctly (vowel signs, conjuncts), and stores each page as an image.
/// The `pdf` package cannot shape Tamil, so its text would show broken
/// letters. An invisible copy of the text, in the embedded Noto Sans Tamil
/// font, lies over each line so the PDF text can still be selected,
/// copied and searched.
class FlutterTextPdfWriter implements TextPdfWriter {
  FlutterTextPdfWriter({AssetBundle? bundle}) : _bundle = bundle ?? rootBundle;

  final AssetBundle _bundle;

  static const String fontFamily = 'NotoSansTamil';
  static const String fontAsset = 'assets/fonts/NotoSansTamil-Regular.ttf';

  /// Latin text uses the system font (Roboto on Android; on iOS the engine
  /// falls back to the system font by itself).
  static const List<String> fontFallback = ['Roboto'];

  /// A4 in points.
  static const double pageWidth = 595.28;
  static const double pageHeight = 841.89;
  static const double margin = 48;
  static const double fontSize = 12;
  static const double lineHeight = 1.5;

  /// Raster pixels per point (2 = 144 dpi).
  static const double scale = 2;

  @override
  Future<void> write(
    List<OcrPage> pages,
    File output, {
    required String title,
  }) async {
    final fontData = await _bundle.load(fontAsset);
    final rendered = <RenderedTextPage>[];
    for (final page in pages) {
      rendered.addAll(await _renderPage(page.text));
    }
    final job = PdfJob(
      pages: rendered,
      font: fontData.buffer.asUint8List(
        fontData.offsetInBytes,
        fontData.lengthInBytes,
      ),
      title: title,
    );
    final bytes = await Isolate.run(() => assembleTextPdf(job));
    await output.writeAsBytes(bytes, flush: true);
  }

  Future<List<RenderedTextPage>> _renderPage(String text) async {
    const contentWidth = (pageWidth - 2 * margin) * scale;
    const contentHeight = (pageHeight - 2 * margin) * scale;
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              fontFamily: fontFamily,
              fontSize: fontSize * scale,
              height: lineHeight,
              textDirection: ui.TextDirection.ltr,
            ),
          )
          ..pushStyle(
            ui.TextStyle(
              color: const ui.Color(0xff000000),
              fontFamily: fontFamily,
              fontFamilyFallback: fontFallback,
              fontSize: fontSize * scale,
              height: lineHeight,
            ),
          )
          ..addText(text);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: contentWidth));
    try {
      final metrics = paragraph.computeLineMetrics();
      final lines = <_Line>[];
      for (final line in metrics) {
        final top = line.baseline - line.ascent;
        final position = paragraph.getPositionForOffset(
          ui.Offset(1, top + line.height / 2),
        );
        final range = paragraph.getLineBoundary(position);
        lines.add(
          _Line(
            top: line.baseline - line.ascent * lineHeight,
            bottom: line.baseline + line.descent,
            baseline: line.baseline,
            width: line.width,
            text: range.textInside(text).replaceAll('\n', ''),
          ),
        );
      }

      // Split the lines into chunks that each fit on one PDF page.
      final chunks = <List<_Line>>[];
      var current = <_Line>[];
      double? chunkTop;
      for (final line in lines) {
        chunkTop ??= line.top;
        if (current.isNotEmpty && line.bottom - chunkTop > contentHeight) {
          chunks.add(current);
          current = [];
          chunkTop = line.top;
        }
        current.add(line);
      }
      if (current.isNotEmpty || chunks.isEmpty) chunks.add(current);

      final result = <RenderedTextPage>[];
      for (final chunk in chunks) {
        final offsetY = chunk.isEmpty ? 0.0 : chunk.first.top;
        final png = await _rasterize(paragraph, chunk, offsetY);
        result.add(
          RenderedTextPage(
            png: png,
            lines: [
              for (final line in chunk)
                if (line.text.trim().isNotEmpty)
                  TextLine(
                    text: line.text,
                    x: margin,
                    // Baseline measured from the top of the PDF page.
                    baseline: margin + (line.baseline - offsetY) / scale,
                    width: line.width / scale,
                  ),
            ],
          ),
        );
      }
      return result;
    } finally {
      paragraph.dispose();
    }
  }

  Future<Uint8List> _rasterize(
    ui.Paragraph paragraph,
    List<_Line> chunk,
    double offsetY,
  ) async {
    final width = (pageWidth * scale).round();
    final height = (pageHeight * scale).round();
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..drawRect(
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..color = const ui.Color(0xffffffff),
      );
    if (chunk.isNotEmpty) {
      canvas
        ..save()
        ..translate(margin * scale, margin * scale)
        ..clipRect(
          ui.Rect.fromLTRB(
            0,
            0,
            paragraph.width,
            chunk.last.bottom - offsetY + 1,
          ),
        )
        ..drawParagraph(paragraph, ui.Offset(0, -offsetY))
        ..restore();
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Page image could not be encoded');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}

class _Line {
  const _Line({
    required this.top,
    required this.bottom,
    required this.baseline,
    required this.width,
    required this.text,
  });

  final double width;
  final double top;
  final double bottom;
  final double baseline;
  final String text;
}

/// One line of the invisible text layer, in PDF points from the top left.
final class TextLine {
  const TextLine({
    required this.text,
    required this.x,
    required this.baseline,
    required this.width,
  });

  final String text;
  final double x;
  final double baseline;

  /// Width of the drawn line in points; the invisible text is stretched to
  /// it so selections line up with the visible letters.
  final double width;
}

/// A rendered PDF page: a PNG of the whole A4 page plus its text lines.
final class RenderedTextPage {
  const RenderedTextPage({required this.png, required this.lines});

  final Uint8List png;
  final List<TextLine> lines;
}

final class PdfJob {
  const PdfJob({required this.pages, required this.font, required this.title});

  final List<RenderedTextPage> pages;
  final Uint8List font;
  final String title;
}

/// Builds the PDF. Top level so it can run in a background isolate.
Future<Uint8List> assembleTextPdf(PdfJob job) {
  final document = PdfDocument();
  // Registers itself with the document as its /Info dictionary.
  PdfInfo(
    document,
    title: job.title,
    producer: 'DocuSmart',
    creator: 'DocuSmart',
  );
  final font = PdfTtfFont(document, ByteData.sublistView(job.font));
  // Noto Sans Tamil has no Latin letters; the standard Helvetica font
  // (not embedded) carries them in the invisible layer.
  final latin = PdfFont.helvetica(document);
  const format = PdfPageFormat(
    FlutterTextPdfWriter.pageWidth,
    FlutterTextPdfWriter.pageHeight,
  );
  for (final page in job.pages) {
    final decoded = img.decodePng(page.png);
    if (decoded == null) throw StateError('Page image could not be decoded');
    final rgb = decoded
        .convert(numChannels: 3)
        .getBytes(order: img.ChannelOrder.rgb);
    final image = PdfImage(
      document,
      image: rgb,
      width: decoded.width,
      height: decoded.height,
      alpha: false,
    );
    final pdfPage = PdfPage(document, pageFormat: format);
    final graphics = pdfPage.getGraphics()
      ..drawImage(image, 0, 0, format.width, format.height);
    for (final line in page.lines) {
      _drawInvisibleLine(graphics, line, font, latin, format.height);
    }
  }
  return document.save();
}

/// Draws [line] as invisible text, split into runs per font and stretched
/// to the width of the visible line.
void _drawInvisibleLine(
  PdfGraphics graphics,
  TextLine line,
  PdfFont tamil,
  PdfFont latin,
  double pageHeight,
) {
  const size = FlutterTextPdfWriter.fontSize;
  final runs = <(PdfFont, String)>[];
  final buffer = StringBuffer();
  PdfFont? current;
  for (final rune in line.text.runes) {
    final font = tamil.isRuneSupported(rune) || !latin.isRuneSupported(rune)
        ? tamil
        : latin;
    if (current != null && font != current) {
      runs.add((current, buffer.toString()));
      buffer.clear();
    }
    current = font;
    buffer.writeCharCode(rune);
  }
  if (current != null && buffer.isNotEmpty) {
    runs.add((current, buffer.toString()));
  }

  double advance(PdfFont font, String text) =>
      font.stringMetrics(text).advanceWidth * size;
  final natural = runs.fold<double>(0, (sum, r) => sum + advance(r.$1, r.$2));
  final stretch = natural > 0 && line.width > 0 ? line.width / natural : 1.0;

  var x = line.x;
  for (final (font, text) in runs) {
    graphics.drawString(
      font,
      size,
      text,
      x,
      pageHeight - line.baseline,
      mode: PdfTextRenderingMode.invisible,
      scale: stretch,
    );
    x += advance(font, text) * stretch;
  }
}
