import 'dart:io';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/features/ocr/data/ocr_engine.dart';
import 'package:docusmart/features/ocr/data/pdf_page_reader.dart';
import 'package:docusmart/features/pdf_tools/domain/table_extractor.dart';
import 'package:docusmart/features/ocr/data/text_pdf_writer.dart';
import 'package:docusmart/features/ocr/domain/ocr_models.dart';
import 'package:docusmart/features/scanner/data/page_renderer.dart';
import 'package:docusmart/features/scanner/domain/page_edit.dart';

/// Returns queued texts in order (or "text N"), and records each call.
class FakeOcrEngine implements OcrEngine {
  final List<String> texts = [];
  final List<(String, OcrLanguage)> calls = [];

  /// Thrown by the next call, if set.
  Object? error;

  /// Called before each recognition, for example to cancel midway.
  void Function(int call)? onCall;

  @override
  Future<String> recognize(String imagePath, OcrLanguage language) async {
    if (!File(imagePath).existsSync()) {
      throw StateError('Engine got a missing file');
    }
    calls.add((imagePath, language));
    onCall?.call(calls.length);
    final failure = error;
    if (failure != null) throw failure;
    return texts.isEmpty ? 'text ${calls.length}' : texts.removeAt(0);
  }
}

/// Copies the image instead of decoding it, so no engine is needed.
class CopyPageRenderer implements PageRenderer {
  final List<PageEdit> edits = [];

  @override
  Future<bool> canRead(String path) async => File(path).existsSync();

  @override
  Future<void> render(String path, PageEdit edit, File output) async {
    if (!File(path).existsSync()) throw const UnreadableImageException();
    edits.add(edit);
    await File(path).copy(output.path);
  }
}

/// A PDF whose pages hold [embedded] text; pages "render" to a small file.
class FakePdfPageReader implements PdfPageReader {
  FakePdfPageReader([this.embedded = const ['']]);

  List<String> embedded;

  /// Words per page for table extraction; pages not listed have none.
  Map<int, List<WordBox>> words = {};
  bool passwordProtected = false;
  final List<int> rendered = [];
  int closed = 0;

  @override
  Future<OpenedPdf> open(String path) async {
    if (passwordProtected) {
      throw const FailureException(
        UnsupportedFileFailure('This PDF is password-protected.'),
      );
    }
    return _FakeOpenedPdf(this);
  }
}

class _FakeOpenedPdf implements OpenedPdf {
  _FakeOpenedPdf(this._reader);

  final FakePdfPageReader _reader;

  @override
  int get pageCount => _reader.embedded.length;

  @override
  Future<String> embeddedText(int pageNumber) async =>
      _reader.embedded[pageNumber - 1];

  @override
  Future<List<WordBox>> words(int pageNumber) async =>
      _reader.words[pageNumber] ?? const [];

  @override
  Future<void> renderPage(int pageNumber, File output) async {
    _reader.rendered.add(pageNumber);
    await output.writeAsBytes([0x89, 0x50, 0x4e, 0x47]);
  }

  @override
  Future<void> close() async => _reader.closed++;
}

/// Writes a minimal file and records the pages it was given.
class FakeTextPdfWriter implements TextPdfWriter {
  final List<List<OcrPage>> written = [];

  @override
  Future<void> write(
    List<OcrPage> pages,
    File output, {
    required String title,
  }) async {
    written.add(pages);
    await output.writeAsString('%PDF-1.4 fake');
  }
}
