import 'dart:math' as math;

import 'package:equatable/equatable.dart';

/// A word on a page and its box, in points from the top-left corner.
final class WordBox extends Equatable {
  const WordBox(this.text, this.left, this.top, this.right, this.bottom);

  final String text;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get height => bottom - top;
  double get centerY => (top + bottom) / 2;

  @override
  List<Object?> get props => [text, left, top, right, bottom];
}

/// The rows of one page, each a list of cells (columns line up across
/// rows).
final class PageTable extends Equatable {
  const PageTable(
    this.pageNumber,
    this.rows, {
    this.fromRecognisedText = false,
  });

  /// 1-based.
  final int pageNumber;
  final List<List<String>> rows;

  /// True when the page had no text of its own and recognised (OCR) text
  /// was used, which has no positions.
  final bool fromRecognisedText;

  int get columnCount => rows.fold(0, (m, row) => math.max(m, row.length));

  bool get isEmpty => rows.isEmpty;

  /// True when at least one row has two or more filled cells.
  bool get hasColumns =>
      rows.any((row) => row.where((cell) => cell.isNotEmpty).length > 1);

  @override
  List<Object?> get props => [pageNumber, rows, fromRecognisedText];
}

/// Rebuilds table rows and columns from where words sit on a page. Works
/// for PDFs made by a computer (bank statements, invoices, reports);
/// cells that wrap over several lines become several rows.
abstract final class TableExtractor {
  /// Builds the table of page [pageNumber] from its [words].
  static PageTable fromWords(int pageNumber, List<WordBox> words) {
    final usable = [
      for (final w in words)
        if (w.text.trim().isNotEmpty && w.right > w.left && w.bottom > w.top) w,
    ];
    if (usable.isEmpty) return PageTable(pageNumber, const []);
    final heights = [for (final w in usable) w.height]..sort();
    final h = math.max(1.0, heights[heights.length ~/ 2]);

    final lines = _lines(usable, h);
    final space = _wordSpace(usable, h);
    final segmented = [for (final line in lines) _segments(line, space)];
    final columns = [..._columns(segmented, h)];

    if (columns.length < 2) {
      return PageTable(pageNumber, [
        for (final segments in segmented)
          [segments.map((s) => s.text).join(' ')],
      ]);
    }
    final cells = <List<String>>[];
    for (final segments in segmented) {
      final row = List.filled(columns.length, '', growable: true);
      for (final segment in segments) {
        final index = segments.length == 1 && _spans(segment, columns) > 1
            ? 0 // a title or sentence across the table
            : _columnOf(segment, columns);
        row[index] = row[index].isEmpty
            ? segment.text
            : '${row[index]} ${segment.text}';
      }
      cells.add(row);
    }
    _mergeLoneColumns(cells, columns);
    final centers = [
      for (final line in lines)
        line.fold(0.0, (sum, w) => sum + w.centerY) / line.length,
    ];
    final rows = _joinWrappedLines(cells, centers);
    return PageTable(pageNumber, [
      for (final row in rows)
        row.sublist(0, row.lastIndexWhere((c) => c.isNotEmpty) + 1),
    ]);
  }

  /// A column used by one row only (such as a centred header over
  /// left-aligned values) moves into the nearer neighbour that is empty
  /// in that row. Columns with many values (Debit, Credit) stay apart.
  static void _mergeLoneColumns(
    List<List<String>> cells,
    List<(double, double)> columns,
  ) {
    var merged = true;
    while (merged && columns.length > 1) {
      merged = false;
      for (var c = 0; c < columns.length; c++) {
        final used = [
          for (var r = 0; r < cells.length; r++)
            if (cells[r][c].isNotEmpty) r,
        ];
        if (used.length != 1) continue;
        final row = cells[used.single];
        int? target;
        var nearest = double.infinity;
        for (final n in [c - 1, c + 1]) {
          if (n < 0 || n >= columns.length || row[n].isNotEmpty) continue;
          final gap = n < c
              ? columns[c].$1 - columns[n].$2
              : columns[n].$1 - columns[c].$2;
          if (gap < nearest) {
            nearest = gap;
            target = n;
          }
        }
        if (target == null) continue;
        row[target] = row[c];
        columns[target] = (
          math.min(columns[target].$1, columns[c].$1),
          math.max(columns[target].$2, columns[c].$2),
        );
        columns.removeAt(c);
        for (final r in cells) {
          r.removeAt(c);
        }
        merged = true;
        break;
      }
    }
  }

  /// A cell that wraps onto a second line gives a line closer than the
  /// usual row spacing, with an empty first column and no numbers: it is
  /// added to the row above. Normally spaced rows are never joined.
  static List<List<String>> _joinWrappedLines(
    List<List<String>> cells,
    List<double> centers,
  ) {
    final steps = [
      for (var i = 1; i < centers.length; i++) centers[i] - centers[i - 1],
    ]..sort();
    if (steps.isEmpty) return cells;
    final usual = steps[steps.length ~/ 2];
    final rows = <List<String>>[];
    var last = double.negativeInfinity;
    for (var i = 0; i < cells.length; i++) {
      final row = cells[i];
      final filled = row.where((c) => c.isNotEmpty);
      final wraps =
          rows.isNotEmpty &&
          row.first.isEmpty &&
          rows.last.first.isNotEmpty &&
          rows.last.where((c) => c.isNotEmpty).length > 1 &&
          filled.isNotEmpty &&
          filled.every((c) => numberIn(c) == null) &&
          centers[i] - last < usual * 0.9;
      if (wraps) {
        final above = rows.last;
        for (var c = 0; c < row.length; c++) {
          if (row[c].isEmpty) continue;
          above[c] = above[c].isEmpty ? row[c] : '${above[c]} ${row[c]}';
        }
      } else {
        rows.add(row);
      }
      last = centers[i];
    }
    return rows;
  }

  /// Builds a table from recognised text, which has no positions: cells
  /// are split at tabs and runs of two or more spaces.
  static PageTable fromText(int pageNumber, String text) {
    final rows = <List<String>>[];
    for (final line in text.split('\n')) {
      if (line.trim().isEmpty) continue;
      rows.add([
        for (final cell in line.trim().split(RegExp(r'\t+| {2,}'))) cell.trim(),
      ]);
    }
    return PageTable(pageNumber, rows, fromRecognisedText: true);
  }

  /// Spreadsheet column letters for a 0-based [index]: A ... Z, AA, AB.
  static String columnName(int index) {
    var n = index + 1;
    var name = '';
    while (n > 0) {
      name = String.fromCharCode(65 + (n - 1) % 26) + name;
      n = (n - 1) ~/ 26;
    }
    return name;
  }

  static final _numberPattern = RegExp(
    r'^(\()?(-)?(?:\d{1,3}(?:,\d{2,3})+|\d+)(?:\.\d+)?\)?$',
  );

  /// A number for cells such as `24,000`, `1,23,456.50`, `-12` or `(300)`
  /// (negative), so a spreadsheet can add them up. Null for anything
  /// else, including codes with leading zeros like `0044` and numbers too
  /// long to keep exactly.
  static num? numberIn(String cell) {
    var text = cell.trim();
    for (final symbol in ['₹', r'$', '€', '£']) {
      if (text.startsWith(symbol)) text = text.substring(symbol.length).trim();
    }
    final match = _numberPattern.firstMatch(text);
    if (match == null) return null;
    final open = match.group(1) != null;
    if (open != text.endsWith(')')) return null;
    final minus = match.group(2) != null;
    if (open && minus) return null;
    final digits = text.replaceAll(RegExp(r'[(),\-]'), '');
    final whole = digits.split('.').first;
    if (whole.length > 1 && whole.startsWith('0')) return null;
    if (digits.replaceAll('.', '').length > 15) return null;
    final value = num.tryParse(digits);
    if (value == null) return null;
    return open || minus ? -value : value;
  }

  /// Words grouped into lines, top to bottom, each sorted left to right.
  static List<List<WordBox>> _lines(List<WordBox> words, double h) {
    final sorted = [...words]
      ..sort((a, b) {
        final byY = a.centerY.compareTo(b.centerY);
        return byY != 0 ? byY : a.left.compareTo(b.left);
      });
    final lines = <List<WordBox>>[];
    var center = double.negativeInfinity;
    for (final word in sorted) {
      if (lines.isNotEmpty && (word.centerY - center).abs() <= h * 0.5) {
        final line = lines.last..add(word);
        center = line.fold(0.0, (sum, w) => sum + w.centerY) / line.length;
      } else {
        lines.add([word]);
        center = word.centerY;
      }
    }
    for (final line in lines) {
      line.sort((a, b) => a.left.compareTo(b.left));
    }
    return lines;
  }

  /// The widest gap that still counts as a space between words. In a
  /// fixed-width font (typewriter-style bank statements) a space is a
  /// whole character wide, wider than [h] * 0.8, so it is measured from
  /// the character width instead.
  static double _wordSpace(List<WordBox> words, double h) {
    final base = h * 0.8;
    final widths = [
      for (final w in words)
        if (w.text.trim().length >= 3)
          (w.right - w.left) / w.text.trim().length,
    ]..sort();
    if (widths.length < 5) return base;
    final median = widths[widths.length ~/ 2];
    if (median <= 0) return base;
    // Fixed width: nearly every word has the same width per character.
    final close = widths.where((x) => (x - median).abs() <= median * 0.1);
    if (close.length < widths.length * 0.8) return base;
    return math.max(base, median * 1.5);
  }

  /// Words of a line joined into cells where they are close together.
  static List<_Segment> _segments(List<WordBox> line, double space) {
    final segments = <_Segment>[];
    for (final word in line) {
      final last = segments.isEmpty ? null : segments.last;
      if (last != null && word.left - last.right <= space) {
        last
          ..text = '${last.text} ${word.text.trim()}'
          ..right = math.max(last.right, word.right);
      } else {
        segments.add(_Segment(word.text.trim(), word.left, word.right));
      }
    }
    return segments;
  }

  /// Column ranges: where cells of lines with several cells sit. A gap
  /// that only a few lines cross still separates two columns.
  static List<(double, double)> _columns(List<List<_Segment>> lines, double h) {
    final multi = [
      for (final line in lines)
        if (line.length > 1) line,
    ];
    if (multi.isEmpty) return const [];
    final width =
        multi.expand((l) => l).fold(0.0, (m, s) => math.max(m, s.right)) + 2;
    final buckets = width.ceil();
    final coverage = List.filled(buckets, 0);
    for (final line in multi) {
      final covered = List.filled(buckets, false);
      for (final s in line) {
        final from = math.max(0, s.left.floor());
        final to = math.min(buckets - 1, s.right.ceil());
        for (var x = from; x <= to; x++) {
          covered[x] = true;
        }
      }
      for (var x = 0; x < buckets; x++) {
        if (covered[x]) coverage[x]++;
      }
    }
    final threshold = (multi.length * 0.1).floor();
    final columns = <(double, double)>[];
    int? start;
    for (var x = 0; x <= buckets; x++) {
      final filled = x < buckets && coverage[x] > threshold;
      if (filled) {
        start ??= x;
      } else if (start != null) {
        columns.add((start.toDouble(), x.toDouble()));
        start = null;
      }
    }
    // Join columns split by a gap narrower than a word space.
    final joined = <(double, double)>[];
    for (final c in columns) {
      if (joined.isNotEmpty && c.$1 - joined.last.$2 < h * 0.3) {
        joined[joined.length - 1] = (joined.last.$1, c.$2);
      } else {
        joined.add(c);
      }
    }
    return joined;
  }

  static int _columnOf(_Segment s, List<(double, double)> columns) {
    var best = 0;
    var bestScore = double.negativeInfinity;
    for (var i = 0; i < columns.length; i++) {
      final (l, r) = columns[i];
      final overlap = math.min(s.right, r) - math.max(s.left, l);
      // Without overlap, the nearest column wins (negative distance).
      if (overlap > bestScore) {
        bestScore = overlap;
        best = i;
      }
    }
    return best;
  }

  /// How many columns [s] overlaps.
  static int _spans(_Segment s, List<(double, double)> columns) => columns
      .where((c) => math.min(s.right, c.$2) - math.max(s.left, c.$1) > 0)
      .length;
}

class _Segment {
  _Segment(this.text, this.left, this.right);

  String text;
  final double left;
  double right;
}
