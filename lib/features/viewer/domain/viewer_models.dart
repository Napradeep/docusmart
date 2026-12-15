import 'dart:io';

import 'package:equatable/equatable.dart';

import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';

/// Which built-in viewer can show a document.
enum ViewerKind {
  pdf,
  image,
  text,

  /// Office files and everything else: details and "Open with another app".
  external;

  static const Set<String> imageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
  };

  static const Set<String> textExtensions = {
    'txt',
    'md',
    'json',
    'xml',
    'log',
    'csv',
  };

  /// Decides by extension first, then by detected category.
  static ViewerKind of(Document doc) {
    final ext = doc.extension.toLowerCase();
    if (ext == 'pdf' || doc.fileType == DocumentFileType.pdf) return pdf;
    if (imageExtensions.contains(ext)) return image;
    if (textExtensions.contains(ext)) return text;
    if (ext.isEmpty && doc.mimeType == 'text/plain') return text;
    return external;
  }
}

/// A document ready to be shown.
final class ViewerDocument extends Equatable {
  const ViewerDocument({
    required this.document,
    required this.file,
    required this.kind,
  });

  final Document document;
  final File file;
  final ViewerKind kind;

  @override
  List<Object?> get props => [document, file.path, kind];
}

final class PdfBookmark extends Equatable {
  const PdfBookmark({
    required this.id,
    required this.pageNumber,
    required this.createdAt,
    this.label,
  });

  final int id;

  /// 1-based page number.
  final int pageNumber;
  final String? label;
  final DateTime createdAt;

  @override
  List<Object?> get props => [id, pageNumber, label, createdAt];
}

/// One loaded piece of a text file.
final class TextChunk extends Equatable {
  const TextChunk({required this.lines, required this.isLast});

  final List<String> lines;
  final bool isLast;

  @override
  List<Object?> get props => [lines, isLast];
}
