import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../shared/models/document_enums.dart';
import 'app_logger.dart';

/// Draws a small picture of a library file.
abstract interface class ThumbnailRenderer {
  /// PNG bytes no larger than [maxSide] on the longest side, or null when
  /// the file cannot be drawn (locked or damaged PDF, unreadable picture).
  Future<Uint8List?> render(String path, DocumentFileType type, int maxSide);
}

/// Page 1 of a PDF through PDFium, or a picture decoded at a small size.
class EngineThumbnailRenderer implements ThumbnailRenderer {
  const EngineThumbnailRenderer();

  @override
  Future<Uint8List?> render(
    String path,
    DocumentFileType type,
    int maxSide,
  ) async {
    try {
      return switch (type) {
        DocumentFileType.pdf => await _pdf(path, maxSide),
        DocumentFileType.image => await _picture(path, maxSide),
        _ => null,
      };
    } on Object {
      // A thumbnail is optional: the type icon is shown instead.
      return null;
    }
  }

  Future<Uint8List?> _pdf(String path, int maxSide) async {
    await pdfrxFlutterInitialize();
    // No password provider: locked PDFs fail here and keep their icon.
    final document = await PdfDocument.openFile(path);
    try {
      if (document.pages.isEmpty) return null;
      final page = document.pages.first;
      if (page.width <= 0 || page.height <= 0) return null;
      final scale =
          maxSide / (page.width > page.height ? page.width : page.height);
      final width = (page.width * scale).round().clamp(1, maxSide);
      final height = (page.height * scale).round().clamp(1, maxSide);
      final rendered = await page.render(
        width: width,
        height: height,
        fullWidth: width.toDouble(),
        fullHeight: height.toDouble(),
        backgroundColor: 0xFFFFFFFF,
      );
      if (rendered == null) return null;
      try {
        final image = await rendered.createImage();
        try {
          return await _png(image);
        } finally {
          image.dispose();
        }
      } finally {
        rendered.dispose();
      }
    } finally {
      await document.dispose();
    }
  }

  Future<Uint8List?> _picture(String path, int maxSide) async {
    final buffer = await ui.ImmutableBuffer.fromFilePath(path);
    final ui.ImageDescriptor descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
    } finally {
      buffer.dispose();
    }
    try {
      final w = descriptor.width;
      final h = descriptor.height;
      if (w <= 0 || h <= 0) return null;
      final scale = maxSide / (w > h ? w : h);
      final codec = await descriptor.instantiateCodec(
        targetWidth: scale < 1 ? (w * scale).round().clamp(1, maxSide) : w,
        targetHeight: scale < 1 ? (h * scale).round().clamp(1, maxSide) : h,
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          return await _png(frame.image);
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  }

  static Future<Uint8List?> _png(ui.Image image) async {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }
}

/// Small pictures of PDFs and images for the library lists, kept on disk
/// in the app's cache folder (not backed up; the system may clear it) and
/// keyed by the file's SHA-256, so copies share one picture.
///
/// Only library documents get thumbnails: vault items never do. A
/// thumbnail is removed when its document leaves the library (permanent
/// delete, emptying the recycle bin, or moving it to the vault).
class ThumbnailCache {
  ThumbnailCache(this._directory, this._renderer, this._logger);

  /// Longest side in pixels: enough for a 44 dp badge at 4x.
  static const int maxSide = 192;

  /// Renders at a time, so a long list does not stall the phone.
  static const int _parallel = 2;

  final Directory _directory;
  final ThumbnailRenderer _renderer;
  final AppLogger _logger;

  final Map<String, Future<Uint8List?>> _pending = {};
  final Set<String> _failed = {};
  int _running = 0;
  final List<Completer<void>> _waiting = [];

  /// Whether [type] can have a thumbnail.
  static bool supports(DocumentFileType type) =>
      type == DocumentFileType.pdf || type == DocumentFileType.image;

  /// The thumbnail of the file at [path], drawing it the first time.
  /// Null when the file cannot be drawn.
  Future<Uint8List?> load({
    required String checksum,
    required String path,
    required DocumentFileType type,
  }) {
    if (!supports(type) ||
        !_isSafeKey(checksum) ||
        _failed.contains(checksum)) {
      return Future.value();
    }
    return _pending[checksum] ??= _load(checksum, path, type).whenComplete(() {
      // A block, not `=>`: remove() returns this same future, and
      // whenComplete would wait for it, forever.
      _pending.remove(checksum);
    });
  }

  Future<Uint8List?> _load(
    String checksum,
    String path,
    DocumentFileType type,
  ) async {
    final file = _fileFor(checksum);
    try {
      if (await file.exists()) return await file.readAsBytes();
    } on FileSystemException {
      // Fall through and draw it again.
    }
    await _acquire();
    try {
      final bytes = await _renderer.render(path, type, maxSide);
      if (bytes == null) {
        _failed.add(checksum);
        return null;
      }
      try {
        await _directory.create(recursive: true);
        final partial = File('${file.path}.part');
        await partial.writeAsBytes(bytes, flush: true);
        await partial.rename(file.path);
      } on FileSystemException catch (error) {
        // Still shown this time; drawn again next time.
        _logger.warning('Could not keep a thumbnail', error: error);
      }
      return bytes;
    } finally {
      _release();
    }
  }

  /// Deletes the thumbnails of files that left the library.
  Future<void> remove(Iterable<String> checksums) async {
    for (final checksum in checksums) {
      await _pending[checksum];
      _failed.remove(checksum);
      if (!_isSafeKey(checksum)) continue;
      try {
        final file = _fileFor(checksum);
        if (await file.exists()) await file.delete();
      } on FileSystemException catch (error) {
        _logger.warning('Could not remove a thumbnail', error: error);
      }
    }
  }

  /// Deletes every thumbnail. They are drawn again when needed.
  Future<void> clear() async {
    await Future.wait(_pending.values.toList());
    _failed.clear();
    try {
      if (await _directory.exists()) await _directory.delete(recursive: true);
    } on FileSystemException catch (error) {
      _logger.warning('Could not clear thumbnails', error: error);
    }
  }

  File _fileFor(String checksum) =>
      File(p.join(_directory.path, '$checksum.png'));

  // Checksums are hex SHA-256; anything else could reach outside the folder.
  static final _hex = RegExp(r'^[0-9a-f]{16,128}$');
  static bool _isSafeKey(String checksum) => _hex.hasMatch(checksum);

  Future<void> _acquire() async {
    if (_running < _parallel) {
      _running++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete();
    } else {
      _running--;
    }
  }
}
