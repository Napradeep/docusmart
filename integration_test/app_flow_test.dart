// Runs on a device or simulator:
//   flutter test integration_test/app_flow_test.dart -d <device>
//
// Drives the real app UI through the main journeys: import, Open PDF,
// scan to PDF, search, vault lock/unlock, backup and restore. Everything
// is real (database, storage, PDF rendering, encryption, ZIP worker,
// free-space channel) except what a test cannot operate: the system file
// picker, the camera scanner and the system save dialog, which are
// replaced by stand-ins that supply files or copy the result.
import 'dart:io';

import 'package:docusmart/app.dart';
import 'package:docusmart/core/di/injection.dart';
import 'package:docusmart/core/services/disk_space.dart';
import 'package:docusmart/features/files/domain/file_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_it/get_it.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pdf/widgets.dart' as pw;

import '../test/helpers/backup_fakes.dart';
import '../test/helpers/test_helpers.dart';
import '../test/helpers/vault_fakes.dart';

/// A real two-page PDF with text on each page.
Future<List<int>> _samplePdf() async {
  final doc = pw.Document();
  for (final text in ['DocuSmart user guide', 'Page two: backups']) {
    doc.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text(text))));
  }
  return doc.save();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late TempStorageDirectories dirs;
  late FakeFilePickerService picker;
  late FakeDocumentScanner scanner;
  late File savedBackup;

  setUp(() async {
    dirs = await TempStorageDirectories.create();
    picker = FakeFilePickerService();
    scanner = FakeDocumentScanner(Directory('${dirs.base.path}/plugin'));
    savedBackup = File('${dirs.base.path}/saved-backup.zip');
  });

  tearDown(() => dirs.dispose());

  Future<void> configure(GetIt g) => configureDependencies(
    g,
    database: inMemoryDatabase(),
    preferences: InMemoryPreferencesStore(),
    directories: dirs,
    filePicker: picker,
    documentScanner: scanner,
    // No keychain prompt during the test; biometrics are not exercised.
    biometricKeyStore: FakeBiometricKeyStore(),
    backupDestination: FakeBackupDestination(savedBackup),
    diskSpace: const PlatformDiskSpace(),
  );

  /// Pumps frames (real time passes on a device) until [finder] matches.
  Future<void> waitFor(
    WidgetTester tester,
    Finder finder, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final end = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(end)) {
      await tester.pump(const Duration(milliseconds: 100));
      if (finder.evaluate().isNotEmpty) return;
    }
    final texts = find
        .byType(Text)
        .evaluate()
        .map((e) => (e.widget as Text).data)
        .whereType<String>()
        .take(20)
        .join(' | ');
    fail('Timed out waiting for $finder. On screen: $texts');
  }

  Future<void> clearMessages(WidgetTester tester) async {
    tester
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger))
        .removeCurrentSnackBar();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    // Lazy lists build only what is near the screen, so scroll to it.
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
  }

  Future<void> goHome(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(NavigationDestination, 'Home'));
    await tester.pumpAndSettle();
  }

  testWidgets('import, Open PDF, scan to PDF, search, vault, backup', (
    tester,
  ) async {
    final timings = <String, int>{};
    final watch = Stopwatch();
    void lap(String label) {
      timings[label] = watch.elapsedMilliseconds;
      watch.reset();
    }

    watch.start();
    await tester.pumpWidget(AppBootstrap(configure: configure));
    // The loaded dashboard (the empty-library card is below the fold).
    await waitFor(tester, find.text('App storage used'));
    lap('start-up');

    // Import from Home.
    picker.next = [textSource('Water bill.txt', 'water bill paid in March')];
    await tapVisible(tester, find.text('Import'));
    await waitFor(tester, find.text('Imported 1 file.'));
    lap('import');
    await clearMessages(tester);

    // Open PDF: added to the library and shown in the PDF viewer.
    picker.nextPdf = ImportSource(
      name: 'User guide.pdf',
      openRead: () async* {
        yield await _samplePdf();
      },
    );
    await tapVisible(tester, find.text('Open PDF'));
    await waitFor(tester, find.text('1 / 2'));
    expect(find.widgetWithText(AppBar, 'User guide.pdf'), findsOneWidget);
    lap('open pdf');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await clearMessages(tester);

    // Scan two pages and save them as a PDF; the viewer opens it.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Scanner'));
    await tester.pumpAndSettle();
    scanner.nextPages = [pngBytes(width: 600, height: 800), pngBytes(r: 20)];
    await tester.tap(find.widgetWithText(FilledButton, 'Scan document'));
    await waitFor(tester, find.text('2 pages'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Save scan'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Receipt');
    await tester.tap(find.text('PDF'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await waitFor(tester, find.text('1 / 2'));
    expect(find.widgetWithText(AppBar, 'Receipt.pdf'), findsOneWidget);
    lap('scan to pdf');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await clearMessages(tester);

    // Search from Home finds the imported file by name.
    await goHome(tester);
    await tapVisible(tester, find.text('Search documents and text'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'water');
    await waitFor(tester, find.text('1 result'));
    expect(
      find.textContaining('Water bill.txt', findRichText: true),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'receipt');
    await waitFor(tester, find.text('1 result'));
    lap('search');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Vault: set up, lock, wrong PIN, unlock.
    await tapVisible(tester, find.text('Vault'));
    await waitFor(tester, find.text('Create vault'));
    await tester.enterText(find.byType(TextFormField).at(0), '246810');
    await tester.enterText(find.byType(TextFormField).at(1), '246810');
    await tapVisible(tester, find.text('Create vault'));
    await waitFor(tester, find.text('Your recovery key'));
    await clearMessages(tester);
    await tapVisible(tester, find.text('I have saved my recovery key'));
    await tester.pump();
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Continue'));
    await waitFor(tester, find.text('Your vault is empty'));
    lap('vault set-up');

    await tester.tap(find.byTooltip('Lock vault'));
    await waitFor(tester, find.text('Vault locked'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'PIN'), '111111');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await waitFor(tester, find.text('Wrong PIN.'));
    await clearMessages(tester);
    await tester.pumpAndSettle();
    final pinField = find.descendant(
      of: find.widgetWithText(TextFormField, 'PIN'),
      matching: find.byType(EditableText),
    );
    // The app focuses the field again after a wrong PIN (no tap needed).
    expect(
      tester.widget<EditableText>(pinField).focusNode.hasFocus,
      isTrue,
      reason: 'PIN field should be focused for a retry',
    );
    await tester.enterText(find.widgetWithText(TextFormField, 'PIN'), '246810');
    await tester.pumpAndSettle();
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Unlock'));
    await waitFor(tester, find.text('Your vault is empty'));
    lap('vault lock/unlock');
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Backup, then restore the same backup: everything is skipped.
    await tester.tap(find.widgetWithText(NavigationDestination, 'Tools'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Backup & restore'));
    await waitFor(tester, find.text('Create backup'));
    await clearMessages(tester);
    await tapVisible(tester, find.text('Create backup'));
    await waitFor(tester, find.text('Backup saved: 3 documents.'));
    expect(savedBackup.existsSync(), isTrue);
    lap('backup');

    picker.nextBackup = ImportSource(
      name: 'saved-backup.zip',
      openRead: savedBackup.openRead,
    );
    await clearMessages(tester);
    await tapVisible(tester, find.text('Restore from backup'));
    await waitFor(tester, find.text('Backup checked'));
    expect(find.text('3 documents'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Restore').last);
    await waitFor(tester, find.text('Restore finished'));
    expect(
      find.textContaining('3 documents were already in your library'),
      findsOneWidget,
    );
    lap('restore');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // ignore: avoid_print
    print('APP FLOW timings (ms): $timings');

    await tester.pumpWidget(const SizedBox.shrink());
    await getIt.reset();
  });
}
