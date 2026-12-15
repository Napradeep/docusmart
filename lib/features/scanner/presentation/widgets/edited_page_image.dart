import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../shared/extensions/context_extensions.dart';
import '../../domain/page_edit.dart';

/// A page image with its rotation and colour edits, drawn on the GPU.
/// The saved file uses the same colour matrix, so this is an exact preview.
class EditedPageImage extends StatelessWidget {
  const EditedPageImage({
    super.key,
    required this.path,
    required this.edit,
    this.decodeWidth = 480,
  });

  final String path;
  final PageEdit edit;

  /// Decoded width in pixels; keeps thumbnails light on memory.
  final int decodeWidth;

  @override
  Widget build(BuildContext context) {
    Widget image = Image(
      image: ResizeImage(FileImage(File(path)), width: decodeWidth),
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (context, error, stackTrace) => Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: context.colors.onSurfaceVariant,
        ),
      ),
    );
    if (edit.hasColorChanges) {
      image = ColorFiltered(
        colorFilter: ColorFilter.matrix(edit.colorMatrix),
        child: image,
      );
    }
    return RotatedBox(quarterTurns: edit.quarterTurns, child: image);
  }
}

extension PageFilterLabel on PageFilter {
  String get label => switch (this) {
    PageFilter.original => 'Original',
    PageFilter.grayscale => 'Grayscale',
    PageFilter.blackWhite => 'Black & white',
    PageFilter.enhanced => 'Enhance colour',
  };
}
