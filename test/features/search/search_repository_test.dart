import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/search/data/search_repository_impl.dart';
import 'package:docusmart/features/search/domain/search_models.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

T ok<T>(Result<T> r) => switch (r) {
  Ok(:final value) => value,
  Err(:final failure) => throw TestFailure('Expected Ok, got $failure'),
};

void main() {
  late AppDatabase db;
  late TempStorageDirectories dirs;
  late FileRepositoryImpl files;
  late SearchRepositoryImpl repo;
  var clock = DateTime(2026, 1, 1);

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
    clock = DateTime(2026, 1, 1);
    repo = SearchRepositoryImpl(db, errors, logger, clock: () => clock);
  });

  tearDown(() async {
    await db.close();
    await dirs.dispose();
  });

  Future<int> add(ImportSource source, {int? folderId}) async {
    final staged = ok(await files.stageImport([source]));
    return ok(
      await files.commitImport(
        staged.items,
        folderId: folderId,
        includeDuplicates: true,
      ),
    ).documentIds.single;
  }

  Future<void> addText(int documentId, int page, String text) => db
      .into(db.ocrPages)
      .insert(
        OcrPagesCompanion.insert(
          documentId: documentId,
          pageNo: page,
          body: text,
          language: 'eng',
          createdAt: clock,
          updatedAt: clock,
        ),
      );

  Future<SearchResults> search(
    String text, {
    DocumentFileType? type,
    bool starred = false,
    SearchSort sort = SearchSort.relevance,
  }) async => ok(
    await repo.search(
      SearchQuery(text: text, fileType: type, starredOnly: starred, sort: sort),
    ),
  );

  List<String> names(SearchResults r) => [
    for (final hit in r.documents) hit.document.name,
  ];

  test('finds documents by name, extension and folder by name', () async {
    final folder = ok(await files.createFolder('Bills 2025'));
    await add(textSource('Electricity bill.txt', 'a'), folderId: folder.id);
    await add(textSource('Water.pdf', '%PDF-1.4 w'));
    await add(textSource('notes.txt', 'b'));

    final bills = await search('bill');
    expect(names(bills), ['Electricity bill.txt']);
    expect(bills.folders.map((f) => f.name), ['Bills 2025']);

    expect(names(await search('PDF')), ['Water.pdf']);
    expect(names(await search('.pdf')), ['Water.pdf']);
    expect((await search('zzz')).isEmpty, isTrue);
    expect((await search('  ')).isEmpty, isTrue);
  });

  test('finds recognised text with page and snippet, Tamil too', () async {
    final id = await add(textSource('Scan 1.pdf', '%PDF-1.4 s'));
    await addText(id, 1, 'Nothing here');
    await addText(
      id,
      3,
      'Customer copy. மின் கட்டணம் for March is due on the 15th.',
    );

    final hit = (await search('கட்டணம்')).documents.single;
    expect(hit.document.id, id);
    expect(hit.nameMatched, isFalse);
    expect(hit.pageNumber, 3);
    expect(hit.snippet, contains('மின் கட்டணம்'));

    // A name match and a text match are one result.
    await addText(id, 2, 'Scan details');
    final both = (await search('scan')).documents.single;
    expect(both.nameMatched, isTrue);
    expect(both.pageNumber, 2);
  });

  test('never returns recycled documents or folders', () async {
    final folder = ok(await files.createFolder('Old bills'));
    final id = await add(textSource('bill.txt', 'x'));
    await addText(id, 1, 'bill text');
    ok(await files.moveToRecycleBin(documentIds: {id}, folderIds: {folder.id}));
    expect((await search('bill')).isEmpty, isTrue);
  });

  test('filters by type and starred, and hides folders then', () async {
    ok(await files.createFolder('Reports'));
    final pdf = await add(textSource('Report.pdf', '%PDF-1.4 r'));
    await add(textSource('Report.txt', 'r'));
    ok(await files.setFavorite({pdf}, favorite: true));

    final onlyPdf = await search('report', type: DocumentFileType.pdf);
    expect(names(onlyPdf), ['Report.pdf']);
    expect(onlyPdf.folders, isEmpty);
    expect(names(await search('report', starred: true)), ['Report.pdf']);
    expect((await search('report')).folders, hasLength(1));
  });

  test('sorts by relevance, name, date and size', () async {
    clock = DateTime(2026, 1, 1);
    await add(textSource('Annual tax summary.txt', 'a' * 30));
    await add(textSource('Tax.txt', 'b'));
    await add(textSource('Old taxes.txt', 'c' * 10));

    expect(names(await search('tax')).first, 'Tax.txt');
    expect(names(await search('tax', sort: SearchSort.name)), [
      'Annual tax summary.txt',
      'Old taxes.txt',
      'Tax.txt',
    ]);
    expect(
      names(await search('tax', sort: SearchSort.largest)).first,
      'Annual tax summary.txt',
    );
    expect(names(await search('tax', sort: SearchSort.newest)), hasLength(3));
  });

  test('treats % and _ in the query as plain characters', () async {
    await add(textSource('100% done.txt', 'a'));
    await add(textSource('1000 done.txt', 'b'));
    await add(textSource('a_b.txt', 'c'));
    await add(textSource('axb.txt', 'd'));
    expect(names(await search('100%')), ['100% done.txt']);
    expect(names(await search('a_b')), ['a_b.txt']);
  });

  test('recent searches: newest first, no duplicates, capped', () async {
    for (var i = 0; i < SearchRepositoryImpl.maxRecentSearches + 3; i++) {
      clock = DateTime(2026, 1, 1, 0, i);
      await repo.addRecentSearch('query $i');
    }
    clock = DateTime(2026, 2, 1);
    await repo.addRecentSearch('query 5');
    await repo.addRecentSearch('   ');
    final recent = ok(await repo.recentSearches());
    expect(recent, hasLength(SearchRepositoryImpl.maxRecentSearches));
    expect(recent.first, 'query 5');
    expect(recent.where((q) => q == 'query 5'), hasLength(1));

    ok(await repo.removeRecentSearch('query 5'));
    expect(ok(await repo.recentSearches()), isNot(contains('query 5')));
    ok(await repo.clearRecentSearches());
    expect(ok(await repo.recentSearches()), isEmpty);
  });

  test('snippetAround and escapeLike', () {
    expect(escapeLike(r'50%_a\b'), r'50\%\_a\\b');
    final body = '${'word ' * 30}MATCH here ${'tail ' * 40}';
    final snippet = snippetAround(body, 'match');
    expect(snippet, startsWith('…'));
    expect(snippet, endsWith('…'));
    expect(snippet, contains('MATCH here'));
    expect(snippetAround('short\ntext', 'none'), 'short text');
  });
}
