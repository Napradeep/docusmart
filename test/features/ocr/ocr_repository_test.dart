import 'dart:io';

import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/ocr/data/ocr_repository_impl.dart';
import 'package:docusmart/features/ocr/domain/ocr_models.dart';
import 'package:docusmart/features/scanner/domain/page_edit.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/ocr_fakes.dart';
import '../../helpers/test_helpers.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

AppFailure err<T>(Result<T> r) => switch (r) {
  Ok() => throw TestFailure('Expected Err'),
  Err(:final failure) => failure,
};

void main() {
  late AppDatabase db;
  late TempStorageDirectories dirs;
  late AppStorageService storage;
  late FileRepositoryImpl files;
  late FakeOcrEngine engine;
  late FakePdfPageReader pdfReader;
  late FakeTextPdfWriter pdfWriter;
  late CopyPageRenderer renderer;
  late OcrRepositoryImpl repo;

  setUp(() async {
    db = inMemoryDatabase();
    dirs = await TempStorageDirectories.create();
    final logger = silentLogger();
    storage = AppStorageService(
      directories: dirs,
      backupExclusion: RecordingBackupExclusion(),
      logger: logger,
    );
    await storage.init();
    final errors = ErrorMapper(logger);
    files = FileRepositoryImpl(db, storage, errors, logger);
    engine = FakeOcrEngine();
    pdfReader = FakePdfPageReader();
    pdfWriter = FakeTextPdfWriter();
    renderer = CopyPageRenderer();
    repo = OcrRepositoryImpl(
      db: db,
      storage: storage,
      files: files,
      engine: engine,
      pdfReader: pdfReader,
      pdfWriter: pdfWriter,
      renderer: renderer,
      errors: errors,
      logger: logger,
    );
  });

  tearDown(() async {
    await db.close();
    await dirs.dispose();
  });

  Future<int> addDocument(ImportSource source) async {
    final staged = ok(await files.stageImport([source]));
    final result = ok(
      await files.commitImport(staged.items, includeDuplicates: true),
    );
    return result.documentIds.single;
  }

  Future<int> addPdf([String name = 'Bill.pdf']) =>
      addDocument(textSource(name, '%PDF-1.4\n% $name\n'));

  Future<List<String>> tempImages(int count) async {
    final dir = await storage.createTempSubdir('pages');
    return [
      for (var i = 0; i < count; i++)
        (await File(p.join(dir.path, 'img_$i.png')).writeAsBytes(pngBytes()))
            .path,
    ];
  }

  Future<List<String>> indexed(String term) async {
    final rows = await db
        .customSelect(
          'SELECT body FROM search_index WHERE body LIKE ?',
          variables: [Variable.withString('%$term%')],
        )
        .get();
    return [for (final r in rows) r.read<String>('body')];
  }

  group('recognize images', () {
    test('keeps page order and numbers, uses the chosen language', () async {
      final paths = await tempImages(3);
      engine.texts.addAll(['first\r\n\r\n\r\n\r\nline  ', '', 'third']);
      final progress = <OcrProgress>[];
      final pages = ok(
        await repo.recognize(
          source: OcrImagesSource(paths),
          language: OcrLanguage.tamilEnglish,
          onProgress: progress.add,
        ),
      );
      expect(pages, const [
        OcrPage(pageNumber: 1, text: 'first\n\nline'),
        OcrPage(pageNumber: 2, text: ''),
        OcrPage(pageNumber: 3, text: 'third'),
      ]);
      expect(engine.calls.map((c) => c.$2).toSet(), {OcrLanguage.tamilEnglish});
      // Images are prepared in grey before recognition.
      expect(renderer.edits.map((e) => e.filter).toSet(), {
        PageFilter.grayscale,
      });
      expect(progress.first, const OcrProgress(0, 3));
      expect(progress.last, const OcrProgress(3, 3));
      // Working copies are removed; the session's own images remain.
      for (final path in paths) {
        expect(File(path).existsSync(), isTrue);
      }
      final work = storage.tempDir.listSync().whereType<Directory>().where(
        (d) => p.basename(d.path).startsWith('ocr-'),
      );
      expect(work, isEmpty);
    });

    test('can be cancelled between pages', () async {
      final paths = await tempImages(3);
      final token = CancelToken();
      engine.onCall = (call) {
        if (call == 1) token.cancel();
      };
      final failure = err(
        await repo.recognize(
          source: OcrImagesSource(paths),
          language: OcrLanguage.english,
          cancelToken: token,
        ),
      );
      expect(failure, isA<CancelledFailure>());
      expect(engine.calls, hasLength(1));
    });

    test('reports engine failures without crashing', () async {
      final paths = await tempImages(1);
      engine.error = const FailureException(OcrFailure());
      expect(
        err(
          await repo.recognize(
            source: OcrImagesSource(paths),
            language: OcrLanguage.tamil,
          ),
        ),
        const OcrFailure(),
      );
      engine.error = const UnreadableImageException();
      expect(
        err(
          await repo.recognize(
            source: OcrImagesSource(paths),
            language: OcrLanguage.tamil,
          ),
        ),
        isA<CorruptedFileFailure>(),
      );
    });

    test('discardImages removes only temporary files', () async {
      final paths = await tempImages(2);
      final outside = File(p.join(dirs.base.path, 'keep.png'))
        ..writeAsBytesSync(pngBytes());
      await repo.discardImages([...paths, outside.path]);
      expect(paths.any((path) => File(path).existsSync()), isFalse);
      expect(outside.existsSync(), isTrue);
    });
  });

  group('recognize documents', () {
    test('uses text already in a PDF and runs OCR on scanned pages', () async {
      final id = await addPdf();
      pdfReader.embedded = [
        'This page already has plenty of real text in it.',
        '  ',
        'short',
      ];
      engine.texts.addAll(['scanned two', 'scanned three']);
      final pages = ok(
        await repo.recognize(
          source: OcrDocumentSource(id),
          language: OcrLanguage.english,
        ),
      );
      expect(pages, const [
        OcrPage(
          pageNumber: 1,
          text: 'This page already has plenty of real text in it.',
          fromEmbeddedText: true,
        ),
        OcrPage(pageNumber: 2, text: 'scanned two'),
        OcrPage(pageNumber: 3, text: 'scanned three'),
      ]);
      expect(pdfReader.rendered, [2, 3]);
      expect(pdfReader.closed, 1);
    });

    test('recognises an image document', () async {
      final id = await addDocument(imageSource('photo.png', pngBytes()));
      engine.texts.add('from photo');
      final pages = ok(
        await repo.recognize(
          source: OcrDocumentSource(id),
          language: OcrLanguage.english,
        ),
      );
      expect(pages.single.text, 'from photo');
    });

    test('rejects other types, recycled and protected documents', () async {
      final text = await addDocument(textSource('notes.txt', 'hello'));
      expect(err(await repo.documentInfo(text)), isA<UnsupportedFileFailure>());
      expect(err(await repo.documentInfo(999)), isA<NotFoundFailure>());

      final pdf = await addPdf('Locked.pdf');
      pdfReader.passwordProtected = true;
      expect(
        err(
          await repo.recognize(
            source: OcrDocumentSource(pdf),
            language: OcrLanguage.english,
          ),
        ),
        isA<UnsupportedFileFailure>(),
      );

      ok(await files.moveToRecycleBin(documentIds: {pdf}, folderIds: {}));
      expect(err(await repo.documentInfo(pdf)), isA<NotFoundFailure>());
    });
  });

  group('save and export', () {
    test('saving replaces earlier text and makes it searchable', () async {
      final id = await addPdf();
      ok(
        await repo.saveText(
          documentId: id,
          pages: const [
            OcrPage(pageNumber: 1, text: 'old electricity bill'),
            OcrPage(pageNumber: 2, text: '   '),
          ],
          language: OcrLanguage.english,
        ),
      );
      ok(
        await repo.saveText(
          documentId: id,
          pages: const [
            OcrPage(pageNumber: 1, text: 'மின் கட்டணம்'),
            OcrPage(pageNumber: 3, text: 'page three'),
          ],
          language: OcrLanguage.tamilEnglish,
        ),
      );
      final info = ok(await repo.documentInfo(id));
      expect(info.savedPages, const [
        OcrPage(pageNumber: 1, text: 'மின் கட்டணம்'),
        OcrPage(pageNumber: 3, text: 'page three'),
      ]);
      expect(info.savedLanguage, OcrLanguage.tamilEnglish);
      expect(await indexed('electricity'), isEmpty);
      expect(await indexed('கட்டணம்'), ['மின் கட்டணம்']);

      // Deleting the document permanently removes its text from search.
      ok(await files.moveToRecycleBin(documentIds: {id}, folderIds: {}));
      ok(await files.deletePermanently(documentIds: {id}, folderIds: {}));
      expect(await indexed('page three'), isEmpty);
    });

    test('exports TXT to Exports with page markers, searchable', () async {
      const pages = [
        OcrPage(pageNumber: 1, text: 'கோவில் receipt'),
        OcrPage(pageNumber: 2, text: 'second page'),
      ];
      final id = ok(
        await repo.export(
          pages: pages,
          name: 'Temple: receipt',
          format: OcrExportFormat.txt,
          language: OcrLanguage.tamilEnglish,
        ),
      );
      final details = ok(await files.documentDetails(id));
      final doc = details.document;
      expect(doc.name, 'Temple_ receipt.txt');
      expect(doc.source, DocumentSource.exported);
      expect(doc.relativePath, startsWith('Exports/'));
      final content = await storage.resolve(doc.relativePath).readAsString();
      expect(
        content,
        '--- Page 1 ---\nகோவில் receipt\n\n--- Page 2 ---\nsecond page\n',
      );
      expect(await indexed('second'), ['second page']);
    });

    test('exports PDF through the text PDF writer', () async {
      final id = ok(
        await repo.export(
          pages: const [OcrPage(pageNumber: 1, text: 'hello')],
          name: 'Scan text',
          format: OcrExportFormat.pdf,
          language: OcrLanguage.english,
        ),
      );
      final doc = ok(await files.documentDetails(id)).document;
      expect(doc.name, 'Scan text.pdf');
      expect(doc.fileType, DocumentFileType.pdf);
      expect(pdfWriter.written.single.single.text, 'hello');
    });

    test('refuses to export empty text or a blank name', () async {
      expect(
        err(
          await repo.export(
            pages: const [OcrPage(pageNumber: 1, text: ' ')],
            name: 'x',
            format: OcrExportFormat.txt,
            language: OcrLanguage.english,
          ),
        ),
        isA<InvalidInputFailure>(),
      );
      expect(
        err(
          await repo.export(
            pages: const [OcrPage(pageNumber: 1, text: 'a')],
            name: '  ',
            format: OcrExportFormat.txt,
            language: OcrLanguage.english,
          ),
        ),
        isA<InvalidInputFailure>(),
      );
    });
  });

  test('normalizeOcrText and ocrPlainText', () {
    expect(normalizeOcrText(' a  \r\nb\r\r\r\rc \n'), 'a\nb\n\nc');
    expect(normalizeOcrText('மின்\u200c கட்டணம்\u200c'), 'மின் கட்டணம்');
    expect(ocrPlainText(const [OcrPage(pageNumber: 1, text: ' x ')]), 'x\n');
  });
}
