import 'dart:async';
import 'dart:io';

import 'package:docusmart/core/errors/app_exception.dart';
import 'package:docusmart/core/errors/app_failure.dart';

import 'dart:typed_data';

import 'package:docusmart/features/pdf_tools/data/overlay_renderer.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_editor.dart';
import 'package:docusmart/features/pdf_tools/data/pdf_stamper.dart';
import 'package:docusmart/features/pdf_tools/domain/pdf_tool_models.dart';
import 'package:path/path.dart' as p;

/// Records calls and writes small marker files instead of real PDFs.
class FakePdfEditor implements PdfEditor {
  int pageCount = 3;
  bool encrypted = false;
  String? password;
  final merges = <List<String>>[];
  final extracts = <(List<PageSpec>, bool)>[];
  final stamps = <List<PdfOverlay>>[];
  final compressions = <(int dpi, int quality)>[];

  /// Size of the file [compress] writes.
  int compressedBytes = 10;
  Object? failWith;

  @override
  Future<({int pageCount, bool encrypted})> inspect(
    String path, {
    String? password,
  }) async {
    if (failWith case final error?) throw error;
    if (password != null && password != this.password) {
      throw const FailureException(
        InvalidInputFailure('That password is not correct.'),
      );
    }
    return (
      pageCount: encrypted && password == null ? 0 : pageCount,
      encrypted: encrypted,
    );
  }

  /// When set, [merge] waits for it, so a test can act mid-job.
  Completer<void>? mergeGate;

  @override
  Future<void> merge(List<String> inputs, String output) async {
    merges.add(inputs);
    await mergeGate?.future;
    await File(output).writeAsString('%PDF-1.4 merged ${inputs.length}');
  }

  @override
  Future<void> extract(
    String input,
    List<PageSpec> pages,
    String output, {
    String? password,
    bool removeSecurity = false,
  }) async {
    extracts.add((pages, removeSecurity));
    await File(output).writeAsString('%PDF-1.4 ${pages.length} pages');
  }

  @override
  Future<List<String>> renderJpegs(
    String input,
    String outputDir, {
    required int dpi,
  }) async {
    return [
      for (var i = 1; i <= pageCount; i++)
        (await File(p.join(outputDir, 'page-$i.jpg'))
                .writeAsBytes([0xFF, 0xD8, 0xFF, i, dpi % 256]))
            .path,
    ];
  }

  @override
  Future<void> compress(
    String input,
    String output, {
    required int dpi,
    required int quality,
  }) async {
    if (failWith case final error?) throw error;
    compressions.add((dpi, quality));
    await File(output).writeAsBytes(List.filled(compressedBytes, 0x25));
  }

  @override
  Future<void> stamp(
    String input,
    String output,
    List<PdfOverlay> overlays,
  ) async {
    if (failWith case final error?) throw error;
    stamps.add(overlays);
    await File(output).writeAsString('%PDF-1.4 stamped ${overlays.length}');
  }
}

/// Returns tiny images and records what was asked for.
class FakeOverlayRenderer implements OverlayRenderer {
  final watermarks = <WatermarkOptions>[];
  final signatures = <(Signature, SignatureInk)>[];
  final texts = <TextEdit>[];
  final pictures = <Uint8List>[];

  /// When set, [picture] throws it (an unreadable picture).
  Object? pictureError;

  static final _image = OverlayImage(Uint8List(4 * 4 * 2), 4, 2);

  @override
  Future<OverlayImage> watermark(WatermarkOptions options) async {
    watermarks.add(options);
    return _image;
  }

  @override
  Future<OverlayImage> signature(Signature signature, SignatureInk ink) async {
    signatures.add((signature, ink));
    return _image;
  }

  @override
  Future<OverlayImage> text(TextEdit edit) async {
    texts.add(edit);
    return _image;
  }

  @override
  Future<OverlayImage> picture(Uint8List bytes) async {
    if (pictureError case final error?) throw error;
    pictures.add(bytes);
    return _image;
  }
}
