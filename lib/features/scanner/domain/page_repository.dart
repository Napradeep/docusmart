import '../../../core/errors/result.dart';
import '../../../core/utils/cancel_token.dart';
import 'page_models.dart';

/// Captures page images and saves them as a PDF or as images.
abstract interface class PageRepository {
  /// Opens the document scanner (edge detection, crop and perspective
  /// correction happen in the scanner screen). Returns null if the user
  /// cancelled.
  Future<Result<CapturedPages?>> scan();

  /// Lets the user pick images with the system picker. Returns null if the
  /// user cancelled.
  Future<Result<CapturedPages?>> pickImages();

  /// Applies each page's edits and adds the result to the library.
  ///
  /// [name] is the base name without extension. Temporary page images are
  /// deleted after a successful save.
  Future<Result<SavedPages>> save({
    required List<EditablePage> pages,
    required String name,
    required SaveFormat format,
    required PageWorkflow workflow,
    int? folderId,
    CancelToken? cancelToken,
    void Function(SaveProgress progress)? onProgress,
  });

  /// Deletes temporary page images that will not be saved.
  Future<void> discard(Iterable<String> paths);
}
