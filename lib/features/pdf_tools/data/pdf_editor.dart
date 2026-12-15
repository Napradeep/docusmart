import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:pdfrx/pdfrx.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/pdf_tool_models.dart';
import 'pdf_stamper.dart';

/// Low-level PDF page operations on files. Callers give absolute paths of
/// files inside app storage; outputs are written to new files only.
abstract interface class PdfEditor {
  /// Page count and whether a password is needed. With [password], checks
  /// it: a wrong password throws [FailureException] with
  /// [InvalidInputFailure].
  Future<({int pageCount, bool encrypted})> inspect(
    String path, {
    String? password,
  });

  /// Writes the pages of [inputs], in order, to [output].
  Future<void> merge(List<String> inputs, String output);

  /// Writes the pages in [pages], in that order and rotation, to [output].
  /// With [removeSecurity] the output has no password.
  Future<void> extract(
    String input,
    List<PageSpec> pages,
    String output, {
    String? password,
    bool removeSecurity = false,
  });

  /// Renders every page as a JPG into [outputDir] at [dpi], named
  /// `page-001.jpg` and so on. Returns the files in page order.
  Future<List<String>> renderJpegs(
    String input,
    String outputDir, {
    required int dpi,
  });

  /// Redraws every page of [input] as a JPG image at [dpi] and [quality]
  /// and writes the smaller PDF to [output]. Text is no longer selectable.
  Future<void> compress(
    String input,
    String output, {
    required int dpi,
    required int quality,
  });

  /// Draws [overlays] (watermark, signature, page numbers) on the pages of
  /// [input] and writes the result to [output].
  Future<void> stamp(String input, String output, List<PdfOverlay> overlays);
}

/// PDFium through pdfrx.
class PdfiumEditor implements PdfEditor {
  const PdfiumEditor({this.maxImageSide = 4000});

  /// Longest side of a rendered page in pixels, to bound memory use.
  final int maxImageSide;

  static const _wrongPassword = FailureException(
    InvalidInputFailure('That password is not correct.'),
  );
  static const _needsPassword = FailureException(
    InvalidInputFailure(
      'This PDF is password-protected. Use Unlock PDF first.',
    ),
  );

  @override
  Future<void> stamp(
    String input,
    String output,
    List<PdfOverlay> overlays,
  ) async {
    await pdfrxFlutterInitialize();
    final outcome = await stampPdf(input, output, overlays);
    switch (outcome) {
      case StampOutcome.done:
        return;
      case StampOutcome.needsPassword:
        throw _needsPassword;
      case StampOutcome.unreadable:
        throw const FailureException(CorruptedFileFailure());
      case StampOutcome.pageOutOfRange:
        throw const FailureException(
          InvalidInputFailure('That page is not in this PDF.'),
        );
      case StampOutcome.notSaved:
        throw const FailureException(
          UnknownFailure('The new PDF could not be saved.'),
        );
    }
  }

  @override
  Future<void> compress(
    String input,
    String output, {
    required int dpi,
    required int quality,
  }) async {
    final doc = await _open(input);
    final pages = <PdfDocument>[];
    try {
      for (final page in doc.pages) {
        final longest = math.max(page.width, page.height);
        final scale = math.min(dpi / 72, maxImageSide / longest);
        final width = math.max(1, (page.width * scale).round());
        final height = math.max(1, (page.height * scale).round());
        final image = await page.render(
          width: width,
          height: height,
          fullWidth: width.toDouble(),
          fullHeight: height.toDouble(),
          backgroundColor: 0xffffffff,
        );
        if (image == null) throw const FailureException(CorruptedFileFailure());
        final Uint8List jpg;
        try {
          final job = (
            pixels: image.pixels,
            width: image.width,
            height: image.height,
          );
          jpg = await Isolate.run(
            () => encodeBgraAsJpeg(job, quality: quality),
          );
        } finally {
          image.dispose();
        }
        // The new page keeps the size the page is shown at, in points.
        pages.add(
          await PdfDocument.createFromJpegData(
            jpg,
            width: page.width,
            height: page.height,
            sourceName: 'page-${pages.length + 1}',
          ),
        );
      }
      final target = await PdfDocument.createNew(
        sourceName: p.basename(output),
      );
      try {
        target.pages = [for (final single in pages) single.pages.first];
        await _write(target, output);
      } finally {
        await target.dispose();
      }
    } finally {
      for (final single in pages) {
        await single.dispose();
      }
      await doc.dispose();
    }
  }

  Future<PdfDocument> _open(String path, {String? password}) async {
    await pdfrxFlutterInitialize();
    try {
      return await PdfDocument.openFile(
        path,
        passwordProvider: password == null
            ? null
            : createSimplePasswordProvider(password),
        firstAttemptByEmptyPassword: password == null,
      );
    } on PdfPasswordException {
      throw password == null ? _needsPassword : _wrongPassword;
    } on PdfException {
      throw const FailureException(CorruptedFileFailure());
    }
  }

  @override
  Future<({int pageCount, bool encrypted})> inspect(
    String path, {
    String? password,
  }) async {
    await pdfrxFlutterInitialize();
    if (password == null) {
      try {
        final doc = await PdfDocument.openFile(path);
        try {
          return (pageCount: doc.pages.length, encrypted: doc.isEncrypted);
        } finally {
          await doc.dispose();
        }
      } on PdfPasswordException {
        return (pageCount: 0, encrypted: true);
      } on PdfException {
        throw const FailureException(CorruptedFileFailure());
      }
    }
    final doc = await _open(path, password: password);
    try {
      return (pageCount: doc.pages.length, encrypted: true);
    } finally {
      await doc.dispose();
    }
  }

  @override
  Future<void> merge(List<String> inputs, String output) async {
    final sources = <PdfDocument>[];
    try {
      for (final input in inputs) {
        sources.add(await _open(input));
      }
      final target = await PdfDocument.createNew(
        sourceName: p.basename(output),
      );
      try {
        target.pages = [for (final doc in sources) ...doc.pages];
        await _write(target, output);
      } finally {
        await target.dispose();
      }
    } finally {
      for (final doc in sources) {
        await doc.dispose();
      }
    }
  }

  @override
  Future<void> extract(
    String input,
    List<PageSpec> pages,
    String output, {
    String? password,
    bool removeSecurity = false,
  }) async {
    if (pages.isEmpty) {
      throw const FailureException(
        InvalidInputFailure('Keep at least one page.'),
      );
    }
    final source = await _open(input, password: password);
    try {
      final target = await PdfDocument.createNew(
        sourceName: p.basename(output),
      );
      try {
        target.pages = [
          for (final spec in pages)
            _rotated(source.pages[spec.sourceIndex], spec.quarterTurns),
        ];
        await _write(target, output, removeSecurity: removeSecurity);
      } finally {
        await target.dispose();
      }
    } finally {
      await source.dispose();
    }
  }

  PdfPage _rotated(PdfPage page, int quarterTurns) {
    final turns = quarterTurns % 4;
    if (turns == 0) return page;
    return page.rotatedTo(
      PdfPageRotation.values[(page.rotation.index + turns) % 4],
    );
  }

  Future<void> _write(
    PdfDocument doc,
    String output, {
    bool removeSecurity = false,
  }) async {
    final bytes = await doc.encodePdf(removeSecurity: removeSecurity);
    await File(output).writeAsBytes(bytes, flush: true);
  }

  @override
  Future<List<String>> renderJpegs(
    String input,
    String outputDir, {
    required int dpi,
  }) async {
    final doc = await _open(input);
    final outputs = <String>[];
    try {
      final digits = math.max(3, '${doc.pages.length}'.length);
      for (var i = 0; i < doc.pages.length; i++) {
        final page = doc.pages[i];
        final longest = math.max(page.width, page.height);
        final scale = math.min(dpi / 72, maxImageSide / longest);
        final width = math.max(1, (page.width * scale).round());
        final height = math.max(1, (page.height * scale).round());
        final image = await page.render(
          width: width,
          height: height,
          fullWidth: width.toDouble(),
          fullHeight: height.toDouble(),
          backgroundColor: 0xffffffff,
        );
        if (image == null) throw const FailureException(CorruptedFileFailure());
        try {
          final job = (
            pixels: image.pixels,
            width: image.width,
            height: image.height,
          );
          final jpg = await Isolate.run(() => encodeBgraAsJpeg(job));
          final name = 'page-${'${i + 1}'.padLeft(digits, '0')}.jpg';
          final out = File(p.join(outputDir, name));
          await out.writeAsBytes(jpg, flush: true);
          outputs.add(out.path);
        } finally {
          image.dispose();
        }
      }
      return outputs;
    } finally {
      await doc.dispose();
    }
  }
}

/// Encodes BGRA8888 pixels as a JPG. Top level so it can run in an isolate.
Uint8List encodeBgraAsJpeg(
  ({Uint8List pixels, int width, int height}) job, {
  int quality = 90,
}) {
  final image = img.Image.fromBytes(
    width: job.width,
    height: job.height,
    bytes: job.pixels.buffer,
    bytesOffset: job.pixels.offsetInBytes,
    numChannels: 4,
    order: img.ChannelOrder.bgra,
  );
  return img.encodeJpg(image, quality: quality);
}
