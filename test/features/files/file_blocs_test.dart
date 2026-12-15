import 'package:docusmart/core/database/app_database.dart';
import 'package:docusmart/core/errors/error_mapper.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/app_storage_service.dart';
import 'package:docusmart/core/services/external_file_services.dart';
import 'package:docusmart/features/files/data/file_repository_impl.dart';
import 'package:docusmart/features/files/data/files_view_preferences.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/files/presentation/bloc/file_operations_bloc.dart';
import 'package:docusmart/features/files/presentation/bloc/files_bloc.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:docusmart/shared/models/library_models.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

void main() {
  late AppDatabase db;
  late TempStorageDirectories dirs;
  late AppStorageService storage;
  late FileRepositoryImpl repo;
  late FakeFilePickerService picker;
  late FakeShareService share;
  late FakeAppLauncher launcher;
  late FileOperationsBloc ops;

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
    repo = FileRepositoryImpl(db, storage, ErrorMapper(logger), logger);
    picker = FakeFilePickerService();
    share = FakeShareService();
    launcher = FakeAppLauncher();
    ops = FileOperationsBloc(
      repository: repo,
      picker: picker,
      share: share,
      launcher: launcher,
      logger: logger,
    );
  });

  tearDown(() async {
    await ops.close();
    await db.close();
    await dirs.dispose();
  });

  Future<FileOperationsState> settle(
    bool Function(FileOperationsState s) until,
  ) => ops.stream.firstWhere(until).timeout(const Duration(seconds: 5));

  Future<List<Document>> rootDocs() async =>
      (await repo.listFolder() as Ok<FolderListing>).value.documents;

  group('FileOperationsBloc import', () {
    test('imports picked files and reports a summary', () async {
      picker.next = [textSource('a.txt', '1'), textSource('b.txt', '2')];
      ops.add(const ImportRequested());
      final done = await settle((s) => s.message != null);
      expect(done.message!.text, 'Imported 2 files.');
      expect(done.importPhase, ImportPhase.idle);
      expect(picker.clearCalls, 1);
      expect((await rootDocs()).map((d) => d.name), ['a.txt', 'b.txt']);
    });

    test('a cancelled picker does nothing', () async {
      ops.add(const ImportRequested());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ops.state, const FileOperationsState());
    });

    test('picker failure shows an error', () async {
      picker.fail = true;
      ops.add(const ImportRequested());
      final s = await settle((s) => s.message != null);
      expect(s.message!.isError, isTrue);
    });

    test('asks about duplicates, then skips them', () async {
      picker.next = [textSource('a.txt', 'same')];
      ops.add(const ImportRequested());
      await settle((s) => s.message != null);

      picker.next = [
        textSource('copy.txt', 'same'),
        textSource('new.txt', 'x'),
      ];
      ops.add(const ImportRequested());
      final asking = await settle(
        (s) => s.importPhase == ImportPhase.awaitingDecision,
      );
      expect(asking.pendingImport!.duplicateCount, 1);

      ops.add(const ImportDuplicatesResolved(importDuplicates: false));
      final done = await settle(
        (s) => s.importPhase == ImportPhase.idle && s.message!.id > 1,
      );
      expect(done.message!.text, 'Imported 1 file. 1 duplicate skipped.');
      expect((await rootDocs()).map((d) => d.name), ['a.txt', 'new.txt']);
    });

    test('cancelling at the duplicate question imports nothing', () async {
      picker.next = [textSource('a.txt', 'same')];
      ops.add(const ImportRequested());
      await settle((s) => s.message != null);

      picker.next = [textSource('b.txt', 'same')];
      ops.add(const ImportRequested());
      await settle((s) => s.importPhase == ImportPhase.awaitingDecision);
      ops.add(const ImportCancelRequested());
      final done = await settle((s) => s.message?.text == 'Import cancelled.');
      expect(done.importPhase, ImportPhase.idle);
      expect(await rootDocs(), hasLength(1));
      expect(storage.tempDir.listSync(), isEmpty);
    });

    test('summary text covers all cases', () {
      expect(
        FileOperationsBloc.importSummary(
          const ImportResult(imported: 1, skippedDuplicates: 2, failed: 1),
        ),
        'Imported 1 file. 2 duplicates skipped. 1 file could not be imported.',
      );
      expect(
        FileOperationsBloc.importSummary(
          const ImportResult(imported: 0, skippedDuplicates: 1, failed: 0),
        ),
        'No files were imported. 1 duplicate skipped.',
      );
    });
  });

  group('FileOperationsBloc Open PDF', () {
    test('adds a new PDF to the library and asks to open it', () async {
      picker.nextPdf = textSource('Guide.pdf', '%PDF-1.4 guide');
      ops.add(const OpenPdfRequested());
      final done = await settle((s) => s.openRequest != null);
      final docs = await rootDocs();
      expect(docs.map((d) => d.name), ['Guide.pdf']);
      expect(done.openRequest!.documentId, docs.single.id);
      expect(done.message!.text, 'Added to your library.');
      expect(done.importPhase, ImportPhase.idle);
      expect(picker.clearCalls, 1);
    });

    test('a PDF already in the library opens that copy', () async {
      picker.next = [textSource('Guide.pdf', '%PDF-1.4 same')];
      ops.add(const ImportRequested());
      await settle((s) => s.message != null);
      final existing = (await rootDocs()).single;

      picker.nextPdf = textSource('Other name.pdf', '%PDF-1.4 same');
      ops.add(const OpenPdfRequested());
      final done = await settle((s) => s.openRequest != null);
      expect(done.openRequest!.documentId, existing.id);
      expect(done.message!.text, 'This PDF is already in DocuSmart.');
      expect(await rootDocs(), hasLength(1));
      expect(done.pendingImport, isNull);
    });

    test('each open is a new request, even for the same document', () async {
      picker.nextPdf = textSource('Guide.pdf', '%PDF-1.4 g');
      ops.add(const OpenPdfRequested());
      final first = (await settle((s) => s.openRequest != null)).openRequest!;
      ops.add(const OpenPdfRequested());
      final second = (await settle(
        (s) => s.openRequest != null && s.openRequest != first,
      )).openRequest!;
      expect(second.documentId, first.documentId);
      expect(second.id, isNot(first.id));
    });

    test('a file that is not a PDF is rejected and not kept', () async {
      picker.nextPdf = textSource('notes.txt', 'hello');
      ops.add(const OpenPdfRequested());
      final done = await settle((s) => s.message != null);
      expect(done.message!.text, 'This file is not a valid PDF.');
      expect(done.message!.isError, isTrue);
      expect(done.openRequest, isNull);
      expect(await rootDocs(), isEmpty);
    });

    test('a cancelled picker does nothing', () async {
      ops.add(const OpenPdfRequested());
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(ops.state, const FileOperationsState());
    });

    test('picker failure shows an error', () async {
      picker.fail = true;
      ops.add(const OpenPdfRequested());
      final s = await settle((s) => s.message != null);
      expect(s.message!.text, 'The file picker could not be opened.');
      expect(s.message!.isError, isTrue);
    });
  });

  group('FileOperationsBloc repository lookup', () {
    test('documentIdWithChecksum ignores the recycle bin', () async {
      picker.next = [textSource('a.pdf', '%PDF-1.4 a')];
      ops.add(const ImportRequested());
      await settle((s) => s.message != null);
      final doc = (await rootDocs()).single;
      Future<int?> lookup() async =>
          (await repo.documentIdWithChecksum(doc.checksum) as Ok<int?>).value;
      expect(await lookup(), doc.id);
      await repo.moveToRecycleBin(documentIds: {doc.id});
      expect(await lookup(), isNull);
    });
  });

  group('FileOperationsBloc mutations', () {
    Future<Document> importOne(String name) async {
      picker.next = [textSource(name, name)];
      ops.add(const ImportRequested());
      await settle(
        (s) => s.importPhase == ImportPhase.idle && s.message != null,
      );
      return (await rootDocs()).firstWhere((d) => d.name == name);
    }

    test('create folder success and duplicate-name error', () async {
      ops.add(const FolderCreateRequested('Bills'));
      expect(
        (await settle((s) => s.message != null)).message!.text,
        'Folder created.',
      );
      ops.add(const FolderCreateRequested('Bills'));
      final err = await settle((s) => s.message!.isError);
      expect(err.message!.text, 'A folder with this name already exists here.');
    });

    test('share prepares named copies and opens the share sheet', () async {
      final doc = await importOne('report.txt');
      ops.add(DocumentsShareRequested({doc.id}));
      await settle((s) => !s.busy && share.shared.isNotEmpty);
      expect(share.shared.single.single.path, endsWith('report.txt'));
    });

    test('open externally reports when no app can open the file', () async {
      final doc = await importOne('x.abc');
      launcher.result = ExternalOpenResult.noApp;
      ops.add(DocumentOpenExternallyRequested(doc.id));
      final s = await settle(
        (s) => s.message?.text.startsWith('No app') ?? false,
      );
      expect(s.message!.isError, isTrue);
      expect(launcher.opened, hasLength(1));
    });

    test('recycle, restore and delete forever', () async {
      final doc = await importOne('a.txt');
      ops.add(ItemsRecycleRequested(documentIds: {doc.id}));
      await settle((s) => s.message?.text == 'Moved to the recycle bin.');
      expect(await rootDocs(), isEmpty);

      ops.add(ItemsRestoreRequested(documentIds: {doc.id}));
      await settle((s) => s.message?.text == 'Restored.');
      expect(await rootDocs(), hasLength(1));

      ops
        ..add(ItemsRecycleRequested(documentIds: {doc.id}))
        ..add(ItemsDeleteForeverRequested(documentIds: {doc.id}));
      await settle((s) => s.message?.text == 'Deleted permanently.');
      expect(await db.select(db.documents).get(), isEmpty);
    });
  });

  group('FilesBloc', () {
    late InMemoryPreferencesStore prefs;

    setUp(() => prefs = InMemoryPreferencesStore());

    FilesBloc build({int? folderId}) => FilesBloc(
      folderId: folderId,
      repository: repo,
      preferences: FilesViewPreferences(prefs),
    );

    Future<FilesState> settleFiles(
      FilesBloc bloc,
      bool Function(FilesState s) until,
    ) => bloc.stream.firstWhere(until).timeout(const Duration(seconds: 5));

    test('loads, then refreshes itself when the library changes', () async {
      final bloc = build()..add(const FilesStarted());
      final empty = await settleFiles(
        bloc,
        (s) => s.status == FilesStatus.success,
      );
      expect(empty.isEmpty, isTrue);

      await repo.createFolder('New');
      final updated = await settleFiles(bloc, (s) => s.folders.isNotEmpty);
      expect(updated.folders.single.name, 'New');
      await bloc.close();
    });

    test('filter, sort and view mode are applied and remembered', () async {
      await repo.commitImport(
        (await repo.stageImport([
          textSource('b.pdf', '%PDF'),
          textSource('a.txt', 'aa'),
        ]) as Ok<StagedImportBatch>).value.items,
      );
      final bloc = build()..add(const FilesStarted());
      await settleFiles(bloc, (s) => s.status == FilesStatus.success);

      bloc.add(const FilesFilterChanged(DocumentFileType.pdf));
      final filtered = await settleFiles(
        bloc,
        (s) => s.status == FilesStatus.success && s.filter != null,
      );
      expect(filtered.documents.map((d) => d.name), ['b.pdf']);

      bloc
        ..add(const FilesFilterChanged(null))
        ..add(const FilesSortChanged(FileSort(ascending: false)))
        ..add(const FilesViewModeChanged(FileViewMode.grid));
      final sorted = await settleFiles(
        bloc,
        (s) =>
            !s.sort.ascending &&
            s.documents.length == 2 &&
            s.viewMode == FileViewMode.grid,
      );
      expect(sorted.documents.map((d) => d.name), ['b.pdf', 'a.txt']);
      expect(
        FilesViewPreferences(prefs).sort,
        const FileSort(ascending: false),
      );
      expect(FilesViewPreferences(prefs).viewMode, FileViewMode.grid);
      await bloc.close();
    });

    test(
      'selection toggles, select all, and is pruned after deletion',
      () async {
        final folder = (await repo.createFolder('F') as Ok<Folder>).value;
        final bloc = build()..add(const FilesStarted());
        await settleFiles(bloc, (s) => s.folders.isNotEmpty);

        bloc.add(FilesFolderSelectionToggled(folder.id));
        expect(
          (await settleFiles(bloc, (s) => s.isSelecting)).selectionCount,
          1,
        );

        await repo.moveToRecycleBin(folderIds: {folder.id});
        final after = await settleFiles(bloc, (s) => s.folders.isEmpty);
        expect(after.isSelecting, isFalse);
        await bloc.close();
      },
    );

    test('a missing folder shows not found', () async {
      final bloc = build(folderId: 404)..add(const FilesStarted());
      final s = await settleFiles(bloc, (s) => s.status == FilesStatus.failure);
      expect(s.failure, isNotNull);
      await bloc.close();
    });

    test('loads more pages', () async {
      final staged = await repo.stageImport([
        for (var i = 0; i < 60; i++)
          textSource('f${i.toString().padLeft(2, '0')}.txt', '$i'),
      ]);
      await repo.commitImport((staged as Ok<StagedImportBatch>).value.items);
      final bloc = build()..add(const FilesStarted());
      final first = await settleFiles(
        bloc,
        (s) => s.status == FilesStatus.success,
      );
      expect(first.documents, hasLength(50));
      expect(first.hasMore, isTrue);
      bloc.add(const FilesNextPageRequested());
      final second = await settleFiles(bloc, (s) => s.documents.length == 60);
      expect(second.hasMore, isFalse);
      await bloc.close();
    });
  });
}
