import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/utils/file_name_utils.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FileNameUtils.sanitize', () {
    test('keeps a normal name unchanged', () {
      expect(FileNameUtils.sanitize('Invoice 2026.pdf'), 'Invoice 2026.pdf');
    });

    test('replaces path separators and reserved characters', () {
      expect(
        FileNameUtils.sanitize('a/b\\c:d*e?f"g<h>i|j.txt'),
        'a_b_c_d_e_f_g_h_i_j.txt',
      );
    });

    test('blocks traversal and hidden names', () {
      expect(FileNameUtils.sanitize('../../etc/passwd'), '_.._etc_passwd');
      expect(FileNameUtils.sanitize('.hidden'), 'hidden');
    });

    test('removes control characters and collapses whitespace', () {
      expect(
        FileNameUtils.sanitize('  my\tfile\n name  .pdf'),
        'my file name .pdf',
      );
    });

    test('keeps Tamil characters', () {
      expect(FileNameUtils.sanitize('ஆவணம் 1.pdf'), 'ஆவணம் 1.pdf');
    });

    test('truncates long names but keeps the extension', () {
      final result = FileNameUtils.sanitize('${'a' * 200}.pdf');
      expect(result.length, FileNameUtils.maxLength);
      expect(result.endsWith('.pdf'), isTrue);
    });

    test('throws for names with nothing usable', () {
      for (final input in ['', '   ', '...', '. .']) {
        expect(
          () => FileNameUtils.sanitize(input),
          throwsA(isA<InvalidInputException>()),
        );
      }
    });
  });

  test('extensionOf returns lower-case extension without dot', () {
    expect(FileNameUtils.extensionOf('Report.PDF'), 'pdf');
    expect(FileNameUtils.extensionOf('archive.tar.gz'), 'gz');
    expect(FileNameUtils.extensionOf('README'), '');
  });

  test('uniqueName adds a counter until the name is free', () async {
    final taken = {'scan.pdf', 'scan (1).pdf'};
    final name = await FileNameUtils.uniqueName(
      'scan.pdf',
      (c) async => taken.contains(c),
    );
    expect(name, 'scan (2).pdf');
    expect(
      await FileNameUtils.uniqueName('new.pdf', (c) async => taken.contains(c)),
      'new.pdf',
    );
  });
}
