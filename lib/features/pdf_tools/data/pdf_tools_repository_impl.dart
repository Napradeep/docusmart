import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart';

import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/database/mappers.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/errors/error_mapper.dart';
import '../../../core/errors/result.dart';
import '../../../core/services/app_logger.dart';
import '../../../core/services/app_storage_service.dart';
import '../../../core/utils/cancel_token.dart';
import '../../../shared/extensions/byte_size_extension.dart';
import '../../../shared/models/document_enums.dart';
import '../../../shared/models/library_models.dart';
import '../../files/domain/file_models.dart';
import '../../files/domain/file_repository.dart';
import '../../ocr/data/pdf_page_reader.dart';
import '../../ocr/data/text_pdf_writer.dart';
import '../../ocr/domain/ocr_models.dart';
import '../domain/pdf_tool_models.dart';
import '../domain/pdf_tools_repository.dart';
import '../domain/table_extractor.dart';
import 'docx_codec.dart';
import 'overlay_renderer.dart';
import 'pdf_editor.dart';
import 'pdf_stamper.dart';
import 'xlsx_codec.dart';

class PdfToolsRepositoryImpl implements PdfToolsRepository {
  PdfToolsRepositoryImpl(
    this._db,
    this._storage,
    this._files,
    this._editor,
    this._renderer,
    this._pageReader,
    this._textWriter,
    this._errors,
    this._logger,
  );

  final AppDatabase _db;
  final AppStorageService _storage;
  final FileRepository _files;
  final PdfEditor _editor;
  final OverlayRenderer _renderer;
  final PdfPageReader _pageReader;
  final TextPdfWriter _textWriter;
  final ErrorMapper _errors;
  final AppLogger _logger;

  @override
  Future<Result<List<Document>>> pdfDocuments() =>
      _errors.guard('pdfDocuments', () async {
        final rows =
            await (_db.select(_db.documents)
                  ..where(
                    (d) =>
                        d.isDeleted.equals(false) &
                        d.fileType.equalsValue(DocumentFileType.pdf),
                  )
                  ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
                .get();
        return [for (final row in rows) row.toEntity()];
      });

  @override
  Future<Result<PdfInfo>> inspect(int documentId, {String? password}) =>
      _errors.guard('inspectPdf', () async {
        final source = await _source(documentId);
        final info = await _editor.inspect(source.path, password: password);
        return PdfInfo(
          documentId: documentId,
          name: source.document.name,
          pageCount: info.pageCount,
          isEncrypted: info.encrypted,
          path: source.path,
        );
      });

  @override
  Future<Result<PdfToolResult>> merge(
    List<int> documentIds,
    String name, {
    CancelToken? cancel,
  }) => _errors.guard('mergePdf', () async {
    if (documentIds.length < 2) {
      throw const FailureException(
        InvalidInputFailure('Choose at least two PDFs to merge.'),
      );
    }
    final sources = [for (final id in documentIds) await _source(id)];
    final fileName = _pdfName(name);
    return _withWorkDir('merge', (dir) async {
      final out = p.join(dir.path, 'merged.pdf');
      await _editor.merge([for (final s in sources) s.path], out);
      final ids = await _save(
        [(out, fileName)],
        folderId: sources.first.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, fileName);
      return PdfToolResult(ids, 'Merged ${sources.length} PDFs into $saved.');
    });
  });

  @override
  Future<Result<PdfToolResult>> split(
    int documentId,
    List<PageRange> ranges, {
    CancelToken? cancel,
  }) => _errors.guard('splitPdf', () async {
    if (ranges.isEmpty) {
      throw const FailureException(
        InvalidInputFailure('Choose the pages to save.'),
      );
    }
    final source = await _source(documentId);
    final base = p.basenameWithoutExtension(source.document.name);
    return _withWorkDir('split', (dir) async {
      final outputs = <(String, String)>[];
      for (var i = 0; i < ranges.length; i++) {
        cancel?.throwIfCancelled();
        final range = ranges[i];
        final out = p.join(dir.path, 'part-$i.pdf');
        await _editor.extract(source.path, [
          for (var page = range.first; page <= range.last; page++)
            PageSpec(page - 1),
        ], out);
        final label = range.length == 1
            ? 'page ${range.first}'
            : 'pages ${range.first}-${range.last}';
        outputs.add((out, '$base ($label).pdf'));
      }
      final ids = await _save(
        outputs,
        folderId: source.document.folderId,
        cancel: cancel,
      );
      return PdfToolResult(
        ids,
        ids.length == 1 ? 'Saved 1 PDF.' : 'Saved ${ids.length} PDFs.',
      );
    });
  });

  @override
  Future<Result<PdfToolResult>> organize(
    int documentId,
    List<PageSpec> pages, {
    CancelToken? cancel,
  }) => _errors.guard('organizePdf', () async {
    final source = await _source(documentId);
    final base = p.basenameWithoutExtension(source.document.name);
    return _withWorkDir('organize', (dir) async {
      final out = p.join(dir.path, 'organized.pdf');
      await _editor.extract(source.path, pages, out);
      final name = '$base (organized).pdf';
      final ids = await _save(
        [(out, name)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      return PdfToolResult(ids, 'Saved as $saved.');
    });
  });

  @override
  Future<Result<PdfToolResult>> toImages(
    int documentId,
    ImageQuality quality, {
    CancelToken? cancel,
  }) => _errors.guard('pdfToImages', () async {
    final source = await _source(documentId);
    final base = p.basenameWithoutExtension(source.document.name);
    return _withWorkDir('to-images', (dir) async {
      final pages = await _editor.renderJpegs(
        source.path,
        dir.path,
        dpi: quality.dpi,
      );
      final ids = await _save(
        [
          for (var i = 0; i < pages.length; i++)
            (pages[i], '$base - page ${i + 1}.jpg'),
        ],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      return PdfToolResult(
        ids,
        ids.length == 1 ? 'Saved 1 image.' : 'Saved ${ids.length} images.',
      );
    });
  });

  @override
  Future<Result<PdfToolResult>> unlock(
    int documentId,
    String password, {
    CancelToken? cancel,
  }) => _errors.guard('unlockPdf', () async {
    if (password.isEmpty) {
      throw const FailureException(
        InvalidInputFailure('Enter the PDF password.'),
      );
    }
    final source = await _source(documentId);
    final info = await _editor.inspect(source.path, password: password);
    final base = p.basenameWithoutExtension(source.document.name);
    return _withWorkDir('unlock', (dir) async {
      final out = p.join(dir.path, 'unlocked.pdf');
      await _editor.extract(
        source.path,
        [for (var i = 0; i < info.pageCount; i++) PageSpec(i)],
        out,
        password: password,
        removeSecurity: true,
      );
      final name = '$base (unlocked).pdf';
      final ids = await _save(
        [(out, name)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      return PdfToolResult(ids, 'Saved as $saved, without a password.');
    });
  });

  @override
  Future<Result<List<Document>>> wordDocuments() =>
      _errors.guard('wordDocuments', () async {
        final rows =
            await (_db.select(_db.documents)
                  ..where(
                    (d) =>
                        d.isDeleted.equals(false) &
                        d.fileType.isInValues([
                          DocumentFileType.word,
                          DocumentFileType.text,
                        ]),
                  )
                  ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
                .get();
        return [for (final row in rows) row.toEntity()];
      });

  @override
  Future<Result<List<EditPicture>>> pictures() =>
      _errors.guard('editPictures', () async {
        final rows =
            await (_db.select(_db.documents)
                  ..where(
                    (d) =>
                        d.isDeleted.equals(false) &
                        d.fileType.equalsValue(DocumentFileType.image),
                  )
                  ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
                .get();
        return [
          for (final row in rows)
            EditPicture(
              documentId: row.id,
              name: row.name,
              path: _storage.resolve(row.relativePath).path,
            ),
        ];
      });

  @override
  Future<Result<PdfToolResult>> edit(
    int documentId,
    List<PdfEdit> edits, {
    CancelToken? cancel,
  }) => _errors.guard('editPdf', () async {
    if (edits.isEmpty) {
      throw const FailureException(
        InvalidInputFailure('Add text, a picture or a cover box first.'),
      );
    }
    if (edits.length > PdfEdit.maxItems) {
      throw const FailureException(
        InvalidInputFailure(
          'Add up to ${PdfEdit.maxItems} items at a time. Save, then '
          'edit the new copy.',
        ),
      );
    }
    for (final edit in edits) {
      if (!edit.placement.isValid) {
        throw const FailureException(
          InvalidInputFailure('Keep every item inside the page.'),
        );
      }
      if (edit is TextEdit && edit.text.trim().isEmpty) {
        throw const FailureException(
          InvalidInputFailure('A text box is empty.'),
        );
      }
    }
    final source = await _source(documentId);
    final overlays = <PdfOverlay>[];
    // In the order added, so later items are drawn on top.
    for (final edit in edits) {
      cancel?.throwIfCancelled();
      switch (edit) {
        case TextEdit():
          overlays.add(
            PlacedImageOverlay(await _renderer.text(edit), edit.placement),
          );
        case PictureEdit(:final documentId):
          final bytes = await _pictureBytes(documentId);
          overlays.add(
            PlacedImageOverlay(await _renderer.picture(bytes), edit.placement),
          );
        case CoverEdit(:final color):
          overlays.add(FilledBoxOverlay(edit.placement, color.argb));
      }
    }
    return _stamped(source, 'edit', 'edited', cancel, overlays);
  });

  Future<Uint8List> _pictureBytes(int documentId) async {
    final row = await (_db.select(
      _db.documents,
    )..where((d) => d.id.equals(documentId))).getSingleOrNull();
    if (row == null || row.isDeleted) throw const ItemNotFoundException();
    if (row.fileType != DocumentFileType.image) {
      throw const FailureException(
        UnsupportedFileFailure('Only pictures can be added to a page.'),
      );
    }
    final file = _storage.resolve(row.relativePath);
    if (!await file.exists()) throw const MissingFileException();
    return file.readAsBytes();
  }

  @override
  Future<Result<List<String>>> pageTexts(int documentId) =>
      _errors.guard('pdfPageTexts', () async {
        final source = await _source(documentId);
        return _readPageTexts(documentId, source.path);
      });

  @override
  Future<Result<PdfToolResult>> saveText(
    int documentId,
    String name,
    String text, {
    CancelToken? cancel,
  }) => _errors.guard('saveInsightText', () async {
    final source = await _source(documentId);
    var base = p.basenameWithoutExtension(name.trim());
    if (base.isEmpty) base = 'Notes';
    return _withWorkDir('save-text', (dir) async {
      final out = File(p.join(dir.path, 'notes.txt'));
      await out.writeAsString(text, flush: true);
      final fileName = '$base.txt';
      final ids = await _save(
        [(out.path, fileName)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, fileName);
      return PdfToolResult(ids, 'Saved as $saved.');
    });
  });

  /// Text of each page: the PDF's own text, or recognised (OCR) text for
  /// pages without any. Throws when there is no text at all.
  Future<List<String>> _readPageTexts(
    int documentId,
    String path, {
    CancelToken? cancel,
  }) async {
    final opened = await _pageReader.open(path);
    final texts = <String>[];
    try {
      for (var page = 1; page <= opened.pageCount; page++) {
        cancel?.throwIfCancelled();
        texts.add((await opened.embeddedText(page)).trim());
      }
    } finally {
      await opened.close();
    }
    // Scanned pages have no text of their own: use recognised text.
    if (texts.any((t) => t.isEmpty)) {
      final rows = await (_db.select(
        _db.ocrPages,
      )..where((o) => o.documentId.equals(documentId))).get();
      final recognised = {for (final r in rows) r.pageNo: r.body.trim()};
      for (var i = 0; i < texts.length; i++) {
        if (texts[i].isEmpty) texts[i] = recognised[i + 1] ?? '';
      }
    }
    if (texts.every((t) => t.isEmpty)) {
      throw const FailureException(
        InvalidInputFailure(
          'This PDF has no text. Use Text recognition (OCR) on it first.',
        ),
      );
    }
    return texts;
  }

  @override
  Future<Result<List<PageTable>>> pageTables(
    int documentId, {
    CancelToken? cancel,
  }) => _errors.guard('pdfPageTables', () async {
    final source = await _source(documentId);
    final opened = await _pageReader.open(source.path);
    final pages = <(int, List<WordBox>)>[];
    try {
      for (var page = 1; page <= opened.pageCount; page++) {
        cancel?.throwIfCancelled();
        pages.add((page, await opened.words(page)));
      }
    } finally {
      await opened.close();
    }
    final tables = await _buildTables(pages);
    // Scanned pages have no words of their own: use recognised text.
    if (tables.any((t) => t.isEmpty)) {
      final rows = await (_db.select(
        _db.ocrPages,
      )..where((o) => o.documentId.equals(documentId))).get();
      final recognised = {for (final r in rows) r.pageNo: r.body};
      for (var i = 0; i < tables.length; i++) {
        final body = recognised[i + 1];
        if (tables[i].isEmpty && body != null && body.trim().isNotEmpty) {
          tables[i] = TableExtractor.fromText(i + 1, body);
        }
      }
    }
    if (tables.every((t) => t.isEmpty)) {
      throw const FailureException(
        InvalidInputFailure(
          'This PDF has no text. Use Text recognition (OCR) on it first.',
        ),
      );
    }
    return tables;
  });

  @override
  Future<Result<PdfToolResult>> saveExcel(
    int documentId,
    List<PageTable> tables, {
    required bool oneSheet,
    CancelToken? cancel,
  }) => _errors.guard('saveExcel', () async {
    if (tables.every((t) => t.isEmpty)) {
      throw const FailureException(
        InvalidInputFailure('There are no rows to save.'),
      );
    }
    final source = await _source(documentId);
    final base = p.basenameWithoutExtension(source.document.name);
    final bytes = await _writeXlsx(tables, oneSheet);
    return _withWorkDir('to-excel', (dir) async {
      final out = File(p.join(dir.path, 'converted.xlsx'));
      await out.writeAsBytes(bytes, flush: true);
      final name = '$base.xlsx';
      final ids = await _save(
        [(out.path, name)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      final columns = tables.any((t) => t.hasColumns);
      return PdfToolResult(
        ids,
        columns
            ? 'Saved as $saved.'
            : 'Saved as $saved. No columns were found, so each line is in '
                  'one cell.',
      );
    });
  });

  @override
  Future<Result<PdfToolResult>> pdfToWord(
    int documentId, {
    CancelToken? cancel,
  }) => _errors.guard('pdfToWord', () async {
    final source = await _source(documentId);
    final texts = await _readPageTexts(documentId, source.path, cancel: cancel);
    final base = p.basenameWithoutExtension(source.document.name);
    final bytes = await _writeDocx(texts, base);
    return _withWorkDir('to-word', (dir) async {
      final out = File(p.join(dir.path, 'converted.docx'));
      await out.writeAsBytes(bytes, flush: true);
      final name = '$base.docx';
      final ids = await _save(
        [(out.path, name)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      return PdfToolResult(
        ids,
        'Saved as $saved. Only the text is kept, not the layout.',
      );
    });
  });

  @override
  Future<Result<PdfToolResult>> wordToPdf(
    int documentId, {
    CancelToken? cancel,
  }) => _errors.guard('wordToPdf', () async {
    final row = await (_db.select(
      _db.documents,
    )..where((d) => d.id.equals(documentId))).getSingleOrNull();
    if (row == null || row.isDeleted) throw const ItemNotFoundException();
    final ext = p.extension(row.name).toLowerCase();
    final isDocx = row.fileType == DocumentFileType.word;
    if (!(isDocx || row.fileType == DocumentFileType.text) ||
        (isDocx && ext != '.docx' && ext != '.doc')) {
      throw const FailureException(
        UnsupportedFileFailure(
          'Only Word (.docx) and text (.txt) files can be converted.',
        ),
      );
    }
    final file = _storage.resolve(row.relativePath);
    if (!await file.exists()) throw const MissingFileException();
    final bytes = await file.readAsBytes();
    final pages = isDocx
        ? await _readDocx(bytes)
        : [utf8.decode(bytes, allowMalformed: true)];
    if (pages.every((page) => page.trim().isEmpty)) {
      throw const FailureException(
        InvalidInputFailure('This file has no text to convert.'),
      );
    }
    final base = p.basenameWithoutExtension(row.name);
    return _withWorkDir('word-to-pdf', (dir) async {
      final out = File(p.join(dir.path, 'converted.pdf'));
      await _textWriter.write(
        [
          for (var i = 0; i < pages.length; i++)
            OcrPage(pageNumber: i + 1, text: pages[i]),
        ],
        out,
        title: base,
      );
      final name = '$base.pdf';
      final ids = await _save(
        [(out.path, name)],
        folderId: row.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      return PdfToolResult(
        ids,
        'Saved as $saved. Only the text is kept, not the layout.',
      );
    });
  });

  @override
  Future<Result<PdfToolResult>> compress(
    int documentId,
    CompressionLevel level, {
    CancelToken? cancel,
  }) => _errors.guard('compressPdf', () async {
    final source = await _source(documentId);
    final original = await File(source.path).length();
    final base = p.basenameWithoutExtension(source.document.name);
    return _withWorkDir('compress', (dir) async {
      final out = p.join(dir.path, 'compressed.pdf');
      await _editor.compress(
        source.path,
        out,
        dpi: level.dpi,
        quality: level.quality,
      );
      final smaller = await File(out).length();
      if (smaller >= original * 0.9) {
        throw const FailureException(
          InvalidInputFailure(
            'This PDF is already compact. A compressed copy would not be '
            'smaller, so nothing was saved.',
          ),
        );
      }
      final name = '$base (compressed).pdf';
      final ids = await _save(
        [(out, name)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      return PdfToolResult(
        ids,
        'Saved as $saved: ${original.toReadableSize()} → '
        '${smaller.toReadableSize()}.',
      );
    });
  });

  @override
  Future<Result<PdfToolResult>> watermark(
    int documentId,
    WatermarkOptions options, {
    CancelToken? cancel,
  }) => _errors.guard('watermarkPdf', () async {
    if (options.problem case final problem?) {
      throw FailureException(InvalidInputFailure(problem));
    }
    final source = await _source(documentId);
    final image = await _renderer.watermark(options);
    return _stamped(source, 'watermark', 'watermarked', cancel, [
      CenteredImageOverlay(
        image,
        pageFraction: options.size.pageFraction,
        diagonal: options.diagonal,
      ),
    ]);
  });

  @override
  Future<Result<PdfToolResult>> addPageNumbers(
    int documentId,
    PageNumberOptions options, {
    CancelToken? cancel,
  }) => _errors.guard('numberPdf', () async {
    if (options.startAt < 1 || options.startAt > PageNumberOptions.maxStart) {
      throw const FailureException(
        InvalidInputFailure(
          'Start at a number from 1 to ${PageNumberOptions.maxStart}.',
        ),
      );
    }
    final source = await _source(documentId);
    final info = await _editor.inspect(source.path);
    if (info.pageCount == 0) {
      throw const FailureException(
        InvalidInputFailure(
          'This PDF is password-protected. Use Unlock PDF first.',
        ),
      );
    }
    if (options.skipFirstPage && info.pageCount < 2) {
      throw const FailureException(
        InvalidInputFailure('This PDF has only one page to number.'),
      );
    }
    return _stamped(source, 'page-numbers', 'numbered', cancel, [
      PageLabelOverlay(options.labels(info.pageCount), options.position),
    ]);
  });

  @override
  Future<Result<PdfToolResult>> sign(
    int documentId,
    Signature signature,
    SignatureInk ink,
    PagePlacement placement, {
    CancelToken? cancel,
  }) => _errors.guard('signPdf', () async {
    if (signature.isEmpty) {
      throw const FailureException(
        InvalidInputFailure('Draw your signature first.'),
      );
    }
    if (!placement.isValid) {
      throw const FailureException(
        InvalidInputFailure('Place the signature inside the page.'),
      );
    }
    final source = await _source(documentId);
    final image = await _renderer.signature(signature, ink);
    return _stamped(source, 'sign', 'signed', cancel, [
      PlacedImageOverlay(image, placement),
    ]);
  });

  Future<PdfToolResult> _stamped(
    ({Document document, String path}) source,
    String workName,
    String suffix,
    CancelToken? cancel,
    List<PdfOverlay> overlays,
  ) {
    final base = p.basenameWithoutExtension(source.document.name);
    return _withWorkDir(workName, (dir) async {
      final out = p.join(dir.path, '$workName.pdf');
      await _editor.stamp(source.path, out, overlays);
      final name = '$base ($suffix).pdf';
      final ids = await _save(
        [(out, name)],
        folderId: source.document.folderId,
        cancel: cancel,
      );
      final saved = await _savedName(ids, name);
      return PdfToolResult(ids, 'Saved as $saved.');
    });
  }

  Future<({Document document, String path})> _source(int documentId) async {
    final row = await (_db.select(
      _db.documents,
    )..where((d) => d.id.equals(documentId))).getSingleOrNull();
    if (row == null || row.isDeleted) throw const ItemNotFoundException();
    if (row.fileType != DocumentFileType.pdf) {
      throw const FailureException(
        UnsupportedFileFailure('This tool works with PDF files only.'),
      );
    }
    final file = _storage.resolve(row.relativePath);
    if (!await file.exists()) throw const MissingFileException();
    return (document: row.toEntity(), path: file.path);
  }

  Future<T> _withWorkDir<T>(
    String prefix,
    Future<T> Function(Directory dir) action,
  ) async {
    final dir = await _storage.createTempSubdir(prefix);
    try {
      return await action(dir);
    } finally {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException catch (error) {
        _logger.warning('Could not remove PDF tool work folder', error: error);
      }
    }
  }

  /// Adds the files to the library and returns the new document ids.
  Future<List<int>> _save(
    List<(String path, String name)> outputs, {
    int? folderId,
    CancelToken? cancel,
  }) async {
    // The last moment to stop: after this the files are in the library.
    cancel?.throwIfCancelled();
    final staged = _unwrap(
      await _files.stageImport([
        for (final (path, name) in outputs)
          ImportSource(name: name, openRead: File(path).openRead),
      ]),
    );
    final result = _unwrap(
      await _files.commitImport(
        staged.items,
        folderId: folderId,
        includeDuplicates: true,
        previouslyFailed: staged.failed,
        source: DocumentSource.converted,
      ),
    );
    if (result.documentIds.isEmpty) {
      throw const FailureException(
        UnknownFailure('The new file could not be saved.'),
      );
    }
    return result.documentIds;
  }

  /// The name the first saved file really got: saving never overwrites,
  /// so an existing name gets a number added, such as "Report (1).pdf".
  Future<String> _savedName(List<int> ids, String asked) async {
    final row = await (_db.select(
      _db.documents,
    )..where((d) => d.id.equals(ids.first))).getSingleOrNull();
    return row?.name ?? asked;
  }

  T _unwrap<T>(Result<T> result) => result.fold(
    (value) => value,
    (failure) => throw FailureException(failure),
  );

  static String _pdfName(String name) {
    var trimmed = name.trim();
    if (trimmed.toLowerCase().endsWith('.pdf')) {
      trimmed = trimmed.substring(0, trimmed.length - 4).trim();
    }
    if (trimmed.isEmpty) trimmed = 'Merged';
    return '$trimmed.pdf';
  }
}

// Top level, so the isolate closures capture only their arguments (a
// closure made inside a method would also carry the repository).
Future<Uint8List> _writeDocx(List<String> pages, String title) =>
    Isolate.run(() => DocxCodec.write(pages, title: title));

Future<List<String>> _readDocx(Uint8List bytes) =>
    Isolate.run(() => DocxCodec.readText(bytes));

Future<List<PageTable>> _buildTables(List<(int, List<WordBox>)> pages) =>
    Isolate.run(
      () => [
        for (final (number, words) in pages)
          TableExtractor.fromWords(number, words),
      ],
    );

Future<Uint8List> _writeXlsx(List<PageTable> tables, bool oneSheet) =>
    Isolate.run(() => XlsxCodec.write(tables, oneSheet: oneSheet));
