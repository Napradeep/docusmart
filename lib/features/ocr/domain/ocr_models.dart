import 'package:equatable/equatable.dart';

import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';

/// Languages offered for recognition. [code] is the Tesseract language
/// string and is stored in `ocr_pages.language`.
enum OcrLanguage {
  english('eng', 'English'),
  tamil('tam', 'Tamil'),
  tamilEnglish('tam+eng', 'Tamil + English');

  const OcrLanguage(this.code, this.label);

  final String code;
  final String label;

  /// Whether the text may contain Tamil script.
  bool get mayContainTamil => this != OcrLanguage.english;

  static OcrLanguage fromCode(String? code) => OcrLanguage.values.firstWhere(
    (l) => l.code == code,
    orElse: () => OcrLanguage.english,
  );
}

/// Recognised text of one page. Pages are numbered from 1.
final class OcrPage extends Equatable {
  const OcrPage({
    required this.pageNumber,
    required this.text,
    this.fromEmbeddedText = false,
  });

  final int pageNumber;
  final String text;

  /// True when the text was read from the PDF itself instead of OCR.
  final bool fromEmbeddedText;

  OcrPage copyWith({String? text}) => OcrPage(
    pageNumber: pageNumber,
    text: text ?? this.text,
    fromEmbeddedText: fromEmbeddedText,
  );

  @override
  List<Object?> get props => [pageNumber, text, fromEmbeddedText];
}

/// What to recognise.
sealed class OcrSource extends Equatable {
  const OcrSource();
}

/// Temporary images (from the camera or the picker), in page order.
/// They are owned by the OCR session and deleted when it ends.
final class OcrImagesSource extends OcrSource {
  const OcrImagesSource(this.paths);

  final List<String> paths;

  @override
  List<Object?> get props => [paths];
}

/// A PDF or image document from the library.
final class OcrDocumentSource extends OcrSource {
  const OcrDocumentSource(this.documentId);

  final int documentId;

  @override
  List<Object?> get props => [documentId];
}

/// A library document that can be recognised, plus any text saved for it.
final class OcrDocumentInfo extends Equatable {
  const OcrDocumentInfo({
    required this.documentId,
    required this.name,
    required this.savedPages,
    this.savedLanguage,
  });

  final int documentId;
  final String name;
  final List<OcrPage> savedPages;
  final OcrLanguage? savedLanguage;

  @override
  List<Object?> get props => [documentId, name, savedPages, savedLanguage];
}

/// Progress of a recognition run: [done] of [total] pages.
final class OcrProgress extends Equatable {
  const OcrProgress(this.done, this.total);

  final int done;
  final int total;

  double get fraction => total == 0 ? 0 : done / total;

  @override
  List<Object?> get props => [done, total];
}

enum OcrExportFormat {
  txt('TXT'),
  pdf('PDF');

  const OcrExportFormat(this.label);

  final String label;
}

/// Text for copying and TXT export. Pages are marked when there are
/// several, so page numbers are kept.
String ocrPlainText(List<OcrPage> pages) {
  if (pages.length == 1) return '${pages.single.text.trim()}\n';
  final buffer = StringBuffer();
  for (final page in pages) {
    if (buffer.isNotEmpty) buffer.writeln();
    buffer
      ..writeln('--- Page ${page.pageNumber} ---')
      ..writeln(page.text.trim());
  }
  return buffer.toString();
}

extension OcrDocumentX on Document {
  /// Whether text can be recognised in this document (PDFs and images).
  bool get supportsOcr =>
      fileType == DocumentFileType.pdf || fileType == DocumentFileType.image;
}
