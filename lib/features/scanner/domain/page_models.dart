import 'package:equatable/equatable.dart';

import 'page_edit.dart';

/// Where a set of pages comes from, which decides defaults when saving.
enum PageWorkflow {
  /// Camera scan; saved to Scanned, as PDF or images.
  scan,

  /// Images picked from the device; saved to Converted, as PDF.
  imagesToPdf,

  /// Camera scan or picked images whose text is recognised; nothing is
  /// added to the library unless the text is exported.
  ocr,
}

enum SaveFormat { pdf, images }

/// A page waiting to be saved: a temporary image plus its edits.
final class EditablePage extends Equatable {
  const EditablePage({
    required this.id,
    required this.path,
    this.edit = const PageEdit(),
  });

  /// Stable id for list keys while pages are reordered.
  final int id;

  /// Temporary image file owned by the editor session.
  final String path;
  final PageEdit edit;

  EditablePage copyWith({PageEdit? edit}) =>
      EditablePage(id: id, path: path, edit: edit ?? this.edit);

  @override
  List<Object?> get props => [id, path, edit];
}

/// Images brought in by a scan or a pick.
final class CapturedPages extends Equatable {
  const CapturedPages({required this.paths, this.skipped = 0});

  /// Temporary image files, in page order.
  final List<String> paths;

  /// Files that were not usable images.
  final int skipped;

  @override
  List<Object?> get props => [paths, skipped];
}

/// What a save produced.
final class SavedPages extends Equatable {
  const SavedPages({required this.documentIds, required this.format});

  final List<int> documentIds;
  final SaveFormat format;

  @override
  List<Object?> get props => [documentIds, format];
}

/// Save progress: [done] of [total] steps.
final class SaveProgress extends Equatable {
  const SaveProgress(this.done, this.total);

  final int done;
  final int total;

  double get fraction => total == 0 ? 0 : done / total;

  @override
  List<Object?> get props => [done, total];
}
