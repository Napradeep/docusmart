import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:pdfium_dart/pdfium_dart.dart' as pdfium_bindings;
import 'package:pdfrx/pdfrx.dart';

import '../domain/pdf_tool_models.dart';

/// A picture to draw on pages: unpremultiplied RGBA, row by row.
final class OverlayImage {
  const OverlayImage(this.rgba, this.width, this.height);

  final Uint8List rgba;
  final int width;
  final int height;
}

/// Something drawn on top of existing pages.
sealed class PdfOverlay {
  const PdfOverlay();
}

/// [image] in the middle of every page, as large as [pageFraction] of the
/// page allows; corner to corner when [diagonal].
final class CenteredImageOverlay extends PdfOverlay {
  const CenteredImageOverlay(
    this.image, {
    required this.pageFraction,
    required this.diagonal,
  });

  final OverlayImage image;
  final double pageFraction;
  final bool diagonal;
}

/// [image] in a box on one page, as large as fits without stretching,
/// centred in the box.
final class PlacedImageOverlay extends PdfOverlay {
  const PlacedImageOverlay(this.image, this.placement);

  final OverlayImage image;
  final PagePlacement placement;
}

/// A box on one page filled with [argb] (opaque).
final class FilledBoxOverlay extends PdfOverlay {
  const FilledBoxOverlay(this.placement, this.argb);

  final PagePlacement placement;
  final int argb;
}

/// One text label per page (null for none), such as page numbers.
final class PageLabelOverlay extends PdfOverlay {
  const PageLabelOverlay(this.labels, this.position);

  final List<String?> labels;
  final PageNumberPosition position;
}

/// Why [stampPdf] failed.
enum StampOutcome { done, needsPassword, unreadable, pageOutOfRange, notSaved }

/// Draws [overlays] on the pages of [input] and writes [output]. The
/// work runs on pdfrx's PDFium worker, so it never overlaps other PDFium
/// calls (PDFium is not thread-safe).
Future<StampOutcome> stampPdf(
  String input,
  String output,
  List<PdfOverlay> overlays,
) async {
  final code = await PdfrxEntryFunctions.instance.compute(
    _stampOnWorker,
    _StampMessage(input, output, overlays),
  );
  return StampOutcome.values[code];
}

final class _StampMessage {
  const _StampMessage(this.input, this.output, this.overlays);

  final String input;
  final String output;
  final List<PdfOverlay> overlays;
}

pdfium_bindings.PDFium? _pdfium;

const _errPassword = 4; // FPDF_ERR_PASSWORD
const _noIncremental = 2; // FPDF_NO_INCREMENTAL

/// Runs on the PDFium worker isolate. Returns a [StampOutcome] index.
int _stampOnWorker(_StampMessage message) {
  final pdfium = _pdfium ??= pdfium_bindings.getPdfium(
    modulePath: Pdfrx.pdfiumModulePath,
  );
  return using((arena) {
    final doc = pdfium.FPDF_LoadDocument(
      message.input.toNativeUtf8(allocator: arena).cast(),
      nullptr,
    );
    if (doc == nullptr) {
      return pdfium.FPDF_GetLastError() == _errPassword
          ? StampOutcome.needsPassword.index
          : StampOutcome.unreadable.index;
    }
    try {
      final count = pdfium.FPDF_GetPageCount(doc);
      for (final overlay in message.overlays) {
        final placement = switch (overlay) {
          PlacedImageOverlay(:final placement) => placement,
          FilledBoxOverlay(:final placement) => placement,
          CenteredImageOverlay() || PageLabelOverlay() => null,
        };
        if (placement != null &&
            (placement.pageIndex < 0 || placement.pageIndex >= count)) {
          return StampOutcome.pageOutOfRange.index;
        }
      }
      for (var i = 0; i < count; i++) {
        final page = pdfium.FPDF_LoadPage(doc, i);
        if (page == nullptr) return StampOutcome.unreadable.index;
        try {
          final frame = _PageFrame.of(pdfium, page, arena);
          var changed = false;
          for (final overlay in message.overlays) {
            changed |= _draw(pdfium, doc, page, frame, overlay, i, arena);
          }
          if (changed && pdfium.FPDFPage_GenerateContent(page) == 0) {
            return StampOutcome.notSaved.index;
          }
        } finally {
          pdfium.FPDF_ClosePage(page);
        }
      }
      return _save(pdfium, doc, message.output, arena)
          ? StampOutcome.done.index
          : StampOutcome.notSaved.index;
    } finally {
      pdfium.FPDF_CloseDocument(doc);
    }
  });
}

/// Draws one overlay on page [index]. Returns true if anything was added.
bool _draw(
  pdfium_bindings.PDFium pdfium,
  pdfium_bindings.FPDF_DOCUMENT doc,
  pdfium_bindings.FPDF_PAGE page,
  _PageFrame frame,
  PdfOverlay overlay,
  int index,
  Arena arena,
) {
  switch (overlay) {
    case CenteredImageOverlay(:final image, :final pageFraction):
      final w = frame.width;
      final h = frame.height;
      final angle = overlay.diagonal ? math.atan2(h, w) : 0.0;
      final cos = math.cos(angle);
      final sin = math.sin(angle);
      final iw = image.width.toDouble();
      final ih = image.height.toDouble();
      final scale =
          pageFraction *
          math.min(w / (iw * cos + ih * sin), h / (iw * sin + ih * cos));
      final dw = iw * scale;
      final dh = ih * scale;
      final m = _Matrix.translate(w / 2, h / 2)
          .times(_Matrix.rotate(angle))
          .times(_Matrix.translate(-dw / 2, -dh / 2))
          .times(_Matrix.scale(dw, dh));
      return _insertImage(pdfium, doc, page, image, frame.toUser.times(m));
    case PlacedImageOverlay(:final image, :final placement):
      if (placement.pageIndex != index) return false;
      final w = frame.width;
      final h = frame.height;
      final boxW = placement.width * w;
      final boxH = placement.height * h;
      final scale = math.min(boxW / image.width, boxH / image.height);
      final dw = image.width * scale;
      final dh = image.height * scale;
      final m = _Matrix.translate(
        placement.left * w + (boxW - dw) / 2,
        (1 - placement.top - placement.height) * h + (boxH - dh) / 2,
      ).times(_Matrix.scale(dw, dh));
      return _insertImage(pdfium, doc, page, image, frame.toUser.times(m));
    case FilledBoxOverlay(:final placement, :final argb):
      if (placement.pageIndex != index) return false;
      return _insertBox(pdfium, page, frame, placement, argb);
    case PageLabelOverlay(:final labels, :final position):
      final label = index < labels.length ? labels[index] : null;
      if (label == null || label.isEmpty) return false;
      return _insertLabel(pdfium, doc, page, frame, label, position, arena);
  }
}

bool _insertImage(
  pdfium_bindings.PDFium pdfium,
  pdfium_bindings.FPDF_DOCUMENT doc,
  pdfium_bindings.FPDF_PAGE page,
  OverlayImage image,
  _Matrix m,
) {
  final bitmap = pdfium.FPDFBitmap_Create(image.width, image.height, 1);
  if (bitmap == nullptr) return false;
  try {
    final stride = pdfium.FPDFBitmap_GetStride(bitmap);
    final dst = pdfium.FPDFBitmap_GetBuffer(bitmap)
        .cast<Uint8>()
        .asTypedList(stride * image.height);
    final src = image.rgba;
    for (var y = 0; y < image.height; y++) {
      var s = y * image.width * 4;
      var d = y * stride;
      for (var x = 0; x < image.width; x++, s += 4, d += 4) {
        dst[d] = src[s + 2];
        dst[d + 1] = src[s + 1];
        dst[d + 2] = src[s];
        dst[d + 3] = src[s + 3];
      }
    }
    final obj = pdfium.FPDFPageObj_NewImageObj(doc);
    if (obj == nullptr) return false;
    if (pdfium.FPDFImageObj_SetBitmap(nullptr, 0, obj, bitmap) == 0) {
      pdfium.FPDFPageObj_Destroy(obj);
      return false;
    }
    pdfium.FPDFPageObj_Transform(obj, m.a, m.b, m.c, m.d, m.e, m.f);
    pdfium.FPDFPage_InsertObject(page, obj);
    return true;
  } finally {
    pdfium.FPDFBitmap_Destroy(bitmap);
  }
}

bool _insertBox(
  pdfium_bindings.PDFium pdfium,
  pdfium_bindings.FPDF_PAGE page,
  _PageFrame frame,
  PagePlacement placement,
  int argb,
) {
  final w = frame.width;
  final h = frame.height;
  final obj = pdfium.FPDFPageObj_CreateNewRect(
    placement.left * w,
    (1 - placement.top - placement.height) * h,
    placement.width * w,
    placement.height * h,
  );
  if (obj == nullptr) return false;
  if (pdfium.FPDFPageObj_SetFillColor(
            obj,
            (argb >> 16) & 0xFF,
            (argb >> 8) & 0xFF,
            argb & 0xFF,
            255,
          ) ==
          0 ||
      pdfium.FPDFPath_SetDrawMode(
            obj,
            pdfium_bindings.FPDF_FILLMODE_WINDING,
            0,
          ) ==
          0) {
    pdfium.FPDFPageObj_Destroy(obj);
    return false;
  }
  final m = frame.toUser;
  pdfium.FPDFPageObj_Transform(obj, m.a, m.b, m.c, m.d, m.e, m.f);
  pdfium.FPDFPage_InsertObject(page, obj);
  return true;
}

bool _insertLabel(
  pdfium_bindings.PDFium pdfium,
  pdfium_bindings.FPDF_DOCUMENT doc,
  pdfium_bindings.FPDF_PAGE page,
  _PageFrame frame,
  String label,
  PageNumberPosition position,
  Arena arena,
) {
  final minSide = math.min(frame.width, frame.height);
  final fontSize = (minSide / 55).clamp(8.0, 14.0);
  final margin = (minSide * 0.045).clamp(14.0, 40.0);
  final obj = pdfium.FPDFPageObj_NewTextObj(
    doc,
    'Helvetica'.toNativeUtf8(allocator: arena).cast(),
    fontSize,
  );
  if (obj == nullptr) return false;
  final units = label.codeUnits;
  final text = arena<UnsignedShort>(units.length + 1);
  for (var i = 0; i < units.length; i++) {
    text[i] = units[i];
  }
  text[units.length] = 0;
  if (pdfium.FPDFText_SetText(obj, text) == 0) {
    pdfium.FPDFPageObj_Destroy(obj);
    return false;
  }
  pdfium.FPDFPageObj_SetFillColor(obj, 40, 40, 40, 255);
  final left = arena<Float>();
  final bottom = arena<Float>();
  final right = arena<Float>();
  final top = arena<Float>();
  if (pdfium.FPDFPageObj_GetBounds(obj, left, bottom, right, top) == 0) {
    pdfium.FPDFPageObj_Destroy(obj);
    return false;
  }
  final x = switch (position.align) {
    < 0 => margin - left.value,
    0 => (frame.width - (right.value - left.value)) / 2 - left.value,
    _ => frame.width - margin - right.value,
  };
  final y = position.top
      ? frame.height - margin - top.value
      : margin - bottom.value;
  final m = frame.toUser.times(_Matrix.translate(x, y));
  pdfium.FPDFPageObj_Transform(obj, m.a, m.b, m.c, m.d, m.e, m.f);
  pdfium.FPDFPage_InsertObject(page, obj);
  return true;
}

bool _save(
  pdfium_bindings.PDFium pdfium,
  pdfium_bindings.FPDF_DOCUMENT doc,
  String output,
  Arena arena,
) {
  final RandomAccessFile file;
  try {
    file = File(output).openSync(mode: FileMode.writeOnly);
  } on FileSystemException {
    return false;
  }
  var failed = false;
  int write(
    Pointer<pdfium_bindings.FPDF_FILEWRITE> self,
    Pointer<Void> data,
    int size,
  ) {
    try {
      file.writeFromSync(data.cast<Uint8>().asTypedList(size));
      return 1;
    } on FileSystemException {
      failed = true;
      return 0;
    }
  }

  final callable =
      NativeCallable<
        Int Function(
          Pointer<pdfium_bindings.FPDF_FILEWRITE>,
          Pointer<Void>,
          UnsignedLong,
        )
      >.isolateLocal(write, exceptionalReturn: 0);
  try {
    final fw = arena<pdfium_bindings.FPDF_FILEWRITE>();
    fw.ref.version = 1;
    fw.ref.WriteBlock = callable.nativeFunction;
    final saved = pdfium.FPDF_SaveAsCopy(doc, fw, _noIncremental) != 0;
    return saved && !failed;
  } finally {
    callable.close();
    try {
      file.closeSync();
    } on FileSystemException {
      failed = true;
    }
  }
}

/// The page as it is shown: [width] x [height] points with the origin at
/// the bottom-left, and the matrix from that space to PDF user space
/// (crop box offset and page rotation).
final class _PageFrame {
  const _PageFrame(this.width, this.height, this.toUser);

  final double width;
  final double height;
  final _Matrix toUser;

  static _PageFrame of(
    pdfium_bindings.PDFium pdfium,
    pdfium_bindings.FPDF_PAGE page,
    Arena arena,
  ) {
    final box = arena<pdfium_bindings.FS_RECTF>();
    double l = 0, b = 0, r = 612, t = 792;
    if (pdfium.FPDF_GetPageBoundingBox(page, box) != 0) {
      l = math.min(box.ref.left, box.ref.right);
      r = math.max(box.ref.left, box.ref.right);
      b = math.min(box.ref.bottom, box.ref.top);
      t = math.max(box.ref.bottom, box.ref.top);
    }
    final pw = r - l;
    final ph = t - b;
    // Quarter turns clockwise, as shown.
    return switch (pdfium.FPDFPage_GetRotation(page) % 4) {
      1 => _PageFrame(ph, pw, _Matrix(0, 1, -1, 0, r, b)),
      2 => _PageFrame(pw, ph, _Matrix(-1, 0, 0, -1, r, t)),
      3 => _PageFrame(ph, pw, _Matrix(0, -1, 1, 0, l, t)),
      _ => _PageFrame(pw, ph, _Matrix(1, 0, 0, 1, l, b)),
    };
  }
}

/// A PDF matrix: x' = a*x + c*y + e, y' = b*x + d*y + f.
final class _Matrix {
  const _Matrix(this.a, this.b, this.c, this.d, this.e, this.f);

  const _Matrix.translate(double x, double y) : this(1, 0, 0, 1, x, y);

  const _Matrix.scale(double x, double y) : this(x, 0, 0, y, 0, 0);

  factory _Matrix.rotate(double radians) {
    final cos = math.cos(radians);
    final sin = math.sin(radians);
    return _Matrix(cos, sin, -sin, cos, 0, 0);
  }

  final double a, b, c, d, e, f;

  /// This matrix applied after [m].
  _Matrix times(_Matrix m) => _Matrix(
    a * m.a + c * m.b,
    b * m.a + d * m.b,
    a * m.c + c * m.d,
    b * m.c + d * m.d,
    a * m.e + c * m.f + e,
    b * m.e + d * m.f + f,
  );
}
