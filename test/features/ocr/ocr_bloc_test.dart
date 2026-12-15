import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/core/errors/result.dart';
import 'package:docusmart/core/utils/cancel_token.dart';
import 'package:docusmart/features/ocr/data/ocr_preferences.dart';
import 'package:docusmart/features/ocr/domain/ocr_models.dart';
import 'package:docusmart/features/ocr/domain/ocr_repository.dart';
import 'package:docusmart/features/ocr/presentation/bloc/ocr_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_helpers.dart';

class FakeOcrRepository implements OcrRepository {
  Result<OcrDocumentInfo> info = const Ok(
    OcrDocumentInfo(documentId: 1, name: 'Bill.pdf', savedPages: []),
  );
  Result<List<OcrPage>> recognized = const Ok([
    OcrPage(pageNumber: 1, text: 'hello'),
  ]);
  Completer<void>? gate;
  OcrLanguage? usedLanguage;
  final List<List<OcrPage>> saved = [];
  final List<(String, OcrExportFormat)> exported = [];
  final List<List<String>> discarded = [];

  @override
  Future<Result<OcrDocumentInfo>> documentInfo(int documentId) async => info;

  @override
  Future<Result<List<OcrPage>>> recognize({
    required OcrSource source,
    required OcrLanguage language,
    CancelToken? cancelToken,
    void Function(OcrProgress progress)? onProgress,
  }) async {
    usedLanguage = language;
    onProgress?.call(const OcrProgress(0, 1));
    await gate?.future;
    if (cancelToken?.isCancelled ?? false) return const Err(CancelledFailure());
    onProgress?.call(const OcrProgress(1, 1));
    return recognized;
  }

  @override
  Future<Result<void>> saveText({
    required int documentId,
    required List<OcrPage> pages,
    required OcrLanguage language,
  }) async {
    saved.add(pages);
    return const Ok(null);
  }

  @override
  Future<Result<int>> export({
    required List<OcrPage> pages,
    required String name,
    required OcrExportFormat format,
    required OcrLanguage language,
  }) async {
    exported.add((name, format));
    return const Ok(42);
  }

  @override
  Future<void> discardImages(List<String> paths) async => discarded.add(paths);
}

void main() {
  late FakeOcrRepository repo;
  late InMemoryPreferencesStore prefs;

  setUp(() {
    repo = FakeOcrRepository();
    prefs = InMemoryPreferencesStore();
  });

  OcrBloc build(OcrSource source) => OcrBloc(
    source: source,
    repository: repo,
    preferences: OcrPreferences(prefs),
    logger: silentLogger(),
  );

  test('starts with the remembered language', () {
    prefs.values[PreferenceKeys.ocrLanguage] = 'tam';
    expect(
      build(const OcrImagesSource(['a'])).state.language,
      OcrLanguage.tamil,
    );
  });

  blocTest<OcrBloc, OcrState>(
    'images: idle, then recognise with the chosen language',
    build: () => build(const OcrImagesSource(['a.jpg'])),
    act: (bloc) async {
      bloc.add(const OcrStarted());
      bloc.add(const OcrLanguageChanged(OcrLanguage.tamilEnglish));
      bloc.add(const OcrRecognizeRequested());
    },
    wait: const Duration(milliseconds: 50),
    verify: (bloc) {
      expect(bloc.state.status, OcrStatus.ready);
      expect(bloc.state.pages.single.text, 'hello');
      expect(bloc.state.hasUnsavedText, isTrue);
      expect(repo.usedLanguage, OcrLanguage.tamilEnglish);
      expect(prefs.values[PreferenceKeys.ocrLanguage], 'tam+eng');
    },
  );

  blocTest<OcrBloc, OcrState>(
    'document with saved text opens ready, edits are unsaved until saved',
    setUp: () => repo.info = const Ok(
      OcrDocumentInfo(
        documentId: 7,
        name: 'Bill.pdf',
        savedPages: [OcrPage(pageNumber: 1, text: 'saved')],
        savedLanguage: OcrLanguage.tamil,
      ),
    ),
    build: () => build(const OcrDocumentSource(7)),
    act: (bloc) async {
      bloc.add(const OcrStarted());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.status, OcrStatus.ready);
      expect(bloc.state.language, OcrLanguage.tamil);
      expect(bloc.state.hasUnsavedText, isFalse);
      bloc.add(const OcrPageEdited(1, 'saved and fixed'));
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.hasUnsavedText, isTrue);
      bloc.add(const OcrSaveRequested());
    },
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      expect(repo.saved.single.single.text, 'saved and fixed');
      expect(bloc.state.hasUnsavedText, isFalse);
      expect(bloc.state.message?.text, contains('searchable'));
    },
  );

  blocTest<OcrBloc, OcrState>(
    'load failure is shown',
    setUp: () => repo.info = const Err(NotFoundFailure()),
    build: () => build(const OcrDocumentSource(7)),
    act: (bloc) => bloc.add(const OcrStarted()),
    verify: (bloc) {
      expect(bloc.state.status, OcrStatus.loadFailed);
      expect(bloc.state.loadFailure, const NotFoundFailure());
    },
  );

  blocTest<OcrBloc, OcrState>(
    'cancel returns to idle with a message',
    setUp: () => repo.gate = Completer<void>(),
    build: () => build(const OcrImagesSource(['a.jpg'])),
    act: (bloc) async {
      bloc.add(const OcrStarted());
      bloc.add(const OcrRecognizeRequested());
      await Future<void>.delayed(Duration.zero);
      expect(bloc.state.status, OcrStatus.recognizing);
      bloc.add(const OcrCancelRequested());
      await Future<void>.delayed(Duration.zero);
      repo.gate!.complete();
    },
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      expect(bloc.state.status, OcrStatus.idle);
      expect(bloc.state.message?.text, 'Text recognition cancelled.');
    },
  );

  blocTest<OcrBloc, OcrState>(
    'no text found gives a hint; errors keep the screen usable',
    setUp: () => repo.recognized = const Ok([OcrPage(pageNumber: 1, text: '')]),
    build: () => build(const OcrImagesSource(['a.jpg'])),
    act: (bloc) async {
      bloc.add(const OcrStarted());
      bloc.add(const OcrRecognizeRequested());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(bloc.state.message?.text, startsWith('No text was found'));
      repo.recognized = const Err(OcrFailure());
      bloc.add(const OcrRecognizeRequested());
    },
    wait: const Duration(milliseconds: 20),
    verify: (bloc) {
      expect(bloc.state.status, OcrStatus.ready);
      expect(bloc.state.message?.isError, isTrue);
    },
  );

  test('export reports the new document; closing discards images', () async {
    final bloc = build(const OcrImagesSource(['a.jpg', 'b.jpg']))
      ..add(const OcrStarted())
      ..add(const OcrRecognizeRequested());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    bloc.add(
      const OcrExportRequested(name: 'Notes', format: OcrExportFormat.pdf),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(repo.exported.single, ('Notes', OcrExportFormat.pdf));
    expect(bloc.state.exportedDocumentId, 42);
    expect(bloc.state.hasUnsavedText, isFalse);
    bloc.add(const OcrPageEdited(1, 'changed after export'));
    await Future<void>.delayed(Duration.zero);
    expect(bloc.state.hasUnsavedText, isTrue);
    await bloc.close();
    expect(repo.discarded.single, ['a.jpg', 'b.jpg']);
  });
}
