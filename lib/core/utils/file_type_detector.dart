import 'package:mime/mime.dart';

import '../../shared/models/document_enums.dart';

/// Result of [FileTypeDetector.detect].
final class DetectedFileType {
  const DetectedFileType(this.mimeType, this.fileType);

  final String mimeType;
  final DocumentFileType fileType;
}

/// Detects MIME type and category from the extension, falling back to the
/// file's first bytes when the extension is missing or unknown.
///
/// The extension wins over content sniffing on purpose: DOCX, XLSX and PPTX
/// files are ZIP archives inside, so sniffing alone would call them ZIPs.
abstract final class FileTypeDetector {
  static const String fallbackMime = 'application/octet-stream';

  static const Map<String, DocumentFileType> _byExtension = {
    'pdf': DocumentFileType.pdf,
    'doc': DocumentFileType.word,
    'docx': DocumentFileType.word,
    'rtf': DocumentFileType.word,
    'odt': DocumentFileType.word,
    'xls': DocumentFileType.excel,
    'xlsx': DocumentFileType.excel,
    'ods': DocumentFileType.excel,
    'ppt': DocumentFileType.powerPoint,
    'pptx': DocumentFileType.powerPoint,
    'odp': DocumentFileType.powerPoint,
    'txt': DocumentFileType.text,
    'md': DocumentFileType.text,
    'json': DocumentFileType.text,
    'xml': DocumentFileType.text,
    'log': DocumentFileType.text,
    'csv': DocumentFileType.text,
    'zip': DocumentFileType.archive,
    'rar': DocumentFileType.archive,
    '7z': DocumentFileType.archive,
    'tar': DocumentFileType.archive,
    'gz': DocumentFileType.archive,
    'tgz': DocumentFileType.archive,
    'bz2': DocumentFileType.archive,
    'xz': DocumentFileType.archive,
  };

  // MIME types the mime package does not know or reports differently.
  static const Map<String, String> _extraMime = {
    'md': 'text/markdown',
    'log': 'text/plain',
    'heic': 'image/heic',
    'heif': 'image/heif',
    '7z': 'application/x-7z-compressed',
    'rar': 'application/vnd.rar',
  };

  /// [extension] is lower-case without the dot (may be empty);
  /// [header] holds the first bytes of the file (may be empty).
  static DetectedFileType detect(String extension, List<int> header) {
    final ext = extension.toLowerCase();
    var mime = ext.isEmpty
        ? null
        : (_extraMime[ext] ?? lookupMimeType('f.$ext'));
    if (mime == null && header.isNotEmpty) {
      mime = lookupMimeType('', headerBytes: header);
    }
    mime ??= fallbackMime;
    return DetectedFileType(mime, _byExtension[ext] ?? _categoryOfMime(mime));
  }

  static DocumentFileType _categoryOfMime(String mime) {
    if (mime == 'application/pdf') return DocumentFileType.pdf;
    if (mime.startsWith('image/')) return DocumentFileType.image;
    if (mime.startsWith('audio/')) return DocumentFileType.audio;
    if (mime.startsWith('video/')) return DocumentFileType.video;
    if (mime.startsWith('text/')) return DocumentFileType.text;
    if (mime.contains('wordprocessing') || mime == 'application/msword') {
      return DocumentFileType.word;
    }
    if (mime.contains('spreadsheet') || mime.contains('ms-excel')) {
      return DocumentFileType.excel;
    }
    if (mime.contains('presentation') || mime.contains('ms-powerpoint')) {
      return DocumentFileType.powerPoint;
    }
    if (mime.contains('zip') ||
        mime.contains('compressed') ||
        mime.contains('tar')) {
      return DocumentFileType.archive;
    }
    return DocumentFileType.other;
  }
}
