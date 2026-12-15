import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../core/utils/file_name_utils.dart';
import '../../../shared/models/document_enums.dart';
import '../../files/domain/file_models.dart';
import '../../files/domain/file_repository.dart';
import '../../scanner/data/page_renderer.dart';
import '../../scanner/domain/page_edit.dart';
import '../domain/ocr_models.dart';
import '../domain/ocr_repository.dart';
import 'ocr_engine.dart';
import 'pdf_page_reader.dart';
import 'text_pdf_writer.dart';

class OcrRepositoryImpl implements OcrRepository {
  OcrRepositoryImpl({
    required this._db,
    required this._storage,
    required this._files,
    required this._engine,
    required this._pdfReader,
    required this._pdfWriter,
    required this._renderer,
    required this._errors,
    required this._logger,
    DateTime Function()? clock,
  }) : _now = clock ?? DateTime.now;

  /// A PDF page with at least this many letters already has real text, so
  /// OCR is skipped for it.
  static const int minEmbeddedLetters = 20;

  final AppDatabase _db;
  final AppStorageService _storage;
  final FileRepository _files;
  final OcrEngine _engine;
  final PdfPageReader _pdfReader;
  final TextPdfWriter _pdfWriter;
  final PageRenderer _renderer;
  final ErrorMapper _errors;
  final AppLogger _logger;
  final DateTime Function() _now;

  @override
  Future<Result<OcrDocumentInfo>> documentInfo(int documentId) =>
      _errors.guard('ocrDocumentInfo', () async {
        final row = await _requireRecognisable(documentId);
        final rows =
            await (_db.select(_db.ocrPages)
                  ..where((o) => o.documentId.equals(documentId))
                  ..orderBy([(o) => OrderingTerm.asc(o.pageNo)]))
                .get();
        return OcrDocumentInfo(
          documentId: documentId,
          name: row.name,
          savedPages: [
            for (final r in rows) OcrPage(pageNumber: r.pageNo, text: r.body),
          ],
          savedLanguage: rows.isEmpty
              ? null
              : OcrLanguage.fromCode(rows.first.language),
        );
      });

  @override
  Future<Result<List<OcrPage>>> recognize({
    required OcrSource source,
    required OcrLanguage language,
    CancelToken? cancelToken,
    void Function(OcrProgress progress)? onProgress,
  }) => _errors.guard('recognizeText', () async {
    final work = await _storage.createTempSubdir('ocr');
    try {
      switch (source) {
        case OcrImagesSource(:final paths):
          if (paths.isEmpty) {
            throw const InvalidInputException('Add at least one image.');
          }
          return await _recognizeImages(
            paths,
            language,
            work,
            cancelToken,
            onProgress,
          );
        case OcrDocumentSource(:final documentId):
          final row = await _requireRecognisable(documentId);
          final file = _storage.resolve(row.relativePath);
          if (!await file.exists()) throw const MissingFileException();
          if (row.fileType == DocumentFileType.image) {
            return await _recognizeImages(
              [file.path],
              language,
              work,
              cancelToken,
              onProgress,
            );
          }
          return await _recognizePdf(
            file.path,
            language,
            work,
            cancelToken,
            onProgress,
          );
      }
    } finally {
      await _deleteQuietly(work);
    }
  });

  Future<List<OcrPage>> _recognizeImages(
    List<String> paths,
    OcrLanguage language,
    Directory work,
    CancelToken? cancelToken,
    void Function(OcrProgress progress)? onProgress,
  ) async {
    final pages = <OcrPage>[];
    onProgress?.call(OcrProgress(0, paths.length));
    for (final (i, path) in paths.indexed) {
      cancelToken?.throwIfCancelled();
      // A grey, size-capped copy with the photo's rotation applied reads
      // faster and more reliably than the raw camera file.
      final prepared = File(p.join(work.path, 'page_${i + 1}.jpg'));
      await _renderer.render(
        path,
        const PageEdit(filter: PageFilter.grayscale),
        prepared,
      );
      cancelToken?.throwIfCancelled();
      final text = await _engine.recognize(prepared.path, language);
      await _deleteQuietly(prepared);
      pages.add(OcrPage(pageNumber: i + 1, text: normalizeOcrText(text)));
      onProgress?.call(OcrProgress(i + 1, paths.length));
    }
    return pages;
  }

  Future<List<OcrPage>> _recognizePdf(
    String path,
    OcrLanguage language,
    Directory work,
    CancelToken? cancelToken,
    void Function(OcrProgress progress)? onProgress,
  ) async {
    final pdf = await _pdfReader.open(path);
    try {
      final total = pdf.pageCount;
      if (total == 0) throw const FailureException(CorruptedFileFailure());
      final pages = <OcrPage>[];
      onProgress?.call(OcrProgress(0, total));
      for (var n = 1; n <= total; n++) {
        cancelToken?.throwIfCancelled();
        final embedded = normalizeOcrText(await pdf.embeddedText(n));
        if (embedded.replaceAll(RegExp(r'\s'), '').length >=
            minEmbeddedLetters) {
          pages.add(
            OcrPage(pageNumber: n, text: embedded, fromEmbeddedText: true),
          );
        } else {
          final image = File(p.join(work.path, 'pdf_page_$n.png'));
          await pdf.renderPage(n, image);
          cancelToken?.throwIfCancelled();
          final text = await _engine.recognize(image.path, language);
          await _deleteQuietly(image);
          pages.add(OcrPage(pageNumber: n, text: normalizeOcrText(text)));
        }
        onProgress?.call(OcrProgress(n, total));
      }
      return pages;
    } finally {
      try {
        await pdf.close();
      } on Object catch (error) {
        _logger.warning('PDF was not closed after OCR', error: error);
      }
    }
  }

  @override
  Future<Result<void>> saveText({
    required int documentId,
    required List<OcrPage> pages,
    required OcrLanguage language,
  }) => _errors.guard('saveOcrText', () async {
    await _requireRecognisable(documentId);
    await _writeText(documentId, pages, language);
  });

  @override
  Future<Result<int>> export({
    required List<OcrPage> pages,
    required String name,
    required OcrExportFormat format,
    required OcrLanguage language,
  }) => _errors.guard('exportOcrText', () async {
    if (pages.every((page) => page.text.trim().isEmpty)) {
      throw const InvalidInputException('There is no text to export.');
    }
    final baseName = FileNameUtils.sanitize(name);
    if (baseName.isEmpty) throw const InvalidInputException('Enter a name.');

    final work = await _storage.createTempSubdir('ocr-export');
    try {
      final ext = format == OcrExportFormat.txt ? 'txt' : 'pdf';
      final out = File(p.join(work.path, 'export.$ext'));
      if (format == OcrExportFormat.txt) {
        await out.writeAsString(
          ocrPlainText(pages),
          encoding: utf8,
          flush: true,
        );
      } else {
        await _pdfWriter.write(pages, out, title: baseName);
      }
      final staged = _unwrap(
        await _files.stageImport([
          ImportSource(name: '$baseName.$ext', openRead: out.openRead),
        ]),
      );
      final result = _unwrap(
        await _files.commitImport(
          staged.items,
          includeDuplicates: true,
          previouslyFailed: staged.failed,
          source: DocumentSource.exported,
        ),
      );
      if (result.documentIds.isEmpty) {
        throw const FailureException(
          OcrFailure('The text could not be saved as a file.'),
        );
      }
      final id = result.documentIds.first;
      // The new file's text is searchable too.
      await _writeText(id, pages, language);
      return id;
    } finally {
      await _deleteQuietly(work);
    }
  });

  @override
  Future<void> discardImages(List<String> paths) async {
    final dirs = <String>{};
    for (final path in paths) {
      if (!p.isWithin(_storage.tempDir.path, path)) continue;
      dirs.add(p.dirname(path));
      await _deleteQuietly(File(path));
    }
    for (final dir in dirs) {
      try {
        final directory = Directory(dir);
        if (await directory.exists() && await directory.list().isEmpty) {
          await directory.delete();
        }
      } on FileSystemException {
        // Left for the start-up temp cleanup.
      }
    }
  }

  Future<void> _writeText(
    int documentId,
    List<OcrPage> pages,
    OcrLanguage language,
  ) async {
    final now = _now();
    await _db.transaction(() async {
      await (_db.delete(
        _db.ocrPages,
      )..where((o) => o.documentId.equals(documentId))).go();
      for (final page in pages) {
        final text = page.text.trim();
        if (text.isEmpty) continue;
        await _db
            .into(_db.ocrPages)
            .insert(
              OcrPagesCompanion.insert(
                documentId: documentId,
                pageNo: page.pageNumber,
                body: text,
                language: language.code,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
    });
  }

  Future<DocumentRow> _requireRecognisable(int documentId) async {
    final row = await (_db.select(
      _db.documents,
    )..where((d) => d.id.equals(documentId))).getSingleOrNull();
    if (row == null || row.isDeleted) throw const ItemNotFoundException();
    if (row.fileType != DocumentFileType.pdf &&
        row.fileType != DocumentFileType.image) {
      throw const FailureException(
        UnsupportedFileFailure(
          'Text can be recognised only in PDFs and images.',
        ),
      );
    }
    return row;
  }

  T _unwrap<T>(Result<T> result) => switch (result) {
    Ok(:final value) => value,
    Err(:final failure) => throw FailureException(failure),
  };

  Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException catch (error) {
      _logger.warning('A temporary OCR file was not deleted', error: error);
    }
  }
}

/// Tidies engine output: unified line breaks, no trailing spaces, at most
/// one empty line in a row. Tesseract puts zero-width joiners after Tamil
/// vowel-killers (்); they are invisible but stop searches such as
/// "மின் கட்டணம்" from matching, so they are removed.
String normalizeOcrText(String text) => text
    .replaceAll(RegExp('[\u200c\u200d]'), '')
    .replaceAll('\r\n', '\n')
    .replaceAll('\r', '\n')
    .split('\n')
    .map((line) => line.trimRight())
    .join('\n')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();
