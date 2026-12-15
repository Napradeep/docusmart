import 'package:path/path.dart' as p;

import '../errors/app_exception.dart';

/// Helpers for safe, cross-platform file names.
abstract final class FileNameUtils {
  /// Maximum length in UTF-16 code units. Real file systems limit names to
  /// 255 bytes; non-Latin scripts (for example Tamil) use up to 3 bytes per
  /// character in UTF-8, so stay well below that.
  static const int maxLength = 80;

  // Characters that are invalid on Android, iOS or common desktop systems
  // (where backups may be opened), plus control characters.
  static final RegExp _invalidChars = RegExp(r'[\\/:*?"<>|\x00-\x1F\x7F]');
  static final RegExp _whitespace = RegExp(r'\s+');

  /// Returns a safe file name based on [input], keeping the extension.
  ///
  /// Throws [InvalidInputException] when nothing usable remains.
  static String sanitize(String input) {
    // Whitespace first, so tabs and newlines become spaces, not '_'.
    var name = input.replaceAll(_whitespace, ' ');
    name = name.replaceAll(_invalidChars, '_').trim();
    // Leading dots would create hidden files and allow "." / "..".
    name = name.replaceFirst(RegExp(r'^\.+'), '').trim();
    // Trailing dots and spaces are stripped by some file systems.
    name = name.replaceFirst(RegExp(r'[. ]+$'), '');
    if (name.isEmpty) {
      throw const InvalidInputException('Please enter a valid name.');
    }
    if (name.length > maxLength) {
      final ext = extensionOf(name);
      final keep = ext.isEmpty || ext.length >= 12 ? '' : '.$ext';
      name = name.substring(0, maxLength - keep.length).trimRight() + keep;
    }
    return name;
  }

  /// Lower-case extension without the dot, or an empty string.
  static String extensionOf(String fileName) {
    final ext = p.extension(fileName);
    return ext.isEmpty ? '' : ext.substring(1).toLowerCase();
  }

  /// File name without its extension.
  static String baseNameOf(String fileName) =>
      p.basenameWithoutExtension(fileName);

  /// Returns [fileName] or the first free variant `name (1).ext`,
  /// `name (2).ext`, ... for which [isTaken] returns false.
  static Future<String> uniqueName(
    String fileName,
    Future<bool> Function(String candidate) isTaken,
  ) async {
    if (!await isTaken(fileName)) return fileName;
    final ext = p.extension(fileName);
    final base = p.basenameWithoutExtension(fileName);
    for (var i = 1; i < 10000; i++) {
      final candidate = '$base ($i)$ext';
      if (!await isTaken(candidate)) return candidate;
    }
    throw const InvalidInputException('Too many files with this name.');
  }
}
