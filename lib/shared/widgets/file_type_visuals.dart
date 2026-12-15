import 'package:flutter/material.dart';

import '../models/document_enums.dart';

/// Icon, colour and label for each file category.
extension DocumentFileTypeVisuals on DocumentFileType {
  String get label => switch (this) {
    DocumentFileType.pdf => 'PDF',
    DocumentFileType.word => 'Word',
    DocumentFileType.excel => 'Excel',
    DocumentFileType.powerPoint => 'PowerPoint',
    DocumentFileType.image => 'Image',
    DocumentFileType.text => 'Text',
    DocumentFileType.audio => 'Audio',
    DocumentFileType.video => 'Video',
    DocumentFileType.archive => 'Archive',
    DocumentFileType.other => 'Other',
  };

  IconData get icon => switch (this) {
    DocumentFileType.pdf => Icons.picture_as_pdf_outlined,
    DocumentFileType.word => Icons.description_outlined,
    DocumentFileType.excel => Icons.table_chart_outlined,
    DocumentFileType.powerPoint => Icons.slideshow_outlined,
    DocumentFileType.image => Icons.image_outlined,
    DocumentFileType.text => Icons.article_outlined,
    DocumentFileType.audio => Icons.audio_file_outlined,
    DocumentFileType.video => Icons.video_file_outlined,
    DocumentFileType.archive => Icons.folder_zip_outlined,
    DocumentFileType.other => Icons.insert_drive_file_outlined,
  };

  /// Accent colour; adjusted for dark mode by [colorFor].
  Color get _baseColor => switch (this) {
    DocumentFileType.pdf => const Color(0xFFD93025),
    DocumentFileType.word => const Color(0xFF2B579A),
    DocumentFileType.excel => const Color(0xFF217346),
    DocumentFileType.powerPoint => const Color(0xFFC43E1C),
    DocumentFileType.image => const Color(0xFF8E24AA),
    DocumentFileType.text => const Color(0xFF546E7A),
    DocumentFileType.audio => const Color(0xFFEF6C00),
    DocumentFileType.video => const Color(0xFF00838F),
    DocumentFileType.archive => const Color(0xFF6D4C41),
    DocumentFileType.other => const Color(0xFF757575),
  };

  Color colorFor(Brightness brightness) => brightness == Brightness.dark
      ? Color.lerp(_baseColor, Colors.white, 0.35)!
      : _baseColor;
}
