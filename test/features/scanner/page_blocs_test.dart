import 'package:bloc_test/bloc_test.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/features/scanner/domain/page_edit.dart';
import 'package:docusmart/features/scanner/domain/page_models.dart';
import 'package:docusmart/features/scanner/domain/page_repository.dart';
import 'package:docusmart/features/scanner/presentation/bloc/page_capture_bloc.dart';
import 'package:docusmart/features/scanner/presentation/bloc/page_editor_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class MockPageRepository extends Mock implements PageRepository {}

void main() {
  late MockPageRepository repo;

  setUpAll(() {
    registerFallbackValue(SaveFormat.pdf);
    registerFallbackValue(PageWorkflow.scan);
  });

  setUp(() {
    repo = MockPageRepository();
    when(() => repo.discard(any())).thenAnswer((_) async {});
  });

  group('PageCaptureBloc', () {
    blocTest<PageCaptureBloc, PageCaptureState>(
      'a scan emits busy then captured',
      setUp: () =>
          when(() => repo.scan())
              .thenAnswer((_) async => const Ok(CapturedPages(paths: ['/a']))),
      build: () => PageCaptureBloc(repo),
      act: (b) => b.add(const CaptureScanRequested()),
      expect: () => [
        const PageCaptureState(status: PageCaptureStatus.busy),
        const PageCaptureState(
          status: PageCaptureStatus.captured,
          captured: CapturedPages(paths: ['/a']),
        ),
      ],
    );

    blocTest<PageCaptureBloc, PageCaptureState>(
      'cancelling returns to idle; failures are reported',
      setUp: () {
        when(() => repo.pickImages()).thenAnswer((_) async => const Ok(null));
        when(() => repo.scan())
            .thenAnswer((_) async => const Err(ScannerFailure('No camera')));
      },
      build: () => PageCaptureBloc(repo),
      act: (b) async {
        b.add(const CapturePickRequested(PageWorkflow.imagesToPdf));
        await Future<void>.delayed(Duration.zero);
        b.add(const CaptureScanRequested());
      },
      expect: () => [
        const PageCaptureState(
          status: PageCaptureStatus.busy,
          workflow: PageWorkflow.imagesToPdf,
        ),
        const PageCaptureState(workflow: PageWorkflow.imagesToPdf),
        const PageCaptureState(status: PageCaptureStatus.busy),
        const PageCaptureState(
          status: PageCaptureStatus.failure,
          failure: ScannerFailure('No camera'),
        ),
      ],
    );
  });

  group('PageEditorBloc', () {
    PageEditorBloc build([List<String> paths = const ['/1', '/2', '/3']]) =>
        PageEditorBloc(
          workflow: PageWorkflow.scan,
          initialPaths: paths,
          repository: repo,
        );

    List<String> paths(PageEditorState s) =>
        s.pages.map((p) => p.path).toList();

    test('starts with the captured pages', () {
      final bloc = build();
      expect(paths(bloc.state), ['/1', '/2', '/3']);
      expect(bloc.state.pages.map((p) => p.id).toSet(), hasLength(3));
      bloc.close();
    });

    blocTest<PageEditorBloc, PageEditorState>(
      'reorders pages',
      build: build,
      act: (b) => b
        ..add(const EditorPageMoved(0, 2))
        ..add(const EditorPageMoved(2, 0)),
      verify: (b) => expect(paths(b.state), ['/1', '/2', '/3']),
      expect: () => [
        isA<PageEditorState>().having(paths, 'paths', ['/2', '/3', '/1']),
        isA<PageEditorState>().having(paths, 'paths', ['/1', '/2', '/3']),
      ],
    );

    blocTest<PageEditorBloc, PageEditorState>(
      'rotates, edits and applies colours to all pages',
      build: build,
      act: (b) {
        final first = b.state.pages.first.id;
        b
          ..add(EditorPageRotated(first))
          ..add(
            EditorPageEdited(
              first,
              const PageEdit(quarterTurns: 1, contrast: 0.5),
            ),
          )
          ..add(
            const EditorEditAppliedToAll(
              PageEdit(filter: PageFilter.blackWhite, quarterTurns: 3),
            ),
          );
      },
      verify: (b) {
        final pages = b.state.pages;
        expect(
          pages.every((p) => p.edit.filter == PageFilter.blackWhite),
          isTrue,
        );
        // Rotation stays per page.
        expect(pages.map((p) => p.edit.quarterTurns), [1, 0, 0]);
        expect(b.state.message?.text, 'Applied to all pages.');
      },
    );

    blocTest<PageEditorBloc, PageEditorState>(
      'deleting a page removes its temp file',
      build: build,
      act: (b) => b.add(EditorPageDeleted(b.state.pages[1].id)),
      verify: (b) {
        expect(paths(b.state), ['/1', '/3']);
        verify(() => repo.discard(['/2'])).called(1);
      },
    );

    blocTest<PageEditorBloc, PageEditorState>(
      'adds pages from the scanner and reports skipped files',
      setUp: () => when(() => repo.pickImages()).thenAnswer(
        (_) async => const Ok(CapturedPages(paths: ['/4'], skipped: 2)),
      ),
      build: build,
      act: (b) => b.add(const EditorAddPagesRequested(fromScanner: false)),
      verify: (b) {
        expect(paths(b.state), ['/1', '/2', '/3', '/4']);
        expect(b.state.pages.map((p) => p.id).toSet(), hasLength(4));
        expect(b.state.message?.text, contains('2 files were skipped'));
        expect(b.state.status, PageEditorStatus.editing);
      },
    );

    blocTest<PageEditorBloc, PageEditorState>(
      'saves with progress and does not discard saved pages on close',
      setUp: () =>
          when(
            () => repo.save(
              pages: any(named: 'pages'),
              name: any(named: 'name'),
              format: any(named: 'format'),
              workflow: any(named: 'workflow'),
              folderId: any(named: 'folderId'),
              cancelToken: any(named: 'cancelToken'),
              onProgress: any(named: 'onProgress'),
            ),
          ).thenAnswer((inv) async {
            final onProgress =
                inv.namedArguments[#onProgress] as void Function(SaveProgress)?;
            onProgress?.call(const SaveProgress(1, 2));
            return const Ok(
              SavedPages(documentIds: [7], format: SaveFormat.pdf),
            );
          }),
      build: () => build(['/1']),
      act: (b) =>
          b.add(const EditorSaveRequested(name: 'Doc', format: SaveFormat.pdf)),
      expect: () => [
        isA<PageEditorState>()
            .having((s) => s.status, 'status', PageEditorStatus.saving)
            .having((s) => s.progress, 'progress', const SaveProgress(0, 1)),
        isA<PageEditorState>().having(
          (s) => s.progress,
          'progress',
          const SaveProgress(1, 2),
        ),
        isA<PageEditorState>()
            .having((s) => s.status, 'status', PageEditorStatus.saved)
            .having((s) => s.saved?.documentIds, 'ids', [7]),
      ],
      verify: (_) => verifyNever(() => repo.discard(any())),
    );

    blocTest<PageEditorBloc, PageEditorState>(
      'a failed save goes back to editing with the message',
      setUp: () => when(
        () => repo.save(
          pages: any(named: 'pages'),
          name: any(named: 'name'),
          format: any(named: 'format'),
          workflow: any(named: 'workflow'),
          folderId: any(named: 'folderId'),
          cancelToken: any(named: 'cancelToken'),
          onProgress: any(named: 'onProgress'),
        ),
      ).thenAnswer((_) async => const Err(LowStorageFailure())),
      build: () => build(['/1']),
      act: (b) =>
          b.add(const EditorSaveRequested(name: 'Doc', format: SaveFormat.pdf)),
      verify: (b) {
        expect(b.state.status, PageEditorStatus.editing);
        expect(b.state.message?.text, const LowStorageFailure().message);
        expect(b.state.message?.isError, isTrue);
      },
    );

    test('closing without saving discards every page', () async {
      final bloc = build(['/1', '/2']);
      await bloc.close();
      verify(() => repo.discard(['/1', '/2'])).called(1);
    });
  });
}
