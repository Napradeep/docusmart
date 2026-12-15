import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../../core/errors/app_exception.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/pdf_tool_models.dart';
import 'pdf_stamper.dart';

/// Turns watermark text, drawn signatures, edit text and pictures into
/// images to place on PDF pages.
abstract interface class OverlayRenderer {
  Future<OverlayImage> watermark(WatermarkOptions options);

  Future<OverlayImage> signature(Signature signature, SignatureInk ink);

  /// The text of [edit] on a transparent background, with
  /// [TextEdit.padding] around it.
  Future<OverlayImage> text(TextEdit edit);

  /// The picture in [bytes] (JPG, PNG, ...), scaled down if large.
  Future<OverlayImage> picture(Uint8List bytes);
}

/// Draws with Flutter's engine, so any script (Tamil included) is shaped
/// correctly. Must run on the UI isolate.
class FlutterOverlayRenderer implements OverlayRenderer {
  const FlutterOverlayRenderer();

  /// Longest side of a rendered image in pixels.
  static const _maxSide = 2400;

  @override
  Future<OverlayImage> watermark(WatermarkOptions options) async {
    final text = options.text.trim();
    var fontSize = 220.0;
    var paragraph = _layout(text, options, fontSize);
    final widest = paragraph.maxIntrinsicWidth;
    if (widest > _maxSide - 80) {
      fontSize *= (_maxSide - 80) / widest;
      paragraph = _layout(text, options, fontSize);
    }
    final pad = (fontSize * 0.15).ceilToDouble();
    final width = (paragraph.maxIntrinsicWidth + pad * 2).ceil();
    final height = (paragraph.height + pad * 2).ceil();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawParagraph(paragraph, ui.Offset(pad, pad));
    return _toOverlay(recorder, width, height);
  }

  ui.Paragraph _layout(String text, WatermarkOptions options, double size) {
    final color = ui.Color(options.color.argb)
        .withValues(alpha: options.opacity);
    final builder =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(maxLines: 1, textAlign: ui.TextAlign.left),
          )
          ..pushStyle(
            ui.TextStyle(
              color: color,
              fontSize: size,
              fontWeight: ui.FontWeight.w700,
              letterSpacing: size * 0.04,
              fontFamilyFallback: const ['NotoSansTamil'],
            ),
          )
          ..addText(text);
    return builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
  }

  @override
  Future<OverlayImage> signature(Signature signature, SignatureInk ink) async {
    final bounds = signature.bounds;
    if (bounds == null) {
      throw const FailureException(
        InvalidInputFailure('Draw your signature first.'),
      );
    }
    const strokeWidth = 3.0; // in pad pixels
    final contentW = math.max(bounds.width, 1.0) + strokeWidth * 2;
    final contentH = math.max(bounds.height, 1.0) + strokeWidth * 2;
    final scale = math.min(4.0, _maxSide / math.max(contentW, contentH));
    final width = (contentW * scale).ceil();
    final height = (contentH * scale).ceil();
    final paint = ui.Paint()
      ..color = ui.Color(ink.argb)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = strokeWidth * scale
      ..strokeCap = ui.StrokeCap.round
      ..strokeJoin = ui.StrokeJoin.round
      ..isAntiAlias = true;
    final dot = ui.Paint()
      ..color = ui.Color(ink.argb)
      ..isAntiAlias = true;
    ui.Offset map(StrokePoint pt) => ui.Offset(
      (pt.x - bounds.left + strokeWidth) * scale,
      (pt.y - bounds.top + strokeWidth) * scale,
    );
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    for (final stroke in signature.strokes) {
      if (stroke.isEmpty) continue;
      if (stroke.length == 1) {
        canvas.drawCircle(map(stroke.first), strokeWidth * scale / 2, dot);
        continue;
      }
      // Smooth through the midpoints between samples.
      final path = ui.Path();
      final first = map(stroke.first);
      path.moveTo(first.dx, first.dy);
      for (var i = 1; i < stroke.length - 1; i++) {
        final p = map(stroke[i]);
        final next = map(stroke[i + 1]);
        path.quadraticBezierTo(
          p.dx,
          p.dy,
          (p.dx + next.dx) / 2,
          (p.dy + next.dy) / 2,
        );
      }
      final last = map(stroke.last);
      path.lineTo(last.dx, last.dy);
      canvas.drawPath(path, paint);
    }
    return _toOverlay(recorder, width, height);
  }

  /// Longest side of an added picture; photos are scaled to this.
  static const _maxPictureSide = 1600;

  @override
  Future<OverlayImage> text(TextEdit edit) async {
    final text = edit.text.trim();
    if (text.isEmpty) {
      throw const FailureException(InvalidInputFailure('A text box is empty.'));
    }
    var fontSize = 120.0;
    var paragraph = _layoutEditText(edit, text, fontSize);
    final pad = fontSize * TextEdit.padding;
    final longest = math.max(
      paragraph.maxIntrinsicWidth + pad * 2,
      paragraph.height + pad * 2,
    );
    if (longest > _maxSide) {
      fontSize *= _maxSide / longest;
      paragraph = _layoutEditText(edit, text, fontSize);
    }
    final padding = fontSize * TextEdit.padding;
    final width = math.max(
      1,
      (paragraph.maxIntrinsicWidth + padding * 2).ceil(),
    );
    final height = math.max(1, (paragraph.height + padding * 2).ceil());
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawParagraph(paragraph, ui.Offset(padding, padding));
    return _toOverlay(recorder, width, height);
  }

  ui.Paragraph _layoutEditText(TextEdit edit, String text, double size) {
    final builder = ui.ParagraphBuilder(ui.ParagraphStyle())
      ..pushStyle(
        ui.TextStyle(
          color: ui.Color(edit.color.argb),
          fontSize: size,
          fontWeight: edit.bold ? ui.FontWeight.w700 : ui.FontWeight.w400,
          fontFamilyFallback: const ['NotoSansTamil'],
        ),
      )
      ..addText(text);
    final paragraph = builder.build()
      ..layout(const ui.ParagraphConstraints(width: double.infinity));
    // Lay out again at the widest line, so the paragraph is no wider
    // than its text.
    return paragraph
      ..layout(ui.ParagraphConstraints(width: paragraph.maxIntrinsicWidth + 1));
  }

  @override
  Future<OverlayImage> picture(Uint8List bytes) async {
    final ui.Codec codec;
    try {
      codec = await ui.instantiateImageCodec(bytes);
    } on Object {
      throw const FailureException(
        UnsupportedFileFailure('This picture could not be read.'),
      );
    }
    final ui.Image image;
    try {
      image = (await codec.getNextFrame()).image;
    } on Object {
      throw const FailureException(
        UnsupportedFileFailure('This picture could not be read.'),
      );
    } finally {
      codec.dispose();
    }
    try {
      final scale = math.min(
        1.0,
        _maxPictureSide / math.max(image.width, image.height),
      );
      final width = math.max(1, (image.width * scale).round());
      final height = math.max(1, (image.height * scale).round());
      final recorder = ui.PictureRecorder();
      ui.Canvas(recorder).drawImageRect(
        image,
        ui.Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      );
      return await _toOverlay(recorder, width, height);
    } finally {
      image.dispose();
    }
  }

  Future<OverlayImage> _toOverlay(
    ui.PictureRecorder recorder,
    int width,
    int height,
  ) async {
    final image = await recorder.endRecording().toImage(width, height);
    try {
      final data = await image.toByteData(
        format: ui.ImageByteFormat.rawStraightRgba,
      );
      if (data == null) {
        throw const FailureException(
          UnknownFailure('The image could not be drawn.'),
        );
      }
      return OverlayImage(data.buffer.asUint8List(), width, height);
    } finally {
      image.dispose();
    }
  }
}
