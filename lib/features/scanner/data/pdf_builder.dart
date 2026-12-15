import 'dart:io';
import 'dart:isolate';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Builds a PDF with one JPEG per page.
abstract interface class PdfBuilder {
  Future<void> build(List<String> jpegPaths, File output, {String? title});
}

/// Each page is sized to its image: the short side is A4 width (210 mm),
/// so pages keep their shape and print well. Runs in a background isolate.
class ImagePdfBuilder implements PdfBuilder {
  const ImagePdfBuilder();

  @override
  Future<void> build(List<String> jpegPaths, File output, {String? title}) {
    final outPath = output.path;
    return Isolate.run(() => buildImagePdf(jpegPaths, outPath, title: title));
  }
}

/// A4 width in PDF points.
const double shortSidePoints = 595.28;

Future<void> buildImagePdf(
  List<String> jpegPaths,
  String outputPath, {
  String? title,
}) async {
  final doc = pw.Document(title: title, creator: 'DocuSmart', compress: true);
  for (final path in jpegPaths) {
    final image = pw.MemoryImage(await File(path).readAsBytes());
    final w = (image.width ?? 1).toDouble();
    final h = (image.height ?? 1).toDouble();
    final format = w <= h
        ? PdfPageFormat(shortSidePoints, shortSidePoints * h / w)
        : PdfPageFormat(shortSidePoints * w / h, shortSidePoints);
    doc.addPage(
      pw.Page(
        pageFormat: format,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(image, fit: pw.BoxFit.fill),
      ),
    );
  }
  await File(outputPath).writeAsBytes(await doc.save(), flush: true);
}
