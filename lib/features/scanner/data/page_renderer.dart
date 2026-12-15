import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:image/image.dart' as img;

import '../../../core/errors/app_exception.dart';
import '../domain/page_edit.dart';

/// Turns a page image plus its edits into the JPEG that gets saved.
abstract interface class PageRenderer {
  /// Whether [path] is an image that can be rendered.
  Future<bool> canRead(String path);

  /// Renders [path] with [edit] and writes a JPEG to [output].
  /// Throws [UnreadableImageException] if the image cannot be decoded.
  Future<void> render(String path, PageEdit edit, File output);
}

/// Decodes with Flutter's engine (native, downscaled while decoding, so a
/// 48 MP photo does not need 200 MB), then applies colour, rotation and JPEG
/// encoding in a background isolate.
class EnginePageRenderer implements PageRenderer {
  const EnginePageRenderer({this.maxSide = 2480, this.jpegQuality = 88});

  /// Longest side of a saved page in pixels; 2480 is A4 width at 300 dpi.
  final int maxSide;
  final int jpegQuality;

  @override
  Future<bool> canRead(String path) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromFilePath(path);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        final ok = descriptor.width > 0 && descriptor.height > 0;
        descriptor.dispose();
        return ok;
      } finally {
        buffer.dispose();
      }
    } on Object {
      return false;
    }
  }

  @override
  Future<void> render(String path, PageEdit edit, File output) async {
    final raw = await _decode(path);
    final job = PageJob(
      rgba: raw.bytes,
      width: raw.width,
      height: raw.height,
      matrix: edit.hasColorChanges ? edit.colorMatrix : null,
      quarterTurns: edit.quarterTurns,
      jpegQuality: jpegQuality,
    );
    final jpeg = await Isolate.run(() => encodePage(job));
    await output.writeAsBytes(jpeg, flush: true);
  }

  Future<({Uint8List bytes, int width, int height})> _decode(
    String path,
  ) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width;
      final h = descriptor.height;
      // Give only the long side, so the decoder keeps the aspect ratio even
      // when it applies the photo's EXIF rotation.
      final longest = math.max(w, h);
      codec = longest <= maxSide
          ? await descriptor.instantiateCodec()
          : w >= h
          ? await descriptor.instantiateCodec(targetWidth: maxSide)
          : await descriptor.instantiateCodec(targetHeight: maxSide);
      final frame = await codec.getNextFrame();
      image = frame.image;
      final data = await image.toByteData();
      if (data == null) throw const UnreadableImageException();
      return (
        bytes: data.buffer.asUint8List(),
        width: image.width,
        height: image.height,
      );
    } on UnreadableImageException {
      rethrow;
    } on FileSystemException {
      rethrow;
    } on Object {
      throw const UnreadableImageException();
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }
}

/// Input for [encodePage]; sent to a background isolate.
final class PageJob {
  const PageJob({
    required this.rgba,
    required this.width,
    required this.height,
    required this.matrix,
    required this.quarterTurns,
    required this.jpegQuality,
  });

  /// Premultiplied RGBA pixels, as Flutter's engine returns them.
  final Uint8List rgba;
  final int width;
  final int height;

  /// 4x5 colour matrix, or null to keep colours.
  final List<double>? matrix;
  final int quarterTurns;
  final int jpegQuality;
}

/// Flattens transparency onto white, applies the colour matrix and
/// rotation, and encodes JPEG. Pure Dart: runs in an isolate.
Uint8List encodePage(PageJob job) {
  final src = job.rgba;
  final pixels = job.width * job.height;
  final rgb = Uint8List(pixels * 3);
  final m = job.matrix;
  for (var i = 0, s = 0, d = 0; i < pixels; i++, s += 4, d += 3) {
    // Premultiplied colour over white: c + (255 - alpha).
    final white = 255 - src[s + 3];
    final r = src[s] + white;
    final g = src[s + 1] + white;
    final b = src[s + 2] + white;
    if (m == null) {
      rgb[d] = r;
      rgb[d + 1] = g;
      rgb[d + 2] = b;
    } else {
      // Alpha is 255 after flattening.
      rgb[d] = _clamp(m[0] * r + m[1] * g + m[2] * b + m[3] * 255 + m[4]);
      rgb[d + 1] = _clamp(m[5] * r + m[6] * g + m[7] * b + m[8] * 255 + m[9]);
      rgb[d + 2] = _clamp(
        m[10] * r + m[11] * g + m[12] * b + m[13] * 255 + m[14],
      );
    }
  }
  var image = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: rgb.buffer,
    numChannels: 3,
  );
  if (job.quarterTurns % 4 != 0) {
    image = img.copyRotate(image, angle: 90 * (job.quarterTurns % 4));
  }
  return img.encodeJpg(image, quality: job.jpegQuality);
}

int _clamp(double v) => v <= 0
    ? 0
    : v >= 255
    ? 255
    : v.round();
