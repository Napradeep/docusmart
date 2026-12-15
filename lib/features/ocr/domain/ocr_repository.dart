import '../../../core/errors/result.dart';
import '../../../core/utils/cancel_token.dart';
import 'ocr_models.dart';

abstract interface class OcrRepository {
  /// Name and saved text of a library document. Fails with NotFound for
  /// missing or recycled documents and Unsupported for types other than
  /// PDF and images.
  Future<Result<OcrDocumentInfo>> documentInfo(int documentId);

  /// Recognises every page of [source], in order. PDF pages that already
  /// contain text use that text instead of OCR.
  Future<Result<List<OcrPage>>> recognize({
    required OcrSource source,
    required OcrLanguage language,
    CancelToken? cancelToken,
    void Function(OcrProgress progress)? onProgress,
  });

  /// Saves [pages] as the searchable text of [documentId], replacing any
  /// earlier text.
  Future<Result<void>> saveText({
    required int documentId,
    required List<OcrPage> pages,
    required OcrLanguage language,
  });

  /// Writes [pages] to a new TXT or PDF document in the library (Exports)
  /// and returns its id. The text is saved with it, so it is searchable.
  Future<Result<int>> export({
    required List<OcrPage> pages,
    required String name,
    required OcrExportFormat format,
    required OcrLanguage language,
  });

  /// Deletes temporary images owned by an OCR session.
  Future<void> discardImages(List<String> paths);
}
