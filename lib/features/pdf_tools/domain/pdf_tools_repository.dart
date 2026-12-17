import '../../../core/errors/result.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../shared/models/library_models.dart';
import 'pdf_tool_models.dart';
import 'table_extractor.dart';

/// PDF page tools. Every tool writes new documents into the library and
/// never changes the original files.
///
/// Long jobs take an optional [CancelToken]. A cancelled job saves nothing
/// and fails with a cancelled failure; work already inside PDFium finishes
/// first, so the job stops at its next step.
abstract interface class PdfToolsRepository {
  /// PDFs in the library, newest first.
  Future<Result<List<Document>>> pdfDocuments();

  /// Page count and password state of a PDF. With [password], checks it.
  Future<Result<PdfInfo>> inspect(int documentId, {String? password});

  /// Combines [documentIds], in order, into a new PDF named [name].
  Future<Result<PdfToolResult>> merge(
    List<int> documentIds,
    String name, {
    CancelToken? cancel,
  });

  /// Saves each range as its own PDF.
  Future<Result<PdfToolResult>> split(
    int documentId,
    List<PageRange> ranges, {
    CancelToken? cancel,
  });

  /// Saves the pages in [pages] (order and rotation) as a new PDF.
  Future<Result<PdfToolResult>> organize(
    int documentId,
    List<PageSpec> pages, {
    CancelToken? cancel,
  });

  /// Saves every page as a JPG.
  Future<Result<PdfToolResult>> toImages(
    int documentId,
    ImageQuality quality, {
    CancelToken? cancel,
  });

  /// Saves a copy without the password.
  Future<Result<PdfToolResult>> unlock(
    int documentId,
    String password, {
    CancelToken? cancel,
  });

  /// Word (.docx) and text files in the library, newest first.
  Future<Result<List<Document>>> wordDocuments();

  /// Saves the text of a PDF (its own text, or recognised text) as .docx.
  Future<Result<PdfToolResult>> pdfToWord(
    int documentId, {
    CancelToken? cancel,
  });

  /// Saves the text of a .docx or .txt file as a PDF.
  Future<Result<PdfToolResult>> wordToPdf(
    int documentId, {
    CancelToken? cancel,
  });

  /// Text of each page (the PDF's own text, else recognised text).
  Future<Result<List<String>>> pageTexts(int documentId);

  /// Saves [text] as a .txt file named [name] next to the PDF.
  Future<Result<PdfToolResult>> saveText(
    int documentId,
    String name,
    String text, {
    CancelToken? cancel,
  });

  /// Saves a smaller copy with pages redrawn as images.
  Future<Result<PdfToolResult>> compress(
    int documentId,
    CompressionLevel level, {
    CancelToken? cancel,
  });

  /// Saves a copy with text stamped across every page.
  Future<Result<PdfToolResult>> watermark(
    int documentId,
    WatermarkOptions options, {
    CancelToken? cancel,
  });

  /// Saves a copy with a number on each page.
  Future<Result<PdfToolResult>> addPageNumbers(
    int documentId,
    PageNumberOptions options, {
    CancelToken? cancel,
  });

  /// Saves a copy with [signature] drawn in [placement].
  Future<Result<PdfToolResult>> sign(
    int documentId,
    Signature signature,
    SignatureInk ink,
    PagePlacement placement, {
    CancelToken? cancel,
  });

  /// Pictures in the library that can be added to a page, newest first.
  Future<Result<List<EditPicture>>> pictures();

  /// Saves a copy with [edits] drawn on its pages, in order.
  Future<Result<PdfToolResult>> edit(
    int documentId,
    List<PdfEdit> edits, {
    CancelToken? cancel,
  });

  /// Rows and columns of each page, for PDF to Excel.
  Future<Result<List<PageTable>>> pageTables(
    int documentId, {
    CancelToken? cancel,
  });

  /// Saves [tables] as an Excel workbook next to the PDF.
  Future<Result<PdfToolResult>> saveExcel(
    int documentId,
    List<PageTable> tables, {
    required bool oneSheet,
    CancelToken? cancel,
  });
}
