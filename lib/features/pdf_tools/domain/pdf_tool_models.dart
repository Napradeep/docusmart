import 'package:equatable/equatable.dart';

/// The PDF tools in the Tools tab.
enum PdfTool {
  merge('merge', 'Merge PDF', 'Combine several PDFs into one.'),
  split('split', 'Split PDF', 'Save pages or page ranges as separate PDFs.'),
  organize(
    'organize',
    'Organize pages',
    'Reorder, rotate and delete pages, then save a copy.',
  ),
  toImages('to-images', 'PDF to JPG', 'Save every page as a JPG image.'),
  unlock(
    'unlock',
    'Unlock PDF',
    'Save a copy without the password, when you know it.',
  ),
  watermark(
    'watermark',
    'Watermark',
    'Stamp text such as DRAFT on every page.',
  ),
  pageNumbers('page-numbers', 'Page numbers', 'Number every page.'),
  sign('sign', 'Sign PDF', 'Draw your signature and place it on a page.'),
  compress('compress', 'Compress PDF', 'Make a smaller copy to share.'),
  toWord('to-word', 'PDF to Word', 'Save the text of a PDF as a .docx file.'),
  fromWord(
    'word-to-pdf',
    'Word to PDF',
    'Save the text of a .docx or .txt as a PDF.',
  ),
  keyPoints(
    'key-points',
    'Key points',
    'Pick out the main sentences, on your phone.',
  ),
  ask('ask', 'Ask the PDF', 'Find the passages that answer a question.'),
  edit('edit', 'Edit PDF', 'Add text, pictures and cover boxes to pages.'),
  toExcel(
    'to-excel',
    'PDF to Excel',
    'Save the tables of a PDF as an .xlsx file.',
  );

  /// Whether the tool starts from Word or text files instead of PDFs.
  bool get usesWordFiles => this == PdfTool.fromWord;

  const PdfTool(this.slug, this.title, this.description);

  final String slug;
  final String title;
  final String description;

  static PdfTool? fromSlug(String? slug) {
    for (final tool in values) {
      if (tool.slug == slug) return tool;
    }
    return null;
  }
}

/// One page of a PDF being reorganised: which page of the source it is
/// (0-based) and how many clockwise quarter turns to add.
final class PageSpec extends Equatable {
  const PageSpec(this.sourceIndex, {this.quarterTurns = 0});

  final int sourceIndex;
  final int quarterTurns;

  PageSpec rotatedClockwise() =>
      PageSpec(sourceIndex, quarterTurns: (quarterTurns + 1) % 4);

  @override
  List<Object?> get props => [sourceIndex, quarterTurns];
}

/// An inclusive range of 1-based page numbers.
final class PageRange extends Equatable {
  const PageRange(this.first, this.last);

  final int first;
  final int last;

  int get length => last - first + 1;

  @override
  String toString() => first == last ? '$first' : '$first-$last';

  @override
  List<Object?> get props => [first, last];
}

/// Why a page range text could not be used.
final class PageRangeError implements Exception {
  const PageRangeError(this.message);

  final String message;

  @override
  String toString() => 'PageRangeError($message)';
}

/// Parses text such as `1-3, 5, 8-10` for a PDF with [pageCount] pages.
/// Throws [PageRangeError] with a message for the user when it is invalid.
List<PageRange> parsePageRanges(String text, int pageCount) {
  final parts = text
      .split(RegExp(r'[,;]'))
      .map((part) => part.trim())
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.isEmpty) {
    throw const PageRangeError('Enter page numbers, for example 1-3, 5.');
  }
  final ranges = <PageRange>[];
  final pattern = RegExp(r'^(\d+)\s*(?:[-–]\s*(\d+))?$');
  for (final part in parts) {
    final match = pattern.firstMatch(part);
    if (match == null) {
      throw PageRangeError('"$part" is not a page or a range like 2-4.');
    }
    final first = int.parse(match.group(1)!);
    final last = int.parse(match.group(2) ?? match.group(1)!);
    if (first < 1 || last < 1) {
      throw const PageRangeError('Page numbers start at 1.');
    }
    if (first > last) {
      throw PageRangeError('"$part" goes backwards. Use $last-$first.');
    }
    if (last > pageCount) {
      throw PageRangeError(
        pageCount == 1
            ? 'This PDF has only 1 page.'
            : 'This PDF has only $pageCount pages.',
      );
    }
    ranges.add(PageRange(first, last));
  }
  return ranges;
}

/// Facts about a PDF needed before running a tool.
final class PdfInfo extends Equatable {
  const PdfInfo({
    required this.documentId,
    required this.name,
    required this.pageCount,
    required this.isEncrypted,
    required this.path,
  });

  final int documentId;
  final String name;

  /// Absolute path inside app storage, for page thumbnails.
  final String path;

  /// Zero when the PDF needs a password that was not given.
  final int pageCount;
  final bool isEncrypted;

  @override
  List<Object?> get props => [documentId, name, pageCount, isEncrypted, path];
}

/// Image quality for PDF to JPG.
enum ImageQuality {
  standard('Standard', 150),
  high('High', 300);

  const ImageQuality(this.label, this.dpi);

  final String label;
  final int dpi;
}

/// The documents a tool created.
final class PdfToolResult extends Equatable {
  const PdfToolResult(this.documentIds, this.message);

  final List<int> documentIds;
  final String message;

  @override
  List<Object?> get props => [documentIds, message];
}

// ------------------------------------------------------------ Watermark

enum WatermarkColor {
  grey('Grey', 0xFF5F6368),
  red('Red', 0xFFC62828),
  blue('Blue', 0xFF1E4FD8);

  const WatermarkColor(this.label, this.argb);

  final String label;
  final int argb;
}

enum WatermarkSize {
  small('Small', 0.45),
  medium('Medium', 0.7),
  large('Large', 0.9);

  const WatermarkSize(this.label, this.pageFraction);

  final String label;

  /// Share of the page the watermark may cover.
  final double pageFraction;
}

final class WatermarkOptions extends Equatable {
  const WatermarkOptions({
    this.text = 'CONFIDENTIAL',
    this.color = WatermarkColor.grey,
    this.opacity = 0.3,
    this.size = WatermarkSize.medium,
    this.diagonal = true,
  });

  static const maxLength = 40;
  static const minOpacity = 0.1;
  static const maxOpacity = 0.6;

  final String text;
  final WatermarkColor color;

  /// 0.1 (faint) to 0.6 (strong).
  final double opacity;
  final WatermarkSize size;

  /// Corner to corner; otherwise straight across the middle.
  final bool diagonal;

  WatermarkOptions copyWith({
    String? text,
    WatermarkColor? color,
    double? opacity,
    WatermarkSize? size,
    bool? diagonal,
  }) {
    return WatermarkOptions(
      text: text ?? this.text,
      color: color ?? this.color,
      opacity: opacity ?? this.opacity,
      size: size ?? this.size,
      diagonal: diagonal ?? this.diagonal,
    );
  }

  /// A message for the user when the options cannot be used, else null.
  String? get problem {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return 'Enter the watermark text.';
    if (trimmed.length > maxLength) {
      return 'Use at most $maxLength characters.';
    }
    return null;
  }

  @override
  List<Object?> get props => [text, color, opacity, size, diagonal];
}

// --------------------------------------------------------- Page numbers

enum PageNumberPosition {
  bottomCenter('Bottom centre', top: false, align: 0),
  bottomRight('Bottom right', top: false, align: 1),
  bottomLeft('Bottom left', top: false, align: -1),
  topCenter('Top centre', top: true, align: 0),
  topRight('Top right', top: true, align: 1),
  topLeft('Top left', top: true, align: -1);

  const PageNumberPosition(
    this.label, {
    required this.top,
    required this.align,
  });

  final String label;
  final bool top;

  /// -1 left, 0 centre, 1 right.
  final int align;
}

enum PageNumberFormat {
  number('1'),
  pageOfTotal('Page 1 of 9'),
  ofTotal('1 / 9');

  const PageNumberFormat(this.example);

  final String example;

  String format(int page, int total) => switch (this) {
    PageNumberFormat.number => '$page',
    PageNumberFormat.pageOfTotal => 'Page $page of $total',
    PageNumberFormat.ofTotal => '$page / $total',
  };
}

final class PageNumberOptions extends Equatable {
  const PageNumberOptions({
    this.position = PageNumberPosition.bottomCenter,
    this.format = PageNumberFormat.number,
    this.startAt = 1,
    this.skipFirstPage = false,
  });

  static const maxStart = 9999;

  final PageNumberPosition position;
  final PageNumberFormat format;

  /// The number printed on the first numbered page.
  final int startAt;

  /// Leaves a cover page without a number; numbering starts on page 2.
  final bool skipFirstPage;

  PageNumberOptions copyWith({
    PageNumberPosition? position,
    PageNumberFormat? format,
    int? startAt,
    bool? skipFirstPage,
  }) {
    return PageNumberOptions(
      position: position ?? this.position,
      format: format ?? this.format,
      startAt: startAt ?? this.startAt,
      skipFirstPage: skipFirstPage ?? this.skipFirstPage,
    );
  }

  /// The label for each page (0-based), or null for no number.
  List<String?> labels(int pageCount) {
    final first = skipFirstPage ? 1 : 0;
    final total = startAt + (pageCount - first) - 1;
    return [
      for (var i = 0; i < pageCount; i++)
        i < first ? null : format.format(startAt + i - first, total),
    ];
  }

  @override
  List<Object?> get props => [position, format, startAt, skipFirstPage];
}

// ------------------------------------------------------------ Signature

/// A point of a drawn stroke, in the drawing pad's logical pixels.
typedef StrokePoint = ({double x, double y});

/// A hand-drawn signature: strokes of points.
final class Signature extends Equatable {
  const Signature(this.strokes);

  final List<List<StrokePoint>> strokes;

  bool get isEmpty => strokes.every((s) => s.isEmpty);

  /// Bounding box of all points, or null when empty.
  ({double left, double top, double width, double height})? get bounds {
    double? minX, minY, maxX, maxY;
    for (final stroke in strokes) {
      for (final pt in stroke) {
        minX = minX == null || pt.x < minX ? pt.x : minX;
        minY = minY == null || pt.y < minY ? pt.y : minY;
        maxX = maxX == null || pt.x > maxX ? pt.x : maxX;
        maxY = maxY == null || pt.y > maxY ? pt.y : maxY;
      }
    }
    if (minX == null || minY == null || maxX == null || maxY == null) {
      return null;
    }
    return (left: minX, top: minY, width: maxX - minX, height: maxY - minY);
  }

  @override
  List<Object?> get props => [strokes];
}

enum SignatureInk {
  black('Black', 0xFF111111),
  blue('Blue', 0xFF1A3FB0);

  const SignatureInk(this.label, this.argb);

  final String label;
  final int argb;
}

/// A box on one page (a signature, or an Edit PDF item), as fractions of
/// the page as it is shown
/// (rotation applied): [left] and [top] from the top-left corner.
final class PagePlacement extends Equatable {
  const PagePlacement({
    required this.pageIndex,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
  });

  final int pageIndex;
  final double left;
  final double top;
  final double width;
  final double height;

  /// True when the box lies on the page.
  bool get isValid =>
      width > 0 &&
      height > 0 &&
      left >= -0.0001 &&
      top >= -0.0001 &&
      left + width <= 1.0001 &&
      top + height <= 1.0001;

  @override
  List<Object?> get props => [pageIndex, left, top, width, height];
}

// ------------------------------------------------------------- Compress

/// How hard to compress. Pages are redrawn as JPG images at [dpi].
enum CompressionLevel {
  strong('Smallest', 'Good for reading on a phone', 72, 50),
  balanced('Balanced', 'Good for sharing and most printing', 110, 62),
  light('Light', 'Close to the original quality', 150, 75);

  const CompressionLevel(this.label, this.description, this.dpi, this.quality);

  final String label;
  final String description;
  final int dpi;

  /// JPG quality, 1 to 100.
  final int quality;
}

// ------------------------------------------------------------- Edit PDF

/// Colours for text added with Edit PDF.
enum EditTextColor {
  black('Black', 0xFF111111),
  blue('Blue', 0xFF1A3FB0),
  red('Red', 0xFFC62828);

  const EditTextColor(this.label, this.argb);

  final String label;
  final int argb;
}

/// Colours for cover boxes.
enum CoverColor {
  white('White', 0xFFFFFFFF),
  black('Black', 0xFF000000);

  const CoverColor(this.label, this.argb);

  final String label;
  final int argb;
}

/// Something added to a page with Edit PDF.
sealed class PdfEdit extends Equatable {
  const PdfEdit(this.placement);

  final PagePlacement placement;

  /// The most items saved at once; each picture is held in memory.
  static const maxItems = 20;
}

/// Text in a box. It is drawn as a picture, so any script is shaped
/// correctly; the box keeps the text's shape.
final class TextEdit extends PdfEdit {
  const TextEdit(
    super.placement, {
    required this.text,
    this.color = EditTextColor.black,
    this.bold = false,
  });

  final String text;
  final EditTextColor color;
  final bool bold;

  /// Space around the text, as a share of the font size, both on screen
  /// and in the saved picture, so the two have the same shape.
  static const padding = 0.15;

  /// Longest text allowed in one box.
  static const maxLength = 300;

  @override
  List<Object?> get props => [placement, text, color, bold];
}

/// A picture from the library.
final class PictureEdit extends PdfEdit {
  const PictureEdit(super.placement, {required this.documentId});

  final int documentId;

  @override
  List<Object?> get props => [placement, documentId];
}

/// A filled box that hides what is under it on the page. The hidden
/// content is still in the file: it is not a secure redaction.
final class CoverEdit extends PdfEdit {
  const CoverEdit(super.placement, {this.color = CoverColor.white});

  final CoverColor color;

  @override
  List<Object?> get props => [placement, color];
}

/// A picture in the library that can be added to a page.
final class EditPicture extends Equatable {
  const EditPicture({
    required this.documentId,
    required this.name,
    required this.path,
  });

  final int documentId;
  final String name;

  /// Absolute path inside app storage, for thumbnails.
  final String path;

  @override
  List<Object?> get props => [documentId, name, path];
}
