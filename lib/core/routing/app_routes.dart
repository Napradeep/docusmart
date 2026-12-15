/// Route paths. Use these constants and helpers; never type paths inline.
abstract final class AppRoutes {
  static const String home = '/home';
  static const String files = '/files';
  static const String scanner = '/scanner';
  static const String tools = '/tools';
  static const String settings = '/settings';

  static const String recycleBin = '/files/recycle-bin';
  static const String folderPicker = '/pick-folder';
  static const String pageEditor = '/pages';

  /// Text recognition for captured images (passed as route `extra`).
  static const String ocrImages = '/ocr';
  static const String search = '/search';
  static const String vault = '/vault';
  static const String backup = '/backup';
  static const String storage = '/storage';

  /// A PDF tool, by [PdfTool.slug].
  static String pdfTool(String slug) => '/pdf-tools/$slug';

  static String vaultItem(int id) => '/vault/item/$id';

  static String folder(int id) => '/files/folder/$id';

  static String document(int id) => '/document/$id';

  /// Opens the viewer, optionally at [page] (1-based).
  static String viewer(int id, {int? page}) =>
      page == null ? '/viewer/$id' : '/viewer/$id?page=$page';

  static String ocrDocument(int id) => '/ocr/document/$id';
}
