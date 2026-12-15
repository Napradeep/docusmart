import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';

/// Reads and writes the text of Word (.docx) files. A .docx is a ZIP of
/// XML parts; only paragraphs, tabs, line and page breaks are kept, not
/// layout, tables, pictures or styles. Pure Dart, so it can run in an
/// isolate.
abstract final class DocxCodec {
  static const _oleMagic = [0xD0, 0xCF, 0x11, 0xE0];

  /// The text of [bytes], one string per page (split at page breaks),
  /// with paragraphs separated by new lines.
  static List<String> readText(Uint8List bytes) {
    if (bytes.length >= 4 &&
        List.generate(4, (i) => bytes[i]).join(',') == _oleMagic.join(',')) {
      throw const FailureException(
        UnsupportedFileFailure(
          'Old .doc files cannot be converted. Save it as .docx in Word '
          'or Google Docs, then try again.',
        ),
      );
    }
    final XmlDocument xml;
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final part = archive.findFile('word/document.xml');
      final content = part?.readBytes();
      if (content == null) throw const FormatException('no document part');
      xml = XmlDocument.parse(utf8.decode(content, allowMalformed: true));
    } on FormatException {
      throw _unreadable;
    } on XmlException {
      throw _unreadable;
    } on RangeError {
      // A cut-off ZIP can run past its end.
      throw _unreadable;
    }

    final pages = <String>[];
    final page = StringBuffer();
    var lines = 0;
    for (final paragraph in xml.findAllElements('w:p')) {
      // A text box inside a paragraph is read with its outer paragraph.
      if (paragraph.ancestors.whereType<XmlElement>().any(
        (e) => e.name.qualified == 'w:p',
      )) {
        continue;
      }
      final line = StringBuffer();
      var newPage = false;
      for (final node in paragraph.descendants.whereType<XmlElement>()) {
        switch (node.name.qualified) {
          case 'w:t':
            line.write(node.innerText);
          case 'w:tab':
            line.write('\t');
          case 'w:br' when node.getAttribute('w:type') == 'page':
            if (line.isNotEmpty) {
              page.writeln(line);
              line.clear();
            }
            pages.add(page.toString().trimRight());
            page.clear();
            lines = 0;
            newPage = true;
          case 'w:br' || 'w:cr':
            line.write('\n');
        }
      }
      // A paragraph that only holds a page break adds no line.
      if (newPage && line.isEmpty) continue;
      page.writeln(line);
      lines++;
    }
    if (lines > 0 || page.isNotEmpty) pages.add(page.toString().trimRight());
    return pages;
  }

  static const _unreadable = FailureException(
    CorruptedFileFailure('This Word file could not be read.'),
  );

  /// A .docx with one section per page of [pages]; lines become
  /// paragraphs and pages are separated by page breaks.
  static Uint8List write(List<String> pages, {required String title}) {
    final body = StringBuffer();
    for (var i = 0; i < pages.length; i++) {
      if (i > 0) body.write('<w:p><w:r><w:br w:type="page"/></w:r></w:p>');
      for (final line in pages[i].split('\n')) {
        final text = _clean(line.trimRight());
        if (text.isEmpty) {
          body.write('<w:p/>');
          continue;
        }
        body.write('<w:p><w:r>');
        final parts = text.split('\t');
        for (var j = 0; j < parts.length; j++) {
          if (j > 0) body.write('<w:tab/>');
          if (parts[j].isNotEmpty) {
            body.write('<w:t xml:space="preserve">${_escape(parts[j])}</w:t>');
          }
        }
        body.write('</w:r></w:p>');
      }
    }
    final archive = Archive()
      ..add(_file('[Content_Types].xml', _contentTypes))
      ..add(_file('_rels/.rels', _rootRels))
      ..add(_file('word/_rels/document.xml.rels', _documentRels))
      ..add(_file('word/styles.xml', _styles))
      ..add(_file('docProps/core.xml', _core(_escape(_clean(title)))))
      ..add(_file('word/document.xml', _document(body.toString())));
    return Uint8List.fromList(ZipEncoder().encode(archive));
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

  static const _contentTypes =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
      '</Types>';

  static const _rootRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
      '</Relationships>';

  static const _documentRels =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  // Calibri for Latin; Nirmala UI (Windows) / system fallback for Tamil.
  static const _styles =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:docDefaults><w:rPrDefault><w:rPr>'
      '<w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:eastAsia="Calibri" w:cs="Nirmala UI"/>'
      '<w:sz w:val="22"/><w:szCs w:val="22"/><w:lang w:val="en-GB" w:bidi="ta-IN"/>'
      '</w:rPr></w:rPrDefault>'
      '<w:pPrDefault><w:pPr><w:spacing w:after="120" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault>'
      '</w:docDefaults>'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>'
      '</w:styles>';

  static String _core(String title) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
      'xmlns:dc="http://purl.org/dc/elements/1.1/">'
      '<dc:title>$title</dc:title><dc:creator>DocuSmart</dc:creator>'
      '</cp:coreProperties>';

  static String _document(String body) =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:body>$body'
      '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
      '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440" w:header="708" w:footer="708" w:gutter="0"/>'
      '</w:sectPr></w:body></w:document>';
}
