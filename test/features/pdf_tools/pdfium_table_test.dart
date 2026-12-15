// Real PDFium (pdfium_dart's native asset): reads word positions from
// PDFs made by the pdf package and rebuilds their tables.
import 'dart:io';

import 'package:docusmart/features/ocr/data/pdf_page_reader.dart';
import 'package:docusmart/features/pdf_tools/data/xlsx_codec.dart';
import 'package:docusmart/features/pdf_tools/domain/table_extractor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pdf/pdf.dart' as pdf;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdfrx/pdfrx.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;

  setUpAll(() async {
    Pdfrx.cacheDirectoryPath ??= Directory.systemTemp.path;
    await pdfrxFlutterInitialize();
  });
  setUp(() async => dir = await Directory.systemTemp.createTemp('tables'));
  tearDown(() => dir.delete(recursive: true));

  Future<List<PageTable>> tablesOf(pw.Document doc) async {
    final path = p.join(dir.path, 'in.pdf');
    await File(path).writeAsBytes(await doc.save());
    final opened = await const PdfiumPageReader().open(path);
    try {
      return [
        for (var i = 1; i <= opened.pageCount; i++)
          TableExtractor.fromWords(i, await opened.words(i)),
      ];
    } finally {
      await opened.close();
    }
  }

  test('a bordered table: header, text, right-aligned amounts', () async {
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: pdf.PdfPageFormat.a4,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Statement for March 2026'),
              pw.SizedBox(height: 16),
              pw.TableHelper.fromTextArray(
                headers: ['Date', 'Description', 'Amount'],
                data: [
                  ['01/03/2026', 'Salary', '52,000.00'],
                  ['05/03/2026', 'Electricity bill', '1,240.50'],
                  ['09/03/2026', 'Tea', '80.00'],
                  ['12/03/2026', 'Rent for the flat', '18,000.00'],
                ],
                cellAlignments: {2: pw.Alignment.centerRight},
              ),
            ],
          ),
        ),
      );
    final table = (await tablesOf(doc)).single;
    expect(table.rows, [
      ['Statement for March 2026'],
      ['Date', 'Description', 'Amount'],
      ['01/03/2026', 'Salary', '52,000.00'],
      ['05/03/2026', 'Electricity bill', '1,240.50'],
      ['09/03/2026', 'Tea', '80.00'],
      ['12/03/2026', 'Rent for the flat', '18,000.00'],
    ]);

    final out = Platform.environment['DOCUSMART_XLSX_OUT'];
    if (out != null) {
      await File(out).writeAsBytes(XlsxCodec.write([table], oneSheet: false));
    }
  });

  test('a page of plain text stays one cell per line', () async {
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Dear Arun,'),
              pw.Text('Thank you for the payment received on time.'),
            ],
          ),
        ),
      );
    final table = (await tablesOf(doc)).single;
    expect(table.rows, [
      ['Dear Arun,'],
      ['Thank you for the payment received on time.'],
    ]);
  });

  test('borderless table with a wrapped cell; centred headers', () async {
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          pageFormat: pdf.PdfPageFormat.a4,
          build: (_) => pw.Table(
            columnWidths: const {
              0: pw.FixedColumnWidth(80),
              1: pw.FixedColumnWidth(220),
              2: pw.FixedColumnWidth(90),
            },
            children: [
              for (final row in [
                ['Date', 'Description', 'Amount'],
                ['01/03', 'Salary', '52,000.00'],
                [
                  '05/03',
                  'Payment to the electricity board for the two months of January and February',
                  '1,240.50',
                ],
                ['09/03', 'Tea', '80.00'],
              ])
                pw.TableRow(
                  children: [
                    for (final (i, cell) in row.indexed)
                      pw.Padding(
                        padding: const pw.EdgeInsets.all(3),
                        child: pw.Text(
                          cell,
                          textAlign: i == 2
                              ? pw.TextAlign.right
                              : pw.TextAlign.left,
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
      )
      ..addPage(
        pw.Page(
          pageFormat: pdf.PdfPageFormat.a4.landscape,
          build: (_) => pw.TableHelper.fromTextArray(
            headers: ['Name', 'Marks'],
            data: [
              ['Meena', '91'],
              ['Arun', '78'],
            ],
          ),
        ),
      );
    final tables = await tablesOf(doc);
    expect(tables[0].rows, [
      ['Date', 'Description', 'Amount'],
      ['01/03', 'Salary', '52,000.00'],
      [
        '05/03',
        'Payment to the electricity board for the two months of January '
            'and February',
        '1,240.50',
      ],
      ['09/03', 'Tea', '80.00'],
    ]);
    expect(tables[1].rows, [
      ['Name', 'Marks'],
      ['Meena', '91'],
      ['Arun', '78'],
    ]);
  });

  test('bank statement: Debit and Credit stay apart, dates once', () async {
    pw.Widget cell(String text, {bool right = false}) => pw.Text(
      text,
      textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
    );
    final rows = [
      ['Date', 'Details', 'Debit', 'Credit', 'Balance'],
      ['01/03', 'Opening balance', '', '', '10,000.00'],
      ['02/03', 'Salary', '', '52,000.00', '62,000.00'],
      ['', 'ATM withdrawal', '2,000.00', '', '60,000.00'],
      ['04/03', 'Rent', '18,000.00', '', '42,000.00'],
    ];
    final doc = pw.Document()
      ..addPage(
        pw.Page(
          build: (_) => pw.Table(
            columnWidths: const {
              0: pw.FixedColumnWidth(60),
              1: pw.FixedColumnWidth(150),
              2: pw.FixedColumnWidth(80),
              3: pw.FixedColumnWidth(80),
              4: pw.FixedColumnWidth(90),
            },
            children: [
              for (final row in rows)
                pw.TableRow(
                  children: [
                    for (final (i, text) in row.indexed)
                      cell(text, right: i >= 2),
                  ],
                ),
            ],
          ),
        ),
      );
    final table = (await tablesOf(doc)).single;
    expect(table.rows, [
      for (final row in rows)
        row.sublist(0, row.lastIndexWhere((c) => c.isNotEmpty) + 1),
    ]);
  });

  test(
    'a fixed-width (typewriter) statement keeps date and text apart',
    () async {
      const lines = [
        'ACCOUNT STATEMENT - DECEMBER 2026',
        '',
        'Date        Description          Debit       Balance',
        '01-12-2026  Opening balance                  1,20,000.00',
        '05-12-2026  Electricity bill     2,345.50    1,17,654.50',
        '09-12-2026  Grocery store        1,280.00    1,16,374.50',
      ];
      final doc = pw.Document()
        ..addPage(
          pw.Page(
            pageFormat: pdf.PdfPageFormat.a4,
            build: (_) => pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (final line in lines)
                  pw.Text(
                    line.isEmpty ? ' ' : line,
                    style: pw.TextStyle(font: pw.Font.courier(), fontSize: 11),
                  ),
              ],
            ),
          ),
        );
      final table = (await tablesOf(doc)).single;
      expect(table.rows, [
        ['ACCOUNT STATEMENT - DECEMBER 2026'],
        ['Date', 'Description', 'Debit', 'Balance'],
        ['01-12-2026', 'Opening balance', '', '1,20,000.00'],
        ['05-12-2026', 'Electricity bill', '2,345.50', '1,17,654.50'],
        ['09-12-2026', 'Grocery store', '1,280.00', '1,16,374.50'],
      ]);
    },
  );
}
