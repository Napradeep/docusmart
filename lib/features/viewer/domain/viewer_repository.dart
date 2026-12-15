import '../../../core/errors/result.dart';
import 'viewer_models.dart';

abstract interface class ViewerRepository {
  /// Loads a document for viewing and records that it was opened.
  /// Fails with NotFound for missing or recycled documents, and with
  /// MissingFile when the stored file is gone.
  Future<Result<ViewerDocument>> open(int documentId);

  /// Remembers the page to resume from (1-based). Does not refresh lists.
  Future<void> saveLastPage(int documentId, int pageNumber);

  Future<void> savePageCount(int documentId, int pageCount);

  Future<Result<List<PdfBookmark>>> bookmarks(int documentId);

  Future<Result<void>> addBookmark(int documentId, int pageNumber);

  Future<Result<void>> removeBookmark(int documentId, int pageNumber);
}
