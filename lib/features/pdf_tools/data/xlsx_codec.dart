import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../domain/table_extractor.dart';

/// Writes Excel (.xlsx) workbooks: plain cells, numbers as numbers.
abstract final class XlsxCodec {
  /// Excel's limit for the text of one cell.
  static const _maxCellLength = 32767;

  /// One sheet per page ("Page 1", ...), or with [oneSheet] all pages in a
  /// sheet named "Tables" with a "Page N" row before each page. Pages
  /// without rows are left out.
  static Uint8List write(List<PageTable> tables, {required bool oneSheet}) {
    final pages = [
      for (final t in tables)
        if (!t.isEmpty) t,
    ];
    final sheets = <(String, List<List<String>>)>[];
    if (oneSheet) {
      final rows = <List<String>>[];
      for (final page in pages) {
        if (rows.isNotEmpty) rows.add(const []);
        rows
          ..add(['Page ${page.pageNumber}'])
          ..addAll(page.rows);
      }
      sheets.add(('Tables', rows));
    } else {
      for (final page in pages) {
        sheets.add(('Page ${page.pageNumber}', page.rows));
      }
    }
    if (sheets.isEmpty) sheets.add(('Sheet1', const []));

    final archive = Archive()
      ..add(_file('[Content_Types].xml', _contentTypes(sheets.length)))
      ..add(_file('_rels/.rels', _rootRels))
      ..add(_file('xl/workbook.xml', _workbook([for (final s in sheets) s.$1])))
      ..add(_file('xl/_rels/workbook.xml.rels', _workbookRels(sheets.length)))
      ..add(_file('xl/styles.xml', _styles));
    for (var i = 0; i < sheets.length; i++) {
      archive.add(
        _file('xl/worksheets/sheet${i + 1}.xml', _sheet(sheets[i].$2)),
      );
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }

  static String _sheet(List<List<String>> rows) {
    final widths = <int, int>{};
    final data = StringBuffer();
    int filledIn(List<String> row) =>
        row.where((c) => c.trim().isNotEmpty).length;
    // A title or "Page N" line alone on its row spills into the empty
    // cells beside it, so it does not widen its column when the sheet has
    // real columns.
    final hasColumns = rows.any((row) => filledIn(row) > 1);
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      if (row.every((c) => c.trim().isEmpty)) continue;
      final setsWidth = !hasColumns || filledIn(row) > 1;
      data.write('<row r="${r + 1}">');
      for (var c = 0; c < row.length; c++) {
        final text = _clean(row[c].trim());
        if (text.isEmpty) continue;
        if (setsWidth) widths[c] = math.max(widths[c] ?? 0, text.length);
        final ref = '${TableExtractor.columnName(c)}${r + 1}';
        final number = TableExtractor.numberIn(text);
        if (number != null) {
          // Show the number as the PDF did: thousands separators and two
          // decimal places are kept.
          final grouped = text.contains(',');
          final twoDecimals = RegExp(r'\.\d\d\)?$').hasMatch(text);
          final style = switch ((grouped, twoDecimals)) {
            (true, false) => 1,
            (true, true) => 2,
            (false, true) => 3,
            (false, false) => 0,
          };
          final value = number is double && number == number.truncate()
              ? number.toInt().toString()
              : number.toString();
          data.write(
            '<c r="$ref"${style == 0 ? '' : ' s="$style"'}><v>$value</v></c>',
          );
        } else {
          final limited = text.length > _maxCellLength
              ? text.substring(0, _maxCellLength)
              : text;
          data.write(
            '<c r="$ref" t="inlineStr"><is><t xml:space="preserve">'
            '${_escape(limited)}</t></is></c>',
          );
        }
      }
      data.write('</row>');
    }
    final cols = StringBuffer();
    if (widths.isNotEmpty) {
      cols.write('<cols>');
      for (final c in widths.keys.toList()..sort()) {
        final width = (widths[c]! * 1.1 + 2).clamp(6, 60).toStringAsFixed(1);
        cols.write(
          '<col min="${c + 1}" max="${c + 1}" width="$width" customWidth="1"/>',
        );
      }
      cols.write('</cols>');
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '$cols<sheetData>$data</sheetData></worksheet>';
  }

  static ArchiveFile _file(String name, String content) {
    final data = utf8.encode(content);
    return ArchiveFile(name, data.length, data);
  }

  /// Drops characters XML 1.0 does not allow.
  static String _clean(String text) =>
      text.replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F￾￿]'), '');

  static String _escape(String text) => text
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Sheet names: at most 31 characters, none of []:*?/\ .
  static String _sheetName(String name) {
    final clean = name.replaceAll(RegExp(r'[\[\]:*?/\\]'), ' ').trim();
    return clean.length > 31 ? clean.substring(0, 31) : clean;
  }

  static String _contentTypes(int sheets) {
    final overrides = StringBuffer();
    for (var i = 1; i <= sheets; i++) {
      overrides.write(
        '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>',
      );
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '$overrides</Types>';
  }

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      '</Relationships>';

  static String _workbook(List<String> names) {
    final sheets = StringBuffer();
    for (var i = 0; i < names.length; i++) {
      sheets.write(
        '<sheet name="${_escape(_sheetName(names[i]))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>',
      );
    }
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets>$sheets</sheets></workbook>';
  }

  static String _workbookRels(int sheets) {
    final rels = StringBuffer();
    for (var i = 1; i <= sheets; i++) {
      rels.write(
        '<Relationship Id="rId$i" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$i.xml"/>',
      );
    }
    rels.write(
      '<Relationship Id="rId${sheets + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>',
    );
    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '$rels</Relationships>';
  }

  /// Style 0: plain. 1: #,##0. 2: #,##0.00. 3: 0.00.
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill>'
      '<fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="4">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="3" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="2" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '</cellXfs>'
      '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
      '</styleSheet>';
}
