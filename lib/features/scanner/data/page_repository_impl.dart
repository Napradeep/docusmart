import 'dart:io';

import 'package:path/path.dart' as p;

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../core/utils/file_name_utils.dart';
import '../../../shared/models/document_enums.dart';
import '../../files/data/file_picker_service.dart';
import '../../files/domain/file_models.dart';
import '../../files/domain/file_repository.dart';
import '../domain/page_models.dart';
import '../domain/page_repository.dart';
import 'document_scanner_service.dart';
import 'page_renderer.dart';
import 'pdf_builder.dart';

class PageRepositoryImpl implements PageRepository {
  PageRepositoryImpl({
    required this._files,
    required this._storage,
    required this._scanner,
    required this._picker,
    required this._renderer,
    required this._pdfBuilder,
    required this._errors,
    required this._logger,
  });

  /// Largest number of pages in one scan or document.
  static const int maxPages = 100;

  final FileRepository _files;
  final AppStorageService _storage;
  final DocumentScannerService _scanner;
  final FilePickerService _picker;
  final PageRenderer _renderer;
  final PdfBuilder _pdfBuilder;
  final ErrorMapper _errors;
  final AppLogger _logger;

  @override
  Future<Result<CapturedPages?>> scan() => _errors.guard('scanPages', () async {
    final paths = await _scanner.scan(maxPages: maxPages);
    if (paths == null || paths.isEmpty) return null;
    final dir = await _storage.createTempSubdir('pages');
    final kept = <String>[];
    var skipped = 0;
    for (final (i, path) in paths.indexed) {
      final source = File(path);
      try {
        final target = File(
          p.join(dir.path, 'scan_${i}_${_storage.newStorageFileName('jpg')}'),
        );
        await source.copy(target.path);
        kept.add(target.path);
      } on FileSystemException catch (error) {
        skipped++;
        _logger.warning('A scanned page could not be kept', error: error);
      } finally {
        // The scanner's copies live in a shared cache; remove them now.
        await _deleteQuietly(source);
      }
    }
    if (kept.isEmpty) throw const UnreadableImageException();
    return CapturedPages(paths: kept, skipped: skipped);
  });

  @override
  Future<Result<CapturedPages?>>
  pickImages() => _errors.guard('pickImages', () async {
    try {
      final sources = await _picker.pickImages();
      if (sources.isEmpty) return null;
      final dir = await _storage.createTempSubdir('pages');
      final kept = <String>[];
      var skipped = 0;
      for (final (i, source) in sources.take(maxPages).indexed) {
        final ext = FileNameUtils.extensionOf(source.name);
        final target = File(
          p.join(
            dir.path,
            'pick_${i}_${_storage.newStorageFileName(ext.isEmpty ? 'img' : ext)}',
          ),
        );
        try {
          final sink = target.openWrite();
          try {
            await sink.addStream(source.openRead());
          } finally {
            await sink.close();
          }
          if (await _renderer.canRead(target.path)) {
            kept.add(target.path);
          } else {
            skipped++;
            await _deleteQuietly(target);
          }
        } on Object catch (error) {
          skipped++;
          await _deleteQuietly(target);
          _logger.warning('A picked image could not be read', error: error);
        }
      }
      skipped += sources.length > maxPages ? sources.length - maxPages : 0;
      if (kept.isEmpty) {
        await _deleteQuietly(dir);
        throw const UnreadableImageException();
      }
      return CapturedPages(paths: kept, skipped: skipped);
    } finally {
      await _clearPickerCache();
    }
  });

  @override
  Future<Result<SavedPages>> save({
    required List<EditablePage> pages,
    required String name,
    required SaveFormat format,
    required PageWorkflow workflow,
    int? folderId,
    CancelToken? cancelToken,
    void Function(SaveProgress progress)? onProgress,
  }) => _errors.guard('savePages', () async {
    if (pages.isEmpty) {
      throw const InvalidInputException('Add at least one page.');
    }
    final baseName = FileNameUtils.sanitize(name);
    if (baseName.isEmpty) {
      throw const InvalidInputException('Enter a name.');
    }
    // Steps: one per page, one for the PDF, one for adding to the library.
    final total = pages.length + (format == SaveFormat.pdf ? 1 : 0) + 1;
    var done = 0;
    void step() => onProgress?.call(SaveProgress(++done, total));

    final work = await _storage.createTempSubdir('save');
    try {
      final rendered = <String>[];
      for (final (i, page) in pages.indexed) {
        cancelToken?.throwIfCancelled();
        final out = File(p.join(work.path, 'page_${i + 1}.jpg'));
        await _renderer.render(page.path, page.edit, out);
        rendered.add(out.path);
        step();
      }
      cancelToken?.throwIfCancelled();

      final List<ImportSource> sources;
      if (format == SaveFormat.pdf) {
        final pdf = File(p.join(work.path, 'document.pdf'));
        await _pdfBuilder.build(rendered, pdf, title: baseName);
        step();
        sources = [ImportSource(name: '$baseName.pdf', openRead: pdf.openRead)];
      } else {
        sources = [
          for (final (i, path) in rendered.indexed)
            ImportSource(
              name: rendered.length == 1
                  ? '$baseName.jpg'
                  : '$baseName - page ${i + 1}.jpg',
              openRead: File(path).openRead,
            ),
        ];
      }
      cancelToken?.throwIfCancelled();

      final staged = _unwrap(
        await _files.stageImport(sources, cancelToken: cancelToken),
      );
      final result = _unwrap(
        await _files.commitImport(
          staged.items,
          folderId: folderId,
          // A scan identical to an earlier one is still a new document.
          includeDuplicates: true,
          previouslyFailed: staged.failed,
          source: workflow == PageWorkflow.scan
              ? DocumentSource.scanned
              : DocumentSource.converted,
        ),
      );
      if (result.documentIds.isEmpty) {
        throw const FileSystemException('Nothing was saved');
      }
      step();
      await discard(pages.map((page) => page.path));
      return SavedPages(documentIds: result.documentIds, format: format);
    } finally {
      await _deleteQuietly(work);
    }
  });

  @override
  Future<void> discard(Iterable<String> paths) async {
    final dirs = <String>{};
    for (final path in paths) {
      dirs.add(p.dirname(path));
      await _deleteQuietly(File(path));
    }
    // Remove session folders once they are empty.
    for (final dir in dirs) {
      final directory = Directory(dir);
      try {
        if (p.isWithin(_storage.tempDir.path, dir) &&
            await directory.list().isEmpty) {
          await directory.delete();
        }
      } on FileSystemException {
        // Left for the start-up temp cleanup.
      }
    }
  }

  T _unwrap<T>(Result<T> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw FailureException(failure),
  };

  Future<void> _clearPickerCache() async {
    try {
      await _picker.clearTemporaryFiles();
    } on Object catch (error) {
      _logger.warning('Picker cache was not cleared', error: error);
    }
  }

  Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException catch (error) {
      _logger.warning('A temporary file was not deleted', error: error);
    }
  }
}
