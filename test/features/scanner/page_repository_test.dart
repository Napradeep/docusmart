import 'dart:io';
import 'dart:typed_data';

import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/scanner/data/page_renderer.dart';
import 'package:docusmart/features/scanner/data/page_repository_impl.dart';
import 'package:docusmart/features/scanner/data/pdf_builder.dart';
import 'package:docusmart/features/scanner/domain/page_edit.dart';
import 'package:docusmart/features/scanner/domain/page_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/test_helpers.dart';

/// Recognises PNGs by their signature and "renders" a tiny JPEG, so these
/// tests do not need Flutter's engine (covered in page_processing_test).
class FakePageRenderer implements PageRenderer {
  final List<PageEdit> rendered = [];
  bool fail = false;

  @override
  Future<bool> canRead(String path) async {
    final bytes = await File(path).openRead(0, 4).first;
    return bytes.length == 4 && bytes[0] == 0x89 && bytes[1] == 0x50;
  }

  @override
  Future<void> render(String path, PageEdit edit, File output) async {
    if (fail) throw const UnreadableImageException();
    rendered.add(edit);
    final rgba = Uint8List(10 * 14 * 4)..fillRange(0, 10 * 14 * 4, 255);
    await output.writeAsBytes(
      encodePage(
        PageJob(
          rgba: rgba,
          width: 10,
          height: 14,
          matrix: null,
          quarterTurns: edit.quarterTurns,
          jpegQuality: 80,
        ),
      ),
    );
  }
}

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
  late FakeDocumentScanner scanner;
  late FakeFilePickerService picker;
  late FakePageRenderer renderer;
  late PageRepositoryImpl repo;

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
    scanner = FakeDocumentScanner(Directory(p.join(dirs.base.path, 'plugin')));
    picker = FakeFilePickerService();
    renderer = FakePageRenderer();
    repo = PageRepositoryImpl(
      files: files,
      storage: storage,
      scanner: scanner,
      picker: picker,
      renderer: renderer,
      pdfBuilder: const ImagePdfBuilder(),
      errors: errors,
      logger: logger,
    );
  });

  tearDown(() async {
    await db.close();
    await dirs.dispose();
  });

  Future<List<EditablePage>> scanPages(int count) async {
    scanner.nextPages = [for (var i = 0; i < count; i++) pngBytes()];
    final captured = ok(await repo.scan())!;
    return [
      for (final (i, path) in captured.paths.indexed)
        EditablePage(id: i, path: path),
    ];
  }

  group('scan', () {
    test(
      'copies pages into app temp storage and clears the plugin cache',
      () async {
        scanner.nextPages = [pngBytes(), pngBytes()];
        final captured = ok(await repo.scan())!;
        expect(captured.paths, hasLength(2));
        for (final path in captured.paths) {
          expect(p.isWithin(storage.tempDir.path, path), isTrue);
          expect(File(path).existsSync(), isTrue);
        }
        expect(scanner.cacheDir.listSync(), isEmpty);
      },
    );

    test('cancel returns null', () async {
      scanner.nextPages = null;
      expect(ok(await repo.scan()), isNull);
    });

    test('scanner errors become a ScannerFailure with the message', () async {
      scanner.error = const ScannerException('Camera access is off.');
      final failure = err(await repo.scan());
      expect(failure, isA<ScannerFailure>());
      expect(failure.message, 'Camera access is off.');
    });
  });

  group('pickImages', () {
    test('keeps readable images and counts the rest', () async {
      picker.nextImages = [
        imageSource('a.png', pngBytes()),
        textSource('notes.png', 'not an image'),
        imageSource('b.png', pngBytes()),
      ];
      final captured = ok(await repo.pickImages())!;
      expect(captured.paths, hasLength(2));
      expect(captured.skipped, 1);
      expect(picker.clearCalls, 1);
    });

    test('fails when nothing is a readable image', () async {
      picker.nextImages = [textSource('x.jpg', 'nope')];
      expect(err(await repo.pickImages()), isA<CorruptedFileFailure>());
      expect(picker.clearCalls, 1);
    });

    test('cancel returns null', () async {
      expect(ok(await repo.pickImages()), isNull);
    });
  });

  group('save', () {
    test(
      'saves a multi-page PDF into Scanned and removes the temp pages',
      () async {
        final pages = await scanPages(3);
        final progress = <SaveProgress>[];
        final saved = ok(
          await repo.save(
            pages: [
              pages[0].copyWith(edit: const PageEdit(quarterTurns: 1)),
              ...pages.skip(1),
            ],
            name: 'Electricity bill',
            format: SaveFormat.pdf,
            workflow: PageWorkflow.scan,
            onProgress: progress.add,
          ),
        );
        expect(saved.documentIds, hasLength(1));
        expect(renderer.rendered.first.quarterTurns, 1);
        expect(progress.last, const SaveProgress(5, 5));

        final row = await db.select(db.documents).getSingle();
        expect(row.name, 'Electricity bill.pdf');
        expect(row.source, DocumentSource.scanned);
        expect(row.fileType, DocumentFileType.pdf);
        expect(row.relativePath, startsWith('Scanned/'));
        final bytes = await storage.resolve(row.relativePath).readAsBytes();
        expect(String.fromCharCodes(bytes), contains('/Count 3'));

        for (final page in pages) {
          expect(File(page.path).existsSync(), isFalse);
        }
        expect(storage.tempDir.listSync(), isEmpty);
      },
    );

    test('saves images into a folder, one per page', () async {
      final folder = ok(await files.createFolder('Receipts'));
      final pages = await scanPages(2);
      final saved = ok(
        await repo.save(
          pages: pages,
          name: 'Receipt',
          format: SaveFormat.images,
          workflow: PageWorkflow.scan,
          folderId: folder.id,
        ),
      );
      expect(saved.documentIds, hasLength(2));
      final rows = await db.select(db.documents).get();
      expect(rows.map((r) => r.name), [
        'Receipt - page 1.jpg',
        'Receipt - page 2.jpg',
      ]);
      expect(rows.every((r) => r.folderId == folder.id), isTrue);
      expect(rows.every((r) => r.fileType == DocumentFileType.image), isTrue);
    });

    test('images to PDF goes to Converted', () async {
      picker.nextImages = [imageSource('a.png', pngBytes())];
      final captured = ok(await repo.pickImages())!;
      ok(
        await repo.save(
          pages: [EditablePage(id: 0, path: captured.paths.single)],
          name: 'Photos',
          format: SaveFormat.pdf,
          workflow: PageWorkflow.imagesToPdf,
        ),
      );
      final row = await db.select(db.documents).getSingle();
      expect(row.source, DocumentSource.converted);
      expect(row.relativePath, startsWith('Converted/'));
    });

    test('the same scan saved twice is kept twice with unique names', () async {
      for (var i = 0; i < 2; i++) {
        final pages = await scanPages(1);
        ok(
          await repo.save(
            pages: pages,
            name: 'Scan',
            format: SaveFormat.pdf,
            workflow: PageWorkflow.scan,
          ),
        );
      }
      final names = (await db.select(db.documents).get()).map((r) => r.name);
      expect(names, unorderedEquals(['Scan.pdf', 'Scan (1).pdf']));
    });

    test('rejects an empty name or no pages', () async {
      final pages = await scanPages(1);
      expect(
        err(
          await repo.save(
            pages: pages,
            name: '   ',
            format: SaveFormat.pdf,
            workflow: PageWorkflow.scan,
          ),
        ),
        isA<InvalidInputFailure>(),
      );
      expect(
        err(
          await repo.save(
            pages: const [],
            name: 'x',
            format: SaveFormat.pdf,
            workflow: PageWorkflow.scan,
          ),
        ),
        isA<InvalidInputFailure>(),
      );
      // Pages are kept so the user can try again.
      expect(File(pages.single.path).existsSync(), isTrue);
    });

    test('cancel stops without saving and keeps the pages', () async {
      final pages = await scanPages(2);
      final token = CancelToken()..cancel();
      expect(
        err(
          await repo.save(
            pages: pages,
            name: 'x',
            format: SaveFormat.pdf,
            workflow: PageWorkflow.scan,
            cancelToken: token,
          ),
        ),
        isA<CancelledFailure>(),
      );
      expect(await db.select(db.documents).get(), isEmpty);
      expect(pages.every((pg) => File(pg.path).existsSync()), isTrue);
    });

    test('a page that cannot be rendered fails cleanly', () async {
      final pages = await scanPages(1);
      renderer.fail = true;
      expect(
        err(
          await repo.save(
            pages: pages,
            name: 'x',
            format: SaveFormat.pdf,
            workflow: PageWorkflow.scan,
          ),
        ),
        isA<CorruptedFileFailure>(),
      );
      expect(await db.select(db.documents).get(), isEmpty);
    });
  });

  test('discard deletes pages and their empty session folder', () async {
    final pages = await scanPages(2);
    await repo.discard(pages.map((pg) => pg.path));
    expect(storage.tempDir.listSync(), isEmpty);
  });
}
