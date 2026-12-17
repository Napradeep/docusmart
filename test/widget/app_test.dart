import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:docusmart/app.dart';
import 'package:docusmart/core/ads/ad_service.dart';
import 'package:docusmart/core/constants/app_constants.dart';
import 'package:docusmart/core/di/injection.dart';
import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:docusmart/features/pdf_tools/domain/table_extractor.dart';
import 'package:docusmart/shared/widgets/document_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:pdfrx/pdfrx.dart';

import '../helpers/backup_fakes.dart';
import '../helpers/ocr_fakes.dart';
import '../helpers/pdf_tools_fakes.dart';
import '../helpers/vault_fakes.dart';
import '../helpers/test_helpers.dart';

void main() {
  late TempStorageDirectories dirs;
  late InMemoryPreferencesStore prefs;
  late FakeFilePickerService picker;
  late FakeShareService share;
  late FakeAppLauncher launcher;
  late FakeDocumentScanner scanner;
  late FakeOcrEngine ocr;
  late FakeSecureWindow secureWindow;
  late FakeBiometricKeyStore biometrics;
  late File savedBackup;
  late FakeBackupDestination backupDestination;
  late FakePdfEditor pdfEditor;
  late FakePdfPageReader pageReader;
  late FakeThumbnailRenderer thumbnails;

  setUp(() async {
    dirs = await TempStorageDirectories.create();
    prefs = InMemoryPreferencesStore();
    picker = FakeFilePickerService();
    share = FakeShareService();
    launcher = FakeAppLauncher();
    scanner = FakeDocumentScanner(Directory('${dirs.base.path}/plugin'));
    ocr = FakeOcrEngine();
    secureWindow = FakeSecureWindow();
    biometrics = FakeBiometricKeyStore();
    savedBackup = File('${dirs.base.path}/saved-backup.zip');
    backupDestination = FakeBackupDestination(savedBackup);
    pdfEditor = FakePdfEditor();
    thumbnails = FakeThumbnailRenderer();
    pageReader = FakePdfPageReader([
      'Payment is due on the fifth day of every month. Late payment adds '
          'a fee of five hundred rupees each week.',
      'Either party may end this agreement with thirty days notice in '
          'writing sent by post.',
    ]);
    // Page previews (pdfrx) would ask path_provider, which tests lack.
    Pdfrx.cacheDirectoryPath ??= Directory.systemTemp.path;
  });

  tearDown(() => dirs.dispose());

  /// Unmounts the app and closes the database and BLoCs. The database was
  /// opened inside the fake test zone, so it is closed there too, pumping
  /// until the close completes.
  Future<void> disposeApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    var closed = false;
    unawaited(getIt.reset().whenComplete(() => closed = true));
    for (var i = 0; i < 100 && !closed; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(closed, isTrue, reason: 'dependencies did not close');
  }

  Future<void> configure(GetIt g) => configureDependencies(
    g,
    database: inMemoryDatabase(),
    preferences: prefs,
    directories: dirs,
    backupExclusion: RecordingBackupExclusion(),
    logger: silentLogger(),
    filePicker: picker,
    shareService: share,
    appLauncher: launcher,
    documentScanner: scanner,
    ocrEngine: ocr,
    textPdfWriter: FakeTextPdfWriter(),
    secureWindow: secureWindow,
    biometricKeyStore: biometrics,
    vaultKdf: testKdf,
    backupDestination: backupDestination,
    diskSpace: FakeDiskSpace()
      ..total = 128 * 1024 * 1024 * 1024
      ..free = 40 * 1024 * 1024 * 1024,
    adService: const DisabledAdService(),
    pdfEditor: pdfEditor,
    overlayRenderer: FakeOverlayRenderer(),
    pdfPageReader: pageReader,
    thumbnailRenderer: thumbnails,
  );

  /// Real file and database I/O does not run inside the fake test clock,
  /// so let real time pass until [finder] appears. The fake clock moves on
  /// by the same step, so animations progress too.
  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition,
    String description,
  ) async {
    const step = Duration(milliseconds: 20);
    // Up to 6 s: real I/O is slower when the whole suite runs in parallel.
    for (var i = 0; i < 300; i++) {
      await tester.runAsync(() => Future<void>.delayed(step));
      await tester.pump(step);
      if (condition()) return;
    }
    final texts = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .take(15)
        .join(' | ');
    fail('Timed out waiting for $description. On screen: $texts');
  }

  Future<void> pumpUntilFound(WidgetTester tester, Finder finder) =>
      pumpUntil(tester, () => finder.evaluate().isNotEmpty, '$finder');

  /// Scrolls the visible list (such as Tools) until [finder] is on screen.
  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      150,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await tester.pumpAndSettle();
  }

  /// Starts the app on a [size] screen (logical pixels). The default is
  /// taller than the test framework's 800x600 so Home fits like a phone.
  Future<void> startApp(
    WidgetTester tester, {
    Size size = const Size(800, 1000),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(AppBootstrap(configure: configure));
    // The loaded dashboard (the empty-library card can be below the fold).
    await pumpUntilFound(tester, find.text('App storage used'));
  }

  testWidgets('starts on Home with real, empty library stats', (tester) async {
    await startApp(tester);

    expect(find.text(AppConstants.appName), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text('Folders'), findsOneWidget);
    expect(find.text('App storage used'), findsOneWidget);
    expect(find.text('0 B'), findsOneWidget);
    expect(find.byType(NavigationDestination), findsNWidgets(5));

    await disposeApp(tester);
  });

  testWidgets('bottom navigation opens every tab', (tester) async {
    await startApp(tester);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
    await pumpUntilFound(tester, find.text('No files yet'));
    expect(find.widgetWithText(AppBar, 'Files'), findsOneWidget);

    for (final (tab, content) in [
      ('Scanner', 'Scan paper documents'),
      ('Tools', 'Images to PDF'),
    ]) {
      await tester.tap(find.widgetWithText(NavigationDestination, tab));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, tab), findsOneWidget);
      // Tools lists the PDF tools first, so scroll to the content.
      await scrollTo(tester, find.text(content));
      expect(find.text(content), findsOneWidget);
    }

    await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
    await tester.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);

    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
    expect(find.text('Your library is empty'), findsOneWidget);

    await disposeApp(tester);
  });

  testWidgets('choosing Dark in Settings switches and saves the theme', (
    tester,
  ) async {
    await startApp(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Settings'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dark'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    expect(prefs.values[PreferenceKeys.themeMode], 'dark');

    await disposeApp(tester);
  });

  testWidgets('shows an error with retry when start-up fails', (tester) async {
    var attempts = 0;
    Future<void> flaky(GetIt g) async {
      attempts++;
      if (attempts == 1) throw StateError('disk unavailable');
      await configure(g);
    }

    await tester.pumpWidget(AppBootstrap(configure: flaky));
    await pumpUntilFound(tester, find.text('DocuSmart could not start'));
    expect(find.text('Try again'), findsOneWidget);

    await tester.tap(find.text('Try again'));
    await pumpUntilFound(tester, find.text('App storage used'));
    expect(attempts, 2);

    await disposeApp(tester);
  });

  testWidgets('import from Home updates the counts', (tester) async {
    await startApp(tester);
    picker.next = [textSource('Report.pdf', '%PDF-1.4')];

    await tester.tap(find.text('Import'));
    await pumpUntilFound(tester, find.text('Imported 1 file.'));
    await pumpUntilFound(tester, find.text('1'));

    expect(find.text('Your library is empty'), findsNothing);
    await disposeApp(tester);
  });

  group('PDF tools', () {
    Future<void> openTool(WidgetTester tester, String title) async {
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await pumpUntilFound(tester, find.text(title));
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    testWidgets('Tools lists every PDF tool; no PDFs shows a hint', (
      tester,
    ) async {
      await startApp(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      for (final title in [
        'Merge PDF',
        'Split PDF',
        'Organize pages',
        'PDF to JPG',
        'Unlock PDF',
        'Watermark',
        'Page numbers',
        'Sign PDF',
        'Compress PDF',
        'PDF to Word',
        'Word to PDF',
        'Key points',
        'Ask the PDF',
      ]) {
        await tester.scrollUntilVisible(
          find.text(title),
          150,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
        expect(find.text(title), findsOneWidget);
      }
      await tester.scrollUntilVisible(
        find.text('Split PDF'),
        -150,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );

      await tester.tap(find.text('Split PDF'));
      await pumpUntilFound(tester, find.text('No PDFs yet'));
      expect(find.widgetWithText(AppBar, 'Split PDF'), findsOneWidget);

      await disposeApp(tester);
    });

    testWidgets('merge two PDFs into a new file', (tester) async {
      await startApp(tester);
      picker.next = [
        textSource('January.pdf', '%PDF-1.4 jan'),
        textSource('February.pdf', '%PDF-1.4 feb'),
      ];
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.text('Imported 2 files.'));
      // The test clock does not run, so remove the import message first.
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();

      await openTool(tester, 'Merge PDF');
      await pumpUntilFound(tester, find.text('Choose at least 2 PDFs'));
      await tester.tap(find.widgetWithText(CheckboxListTile, 'January.pdf'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'February.pdf'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Merge 2 PDFs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Merge 2 PDFs'));
      await pumpUntilFound(tester, find.text('Merged 2 PDFs into Merged.pdf.'));
      expect(pdfEditor.merges.single, hasLength(2));

      await disposeApp(tester);
    });

    testWidgets('a running job can be cancelled', (tester) async {
      await startApp(tester);
      picker.next = [
        textSource('One.pdf', '%PDF-1.4 one'),
        textSource('Two.pdf', '%PDF-1.4 two'),
      ];
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.text('Imported 2 files.'));
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();

      await openTool(tester, 'Merge PDF');
      await pumpUntilFound(tester, find.text('Choose at least 2 PDFs'));
      await tester.tap(find.widgetWithText(CheckboxListTile, 'One.pdf'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Two.pdf'));
      await tester.pumpAndSettle();

      pdfEditor.mergeGate = Completer<void>();
      await tester.ensureVisible(find.text('Merge 2 PDFs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Merge 2 PDFs'));
      await pumpUntilFound(tester, find.text('Working… Keep DocuSmart open.'));
      await tester.pump(const Duration(seconds: 1)); // the bar slides in

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pump();
      expect(find.text('Stopping…'), findsOneWidget);
      pdfEditor.mergeGate!.complete();
      await pumpUntilFound(tester, find.text('Cancelled. Nothing was saved.'));
      expect(pdfEditor.merges, hasLength(1));
      expect(find.textContaining('Merged 2 PDFs'), findsNothing);

      await disposeApp(tester);
    });
  });

  group('stamp tools', () {
    Future<void> openWithPdf(WidgetTester tester, String title) async {
      await startApp(tester);
      picker.next = [textSource('Report.pdf', '%PDF-1.4 report')];
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.text('Imported 1 file.'));
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(title),
        150,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await pumpUntilFound(tester, find.text('Report.pdf'));
      await tester.tap(find.text('Report.pdf'));
      await pumpUntilFound(tester, find.text('3 pages'));
    }

    Future<void> tapAction(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
    }

    testWidgets('watermark: blank text is refused, then a copy is saved', (
      tester,
    ) async {
      await openWithPdf(tester, 'Watermark');
      await tester.enterText(find.byType(TextField), '   ');
      await tapAction(tester, 'Save watermarked copy');
      await pumpUntilFound(tester, find.text('Enter the watermark text.'));

      await tester.tap(find.widgetWithText(ActionChip, 'DRAFT'));
      await tapAction(tester, 'Save watermarked copy');
      await pumpUntilFound(
        tester,
        find.text('Saved as Report (watermarked).pdf.'),
      );
      expect(pdfEditor.stamps, hasLength(1));
      await disposeApp(tester);
    });

    testWidgets('page numbers: choose style and save', (tester) async {
      await openWithPdf(tester, 'Page numbers');
      await tester.tap(find.text('Top right'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Page 1 of 9'),
        150,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.tap(find.text('Page 1 of 9'));
      await tester.pumpAndSettle();
      await tapAction(tester, 'Add page numbers');
      await pumpUntilFound(
        tester,
        find.text('Saved as Report (numbered).pdf.'),
      );
      await disposeApp(tester);
    });

    testWidgets('sign: draw, place and save', (tester) async {
      await openWithPdf(tester, 'Sign PDF');
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Next: place signature'),
            )
            .onPressed,
        isNull,
      );
      // The drawing layer covers the hint text and receives the drag.
      await tester.drag(
        find.text('Sign here'),
        const Offset(120, 30),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next: place signature'));
      await tester.pumpAndSettle();
      expect(find.text('Page 3 of 3'), findsOneWidget);
      await tapAction(tester, 'Save signed copy');
      await pumpUntilFound(tester, find.text('Saved as Report (signed).pdf.'));
      await disposeApp(tester);
    });
    testWidgets('edit: add text and a cover box, remove one, save', (
      tester,
    ) async {
      await openWithPdf(tester, 'Edit PDF');
      FilledButton saveButton() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Save edited copy'),
      );
      expect(saveButton().onPressed, isNull);

      await tester.tap(find.text('Picture'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('No pictures in your library yet'),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Text'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'Approved',
      );
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Add'));
      await tester.pumpAndSettle();
      expect(find.text('Approved'), findsOneWidget);
      expect(find.text('Edit text'), findsOneWidget);

      await tester.tap(find.text('Cover'));
      await tester.pumpAndSettle();
      expect(find.textContaining('hidden text stays in the file'), findsOne);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('hidden text stays in the file'),
        findsNothing,
      );

      await tapAction(tester, 'Save edited copy');
      await pumpUntilFound(tester, find.text('Saved as Report (edited).pdf.'));
      expect(pdfEditor.stamps.single, hasLength(1));
      // The message with its Open button goes away by itself, so it does
      // not keep covering the save button.
      await tester.pump(const Duration(seconds: 1)); // shown; timer starts
      await tester.pump(const Duration(seconds: 7));
      await tester.pumpAndSettle();
      expect(find.text('Saved as Report (edited).pdf.'), findsNothing);
      await disposeApp(tester);
    });
  });

  group('convert tools', () {
    Future<void> openTool(WidgetTester tester, String title) async {
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(title),
        150,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
    }

    Future<void> importFiles(
      WidgetTester tester,
      List<ImportSource> sources,
    ) async {
      picker.next = sources;
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.textContaining('Imported'));
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
    }

    testWidgets('Word to PDF: empty hint, then convert a text file', (
      tester,
    ) async {
      await startApp(tester);
      await openTool(tester, 'Word to PDF');
      await pumpUntilFound(tester, find.text('No Word files yet'));
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
      await tester.pumpAndSettle();
      await importFiles(tester, [
        textSource('Notes.txt', 'Meeting at ten'),
        textSource('Report.pdf', '%PDF-1.4 r'),
      ]);
      await openTool(tester, 'Word to PDF');
      await pumpUntilFound(tester, find.text('Notes.txt'));
      expect(find.text('Report.pdf'), findsNothing);
      await tester.tap(find.text('Notes.txt'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Convert to PDF'));
      await pumpUntilFound(tester, find.textContaining('Saved as Notes.pdf.'));
      await disposeApp(tester);
    });

    testWidgets('Compress: choose a level and save a smaller copy', (
      tester,
    ) async {
      await startApp(tester);
      await importFiles(tester, [
        textSource('Scan.pdf', '%PDF-1.4 ${'x' * 4000}'),
      ]);
      pdfEditor.compressedBytes = 500;
      await openTool(tester, 'Compress PDF');
      await pumpUntilFound(tester, find.text('Scan.pdf'));
      await tester.tap(find.text('Scan.pdf'));
      await pumpUntilFound(tester, find.text('Smallest'));
      await tester.tap(find.text('Smallest'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Compress PDF').last);
      await tester.tap(find.widgetWithText(FilledButton, 'Compress PDF'));
      await pumpUntilFound(
        tester,
        find.textContaining('Saved as Scan (compressed).pdf'),
      );
      expect(pdfEditor.compressions.single, (72, 50));
      await disposeApp(tester);
    });
  });

  group('understand tools', () {
    Future<void> openWithPdf(WidgetTester tester, String title) async {
      await startApp(tester);
      picker.next = [textSource('Lease.pdf', '%PDF-1.4 lease')];
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.text('Imported 1 file.'));
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text(title));
      await tester.tap(find.text(title));
      await pumpUntilFound(tester, find.text('Lease.pdf'));
      await tester.tap(find.text('Lease.pdf'));
      // The fake editor reports 3 pages.
      await pumpUntilFound(tester, find.text('3 pages'));
    }

    testWidgets('key points: find, then save as a text file', (tester) async {
      await openWithPdf(tester, 'Key points');
      expect(find.textContaining('uploads nothing'), findsOneWidget);
      await tester.tap(find.text('Find key points'));
      await pumpUntilFound(tester, find.text('KEY POINTS'));
      expect(find.textContaining('Payment is due'), findsOneWidget);
      expect(find.text('Page 1'), findsWidgets);

      await tester.tap(find.text('Save as text'));
      await pumpUntilFound(
        tester,
        find.text('Saved as Lease - key points.txt.'),
      );
      await disposeApp(tester);
    });

    testWidgets('PDF to Excel: find tables, preview, save', (tester) async {
      WordBox word(String text, double left, double top) =>
          WordBox(text, left, top, left + text.length * 5, top + 10);
      pageReader.words = {
        1: [
          word('Item', 40, 20),
          word('Amount', 300, 20),
          word('Rent', 40, 40),
          word('18,000', 300, 40),
        ],
        2: [word('Thank', 40, 20), word('you', 72, 20)],
      };
      await openWithPdf(tester, 'PDF to Excel');
      expect(find.textContaining('Amounts become numbers'), findsOneWidget);
      await tester.tap(find.text('Find tables'));
      await pumpUntilFound(tester, find.text('18,000'));
      expect(find.textContaining('rows on'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      // Page 2 has text but no columns.
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No columns were found'), findsOneWidget);

      await tester.tap(find.text('One sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save as Excel (.xlsx)'));
      await pumpUntilFound(tester, find.text('Saved as Lease.xlsx.'));
      await disposeApp(tester);
    });

    testWidgets('ask: shows the matching passage with its page', (
      tester,
    ) async {
      await openWithPdf(tester, 'Ask the PDF');
      await tester.enterText(find.byType(TextField), 'How do I end it?');
      await tester.tap(find.byTooltip('Ask'));
      await pumpUntilFound(tester, find.text('BEST MATCH'));
      expect(find.text('How do I end it?'), findsOneWidget);
      expect(find.text('Page 2'), findsWidgets);

      await tester.enterText(find.byType(TextField), 'submarine');
      await tester.tap(find.byTooltip('Ask'));
      await pumpUntilFound(
        tester,
        find.textContaining('No passage in this PDF uses those words'),
      );
      await disposeApp(tester);
    });
  });

  testWidgets('the Home storage card opens storage details', (tester) async {
    await startApp(tester);
    picker.next = [textSource('Notes.txt', 'some text')];
    await tester.tap(find.text('Import'));
    await pumpUntilFound(tester, find.text('Imported 1 file.'));

    await tester.tap(find.text('App storage used'));
    await pumpUntilFound(tester, find.text('Phone storage'));
    expect(find.widgetWithText(AppBar, 'Storage'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Imported files'), 200);
    expect(find.text('WHAT TAKES SPACE'), findsOneWidget);
    expect(find.text('Temporary files'), findsOneWidget);

    await disposeApp(tester);
  });

  // Opening the viewer itself needs native PDFium, so the full pick ->
  // viewer flow is covered by integration_test/app_flow_test.dart.
  testWidgets('Open PDF: cancel does nothing, picker failure is reported', (
    tester,
  ) async {
    await startApp(tester);
    await tester.tap(find.text('Open PDF'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('Your library is empty'), findsOneWidget);

    picker.fail = true;
    await tester.tap(find.text('Open PDF'));
    await pumpUntilFound(
      tester,
      find.text('The file picker could not be opened.'),
    );
    await disposeApp(tester);
  });

  testWidgets('create a folder, open it, and import into it', (tester) async {
    await startApp(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
    await pumpUntilFound(tester, find.text('No files yet'));

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Bills');
    await tester.tap(find.widgetWithText(FilledButton, 'Create'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'Bills'));

    await tester.tap(find.widgetWithText(ListTile, 'Bills'));
    await pumpUntilFound(tester, find.text('This folder is empty'));
    expect(find.widgetWithText(AppBar, 'Bills'), findsOneWidget);

    picker.next = [textSource('water.txt', 'bill')];
    await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'water.txt'));
    await disposeApp(tester);
  });

  testWidgets('PDFs show a thumbnail; other files keep their icon', (
    tester,
  ) async {
    // A real 1x1 PNG, so the thumbnail can be decoded and shown.
    thumbnails.result = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8/5+hHgAHggJ/'
      'PchI7wAAAABJRU5ErkJggg==',
    );
    await startApp(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
    await pumpUntilFound(tester, find.text('No files yet'));
    picker.next = [
      // Content no other test uses: thumbnails are cached by checksum.
      textSource('Lease.pdf', '%PDF-1.4 thumbnail test'),
      textSource('notes.txt', 'hello'),
    ];
    imageCache
      ..clear()
      ..clearLiveImages();
    await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'notes.txt'));

    bool hasThumbnail(String name) => find
        .descendant(
          of: find.widgetWithText(ListTile, name),
          matching: find.byWidgetPredicate(
            (w) => w is Image && w.image is DocumentThumbnailImage,
          ),
        )
        .evaluate()
        .isNotEmpty;
    expect(hasThumbnail('Lease.pdf'), isTrue);
    expect(hasThumbnail('notes.txt'), isFalse);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pump();
    expect(thumbnails.paths, hasLength(1));
    expect(thumbnails.paths.single, endsWith('.pdf'));
    await disposeApp(tester);
  });

  /// Imports [source] from the Files tab and taps it to open the viewer.
  Future<void> importAndOpen(WidgetTester tester, ImportSource source) async {
    picker.next = [source];
    await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
    await pumpUntilFound(tester, find.text('No files yet'));
    await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, source.name));
    await tester.tap(find.widgetWithText(ListTile, source.name));
  }

  testWidgets('tapping a text file opens it in the viewer', (tester) async {
    await startApp(tester);
    await importAndOpen(tester, textSource('notes.txt', 'first line\nsecond'));
    await pumpUntilFound(tester, find.text('second'));
    expect(find.text('first line'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'notes.txt'), findsOneWidget);

    // Open with another app from the viewer menu also counts as an open.
    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open with another app'));
    await pumpUntil(tester, () => launcher.opened.isNotEmpty, 'open with');
    expect(launcher.opened.single.path, endsWith('notes.txt'));

    await tester.pageBack();
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'notes.txt'));
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await pumpUntilFound(tester, find.text('Recent'));
    // The Home list (inside its pull-to-refresh).
    await tester.scrollUntilVisible(
      find.text('Most opened'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(RefreshIndicator),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await pumpUntilFound(tester, find.text('Opened 2 times'));
    await disposeApp(tester);
  });

  testWidgets('an empty text file shows an empty state', (tester) async {
    await startApp(tester);
    await importAndOpen(tester, textSource('empty.txt', ''));
    await pumpUntilFound(tester, find.text('This file is empty'));
    await disposeApp(tester);
  });

  testWidgets('binary data in a .txt file is not shown as text', (
    tester,
  ) async {
    await startApp(tester);
    await importAndOpen(
      tester,
      ImportSource(
        name: 'data.txt',
        openRead: () => Stream.value([0x50, 0x00, 0x01, 0xFF, 0x00]),
      ),
    );
    await pumpUntilFound(
      tester,
      find.textContaining('does not contain readable text'),
    );
    expect(find.text('Open with another app'), findsOneWidget);
    await disposeApp(tester);
  });

  testWidgets('office files show details and Open with another app', (
    tester,
  ) async {
    await startApp(tester);
    await importAndOpen(tester, textSource('budget.xlsx', 'PK fake'));
    await pumpUntilFound(
      tester,
      find.textContaining('cannot preview .xlsx files'),
    );
    await tester.tap(
      find.widgetWithText(FilledButton, 'Open with another app'),
    );
    await pumpUntil(tester, () => launcher.opened.isNotEmpty, 'open with');
    await disposeApp(tester);
  });

  testWidgets('a damaged image shows details instead of a blank screen', (
    tester,
  ) async {
    await startApp(tester);
    await importAndOpen(tester, textSource('photo.png', 'not an image'));
    await pumpUntilFound(tester, find.textContaining('could not be displayed'));
    expect(find.text('Open with another app'), findsOneWidget);
    await disposeApp(tester);
  });

  testWidgets('a missing file shows an error', (tester) async {
    await startApp(tester);
    picker.next = [textSource('gone.txt', 'x')];
    await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
    await pumpUntilFound(tester, find.text('No files yet'));
    await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'gone.txt'));

    // Delete the stored file behind the app's back.
    await tester.runAsync(() async {
      final root = Directory('${dirs.base.path}/documents/DocuSmart');
      for (final f in root.listSync(recursive: true).whereType<File>()) {
        f.deleteSync();
      }
    });
    await tester.tap(find.widgetWithText(ListTile, 'gone.txt'));
    await pumpUntilFound(tester, find.text('File missing'));
    await disposeApp(tester);
  });

  testWidgets('delete to recycle bin and restore', (tester) async {
    await startApp(tester);
    picker.next = [textSource('old.txt', 'o')];
    await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
    await pumpUntilFound(tester, find.text('No files yet'));
    await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
    await pumpUntilFound(tester, find.text('Imported 1 file.'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'old.txt'));

    await tester.longPress(find.widgetWithText(ListTile, 'old.txt'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.tap(find.byTooltip('Move to recycle bin'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Move to bin'));
    await pumpUntilFound(tester, find.text('No files yet'));

    await tester.tap(find.byTooltip('More options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Recycle bin'));
    await pumpUntilFound(tester, find.widgetWithText(ListTile, 'old.txt'));
    await tester.tap(find.widgetWithText(ListTile, 'old.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore'));
    await pumpUntilFound(tester, find.text('The recycle bin is empty'));
    await disposeApp(tester);
  });

  group('scanner', () {
    Future<void> openScannerTab(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(NavigationDestination, 'Scanner'));
      await tester.pumpAndSettle();
      expect(find.text('Scan paper documents'), findsOneWidget);
    }

    testWidgets('scan, rotate, delete and save as images', (tester) async {
      await startApp(tester);
      await openScannerTab(tester);
      scanner.nextPages = [pngBytes(), pngBytes(r: 10)];

      await tester.tap(find.widgetWithText(FilledButton, 'Scan document'));
      await pumpUntilFound(tester, find.text('2 pages'));

      await tester.tap(find.byTooltip('Rotate page 1'));
      await tester.pump();
      await tester.tap(find.byTooltip('Delete page 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.text('1 page'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(find.text('Save scan'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'Receipt');
      await tester.tap(find.text('Images'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
      await pumpUntilFound(tester, find.text('Image saved to Files.'));
      expect(find.text('Scan paper documents'), findsOneWidget);

      await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
      await pumpUntilFound(
        tester,
        find.widgetWithText(ListTile, 'Receipt.jpg'),
      );
      await disposeApp(tester);
    });

    testWidgets('adjusting a page shows the chosen filter', (tester) async {
      await startApp(tester);
      await openScannerTab(tester);
      scanner.nextPages = [pngBytes()];
      await tester.tap(find.widgetWithText(FilledButton, 'Scan document'));
      await pumpUntilFound(tester, find.text('1 page'));

      await tester.tap(find.byTooltip('Adjust page 1'));
      await tester.pumpAndSettle();
      expect(find.text('Adjust page'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Grayscale'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Done'));
      await tester.pumpAndSettle();
      expect(find.text('Grayscale'), findsOneWidget);
      await disposeApp(tester);
    });

    testWidgets('shows why the scanner cannot start', (tester) async {
      await startApp(tester);
      await openScannerTab(tester);
      scanner.error = const ScannerException('Camera access is turned off.');
      await tester.tap(find.widgetWithText(FilledButton, 'Scan document'));
      await pumpUntilFound(tester, find.text('Camera access is turned off.'));
      expect(
        find.widgetWithText(OutlinedButton, 'Choose images instead'),
        findsOneWidget,
      );
      await disposeApp(tester);
    });

    testWidgets('closing the editor asks before discarding', (tester) async {
      await startApp(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      picker.nextImages = [imageSource('a.png', pngBytes())];
      await scrollTo(tester, find.text('Images to PDF'));
      await tester.tap(find.text('Images to PDF'));
      await pumpUntilFound(tester, find.text('1 page'));
      // Images to PDF has no camera button.
      expect(find.text('Scan more'), findsNothing);

      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Discard these pages?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Discard'));
      await pumpUntilFound(tester, find.text('Images to PDF'));
      expect(find.text('1 page'), findsNothing);
      await disposeApp(tester);
    });

    testWidgets('Home has Scan and Create PDF quick actions', (tester) async {
      await startApp(tester);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.text('Create PDF'), findsOneWidget);
      scanner.nextPages = [pngBytes()];
      await tester.tap(find.text('Scan'));
      await pumpUntilFound(tester, find.text('1 page'));
      await disposeApp(tester);
    });
  });

  group('text recognition', () {
    testWidgets('Tools: scan, recognise Tamil, edit and export as TXT', (
      tester,
    ) async {
      await startApp(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      scanner.nextPages = [pngBytes()];
      ocr.texts.add('வணக்கம் receipt');

      await scrollTo(tester, find.text('Text recognition (OCR)'));
      await tester.tap(find.text('Text recognition (OCR)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Scan with camera'));
      await pumpUntilFound(tester, find.text('1 image'));
      expect(
        find.textContaining('Accuracy depends on image quality'),
        findsOne,
      );

      await tester.tap(find.text('Tamil'));
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Recognise text'));
      await pumpUntilFound(tester, find.text('வணக்கம் receipt'));
      expect(ocr.calls.single.$2.code, 'tam');
      expect(prefs.values[PreferenceKeys.ocrLanguage], 'tam');

      await tester.enterText(find.byType(TextField), 'வணக்கம் receipt 42');
      await tester.pump();

      // Leaving now would lose the text, so the app asks first.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard the text?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export as TXT'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Temple receipt');
      await tester.tap(find.widgetWithText(FilledButton, 'Export'));
      // The export opens in the viewer.
      await pumpUntilFound(tester, find.text('Temple receipt.txt'));
      await pumpUntilFound(tester, find.text('வணக்கம் receipt 42'));
      await disposeApp(tester);
    });

    testWidgets('document menu: recognise, save, then find it in search', (
      tester,
    ) async {
      await startApp(tester);
      picker.next = [imageSource('Photo.png', pngBytes())];
      await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
      await pumpUntilFound(tester, find.text('No files yet'));
      await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
      await pumpUntilFound(tester, find.widgetWithText(ListTile, 'Photo.png'));

      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'Photo.png'),
          matching: find.byTooltip('More options'),
        ),
      );
      // The image thumbnail keeps the sheet from settling.
      await pumpUntilFound(tester, find.text('Recognise text'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Recognise text'));
      await pumpUntilFound(tester, find.text('Photo.png'));
      ocr.texts.add('Electricity bill March');
      await tester.tap(find.widgetWithText(FilledButton, 'Recognise text'));
      await pumpUntilFound(tester, find.text('Electricity bill March'));
      await tester.tap(find.byTooltip('Save text'));
      await pumpUntilFound(
        tester,
        find.text('Text saved. It is now searchable.'),
      );
      // Saved, so leaving does not ask.
      await tester.tap(find.byType(BackButton));
      await pumpUntilFound(tester, find.byTooltip('Search'));

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'march');
      // Let the search debounce pass on the test clock.
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntilFound(tester, find.text('1 result'));
      expect(find.text('Page 1'), findsOneWidget);
      expect(
        find.textContaining('Electricity bill March', findRichText: true),
        findsOneWidget,
      );
      await disposeApp(tester);
    });
  });

  group('search', () {
    testWidgets('from Home: finds by name, remembers the search', (
      tester,
    ) async {
      await startApp(tester);
      picker.next = [textSource('Water bill.txt', 'paid')];
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.text('Imported 1 file.'));

      await tester.tap(find.text('Search documents and text'));
      await tester.pumpAndSettle();
      expect(find.text('Search your documents'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'nothing like it');
      // Let the search debounce pass on the test clock.
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntilFound(tester, find.text('No results'));

      await tester.enterText(find.byType(TextField), 'water');
      // Let the search debounce pass on the test clock.
      await tester.pump(const Duration(milliseconds: 300));
      await pumpUntilFound(tester, find.text('1 result'));
      await tester.tap(
        find.textContaining('Water bill.txt', findRichText: true),
      );
      await pumpUntilFound(tester, find.text('paid'));
      await tester.tap(find.byType(BackButton));
      await pumpUntilFound(tester, find.text('1 result'));

      await tester.tap(find.byTooltip('Clear'));
      await pumpUntilFound(tester, find.text('Recent searches'));
      expect(find.widgetWithText(ListTile, 'water'), findsOneWidget);

      // Type filter with no matches.
      await tester.tap(find.widgetWithText(ListTile, 'water'));
      await pumpUntilFound(tester, find.text('1 result'));
      await tester.tap(find.widgetWithText(FilterChip, 'PDF'));
      await pumpUntilFound(tester, find.text('No results'));
      await disposeApp(tester);
    });
  });

  group('vault', () {
    /// Like pumpUntilFound, but also advances the test clock so route
    /// transitions and snackbars finish.
    Future<void> waitFor(WidgetTester tester, Finder finder) async {
      for (var i = 0; i < 150; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
        if (finder.evaluate().isNotEmpty) return;
      }
      final texts = find
          .byType(Text)
          .evaluate()
          .map((e) => (e.widget as Text).data)
          .whereType<String>()
          .take(15)
          .join(' | ');
      fail('Timed out waiting for $finder. On screen: $texts');
    }

    /// From the vault setup screen: creates the vault with [pin] and
    /// confirms the recovery key. Returns the recovery key.
    Future<String> setUpVault(
      WidgetTester tester, {
      String pin = '246810',
    }) async {
      await waitFor(tester, find.text('Create vault'));
      await tester.enterText(find.byType(TextFormField).at(0), pin);
      await tester.enterText(find.byType(TextFormField).at(1), pin);
      await tester.tap(find.text('Create vault'));
      await waitFor(tester, find.text('Your recovery key'));
      final key = (tester.widget(
        find.byKey(const ValueKey('recoveryKey')),
      ) as SelectableText).data!;
      // Continue stays off until the user confirms saving the key.
      final continueButton = find.widgetWithText(FilledButton, 'Continue');
      expect(tester.widget<FilledButton>(continueButton).onPressed, isNull);
      expect(
        find.textContaining('lose both your PIN and this recovery key'),
        findsOneWidget,
      );
      // A library snackbar may still cover the bottom of the screen.
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.pump();
      await tester.ensureVisible(find.text('I have saved my recovery key'));
      await tester.pump();
      await tester.tap(find.text('I have saved my recovery key'));
      await tester.pump();
      await tester.ensureVisible(continueButton);
      await tester.pump();
      await tester.tap(continueButton);
      await tester.pump();
      return key;
    }

    Future<void> unlockWithPin(WidgetTester tester, String pin) async {
      await waitFor(tester, find.text('Vault locked'));
      // Let closing dialogs finish so only the lock screen's field is left.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.enterText(find.widgetWithText(TextFormField, 'PIN'), pin);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    }

    testWidgets('Home quick actions fit a 360 dp wide phone', (tester) async {
      await startApp(tester, size: const Size(360, 740));
      for (final label in [
        'Open PDF',
        'Scan',
        'Create PDF',
        'Import',
        'Browse',
        'Vault',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      // A layout overflow would have been reported as an exception.
      expect(tester.takeException(), isNull);
      await disposeApp(tester);
    });

    testWidgets('set up from Home, lock, wrong PIN, unlock, leave locks', (
      tester,
    ) async {
      await startApp(tester);
      await tester.tap(find.text('Vault'));
      final key = await setUpVault(tester);
      expect(key, matches(RegExp(r'^([A-Z2-7]{4}-){7}[A-Z2-7]{4}$')));
      await waitFor(tester, find.text('Your vault is empty'));
      expect(secureWindow.isProtected, isTrue);

      await tester.tap(find.byTooltip('Lock vault'));
      await unlockWithPin(tester, '111111');
      await waitFor(tester, find.text('Wrong PIN.'));
      // The field is focused again for the next try.
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.widgetWithText(TextFormField, 'PIN'),
                matching: find.byType(EditableText),
              ),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      await unlockWithPin(tester, '246810');
      await waitFor(tester, find.text('Your vault is empty'));

      // Leaving the vault locks it and lifts screenshot protection.
      await tester.tap(find.byType(BackButton));
      await waitFor(tester, find.text('Your library is empty'));
      expect(secureWindow.isProtected, isFalse);
      await tester.tap(find.text('Vault'));
      await waitFor(tester, find.text('Vault locked'));
      await disposeApp(tester);
    });

    testWidgets('locks when the app goes to the background', (tester) async {
      await startApp(tester);
      await tester.tap(find.text('Vault'));
      await setUpVault(tester);
      await waitFor(tester, find.text('Your vault is empty'));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await waitFor(tester, find.text('Vault locked'));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await disposeApp(tester);
    });

    testWidgets('locks after two minutes without activity', (tester) async {
      await startApp(tester);
      await tester.tap(find.text('Vault'));
      await setUpVault(tester);
      await waitFor(tester, find.text('Your vault is empty'));

      await tester.pump(const Duration(minutes: 1, seconds: 50));
      expect(find.text('Vault locked'), findsNothing);
      await tester.pump(const Duration(seconds: 15));
      await waitFor(tester, find.text('Vault locked'));
      await disposeApp(tester);
    });

    testWidgets('forgot PIN: recovery key sets a new PIN', (tester) async {
      await startApp(tester);
      await tester.tap(find.text('Vault'));
      final key = await setUpVault(tester);
      await waitFor(tester, find.text('Your vault is empty'));
      await tester.tap(find.byTooltip('Lock vault'));
      await waitFor(tester, find.text('Vault locked'));

      await tester.tap(find.text('Forgot PIN? Use recovery key'));
      await tester.pumpAndSettle();
      final fields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextFormField),
      );
      await tester.enterText(fields.at(0), key.toLowerCase());
      await tester.enterText(fields.at(1), '13579135');
      await tester.enterText(fields.at(2), '13579135');
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock').last);
      await waitFor(tester, find.text('Your vault is empty'));

      await tester.tap(find.byTooltip('Lock vault'));
      await unlockWithPin(tester, '13579135');
      await waitFor(tester, find.text('Your vault is empty'));
      await disposeApp(tester);
    });

    testWidgets(
      'move a file from the library: gone from Files and search, viewable, '
      'shareable',
      (tester) async {
        await startApp(tester);
        picker.next = [textSource('Passport.txt', 'P<IND secret number')];
        await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
        await waitFor(tester, find.text('No files yet'));
        await tester.tap(find.widgetWithText(FilledButton, 'Import files'));
        await waitFor(tester, find.widgetWithText(ListTile, 'Passport.txt'));

        await tester.tap(
          find.descendant(
            of: find.widgetWithText(ListTile, 'Passport.txt'),
            matching: find.byTooltip('More options'),
          ),
        );
        // The file's thumbnail keeps the sheet from settling.
        await waitFor(tester, find.text('Share'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.scrollUntilVisible(
          find.text('Move to vault'),
          100,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.tap(find.text('Move to vault'));
        await waitFor(tester, find.text('Move to vault?'));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.widgetWithText(FilledButton, 'Move to vault'));

        await setUpVault(tester);
        await waitFor(tester, find.text('Moved 1 file to the vault.'));
        await waitFor(tester, find.widgetWithText(ListTile, 'Passport.txt'));

        // Viewed from memory.
        await tester.tap(find.widgetWithText(ListTile, 'Passport.txt'));
        await waitFor(tester, find.text('P<IND secret number'));

        // Share from the viewer: a temporary clear copy, deleted afterwards.
        await tester.tap(find.byTooltip('Share'));
        await pumpUntil(tester, () => share.shared.isNotEmpty, 'share');
        await pumpUntil(
          tester,
          () => !share.shared.single.single.existsSync(),
          'temporary copy deleted',
        );
        expect(
          String.fromCharCodes(share.sharedBytes.single),
          'P<IND secret number',
        );
        // Sharing finishes (the temporary folder is removed) before the
        // list is usable again.
        await pumpUntil(
          tester,
          () => tester
              .widget<ListTile>(find.widgetWithText(ListTile, 'Passport.txt'))
              .enabled,
          'share finished',
        );
        await tester.pump(const Duration(milliseconds: 600));

        // Locking while the viewer is open closes it.
        await tester.tap(find.widgetWithText(ListTile, 'Passport.txt'));
        await waitFor(tester, find.text('P<IND secret number'));
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await waitFor(tester, find.text('Vault locked'));
        expect(find.text('P<IND secret number'), findsNothing);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );

        // Not in the library or search any more.
        await tester.tap(find.byType(BackButton));
        await waitFor(tester, find.text('No files yet'));
        await tester.tap(find.byTooltip('Search'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'passport');
        // Let the search debounce pass on the test clock.
        await tester.pump(const Duration(milliseconds: 300));
        await waitFor(tester, find.text('No results'));
        await disposeApp(tester);
      },
    );

    testWidgets('add files, then move one back to the library', (tester) async {
      await startApp(tester);
      await tester.tap(find.text('Vault'));
      await setUpVault(tester);
      await waitFor(tester, find.text('Your vault is empty'));

      picker.next = [textSource('a.txt', 'alpha'), textSource('b.txt', 'beta')];
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add files'));
      await waitFor(tester, find.text('Added 2 files to the vault.'));
      await waitFor(tester, find.widgetWithText(ListTile, 'b.txt'));

      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'a.txt'),
          matching: find.byTooltip('More options'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move to library'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Move'));
      await waitFor(tester, find.text('Moved to the library.'));
      await pumpUntil(
        tester,
        () => find.widgetWithText(ListTile, 'a.txt').evaluate().isEmpty,
        'a.txt left the vault',
      );

      await tester.tap(
        find.descendant(
          of: find.widgetWithText(ListTile, 'b.txt'),
          matching: find.byTooltip('More options'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete from vault?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await waitFor(tester, find.text('Your vault is empty'));

      await tester.tap(find.byType(BackButton));
      await waitFor(tester, find.text('Search documents and text'));
      await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
      await waitFor(tester, find.widgetWithText(ListTile, 'a.txt'));
      await disposeApp(tester);
    });

    testWidgets('erase the vault needs typing ERASE', (tester) async {
      await startApp(tester);
      await tester.tap(find.text('Vault'));
      await setUpVault(tester);
      await waitFor(tester, find.text('Your vault is empty'));
      await tester.tap(find.byTooltip('Lock vault'));
      await waitFor(tester, find.text('Vault locked'));

      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lost both? Erase vault'));
      await tester.pumpAndSettle();
      final erase = find.widgetWithText(FilledButton, 'Erase vault');
      expect(tester.widget<FilledButton>(erase).onPressed, isNull);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'erase',
      );
      await tester.pump();
      await tester.tap(erase);
      await waitFor(tester, find.text('Create vault'));
      await disposeApp(tester);
    });
  });

  group('backup', () {
    Future<void> openBackup(WidgetTester tester) async {
      await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
      await tester.pumpAndSettle();
      // The PDF tools come first, so Backup is below the fold.
      await tester.scrollUntilVisible(find.text('Backup & restore'), 200);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Backup & restore'));
      await pumpUntilFound(tester, find.text('Create backup'));
    }

    /// The history is below the cards.
    Future<void> scrollToHistory(WidgetTester tester, Finder finder) async {
      await pumpUntil(tester, () {
        try {
          tester.ensureVisible(finder);
        } on Object {
          // Not built yet.
        }
        return finder.evaluate().isNotEmpty;
      }, '$finder');
    }

    testWidgets('create a backup, then restore it: duplicates are skipped', (
      tester,
    ) async {
      await startApp(tester);
      picker.next = [textSource('Report.txt', 'quarterly')];
      await tester.tap(find.text('Import'));
      await pumpUntilFound(tester, find.text('Imported 1 file.'));
      await openBackup(tester);
      expect(
        find.textContaining('Documents in the backup are not encrypted'),
        findsOneWidget,
      );

      // The test clock does not run, so remove the import message first.
      tester
          .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
          .removeCurrentSnackBar();
      await tester.tap(find.text('Create backup'));
      await pumpUntilFound(tester, find.text('Backup saved: 1 document.'));
      expect(savedBackup.existsSync(), isTrue);
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await scrollToHistory(tester, find.text('Backup saved'));
      await tester.drag(find.byType(ListView).first, const Offset(0, 600));
      await tester.pumpAndSettle();

      picker.nextBackup = ImportSource(
        name: 'saved-backup.zip',
        openRead: savedBackup.openRead,
      );
      await tester.tap(find.text('Restore from backup'));
      await pumpUntilFound(tester, find.text('Backup checked'));
      expect(find.text('1 document'), findsOneWidget);
      expect(
        find.textContaining('already in your library and will be skipped'),
        findsOneWidget,
      );
      expect(find.text('Also restore settings'), findsNothing);

      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
      await tester.pumpAndSettle();
      expect(find.text('Restore this backup?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Restore').last);
      await pumpUntilFound(tester, find.text('Restore finished'));
      expect(
        find.textContaining('1 document was already in your library'),
        findsOneWidget,
      );
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await scrollToHistory(tester, find.text('Restored'));
      await disposeApp(tester);
    });

    testWidgets('a file that is not a backup is refused', (tester) async {
      await startApp(tester);
      await openBackup(tester);
      final junk = File('${dirs.base.path}/junk.zip')
        ..writeAsStringSync('not a zip');
      picker.nextBackup = ImportSource(
        name: 'junk.zip',
        openRead: junk.openRead,
      );
      await tester.tap(find.text('Restore from backup'));
      await pumpUntilFound(
        tester,
        find.text('This file is not a DocuSmart backup.'),
      );
      expect(find.text('Backup checked'), findsNothing);
      await disposeApp(tester);
    });

    testWidgets('closing the save dialog says so', (tester) async {
      await startApp(tester);
      await openBackup(tester);
      backupDestination.accept = false;
      await tester.tap(find.text('Create backup'));
      await pumpUntilFound(tester, find.text('Backup not saved.'));
      await disposeApp(tester);
    });
  });

  group('accessibility', () {
    /// Fails on any layout error (such as an overflow) on the current
    /// screen, also after scrolling to its end.
    Future<void> expectCleanLayout(WidgetTester tester, String screen) async {
      expect(tester.takeException(), isNull, reason: screen);
      // The visible screen's list: routes below stay in the tree, and text
      // fields have scrollables of their own.
      final scrollables = find
          .byWidgetPredicate(
            (w) => w is ScrollView && w.scrollDirection == Axis.vertical,
          )
          .hitTestable();
      if (scrollables.evaluate().isEmpty) return;
      await tester.fling(scrollables.first, const Offset(0, -3000), 4000);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$screen (scrolled)');
    }

    Future<void> scrollToTop(WidgetTester tester) async {
      await tester.fling(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, 3000),
        4000,
      );
      await tester.pumpAndSettle();
    }

    for (final brightness in Brightness.values) {
      testWidgets(
        'main screens at 2x text on a 360 dp phone (${brightness.name})',
        (tester) async {
          tester.platformDispatcher
            ..textScaleFactorTestValue = 2.0
            ..platformBrightnessTestValue = brightness;
          addTearDown(tester.platformDispatcher.clearAllTestValues);
          await startApp(tester, size: const Size(360, 740));
          expect(
            Theme.of(tester.element(find.byType(Scaffold).first)).brightness,
            brightness,
          );
          await expectCleanLayout(tester, 'Home (empty)');
          await scrollToTop(tester);

          picker.next = [
            textSource(
              'A very long file name that will not fit on one line at all.txt',
              'one',
            ),
            textSource('Electricity bill March.pdf', '%PDF-1.4 e'),
            textSource('notes.txt', 'three'),
          ];
          // At 2x text the tile can be outside the list's built area.
          await tester.scrollUntilVisible(
            find.text('Import'),
            200,
            scrollable: find.byType(Scrollable).hitTestable().first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Import'));
          await pumpUntilFound(tester, find.text('Imported 3 files.'));
          tester
              .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
              .removeCurrentSnackBar();
          await tester.pumpAndSettle();
          await expectCleanLayout(tester, 'Home (with files)');

          await tester.tap(find.widgetWithText(NavigationDestination, 'Files'));
          await pumpUntilFound(
            tester,
            find.widgetWithText(ListTile, 'notes.txt'),
          );
          await expectCleanLayout(tester, 'Files');
          await scrollToTop(tester);

          await tester.tap(
            find.descendant(
              of: find.byType(AppBar),
              matching: find.byTooltip('More options'),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Recycle bin'));
          await pumpUntilFound(
            tester,
            find.widgetWithText(AppBar, 'Recycle bin'),
          );
          await tester.pumpAndSettle();
          await expectCleanLayout(tester, 'Recycle bin');
          await tester.pageBack();
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(ListTile, 'notes.txt'));
          await pumpUntilFound(tester, find.text('three'));
          await expectCleanLayout(tester, 'Text viewer');
          await tester.pageBack();
          await tester.pumpAndSettle();

          for (final tab in ['Scanner', 'Tools', 'Settings']) {
            await tester.tap(find.widgetWithText(NavigationDestination, tab));
            await tester.pumpAndSettle();
            await expectCleanLayout(tester, tab);
          }

          await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(find.text('Backup & restore'), 200);
          await tester.pumpAndSettle();
          await tester.tap(find.text('Backup & restore'));
          await pumpUntilFound(tester, find.text('Create backup'));
          await tester.pumpAndSettle();
          await expectCleanLayout(tester, 'Backup');
          await tester.pageBack();
          await tester.pumpAndSettle();

          await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
          await tester.pumpAndSettle();
          await scrollToTop(tester);
          await tester.tap(find.text('Search documents and text'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextField), 'bill');
          // Let the search debounce pass on the test clock.
          await tester.pump(const Duration(milliseconds: 300));
          await pumpUntilFound(tester, find.text('1 result'));
          await expectCleanLayout(tester, 'Search');
          await tester.pageBack();
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.text('Vault'),
            200,
            scrollable: find.byType(Scrollable).hitTestable().first,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Vault'));
          await pumpUntilFound(
            tester,
            find.textContaining('Keep private files'),
          );
          await tester.pumpAndSettle();
          await expectCleanLayout(tester, 'Vault set-up');
          await tester.scrollUntilVisible(
            find.text('Create vault'),
            200,
            scrollable: find
                .descendant(
                  of: find.byType(ListView).hitTestable().first,
                  matching: find.byType(Scrollable),
                )
                .first,
          );
          expect(tester.takeException(), isNull);

          await disposeApp(tester);
        },
      );
    }
  });
}
