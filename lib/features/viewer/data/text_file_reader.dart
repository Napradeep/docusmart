import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../domain/viewer_models.dart';

/// Thrown when a file does not look like text.
final class NotTextException implements Exception {
  const NotTextException();

  @override
  String toString() => 'NotTextException';
}

/// Reads a text file in fixed-size chunks so huge files never load into
/// memory at once.
///
/// Handles UTF-8 (with or without BOM) and UTF-16 LE/BE with a BOM.
/// Multi-byte characters split across chunk boundaries are carried over,
/// and very long lines are split for display.
class TextFileReader {
  TextFileReader(this._file, {this.chunkSize = 64 * 1024});

  final File _file;
  final int chunkSize;

  /// Lines longer than this are shown in several pieces.
  static const int maxLineLength = 2000;

  RandomAccessFile? _raf;
  int _length = 0;
  int _position = 0;
  _Encoding _encoding = _Encoding.utf8;
  final List<int> _carryBytes = [];
  String _carryText = '';
  bool _started = false;

  bool get isDone => _started && _position >= _length && _carryText.isEmpty;

  Future<TextChunk> readNext() async {
    final raf = _raf ??= await _file.open();
    if (!_started) {
      _length = await raf.length();
      await _detectEncoding(raf);
      _started = true;
    }
    if (_position >= _length) return _finish();

    final toRead = (_length - _position).clamp(0, chunkSize);
    final bytes = await raf.read(toRead);
    _position += bytes.length;
    if (_position == bytes.length + _bomLength && _looksBinary(bytes)) {
      throw const NotTextException();
    }

    final text = _decode([..._carryBytes, ...bytes]);
    final combined = _carryText + text;
    final isLast = _position >= _length;
    final parts = combined.split(RegExp(r'\r\n|\n|\r'));
    // The last part may continue in the next chunk.
    _carryText = isLast ? '' : parts.removeLast();
    if (isLast && parts.isNotEmpty && parts.last.isEmpty && parts.length > 1) {
      parts.removeLast(); // file ends with a newline
    }
    // An unfinished line that is already too long: emit whole pieces now
    // and keep only the remainder.
    if (_carryText.length > maxLineLength) {
      final whole = _carryText.length - _carryText.length % maxLineLength;
      parts.add(_carryText.substring(0, whole));
      _carryText = _carryText.substring(whole);
    }
    if (isLast) await close();
    return TextChunk(lines: _splitLong(parts), isLast: isLast);
  }

  Future<TextChunk> _finish() async {
    final lines = _carryText.isEmpty ? <String>[] : [_carryText];
    _carryText = '';
    await close();
    return TextChunk(lines: _splitLong(lines), isLast: true);
  }

  Future<void> close() async {
    await _raf?.close();
    _raf = null;
  }

  int _bomLength = 0;

  Future<void> _detectEncoding(RandomAccessFile raf) async {
    final head = await raf.read(_length < 3 ? _length : 3);
    if (head.length >= 3 &&
        head[0] == 0xEF &&
        head[1] == 0xBB &&
        head[2] == 0xBF) {
      _encoding = _Encoding.utf8;
      _bomLength = 3;
    } else if (head.length >= 2 && head[0] == 0xFF && head[1] == 0xFE) {
      _encoding = _Encoding.utf16le;
      _bomLength = 2;
    } else if (head.length >= 2 && head[0] == 0xFE && head[1] == 0xFF) {
      _encoding = _Encoding.utf16be;
      _bomLength = 2;
    }
    _position = _bomLength;
    await raf.setPosition(_position);
  }

  bool _looksBinary(List<int> bytes) {
    if (_encoding != _Encoding.utf8) return false;
    final sample = bytes.length > 8000 ? bytes.sublist(0, 8000) : bytes;
    return sample.contains(0);
  }

  String _decode(List<int> bytes) {
    _carryBytes.clear();
    switch (_encoding) {
      case _Encoding.utf8:
        final cut = _incompleteUtf8Tail(bytes);
        if (cut > 0 && _position < _length) {
          _carryBytes.addAll(bytes.sublist(bytes.length - cut));
          bytes = bytes.sublist(0, bytes.length - cut);
        }
        return utf8.decode(bytes, allowMalformed: true);
      case _Encoding.utf16le || _Encoding.utf16be:
        if (bytes.length.isOdd && _position < _length) {
          _carryBytes.add(bytes.last);
          bytes = bytes.sublist(0, bytes.length - 1);
        }
        final data = ByteData.sublistView(Uint8List.fromList(bytes));
        final endian = _encoding == _Encoding.utf16le
            ? Endian.little
            : Endian.big;
        final units = [
          for (var i = 0; i + 1 < bytes.length; i += 2)
            data.getUint16(i, endian),
        ];
        // Keep a high surrogate for the next chunk.
        if (units.isNotEmpty &&
            units.last >= 0xD800 &&
            units.last <= 0xDBFF &&
            _position < _length) {
          final last = units.removeLast();
          final pair = ByteData(2)..setUint16(0, last, endian);
          _carryBytes.insertAll(0, pair.buffer.asUint8List());
        }
        return String.fromCharCodes(units);
    }
  }

  /// Number of bytes at the end that start an incomplete UTF-8 sequence.
  static int _incompleteUtf8Tail(List<int> bytes) {
    for (var back = 1; back <= 3 && back <= bytes.length; back++) {
      final b = bytes[bytes.length - back];
      if (b & 0xC0 == 0x80) continue; // continuation byte
      final needed = b >= 0xF0
          ? 4
          : b >= 0xE0
          ? 3
          : b >= 0xC0
          ? 2
          : 1;
      return needed > back ? back : 0;
    }
    return 0;
  }

  static List<String> _splitLong(List<String> lines) {
    if (!lines.any((l) => l.length > maxLineLength)) return lines;
    return [
      for (final line in lines)
        if (line.length <= maxLineLength)
          line
        else
          for (var i = 0; i < line.length; i += maxLineLength)
            line.substring(i, (i + maxLineLength).clamp(0, line.length)),
    ];
  }
}

enum _Encoding { utf8, utf16le, utf16be }
