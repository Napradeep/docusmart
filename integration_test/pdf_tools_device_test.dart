// Runs the real PDFium PDF tools on a device or simulator:
//   flutter test integration_test/pdf_tools_device_test.dart -d <device>
import 'dart:convert';
import 'dart:io';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_editor.dart';
import 'package:docusmart/features/pdf_tools/domain/pdf_tool_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

/// Two pages, RC4 40-bit, user password "docu123". Built by hand so the
/// test needs no encryption library.
const _lockedPdf =
    'JVBERi0xLjQKJeLjz9MKMSAwIG9iago8PCAvVHlwZSAvQ2F0YWxvZyAvUGFnZXMgMiAwIFIgPj4KZW5kb2JqCjIgMCBvYmoKPDwgL1R5cGUgL1BhZ2VzIC9LaWRzIFszIDAgUiA1IDAgUl0gL0NvdW50IDIgPj4KZW5kb2JqCjMgMCBvYmoKPDwgL1R5cGUgL1BhZ2UgL1BhcmVudCAyIDAgUiAvTWVkaWFCb3ggWzAgMCA2MTIgNzkyXSAvUmVzb3VyY2VzIDw8IC9Gb250IDw8IC9GMSA3IDAgUiA+PiA+PiAvQ29udGVudHMgNCAwIFIgPj4KZW5kb2JqCjQgMCBvYmoKPDwgL0xlbmd0aCA0NCA+PgpzdHJlYW0KgVSOg1YKiASgPytfZ32rqkbcJursmz826lgNdxpSQ1Tv8XwV1zP/0Liz8IQKZW5kc3RyZWFtCmVuZG9iago1IDAgb2JqCjw8IC9UeXBlIC9QYWdlIC9QYXJlbnQgMiAwIFIgL01lZGlhQm94IFswIDAgNjEyIDc5Ml0gL1Jlc291cmNlcyA8PCAvRm9udCA8PCAvRjEgNyAwIFIgPj4gPj4gL0NvbnRlbnRzIDYgMCBSID4+CmVuZG9iago2IDAgb2JqCjw8IC9MZW5ndGggNDQgPj4Kc3RyZWFtCgqxWMepU/0/Kbou2MWdbq7Hb8yJJLH2e0XwSqu/OScKZ4+bMy8zx+I0E4G9CmVuZHN0cmVhbQplbmRvYmoKNyAwIG9iago8PCAvVHlwZSAvRm9udCAvU3VidHlwZSAvVHlwZTEgL0Jhc2VGb250IC9IZWx2ZXRpY2EgPj4KZW5kb2JqCjggMCBvYmoKPDwgL0ZpbHRlciAvU3RhbmRhcmQgL1YgMSAvUiAyIC9PIDw5OGJhMmJlMWQzOWM3ZmFlMTkyZDJlMTNhMWU0YTA4MWM1NjAzNGI2MDJiMTA5NTZiOTkyMGMyMmVmMzAwOWIxPiAvVSA8MzYwZjZjNWUwNGQ2Mzc5N2JmZmNkODVkNzVhYmI1NGIwZmFmZGNhZmMwNzgxZDMxN2FlOTI3ZTFjNDkzN2IyNz4gL1AgLTQ0ID4+CmVuZG9iagp4cmVmCjAgOQowMDAwMDAwMDAwIDY1NTM1IGYgCjAwMDAwMDAwMTUgMDAwMDAgbiAKMDAwMDAwMDA2NCAwMDAwMCBuIAowMDAwMDAwMTI3IDAwMDAwIG4gCjAwMDAwMDAyNTMgMDAwMDAgbiAKMDAwMDAwMDM0NyAwMDAwMCBuIAowMDAwMDAwNDczIDAwMDAwIG4gCjAwMDAwMDA1NjcgMDAwMDAgbiAKMDAwMDAwMDYzNyAwMDAwMCBuIAp0cmFpbGVyCjw8IC9TaXplIDkgL1Jvb3QgMSAwIFIgL0VuY3J5cHQgOCAwIFIgL0lEIFs8MTIyNjBhNjhhYjQxNDlhYmZkNjVjZDNlNTU3N2JiYTM+IDwxMjI2MGE2OGFiNDE0OWFiZmQ2NWNkM2U1NTc3YmJhMz5dID4+CnN0YXJ0eHJlZgo4MzMKJSVFT0YK';

Future<File> _textPdf(String path, List<String> pages) async {
  final doc = pw.Document();
  for (final text in pages) {
    doc.addPage(pw.Page(build: (_) => pw.Center(child: pw.Text(text))));
  }
  return File(path).writeAsBytes(await doc.save());
}

Future<List<String>> _pageTexts(String path) async {
  final doc = await PdfDocument.openFile(path);
  try {
    return [for (final page in doc.pages) (await page.loadText())!.fullText];
  } finally {
    await doc.dispose();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  const editor = PdfiumEditor();

  setUp(() async => dir = await Directory.systemTemp.createTemp('pdftools'));
  tearDown(() => dir.delete(recursive: true));

  String at(String name) => p.join(dir.path, name);

  test('merge, split and organize keep the right pages', () async {
    final a = await _textPdf(at('a.pdf'), ['Alpha one', 'Alpha two']);
    final b = await _textPdf(at('b.pdf'), ['Bravo one']);

    await editor.merge([a.path, b.path], at('merged.pdf'));
    expect((await editor.inspect(at('merged.pdf'))).pageCount, 3);
    final merged = await _pageTexts(at('merged.pdf'));
    expect(merged[0], contains('Alpha one'));
    expect(merged[2], contains('Bravo one'));

    await editor.extract(at('merged.pdf'), const [
      PageSpec(2, quarterTurns: 1),
      PageSpec(0),
    ], at('organized.pdf'));
    final organized = await PdfDocument.openFile(at('organized.pdf'));
    expect(organized.pages, hasLength(2));
    expect(organized.pages[0].rotation, PdfPageRotation.clockwise90);
    expect(organized.pages[1].rotation, PdfPageRotation.none);
    expect((await organized.pages[0].loadText())!.fullText, contains('Bravo'));
    await organized.dispose();

    // The sources are untouched.
    expect((await editor.inspect(a.path)).pageCount, 2);
  });

  test('PDF to JPG writes real JPEG files', () async {
    final a = await _textPdf(at('a.pdf'), ['One', 'Two']);
    final out = await Directory(at('jpg')).create();
    final files = await editor.renderJpegs(a.path, out.path, dpi: 150);
    expect(files.map(p.basename), ['page-001.jpg', 'page-002.jpg']);
    for (final f in files) {
      final bytes = await File(f).readAsBytes();
      expect(bytes.sublist(0, 3), [0xFF, 0xD8, 0xFF]);
      expect(bytes.length, greaterThan(5000));
    }
  });

  test('unlock: needs the right password, output has none', () async {
    final locked = await File(at('locked.pdf'))
        .writeAsBytes(base64Decode(_lockedPdf));

    final info = await editor.inspect(locked.path);
    expect(info.encrypted, isTrue);

    await expectLater(
      editor.inspect(locked.path, password: 'wrong'),
      throwsA(
        isA<FailureException>().having(
          (e) => e.failure,
          'failure',
          isA<InvalidInputFailure>(),
        ),
      ),
    );
    final checked = await editor.inspect(locked.path, password: 'docu123');
    expect(checked.pageCount, 2);

    await editor.extract(
      locked.path,
      const [PageSpec(0), PageSpec(1)],
      at('unlocked.pdf'),
      password: 'docu123',
      removeSecurity: true,
    );
    final unlocked = await editor.inspect(at('unlocked.pdf'));
    expect(unlocked.encrypted, isFalse);
    expect(unlocked.pageCount, 2);
    expect(
      (await _pageTexts(at('unlocked.pdf')))[1],
      contains('Locked page 2'),
    );

    // Without a password the locked file is refused with a clear message.
    await expectLater(
      editor.extract(locked.path, const [PageSpec(0)], at('x.pdf')),
      throwsA(isA<FailureException>()),
    );
  });
}
