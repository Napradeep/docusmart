import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/pdf_tools/data/docx_codec.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_stamper.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_tools_repository_impl.dart';
import 'package:docusmart/features/pdf_tools/domain/pdf_tool_models.dart';
import 'package:docusmart/features/pdf_tools/domain/table_extractor.dart';
import 'package:docusmart/features/pdf_tools/presentation/bloc/pdf_tool_bloc.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/ocr_fakes.dart';
import '../../helpers/pdf_tools_fakes.dart';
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
  group('parsePageRanges', () {
    test('reads pages and ranges', () {
      expect(parsePageRanges('1-3, 5 ;8–9', 10), const [
        PageRange(1, 3),
        PageRange(5, 5),
        PageRange(8, 9),
      ]);
    });

    test('explains bad input', () {
      String message(String text) {
        try {
          parsePageRanges(text, 5);
        } on PageRangeError catch (e) {
          return e.message;
        }
        return 'no error';
      }

      expect(message(''), contains('Enter page numbers'));
      expect(message('a'), contains('"a" is not a page'));
      expect(message('0'), 'Page numbers start at 1.');
      expect(message('4-2'), contains('Use 2-4'));
      expect(message('6'), 'This PDF has only 5 pages.');
    });
  });

  group('stamp options', () {
    test('page number labels follow start, format and cover page', () {
      expect(const PageNumberOptions().labels(3), ['1', '2', '3']);
      expect(
        const PageNumberOptions(
          startAt: 5,
          format: PageNumberFormat.ofTotal,
        ).labels(2),
        ['5 / 6', '6 / 6'],
      );
      expect(
        const PageNumberOptions(
          skipFirstPage: true,
          format: PageNumberFormat.pageOfTotal,
        ).labels(3),
        [null, 'Page 1 of 2', 'Page 2 of 2'],
      );
    });

    test('watermark text must be short and not blank', () {
      expect(const WatermarkOptions().problem, isNull);
      expect(const WatermarkOptions(text: ' ').problem, isNotNull);
      expect(WatermarkOptions(text: 'x' * 41).problem, contains('40'));
      expect(const WatermarkOptions(text: 'ரகசியம்').problem, isNull);
    });

    test('signature bounds and placement checks', () {
      expect(const Signature([]).isEmpty, isTrue);
      expect(const Signature([]).bounds, isNull);
      const sig = Signature([
        [(x: 10, y: 20), (x: 50, y: 30)],
        [(x: 5, y: 25)],
      ]);
      expect(sig.bounds, (left: 5.0, top: 20.0, width: 45.0, height: 10.0));
      expect(
        const PagePlacement(
          pageIndex: 0,
          left: 0.7,
          top: 0.9,
          width: 0.3,
          height: 0.1,
        ).isValid,
        isTrue,
      );
      expect(
        const PagePlacement(
          pageIndex: 0,
          left: 0.8,
          top: 0.9,
          width: 0.3,
          height: 0.1,
        ).isValid,
        isFalse,
      );
    });
  });

  group('DocxCodec', () {
    test('writes and reads back pages, tabs, Tamil and XML characters', () {
      const pages = [
        'Title & <intro>\n\nName:\tரவி "R"',
        'Second page\nஇரண்டாம் பக்கம்',
      ];
      final bytes = DocxCodec.write(pages, title: 'Notes & more');
      expect(DocxCodec.readText(bytes), pages);
    });

    test('reads line breaks, text boxes once, and skips other parts', () {
      final archive = Archive()
        ..add(
          ArchiveFile.string(
            'word/document.xml',
            '<w:document xmlns:w="w"><w:body>'
                '<w:p><w:r><w:t>One</w:t><w:br/><w:t>two</w:t></w:r></w:p>'
                '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>Cell</w:t></w:r></w:p>'
                '</w:tc></w:tr></w:tbl>'
                '<w:p><w:r><w:t>Outer</w:t><w:pict><w:txbxContent><w:p>'
                '<w:r><w:t> box</w:t></w:r></w:p></w:txbxContent></w:pict>'
                '</w:r></w:p>'
                '</w:body></w:document>',
          ),
        );
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      expect(DocxCodec.readText(bytes), ['One\ntwo\nCell\nOuter box']);
    });

    test('old .doc and damaged files get clear messages', () {
      AppFailure failureOf(List<int> bytes) {
        try {
          DocxCodec.readText(Uint8List.fromList(bytes));
        } on FailureException catch (e) {
          return e.failure;
        }
        throw TestFailure('no failure');
      }

      final doc = failureOf([0xD0, 0xCF, 0x11, 0xE0, 0, 0]);
      expect(doc, isA<UnsupportedFileFailure>());
      expect(doc.message, contains('.docx'));
      expect(failureOf(utf8.encode('not a zip')), isA<CorruptedFileFailure>());
      final emptyZip = ZipEncoder().encode(
        Archive()..add(ArchiveFile.string('x.txt', 'x')),
      );
      expect(failureOf(emptyZip), isA<CorruptedFileFailure>());
    });
  });

  group('PdfToolsRepositoryImpl', () {
    late AppDatabase db;
    late TempStorageDirectories dirs;
    late AppStorageService storage;
    late FileRepositoryImpl files;
    late FakePdfEditor editor;
    late FakeOverlayRenderer renderer;
    late FakePdfPageReader pageReader;
    late FakeTextPdfWriter textWriter;
    late PdfToolsRepositoryImpl repo;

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
      editor = FakePdfEditor();
      renderer = FakeOverlayRenderer();
      pageReader = FakePdfPageReader(['Page one text', 'Page two text']);
      textWriter = FakeTextPdfWriter();
      repo = PdfToolsRepositoryImpl(
        db,
        storage,
        files,
        editor,
        renderer,
        pageReader,
        textWriter,
        errors,
        logger,
      );
    });

    tearDown(() async {
      await db.close();
      await dirs.dispose();
    });

    Future<int> add(String name, String content, {int? folderId}) async {
      final staged = ok(await files.stageImport([textSource(name, content)]));
      final result = ok(
        await files.commitImport(
          staged.items,
          includeDuplicates: true,
          folderId: folderId,
        ),
      );
      return result.documentIds.single;
    }

    Future<List<String>> names() async =>
        (await db.select(db.documents).get()).map((d) => d.name).toList();

    test('lists only PDFs that are not in the recycle bin', () async {
      final a = await add('a.pdf', '%PDF-1.4 a');
      await add('notes.txt', 'text');
      final b = await add('b.pdf', '%PDF-1.4 b');
      ok(await files.moveToRecycleBin(documentIds: {b}));

      final docs = ok(await repo.pdfDocuments());
      expect(docs.map((d) => d.id), [a]);
    });

    test('merge saves one new PDF in the first file\'s folder', () async {
      final folder = ok(await files.createFolder('Bills'));
      final a = await add('a.pdf', '%PDF-1.4 a', folderId: folder.id);
      final b = await add('b.pdf', '%PDF-1.4 b');

      final result = ok(await repo.merge([a, b], 'All bills.pdf'));

      expect(result.message, 'Merged 2 PDFs into All bills.pdf.');
      expect(editor.merges.single.map(p.basename).length, 2);
      final row = await (db.select(
        db.documents,
      )..where((d) => d.id.equals(result.documentIds.single))).getSingle();
      expect(row.name, 'All bills.pdf');
      expect(row.folderId, folder.id);
      expect(row.source, DocumentSource.converted);
      // Originals are untouched and the temporary work folder is gone.
      expect(await names(), containsAll(['a.pdf', 'b.pdf']));
      expect(storage.tempDir.listSync(), isEmpty);
    });

    test('a cancelled job saves nothing and cleans up', () async {
      final a = await add('a.pdf', '%PDF-1.4 a');
      final b = await add('b.pdf', '%PDF-1.4 b');
      final before = await names();
      editor.mergeGate = Completer<void>();
      final cancel = CancelToken();

      final running = repo.merge([a, b], 'Both', cancel: cancel);
      await pumpEventQueue();
      expect(editor.merges, hasLength(1)); // inside PDFium
      cancel.cancel();
      editor.mergeGate!.complete();

      expect(err(await running), isA<CancelledFailure>());
      expect(await names(), before);
      expect(storage.tempDir.listSync(), isEmpty);
    });

    test('merge needs two PDFs and a usable name', () async {
      final a = await add('a.pdf', '%PDF-1.4 a');
      expect(
        err(await repo.merge([a], 'x')).message,
        'Choose at least two PDFs to merge.',
      );
      final b = await add('b.pdf', '%PDF-1.4 b');
      final result = ok(await repo.merge([a, b], '  .pdf'));
      expect(result.message, contains('Merged.pdf'));
    });

    test('split saves one PDF per range with clear names', () async {
      final a = await add('Report.pdf', '%PDF-1.4 r');
      final result = ok(
        await repo.split(a, const [PageRange(1, 2), PageRange(3, 3)]),
      );
      expect(result.documentIds, hasLength(2));
      expect(result.message, 'Saved 2 PDFs.');
      expect(
        await names(),
        containsAll(['Report (pages 1-2).pdf', 'Report (page 3).pdf']),
      );
      expect(editor.extracts.first.$1, const [PageSpec(0), PageSpec(1)]);
    });

    test('organize passes order and rotation and saves a copy', () async {
      final a = await add('Scan.pdf', '%PDF-1.4 s');
      const pages = [PageSpec(2, quarterTurns: 1), PageSpec(0)];
      final result = ok(await repo.organize(a, pages));
      expect(result.message, 'Saved as Scan (organized).pdf.');
      expect(editor.extracts.single.$1, pages);
      expect(await names(), contains('Scan.pdf'));
    });

    test('a second copy keeps the first and reports its real name', () async {
      final a = await add('Scan.pdf', '%PDF-1.4 s');
      const pages = [PageSpec(0)];
      ok(await repo.organize(a, pages));
      final again = ok(await repo.organize(a, pages));
      expect(again.message, 'Saved as Scan (organized) (1).pdf.');
      expect(
        await names(),
        containsAll(['Scan (organized).pdf', 'Scan (organized) (1).pdf']),
      );
    });

    test('PDF to JPG adds one image per page', () async {
      final a = await add('Guide.pdf', '%PDF-1.4 g');
      final result = ok(await repo.toImages(a, ImageQuality.high));
      expect(result.message, 'Saved 3 images.');
      final rows = await (db.select(
        db.documents,
      )..where((d) => d.id.isIn(result.documentIds))).get();
      expect(rows.map((r) => r.name), [
        'Guide - page 1.jpg',
        'Guide - page 2.jpg',
        'Guide - page 3.jpg',
      ]);
      expect(rows.every((r) => r.fileType == DocumentFileType.image), isTrue);
    });

    test('unlock checks the password and removes security', () async {
      editor
        ..encrypted = true
        ..password = 'secret';
      final a = await add('Locked.pdf', '%PDF-1.4 l');

      final info = ok(await repo.inspect(a));
      expect(info.isEncrypted, isTrue);
      expect(info.pageCount, 0);

      expect(
        err(await repo.unlock(a, 'wrong')).message,
        'That password is not correct.',
      );
      expect(err(await repo.unlock(a, '')).message, 'Enter the PDF password.');

      final result = ok(await repo.unlock(a, 'secret'));
      expect(result.message, contains('Locked (unlocked).pdf'));
      expect(editor.extracts.single.$2, isTrue);
      expect(editor.extracts.single.$1, hasLength(3));
    });

    test('refuses files that are not PDFs or are gone', () async {
      final t = await add('notes.txt', 'text');
      expect(err(await repo.inspect(t)), isA<UnsupportedFileFailure>());
      expect(err(await repo.inspect(999)), isA<NotFoundFailure>());

      final a = await add('a.pdf', '%PDF-1.4 a');
      final row = await (db.select(
        db.documents,
      )..where((d) => d.id.equals(a))).getSingle();
      await storage.resolve(row.relativePath).delete();
      expect(err(await repo.inspect(a)), isA<MissingFileFailure>());
    });

    test('watermark stamps every page of a copy', () async {
      final a = await add('Plan.pdf', '%PDF-1.4 p');
      const options = WatermarkOptions(
        text: 'DRAFT',
        size: WatermarkSize.large,
        diagonal: false,
      );
      final result = ok(await repo.watermark(a, options));
      expect(result.message, 'Saved as Plan (watermarked).pdf.');
      expect(renderer.watermarks.single, options);
      final overlay = editor.stamps.single.single as CenteredImageOverlay;
      expect(overlay.pageFraction, WatermarkSize.large.pageFraction);
      expect(overlay.diagonal, isFalse);
      expect(
        await names(),
        containsAll(['Plan.pdf', 'Plan (watermarked).pdf']),
      );
      expect(storage.tempDir.listSync(), isEmpty);
    });

    test('watermark needs text', () async {
      final a = await add('Plan.pdf', '%PDF-1.4 p');
      expect(
        err(await repo.watermark(a, const WatermarkOptions(text: '  ')))
            .message,
        'Enter the watermark text.',
      );
      expect(editor.stamps, isEmpty);
    });

    test('page numbers pass one label per page', () async {
      final a = await add('Book.pdf', '%PDF-1.4 b');
      final result = ok(
        await repo.addPageNumbers(
          a,
          const PageNumberOptions(
            position: PageNumberPosition.topRight,
            format: PageNumberFormat.pageOfTotal,
            skipFirstPage: true,
          ),
        ),
      );
      expect(result.message, 'Saved as Book (numbered).pdf.');
      final overlay = editor.stamps.single.single as PageLabelOverlay;
      expect(overlay.position, PageNumberPosition.topRight);
      expect(overlay.labels, [null, 'Page 1 of 2', 'Page 2 of 2']);
    });

    test('page numbers refuse locked PDFs and bad start numbers', () async {
      final a = await add('Book.pdf', '%PDF-1.4 b');
      expect(
        err(await repo.addPageNumbers(a, const PageNumberOptions(startAt: 0)))
            .message,
        contains('Start at a number'),
      );
      editor.pageCount = 1;
      expect(
        err(
          await repo.addPageNumbers(
            a,
            const PageNumberOptions(skipFirstPage: true),
          ),
        ).message,
        'This PDF has only one page to number.',
      );
      editor.encrypted = true;
      expect(
        err(await repo.addPageNumbers(a, const PageNumberOptions())).message,
        contains('Use Unlock PDF first'),
      );
      expect(editor.stamps, isEmpty);
    });

    test('sign places the drawn signature on the chosen page', () async {
      final a = await add('Contract.pdf', '%PDF-1.4 c');
      const signature = Signature([
        [(x: 0, y: 0), (x: 40, y: 10)],
      ]);
      const placement = PagePlacement(
        pageIndex: 2,
        left: 0.5,
        top: 0.8,
        width: 0.3,
        height: 0.05,
      );
      final result = ok(
        await repo.sign(a, signature, SignatureInk.blue, placement),
      );
      expect(result.message, 'Saved as Contract (signed).pdf.');
      expect(renderer.signatures.single, (signature, SignatureInk.blue));
      final overlay = editor.stamps.single.single as PlacedImageOverlay;
      expect(overlay.placement, placement);
    });

    test('sign needs a signature inside the page', () async {
      final a = await add('Contract.pdf', '%PDF-1.4 c');
      const inside = PagePlacement(
        pageIndex: 0,
        left: 0.1,
        top: 0.1,
        width: 0.2,
        height: 0.1,
      );
      expect(
        err(await repo.sign(a, const Signature([]), SignatureInk.black, inside))
            .message,
        'Draw your signature first.',
      );
      expect(
        err(
          await repo.sign(
            a,
            const Signature([
              [(x: 1, y: 1)],
            ]),
            SignatureInk.black,
            const PagePlacement(
              pageIndex: 0,
              left: 0.9,
              top: 0.1,
              width: 0.2,
              height: 0.1,
            ),
          ),
        ).message,
        'Place the signature inside the page.',
      );
    });
    test('edit lists library pictures with their paths', () async {
      await add('a.pdf', '%PDF-1.4 a');
      final logo = await add('logo.png', 'png bytes');
      final gone = await add('old.jpg', 'jpg bytes');
      ok(await files.moveToRecycleBin(documentIds: {gone}));

      final pictures = ok(await repo.pictures());
      expect(pictures.map((p) => p.documentId), [logo]);
      expect(pictures.single.name, 'logo.png');
      expect(await File(pictures.single.path).readAsString(), 'png bytes');
    });

    test('edit draws text, pictures and cover boxes in order', () async {
      final a = await add('Form.pdf', '%PDF-1.4 f');
      final logo = await add('logo.png', 'png bytes');
      const box = PagePlacement(
        pageIndex: 1,
        left: 0.1,
        top: 0.2,
        width: 0.3,
        height: 0.05,
      );
      const text = TextEdit(
        box,
        text: 'Paid in full',
        color: EditTextColor.red,
        bold: true,
      );
      final result = ok(
        await repo.edit(a, [
          const CoverEdit(box, color: CoverColor.black),
          text,
          PictureEdit(box, documentId: logo),
        ]),
      );
      expect(result.message, 'Saved as Form (edited).pdf.');
      expect(await names(), contains('Form (edited).pdf'));
      final overlays = editor.stamps.single;
      expect(overlays, hasLength(3));
      final cover = overlays[0] as FilledBoxOverlay;
      expect(cover.placement, box);
      expect(cover.argb, CoverColor.black.argb);
      expect((overlays[1] as PlacedImageOverlay).placement, box);
      expect((overlays[2] as PlacedImageOverlay).placement, box);
      expect(renderer.texts.single, text);
      expect(String.fromCharCodes(renderer.pictures.single), 'png bytes');
    });

    test('edit explains what is wrong', () async {
      final a = await add('Form.pdf', '%PDF-1.4 f');
      final notes = await add('notes.txt', 'text');
      const inside = PagePlacement(
        pageIndex: 0,
        left: 0.1,
        top: 0.1,
        width: 0.2,
        height: 0.1,
      );
      Future<String> problem(List<PdfEdit> edits) async =>
          err(await repo.edit(a, edits)).message;

      expect(
        await problem(const []),
        'Add text, a picture or a cover box first.',
      );
      expect(
        await problem(const [TextEdit(inside, text: '   ')]),
        'A text box is empty.',
      );
      expect(
        await problem(const [
          CoverEdit(
            PagePlacement(
              pageIndex: 0,
              left: 0.9,
              top: 0.1,
              width: 0.2,
              height: 0.1,
            ),
          ),
        ]),
        'Keep every item inside the page.',
      );
      expect(
        await problem([
          for (var i = 0; i <= PdfEdit.maxItems; i++) const CoverEdit(inside),
        ]),
        startsWith('Add up to ${PdfEdit.maxItems} items'),
      );
      expect(
        await problem([PictureEdit(inside, documentId: notes)]),
        'Only pictures can be added to a page.',
      );
      renderer.pictureError = const FailureException(
        UnsupportedFileFailure('This picture could not be read.'),
      );
      final logo = await add('logo.png', 'not really a png');
      expect(
        await problem([PictureEdit(inside, documentId: logo)]),
        'This picture could not be read.',
      );
      expect(editor.stamps, isEmpty);
    });

    Future<int> addBytes(String name, List<int> bytes) =>
        add(name, String.fromCharCodes(bytes));

    test('lists Word and text files for Word to PDF', () async {
      await add('a.pdf', '%PDF-1.4 a');
      final t = await add('notes.txt', 'hello');
      final w = await addBytes(
        'Letter.docx',
        DocxCodec.write(['Dear'], title: 'x'),
      );
      final docs = ok(await repo.wordDocuments());
      expect(docs.map((d) => d.id), unorderedEquals([t, w]));
    });

    test('PDF to Word keeps each page, using OCR text for scans', () async {
      pageReader.embedded = ['Typed page', ''];
      final a = await add('Mixed.pdf', '%PDF-1.4 m');
      final now = DateTime.now();
      await db
          .into(db.ocrPages)
          .insert(
            OcrPagesCompanion.insert(
              documentId: a,
              pageNo: 2,
              body: 'Scanned page',
              language: 'eng',
              createdAt: now,
              updatedAt: now,
            ),
          );

      final result = ok(await repo.pdfToWord(a));
      expect(result.message, startsWith('Saved as Mixed.docx.'));
      final row = await (db.select(
        db.documents,
      )..where((d) => d.id.equals(result.documentIds.single))).getSingle();
      expect(row.fileType, DocumentFileType.word);
      final bytes = await storage.resolve(row.relativePath).readAsBytes();
      expect(DocxCodec.readText(bytes), ['Typed page', 'Scanned page']);
    });

    test('PDF to Excel: tables from words, OCR text for scans', () async {
      pageReader.embedded = ['Typed', ''];
      WordBox word(String text, double left, double top) =>
          WordBox(text, left, top, left + text.length * 5, top + 10);
      pageReader.words = {
        1: [
          word('Item', 40, 20),
          word('Price', 300, 20),
          word('Tea', 40, 40),
          word('80', 300, 40),
        ],
      };
      final a = await add('Bill.pdf', '%PDF-1.4 b');
      final now = DateTime.now();
      await db
          .into(db.ocrPages)
          .insert(
            OcrPagesCompanion.insert(
              documentId: a,
              pageNo: 2,
              body: 'Pens  10\nTotal  90',
              language: 'eng',
              createdAt: now,
              updatedAt: now,
            ),
          );
      final tables = ok(await repo.pageTables(a));
      expect(tables[0].rows, [
        ['Item', 'Price'],
        ['Tea', '80'],
      ]);
      expect(tables[1].rows, [
        ['Pens', '10'],
        ['Total', '90'],
      ]);
      expect(tables[1].fromRecognisedText, isTrue);

      final result = ok(await repo.saveExcel(a, tables, oneSheet: false));
      expect(result.message, 'Saved as Bill.xlsx.');
      final row = await (db.select(
        db.documents,
      )..where((d) => d.id.equals(result.documentIds.single))).getSingle();
      expect(row.fileType, DocumentFileType.excel);
      final zip = ZipDecoder().decodeBytes(
        await storage.resolve(row.relativePath).readAsBytes(),
      );
      expect(
        zip.files.map((f) => f.name),
        containsAll(['xl/worksheets/sheet1.xml', 'xl/worksheets/sheet2.xml']),
      );
    });

    test('PDF to Excel explains a PDF without text or columns', () async {
      pageReader.embedded = [''];
      final a = await add('Scan.pdf', '%PDF-1.4 s');
      expect(
        err(await repo.pageTables(a)).message,
        'This PDF has no text. Use Text recognition (OCR) on it first.',
      );
      expect(
        err(await repo.saveExcel(a, const [PageTable(1, [])], oneSheet: true))
            .message,
        'There are no rows to save.',
      );
      final plain = ok(
        await repo.saveExcel(a, const [
          PageTable(1, [
            ['Dear Arun,'],
          ]),
        ], oneSheet: true),
      );
      expect(
        plain.message,
        'Saved as Scan.xlsx. No columns were found, so each line is in one '
        'cell.',
      );
    });

    test('PDF to Word needs some text', () async {
      pageReader.embedded = ['', '  '];
      final a = await add('Scan.pdf', '%PDF-1.4 s');
      expect(
        err(await repo.pdfToWord(a)).message,
        contains('Text recognition (OCR)'),
      );
    });

    test('Word to PDF draws the text of .docx and .txt files', () async {
      final w = await addBytes(
        'Letter.docx',
        DocxCodec.write(['Dear Ravi,', 'Page two'], title: 'x'),
      );
      final result = ok(await repo.wordToPdf(w));
      expect(result.message, startsWith('Saved as Letter.pdf.'));
      expect(textWriter.written.single.map((p) => p.text), [
        'Dear Ravi,',
        'Page two',
      ]);

      final t = await add('todo.txt', 'Buy milk');
      ok(await repo.wordToPdf(t));
      expect(textWriter.written.last.single.text, 'Buy milk');
      expect(await names(), contains('todo.pdf'));
    });

    test('Word to PDF refuses .doc, empty and other files', () async {
      final doc = await addBytes('Old.doc', [0xD0, 0xCF, 0x11, 0xE0, 1, 2]);
      expect(err(await repo.wordToPdf(doc)).message, contains('.docx'));
      final empty = await add('blank.txt', '   ');
      expect(
        err(await repo.wordToPdf(empty)).message,
        'This file has no text to convert.',
      );
      final pdf = await add('a.pdf', '%PDF-1.4');
      expect(err(await repo.wordToPdf(pdf)), isA<UnsupportedFileFailure>());
      expect(textWriter.written, isEmpty);
    });

    test('compress saves a smaller copy and reports both sizes', () async {
      final a = await add('Big.pdf', '%PDF-1.4 ${'x' * 5000}');
      editor.compressedBytes = 1000;
      final result = ok(await repo.compress(a, CompressionLevel.strong));
      expect(result.message, contains('Big (compressed).pdf'));
      expect(result.message, contains('→'));
      expect(editor.compressions.single, (72, 50));
    });

    test('compress saves nothing when the copy is not smaller', () async {
      final a = await add('Small.pdf', '%PDF-1.4 tiny');
      editor.compressedBytes = 13;
      expect(
        err(await repo.compress(a, CompressionLevel.light)).message,
        contains('already compact'),
      );
      expect(await names(), isNot(contains('Small (compressed).pdf')));
      expect(storage.tempDir.listSync(), isEmpty);
    });
    test('page texts and saving notes as a text file', () async {
      final a = await add('Guide.pdf', '%PDF-1.4 g');
      expect(ok(await repo.pageTexts(a)), ['Page one text', 'Page two text']);
      final saved = ok(
        await repo.saveText(a, 'Guide - key points', '• Point (page 1)'),
      );
      expect(saved.message, 'Saved as Guide - key points.txt.');
      final row = await (db.select(
        db.documents,
      )..where((d) => d.id.equals(saved.documentIds.single))).getSingle();
      expect(row.fileType, DocumentFileType.text);
      expect(
        await storage.resolve(row.relativePath).readAsString(),
        '• Point (page 1)',
      );
    });
  });

  group('PdfToolBloc', () {
    late AppDatabase db;
    late TempStorageDirectories dirs;
    late FileRepositoryImpl files;
    late FakePdfEditor editor;
    late FakePdfPageReader reader;
    late PdfToolBloc bloc;

    setUp(() async {
      db = inMemoryDatabase();
      dirs = await TempStorageDirectories.create();
      final logger = silentLogger();
      final storage = AppStorageService(
        directories: dirs,
        backupExclusion: RecordingBackupExclusion(),
        logger: logger,
      );
      await storage.init();
      final errors = ErrorMapper(logger);
      files = FileRepositoryImpl(db, storage, errors, logger);
      reader = FakePdfPageReader(['Text']);
      editor = FakePdfEditor();
      bloc = PdfToolBloc(
        PdfToolsRepositoryImpl(
          db,
          storage,
          files,
          editor,
          FakeOverlayRenderer(),
          reader,
          FakeTextPdfWriter(),
          errors,
          logger,
        ),
      );
    });

    tearDown(() async {
      await bloc.close();
      await db.close();
      await dirs.dispose();
    });

    Future<int> add(String name) async {
      final staged = ok(
        await files.stageImport([textSource(name, '%PDF-1.4 $name')]),
      );
      return ok(await files.commitImport(staged.items, includeDuplicates: true))
          .documentIds
          .single;
    }

    Future<PdfToolState> settle(bool Function(PdfToolState) done) =>
        bloc.stream.firstWhere(done);

    test('merge keeps the chosen order and reports the result', () async {
      final a = await add('a.pdf');
      final b = await add('b.pdf');
      final c = await add('c.pdf');
      bloc.add(const PdfToolStarted());
      await settle((s) => s.status == PdfToolStatus.ready);

      bloc
        ..add(PdfToolDocumentToggled(a))
        ..add(PdfToolDocumentToggled(b))
        ..add(PdfToolDocumentToggled(c))
        ..add(PdfToolDocumentToggled(b))
        ..add(PdfToolDocumentToggled(b))
        ..add(const PdfToolSelectionReordered(2, 0));
      await settle((s) => s.selectedIds.length == 3 && s.selectedIds[0] == b);
      expect(bloc.state.selectedIds, [b, a, c]);

      bloc.add(const PdfToolMergeRequested('Joined'));
      final done = await settle((s) => s.result != null);
      expect(done.result!.message, 'Merged 3 PDFs into Joined.pdf.');
      expect(done.documents.map((d) => d.name), contains('Joined.pdf'));
      expect(editor.merges.single, hasLength(3));
    });

    test('Cancel stops a running job and nothing is saved', () async {
      final a = await add('a.pdf');
      final b = await add('b.pdf');
      bloc.add(const PdfToolStarted());
      await settle((s) => s.status == PdfToolStatus.ready);
      bloc
        ..add(PdfToolDocumentToggled(a))
        ..add(PdfToolDocumentToggled(b));
      await settle((s) => s.selectedIds.length == 2);

      editor.mergeGate = Completer<void>();
      bloc.add(const PdfToolMergeRequested('Both'));
      await settle((s) => s.status == PdfToolStatus.working);
      bloc.add(const PdfToolCancelRequested());
      await pumpEventQueue();
      editor.mergeGate!.complete();

      final done = await settle((s) => s.failure != null);
      expect(done.failure, isA<CancelledFailure>());
      expect(done.status, PdfToolStatus.ready);
      expect(done.result, isNull);
      expect(editor.merges, hasLength(1));
      final docs = await db.select(db.documents).get();
      expect(docs.map((d) => d.name), isNot(contains('Both.pdf')));
    });

    test('split shows range mistakes next to the field', () async {
      final a = await add('r.pdf');
      bloc
        ..add(const PdfToolStarted())
        ..add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);

      bloc.add(const PdfToolSplitRequested(everyPage: false, ranges: '2-9'));
      final bad = await settle((s) => s.inputError != null);
      expect(bad.inputError, 'This PDF has only 3 pages.');

      bloc.add(const PdfToolSplitRequested(everyPage: true));
      final done = await settle((s) => s.result != null);
      expect(done.result!.documentIds, hasLength(3));
      expect(done.inputError, isNull);
    });

    test('organize edits pages and keeps at least one', () async {
      editor.pageCount = 2;
      final a = await add('o.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.pages.length == 2);

      bloc
        ..add(const PdfToolPageRotated(1))
        ..add(const PdfToolPageMoved(1, 0))
        ..add(const PdfToolPageRemoved(1));
      await settle((s) => s.pages.length == 1);
      expect(bloc.state.pages, const [PageSpec(1, quarterTurns: 1)]);

      bloc.add(const PdfToolPageRemoved(0));
      final refused = await settle((s) => s.failure != null);
      expect(refused.failure!.message, 'Keep at least one page.');
      expect(refused.pages, hasLength(1));
    });

    test('a wrong unlock password is shown as a field error', () async {
      editor
        ..encrypted = true
        ..password = 'pw';
      final a = await add('l.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);

      bloc.add(const PdfToolUnlockRequested('nope'));
      final wrong = await settle(
        (s) => s.inputError != null && s.status == PdfToolStatus.ready,
      );
      expect(wrong.inputError, 'That password is not correct.');
      expect(wrong.failure, isNull);

      bloc.add(const PdfToolUnlockRequested('pw'));
      final done = await settle((s) => s.result != null);
      expect(done.inputError, isNull);
    });

    test('an unreadable PDF is reported and not selected', () async {
      editor.failWith = const FailureException(CorruptedFileFailure());
      final a = await add('bad.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      final failed = await settle((s) => s.failure != null);
      expect(failed.failure, isA<CorruptedFileFailure>());
      expect(failed.selectedIds, isEmpty);
      expect(failed.info, isNull);
    });

    test('watermark text mistakes show next to the field', () async {
      final a = await add('w.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);

      bloc.add(const PdfToolWatermarkRequested(WatermarkOptions(text: '')));
      final bad = await settle((s) => s.inputError != null);
      expect(bad.inputError, 'Enter the watermark text.');

      bloc.add(const PdfToolWatermarkRequested(WatermarkOptions()));
      final done = await settle((s) => s.result != null);
      expect(done.inputError, isNull);
      expect(done.result!.message, 'Saved as w (watermarked).pdf.');
    });

    test('page numbers and signing report the new file', () async {
      final a = await add('n.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);

      bloc.add(const PdfToolPageNumbersRequested(PageNumberOptions()));
      final numbered = await settle((s) => s.result != null);
      expect(numbered.result!.message, 'Saved as n (numbered).pdf.');

      bloc.add(
        const PdfToolSignRequested(
          Signature([
            [(x: 0, y: 0), (x: 5, y: 5)],
          ]),
          SignatureInk.black,
          PagePlacement(pageIndex: 0, left: 0, top: 0, width: 0.5, height: 0.1),
        ),
      );
      final signed = await settle(
        (s) => s.result?.message == 'Saved as n (signed).pdf.',
      );
      expect(signed.failure, isNull);
    });
    test('edit loads pictures and saves an edited copy', () async {
      final a = await add('e.pdf');
      bloc.add(const PdfToolPicturesRequested());
      final loaded = await settle((s) => s.pictures != null);
      expect(loaded.pictures, isEmpty);

      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);
      bloc.add(
        const PdfToolEditRequested([
          TextEdit(
            PagePlacement(
              pageIndex: 0,
              left: 0.1,
              top: 0.1,
              width: 0.3,
              height: 0.05,
            ),
            text: 'Approved',
          ),
        ]),
      );
      final saved = await settle((s) => s.result != null);
      expect(saved.result!.message, 'Saved as e (edited).pdf.');
      expect(editor.stamps.single, hasLength(1));
    });

    test(
      'PDF to Excel finds tables, then saves; a new PDF clears them',
      () async {
        reader.words = {
          1: const [WordBox('Text', 10, 10, 30, 20)],
        };
        final a = await add('t.pdf');
        final other = await add('u.pdf');
        bloc.add(PdfToolDocumentPicked(a));
        await settle((s) => s.info != null);
        bloc.add(const PdfToolTablesRequested());
        final found = await settle((s) => s.tables != null);
        expect(found.tables!.single.rows, [
          ['Text'],
        ]);
        bloc.add(const PdfToolExcelSaveRequested(oneSheet: true));
        final saved = await settle((s) => s.result != null);
        expect(saved.result!.message, startsWith('Saved as t.xlsx.'));

        bloc.add(PdfToolDocumentPicked(other));
        final cleared = await settle((s) => s.info?.documentId == other);
        expect(cleared.tables, isNull);
      },
    );

    test('Word to PDF lists Word files and converts the chosen one', () async {
      await add('a.pdf');
      final staged = ok(
        await files.stageImport([textSource('notes.txt', 'Hello there')]),
      );
      final t = ok(
        await files.commitImport(staged.items, includeDuplicates: true),
      ).documentIds.single;
      bloc.add(const PdfToolStarted(wordFiles: true));
      final ready = await settle((s) => s.status == PdfToolStatus.ready);
      expect(ready.documents.map((d) => d.id), [t]);

      bloc
        ..add(PdfToolDocumentToggled(t))
        ..add(const PdfToolFromWordRequested());
      final done = await settle((s) => s.result != null);
      expect(done.result!.message, startsWith('Saved as notes.pdf.'));
      // The list stays a list of Word and text files.
      expect(done.documents.map((d) => d.name), ['notes.txt']);
    });

    test('compress and PDF to Word run on the picked PDF', () async {
      final a = await add('c.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);
      bloc.add(const PdfToolToWordRequested());
      final word = await settle((s) => s.result != null);
      expect(word.result!.message, startsWith('Saved as c.docx.'));

      editor.compressedBytes = 100; // Not smaller than the original.
      bloc.add(const PdfToolCompressRequested(CompressionLevel.balanced));
      final compressed = await settle((s) => s.failure != null);
      expect(compressed.failure!.message, contains('already compact'));
    });
    test(
      'key points: found once, then cleared when another PDF is picked',
      () async {
        final a = await add('k.pdf');
        final b = await add('other.pdf');
        bloc.add(PdfToolDocumentPicked(a));
        await settle((s) => s.info != null);
        bloc.add(const PdfToolKeyPointsRequested());
        final done = await settle((s) => s.keyPoints != null);
        // The fake reader gives one short line per page: no full sentences.
        expect(done.keyPoints!.points, isEmpty);
        expect(done.failure!.message, contains('No full sentences'));

        bloc.add(PdfToolDocumentPicked(b));
        final next = await settle((s) => s.info?.documentId == b);
        expect(next.keyPoints, isNull);
        expect(next.answers, isEmpty);
      },
    );

    test('ask: checks the question, reuses the index for later ones', () async {
      reader.embedded = [
        'The rent is paid on the first day of each month by bank transfer.',
        'The tenant must give two months notice before leaving the flat.',
      ];
      final a = await add('lease.pdf');
      bloc.add(PdfToolDocumentPicked(a));
      await settle((s) => s.info != null);

      bloc.add(const PdfToolQuestionAsked('  '));
      expect(
        (await settle((s) => s.inputError != null)).inputError,
        'Type a question.',
      );
      bloc.add(const PdfToolQuestionAsked('what is the'));
      expect(
        (await settle((s) => s.inputError?.contains('few words') ?? false))
            .inputError,
        isNotNull,
      );

      bloc.add(const PdfToolQuestionAsked('When is rent paid?'));
      final first = await settle((s) => s.answers.length == 1);
      expect(first.answers.single.matches.first.snippet.pageNumber, 1);
      expect(first.inputError, isNull);

      bloc.add(const PdfToolQuestionAsked('notice before leaving'));
      final second = await settle((s) => s.answers.length == 2);
      expect(second.answers.last.matches.first.snippet.pageNumber, 2);
      // The PDF was read once: the index is kept between questions.
      expect(reader.closed, 1);
    });
  });
}
