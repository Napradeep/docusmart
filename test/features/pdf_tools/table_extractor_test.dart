import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:docusmart/features/ocr/data/pdf_page_reader.dart';
import 'package:docusmart/features/pdf_tools/data/xlsx_codec.dart';
import 'package:docusmart/features/pdf_tools/domain/table_extractor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:xml/xml.dart';

/// A word 10 pt tall whose letters are 5 pt wide, starting at [left].
WordBox w(String text, double left, double top) =>
    WordBox(text, left, top, left + text.length * 5, top + 10);

/// A word that ends at [right] (right-aligned numbers).
WordBox r(String text, double right, double top) =>
    WordBox(text, right - text.length * 5, top, right, top + 10);

void main() {
  group('TableExtractor.fromWords', () {
    test('finds columns, with right-aligned amounts of any width', () {
      final table = TableExtractor.fromWords(1, [
        w('Statement', 40, 20),
        w('for', 90, 20),
        w('March', 110, 20),
        w('Date', 40, 60),
        w('Description', 120, 60),
        r('Amount', 400, 60),
        w('01/03', 40, 80),
        w('Salary', 120, 80),
        r('52,000.00', 400, 80),
        w('05/03', 40, 100),
        w('Electricity', 120, 100),
        w('bill', 180, 100),
        r('1,240.50', 400, 100),
        w('09/03', 40, 120),
        w('Tea', 120, 120),
        r('80', 400, 120),
      ]);
      expect(table.rows, [
        ['Statement for March'],
        ['Date', 'Description', 'Amount'],
        ['01/03', 'Salary', '52,000.00'],
        ['05/03', 'Electricity bill', '1,240.50'],
        ['09/03', 'Tea', '80'],
      ]);
      expect(table.columnCount, 3);
      expect(table.hasColumns, isTrue);
    });

    test('empty cells keep the other cells in their columns', () {
      final table = TableExtractor.fromWords(2, [
        w('Item', 40, 20),
        w('Qty', 200, 20),
        r('Price', 400, 20),
        w('Pens', 40, 40),
        w('10', 200, 40),
        r('50', 400, 40),
        w('Delivery', 40, 60),
        r('40', 400, 60),
      ]);
      expect(table.rows, [
        ['Item', 'Qty', 'Price'],
        ['Pens', '10', '50'],
        ['Delivery', '', '40'],
      ]);
    });

    test('plain paragraphs become one cell per line', () {
      final table = TableExtractor.fromWords(1, [
        w('This', 40, 20),
        w('is', 65, 20),
        w('a', 80, 20),
        w('letter.', 90, 20),
        w('Second', 40, 34),
        w('line', 75, 34),
      ]);
      expect(table.rows, [
        ['This is a letter.'],
        ['Second line'],
      ]);
      expect(table.hasColumns, isFalse);
    });

    test('words slightly off the line still join it; no words, no rows', () {
      final table = TableExtractor.fromWords(1, [
        w('Name', 40, 20),
        w('Arun', 200, 22),
      ]);
      expect(table.rows, [
        ['Name', 'Arun'],
      ]);
      expect(TableExtractor.fromWords(3, const []).isEmpty, isTrue);
    });
  });

  test('recognised text splits cells at tabs and wide spaces', () {
    final table = TableExtractor.fromText(4, 'Item  Qty\tPrice\n\nPens 10\n');
    expect(table.rows, [
      ['Item', 'Qty', 'Price'],
      ['Pens 10'],
    ]);
    expect(table.fromRecognisedText, isTrue);
  });

  test('numbers: amounts become numbers, codes stay text', () {
    expect(TableExtractor.numberIn('24,000'), 24000);
    expect(TableExtractor.numberIn('1,23,456.50'), 123456.5);
    expect(TableExtractor.numberIn('₹ 1,200'), 1200);
    expect(TableExtractor.numberIn('-12'), -12);
    expect(TableExtractor.numberIn('(300)'), -300);
    expect(TableExtractor.numberIn('0'), 0);
    expect(TableExtractor.numberIn('0.75'), 0.75);
    expect(TableExtractor.numberIn('0044'), isNull);
    expect(TableExtractor.numberIn('4455 6677'), isNull);
    expect(TableExtractor.numberIn('2026-118'), isNull);
    expect(TableExtractor.numberIn('12%'), isNull);
    expect(TableExtractor.numberIn('(300'), isNull);
    expect(TableExtractor.numberIn('1234567890123456'), isNull);
    expect(TableExtractor.numberIn('Total'), isNull);
  });

  test('column names', () {
    expect([0, 1, 25, 26, 27, 701, 702].map(TableExtractor.columnName), [
      'A',
      'B',
      'Z',
      'AA',
      'AB',
      'ZZ',
      'AAA',
    ]);
  });

  test('characters become words at spaces, wide gaps and new lines', () {
    // "Ab Cd" then "Ef" far to the right with no space, then "Gh" on the
    // next line. PDF y grows upwards; the page is 800 pt tall.
    PdfRect at(double left, double top) =>
        PdfRect(left, top, left + 5, top - 10);
    final words = wordsFromChars('Ab CdEfGh', [
      at(10, 790),
      at(15, 790),
      at(20, 790),
      at(25, 790),
      at(30, 790),
      at(100, 790),
      at(105, 790),
      at(10, 770),
      at(15, 770),
    ], 800);
    expect(words.map((w) => w.text), ['Ab', 'Cd', 'Ef', 'Gh']);
    expect(words.first, const WordBox('Ab', 10, 10, 20, 20));
    expect(words.last.top, 30);
  });

  group('XlsxCodec', () {
    Map<String, String> unzip(List<int> bytes) => {
      for (final f in ZipDecoder().decodeBytes(bytes))
        if (f.isFile) f.name: utf8.decode(f.content as List<int>),
    };

    const tables = [
      PageTable(1, [
        ['Item', 'Price'],
        ['Pens & <ink>', '1,250'],
        ['Tea', '80.50'],
        ['Code', '0044'],
      ]),
      PageTable(2, []),
      PageTable(3, [
        ['பணம்', '2,500.75'],
      ]),
    ];

    test('one sheet per page, numbers as numbers, text escaped', () {
      final files = unzip(XlsxCodec.write(tables, oneSheet: false));
      expect(
        files.keys,
        containsAll([
          '[Content_Types].xml',
          '_rels/.rels',
          'xl/workbook.xml',
          'xl/_rels/workbook.xml.rels',
          'xl/styles.xml',
          'xl/worksheets/sheet1.xml',
          'xl/worksheets/sheet2.xml',
        ]),
      );
      expect(files.containsKey('xl/worksheets/sheet3.xml'), isFalse);
      final names = XmlDocument.parse(files['xl/workbook.xml']!)
          .findAllElements('sheet')
          .map((e) => e.getAttribute('name'));
      expect(names, ['Page 1', 'Page 3']);

      final sheet = XmlDocument.parse(files['xl/worksheets/sheet1.xml']!);
      final cells = {
        for (final c in sheet.findAllElements('c'))
          c.getAttribute('r'): (
            c.getAttribute('t'),
            c.getAttribute('s'),
            c.innerText,
          ),
      };
      expect(cells['A2'], ('inlineStr', null, 'Pens & <ink>'));
      expect(cells['B2'], (null, '1', '1250'));
      expect(cells['B3'], (null, '3', '80.5'));
      expect(cells['B4'], ('inlineStr', null, '0044'));
      final tamil = XmlDocument.parse(files['xl/worksheets/sheet2.xml']!);
      expect(tamil.findAllElements('t').single.innerText, 'பணம்');
      expect(tamil.findAllElements('v').single.innerText, '2500.75');
      // Every part is well-formed XML.
      for (final entry in files.entries) {
        expect(() => XmlDocument.parse(entry.value), returnsNormally);
      }
    });

    test('one sheet holds every page under a "Page N" row', () {
      final files = unzip(XlsxCodec.write(tables, oneSheet: true));
      final sheet = XmlDocument.parse(files['xl/worksheets/sheet1.xml']!);
      final firstCells = sheet
          .findAllElements('row')
          .map((row) => row.findElements('c').first.innerText)
          .toList();
      expect(firstCells, [
        'Page 1',
        'Item',
        'Pens & <ink>',
        'Tea',
        'Code',
        'Page 3',
        'பணம்',
      ]);
      expect(files.containsKey('xl/worksheets/sheet2.xml'), isFalse);
    });

    test('a title alone on its row does not widen its column', () {
      List<double> widthsOf(List<List<String>> rows) {
        final files = unzip(
          XlsxCodec.write([PageTable(1, rows)], oneSheet: false),
        );
        return XmlDocument.parse(files['xl/worksheets/sheet1.xml']!)
            .findAllElements('col')
            .map((c) => double.parse(c.getAttribute('width')!))
            .toList();
      }

      final withTitle = widthsOf([
        ['ACCOUNT STATEMENT FOR THE MONTH OF DECEMBER 2026'],
        ['Date', 'Amount'],
        ['01-12-2026', '1,200.00'],
      ]);
      expect(withTitle[0], lessThan(15));
      // Without columns, the only text still sets the width.
      final lines = widthsOf([
        ['A long line of plain text with no columns at all'],
      ]);
      expect(lines.single, greaterThan(40));
    });
  });
}
