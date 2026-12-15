import 'dart:io';

import 'package:bloc_test/bloc_test.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/services/external_file_services.dart';
import 'package:docusmart/features/viewer/domain/viewer_models.dart';
import 'package:docusmart/features/viewer/domain/viewer_repository.dart';
import 'package:docusmart/features/viewer/presentation/bloc/viewer_bloc.dart';
import 'package:docusmart/shared/models/document_enums.dart';
import 'package:docusmart/shared/models/library_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/test_helpers.dart';

class MockViewerRepository extends Mock implements ViewerRepository {}

class MockPrintService extends Mock implements PrintService {}

Document doc({String name = 'book.pdf', int lastPage = 0, int? pageCount}) {
  final ext = name.split('.').last;
  return Document(
    id: 1,
    name: name,
    relativePath: 'Documents/abc',
    folderId: null,
    mimeType: ext == 'pdf' ? 'application/pdf' : 'text/plain',
    extension: ext,
    fileType: ext == 'pdf' ? DocumentFileType.pdf : DocumentFileType.text,
    source: DocumentSource.imported,
    sizeBytes: 10,
    checksum: 'c',
    lastPage: lastPage,
    openCount: 0,
    isFavorite: false,
    isDeleted: false,
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
    pageCount: pageCount,
  );
}

ViewerDocument viewerDoc(Document d) =>
    ViewerDocument(document: d, file: File('/x'), kind: ViewerKind.of(d));

PdfBookmark mark(int page) =>
    PdfBookmark(id: page, pageNumber: page, createdAt: DateTime(2026));

void main() {
  late MockViewerRepository repo;
  late MockPrintService printer;

  setUpAll(() => registerFallbackValue(File('/x')));

  setUp(() {
    repo = MockViewerRepository();
    printer = MockPrintService();
    when(() => repo.bookmarks(1)).thenAnswer((_) async => const Ok([]));
    when(() => repo.saveLastPage(any(), any())).thenAnswer((_) async {});
    when(() => repo.savePageCount(any(), any())).thenAnswer((_) async {});
  });

  ViewerBloc build() => ViewerBloc(
    documentId: 1,
    repository: repo,
    printer: printer,
    logger: silentLogger(),
    saveDelay: Duration.zero,
  );

  blocTest<ViewerBloc, ViewerState>(
    'opens a PDF at the saved page with its bookmarks',
    setUp: () {
      when(
        () => repo.open(1),
      ).thenAnswer((_) async => Ok(viewerDoc(doc(lastPage: 5, pageCount: 9))));
      when(() => repo.bookmarks(1)).thenAnswer((_) async => Ok([mark(2)]));
    },
    build: build,
    act: (bloc) => bloc.add(const ViewerStarted()),
    verify: (bloc) {
      final s = bloc.state;
      expect(s.status, ViewerStatus.ready);
      expect(s.initialPage, 5);
      expect(s.currentPage, 5);
      expect(s.pageCount, 9);
      expect(s.isBookmarked(2), isTrue);
    },
  );

  blocTest<ViewerBloc, ViewerState>(
    'a never-read PDF starts at page 1; non-PDFs load no bookmarks',
    setUp: () =>
        when(() => repo.open(1))
            .thenAnswer((_) async => Ok(viewerDoc(doc(name: 'a.txt')))),
    build: build,
    act: (bloc) => bloc.add(const ViewerStarted()),
    verify: (bloc) {
      expect(bloc.state.initialPage, 1);
      verifyNever(() => repo.bookmarks(any()));
    },
  );

  blocTest<ViewerBloc, ViewerState>(
    'shows the failure and can retry',
    setUp: () {
      var calls = 0;
      when(() => repo.open(1)).thenAnswer(
        (_) async => calls++ == 0
            ? const Err(MissingFileFailure())
            : Ok(viewerDoc(doc())),
      );
    },
    build: build,
    act: (bloc) async {
      bloc.add(const ViewerStarted());
      await Future<void>.delayed(Duration.zero);
      bloc.add(const ViewerStarted());
    },
    expect: () => [
      const ViewerState(
        status: ViewerStatus.failure,
        failure: MissingFileFailure(),
      ),
      const ViewerState(),
      isA<ViewerState>().having((s) => s.status, 'status', ViewerStatus.ready),
    ],
  );

  group('reading position', () {
    setUp(
      () =>
          when(() => repo.open(1))
              .thenAnswer((_) async => Ok(viewerDoc(doc(lastPage: 2)))),
    );

    blocTest<ViewerBloc, ViewerState>(
      'saves only the last page after the reader stops',
      build: build,
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc
          ..add(const ViewerPageChanged(3))
          ..add(const ViewerPageChanged(4))
          ..add(const ViewerPageChanged(5));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      },
      verify: (bloc) {
        expect(bloc.state.currentPage, 5);
        verify(() => repo.saveLastPage(1, 5)).called(1);
        verifyNever(() => repo.saveLastPage(1, 3));
      },
    );

    blocTest<ViewerBloc, ViewerState>(
      'does not save an unchanged page and flushes on close',
      build: () => ViewerBloc(
        documentId: 1,
        repository: repo,
        printer: printer,
        logger: silentLogger(),
        saveDelay: const Duration(hours: 1),
      ),
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const ViewerPageChanged(2));
        bloc.add(const ViewerPageChanged(8));
        await Future<void>.delayed(Duration.zero);
        await bloc.close();
      },
      verify: (_) {
        verify(() => repo.saveLastPage(1, 8)).called(1);
        verifyNever(() => repo.saveLastPage(1, 2));
      },
    );

    blocTest<ViewerBloc, ViewerState>(
      'stores the page count and resets a saved page past the end',
      setUp: () =>
          when(() => repo.open(1))
              .thenAnswer((_) async => Ok(viewerDoc(doc(lastPage: 40)))),
      build: build,
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const ViewerPdfLoaded(10));
      },
      verify: (bloc) {
        expect(bloc.state.pageCount, 10);
        expect(bloc.state.currentPage, 1);
        verify(() => repo.savePageCount(1, 10)).called(1);
      },
    );
  });

  group('bookmarks', () {
    setUp(
      () =>
          when(() => repo.open(1))
              .thenAnswer((_) async => Ok(viewerDoc(doc()))),
    );

    blocTest<ViewerBloc, ViewerState>(
      'toggling adds, then removes',
      setUp: () {
        var stored = <PdfBookmark>[];
        when(() => repo.bookmarks(1)).thenAnswer((_) async => Ok(stored));
        when(() => repo.addBookmark(1, 3)).thenAnswer((_) async {
          stored = [mark(3)];
          return const Ok(null);
        });
        when(() => repo.removeBookmark(1, 3)).thenAnswer((_) async {
          stored = [];
          return const Ok(null);
        });
      },
      build: build,
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const ViewerBookmarkToggled(3));
        await Future<void>.delayed(Duration.zero);
        expect(bloc.state.isBookmarked(3), isTrue);
        bloc.add(const ViewerBookmarkToggled(3));
      },
      verify: (bloc) {
        expect(bloc.state.bookmarks, isEmpty);
        verify(() => repo.addBookmark(1, 3)).called(1);
        verify(() => repo.removeBookmark(1, 3)).called(1);
      },
    );

    blocTest<ViewerBloc, ViewerState>(
      'a failed save shows a message',
      setUp: () =>
          when(() => repo.addBookmark(1, 3))
              .thenAnswer((_) async => const Err(DatabaseFailure())),
      build: build,
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const ViewerBookmarkToggled(3));
      },
      verify: (bloc) {
        expect(bloc.state.message, const DatabaseFailure().message);
        expect(bloc.state.bookmarks, isEmpty);
      },
    );
  });

  group('print', () {
    setUp(
      () =>
          when(() => repo.open(1))
              .thenAnswer((_) async => Ok(viewerDoc(doc()))),
    );

    blocTest<ViewerBloc, ViewerState>(
      'sends the file to the print dialog',
      setUp: () =>
          when(() => printer.printPdf(any(), jobName: any(named: 'jobName')))
              .thenAnswer((_) async => true),
      build: build,
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const ViewerPrintRequested());
      },
      skip: 1,
      expect: () => [
        isA<ViewerState>().having((s) => s.printing, 'printing', true),
        isA<ViewerState>().having((s) => s.printing, 'printing', false),
      ],
      verify: (_) =>
          verify(() => printer.printPdf(any(), jobName: 'book.pdf')).called(1),
    );

    blocTest<ViewerBloc, ViewerState>(
      'a print error shows a message instead of crashing',
      setUp: () =>
          when(() => printer.printPdf(any(), jobName: any(named: 'jobName')))
              .thenThrow(StateError('no printer service')),
      build: build,
      act: (bloc) async {
        bloc.add(const ViewerStarted());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const ViewerPrintRequested());
      },
      verify: (bloc) {
        expect(bloc.state.printing, isFalse);
        expect(bloc.state.message, 'This file could not be printed.');
      },
    );
  });
}
