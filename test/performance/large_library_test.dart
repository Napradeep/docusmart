import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/shared/models/library_models.dart';
import 'package:docusmart/features/home/data/home_repository_impl.dart';
import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/features/search/data/search_repository_impl.dart';
import 'package:docusmart/features/search/domain/search_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_helpers.dart';

/// Seeds a large library and checks that the queries behind Home, the
/// Files list and search stay fast. Budgets are generous (a slow CI
/// machine must not fail them); the printed timings are what matter.
void main() {
  const documentCount = 5000;
  const folderCount = 200;
  const ocrDocuments = 1500;
  const pagesPerDocument = 4;

  late AppDatabase db;
  late TempStorageDirectories dirs;
  late AppStorageService storage;
  late FileRepositoryImpl files;
  late HomeRepositoryImpl home;
  late SearchRepositoryImpl search;

  T ok<T>(Result<T> r) => switch (r) {
    Ok(:final value) => value,
    Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
  };

  Future<(T, int)> timed<T>(String label, Future<T> Function() run) async {
    final watch = Stopwatch()..start();
    final value = await run();
    watch.stop();
    // ignore: avoid_print
    print('PERF $label: ${watch.elapsedMilliseconds} ms');
    return (value, watch.elapsedMilliseconds);
  }

  setUpAll(() async {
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
    home = HomeRepositoryImpl(db, storage, errors);
    search = SearchRepositoryImpl(db, errors, logger);

    final now = DateTime(2026, 1, 1);
    await timed('seed', () async {
      await db.batch((b) {
        for (var i = 0; i < folderCount; i++) {
          b.insert(
            db.folders,
            FoldersCompanion.insert(
              name: 'Folder $i',
              createdAt: now,
              updatedAt: now,
            ),
          );
        }
      });
      const types = DocumentFileType.values;
      final words = ['invoice', 'water', 'bill', 'tax', 'school', 'rent'];
      await db.batch((b) {
        for (var i = 0; i < documentCount; i++) {
          final relative = storage.relativePathFor(
            StorageFolder.documents,
            storage.newStorageFileName('pdf'),
          );
          final folderId = i % 3 == 0 ? null : (i % folderCount) + 1;
          b.insert(
            db.documents,
            DocumentsCompanion.insert(
              name: '${words[i % words.length]} document $i.pdf',
              relativePath: relative,
              folderId: Value(folderId),
              mimeType: 'application/pdf',
              extension: 'pdf',
              fileType: types[i % types.length],
              source: i % 5 == 0
                  ? DocumentSource.scanned
                  : DocumentSource.imported,
              sizeBytes: 1024,
              checksum: i.toRadixString(16).padLeft(64, '0'),
              isFavorite: Value(i % 50 == 0),
              openCount: Value(i % 7),
              lastAccessedAt: Value(
                i % 4 == 0 ? now.add(Duration(minutes: i)) : null,
              ),
              createdAt: now.add(Duration(seconds: i)),
              updatedAt: now,
            ),
          );
        }
      });
      await db.batch((b) {
        for (var d = 1; d <= ocrDocuments; d++) {
          for (var page = 1; page <= pagesPerDocument; page++) {
            b.insert(
              db.ocrPages,
              OcrPagesCompanion.insert(
                documentId: d,
                pageNo: page,
                body:
                    'Page $page of record $d. Customer account ${d * 31}. '
                    'The ${words[d % words.length]} amount is due on the '
                    'tenth. Lorem ipsum dolor sit amet, consectetur '
                    'adipiscing elit, sed do eiusmod tempor incididunt.',
                language: 'eng',
                createdAt: now,
                updatedAt: now,
              ),
            );
          }
        }
      });
      // Real files, so storage usage is measured over many entries.
      final rows = await db.select(db.documents).get();
      for (final row in rows) {
        await storage.resolve(row.relativePath).writeAsBytes(const [1, 2, 3]);
      }
    });
  });

  tearDownAll(() async {
    await db.close();
    await dirs.dispose();
  });

  test('Home dashboard', () async {
    final (dashboard, ms) = await timed(
      'home dashboard',
      () async => ok(await home.loadDashboard()),
    );
    expect(dashboard.stats.documentCount, documentCount);
    expect(dashboard.stats.folderCount, folderCount);
    expect(dashboard.recent, hasLength(HomeRepositoryImpl.sectionSize));
    expect(ms, lessThan(3000));
  });

  test('storage usage over $documentCount files', () async {
    final (bytes, ms) = await timed('storage usage', storage.usedBytes);
    expect(bytes, greaterThanOrEqualTo(documentCount * 3));
    expect(ms, lessThan(3000));
  });

  test('Files list: first and a later page, each sort', () async {
    for (final field in SortField.values) {
      final (listing, ms) = await timed(
        'list root sorted by ${field.name}',
        () async => ok(await files.listFolder(sort: FileSort(field: field))),
      );
      expect(listing.documents, hasLength(50));
      expect(ms, lessThan(1000));
    }
    final (page, ms) = await timed(
      'list root page 20',
      () async => ok(await files.listFolder(offset: 1000)),
    );
    expect(page.documents, hasLength(50));
    expect(ms, lessThan(1000));

    final (filtered, filteredMs) = await timed(
      'list root filtered to PDF',
      () async => ok(await files.listFolder(filter: DocumentFileType.pdf)),
    );
    expect(filtered.documents, isNotEmpty);
    expect(filteredMs, lessThan(1000));
  });

  test('search names and recognised text', () async {
    for (final text in ['invoice', 'account 3100', 'tenth', 'zzzz-none']) {
      final (results, ms) = await timed(
        'search "$text"',
        () async => ok(await search.search(SearchQuery(text: text))),
      );
      if (text == 'zzzz-none') {
        expect(results.isEmpty, isTrue);
      } else {
        expect(results.isEmpty, isFalse);
      }
      expect(ms, lessThan(2000));
    }
    final (_, ms) = await timed(
      'search "bill" starred, newest',
      () async => ok(
        await search.search(
          const SearchQuery(
            text: 'bill',
            starredOnly: true,
            sort: SearchSort.newest,
          ),
        ),
      ),
    );
    expect(ms, lessThan(2000));
  });
}
