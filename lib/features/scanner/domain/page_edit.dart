import 'package:equatable/equatable.dart';

/// Look applied to a page.
enum PageFilter {
  original,
  grayscale,

  /// High-contrast black and white, good for text.
  blackWhite,

  /// Stronger colour and contrast.
  enhanced,
}

/// Edits for one page. The same [colorMatrix] drives the on-screen preview
/// and the saved file, so what the user sees is what gets saved.
final class PageEdit extends Equatable {
  const PageEdit({
    this.filter = PageFilter.original,
    this.brightness = 0,
    this.contrast = 0,
    this.quarterTurns = 0,
  }) : assert(brightness >= -1 && brightness <= 1),
       assert(contrast >= -1 && contrast <= 1);

  final PageFilter filter;

  /// -1 (darker) to 1 (brighter).
  final double brightness;

  /// -1 (flatter) to 1 (stronger).
  final double contrast;

  /// Clockwise rotation in quarter turns, 0 to 3.
  final int quarterTurns;

  bool get hasColorChanges =>
      filter != PageFilter.original || brightness != 0 || contrast != 0;

  bool get isOriginal => !hasColorChanges && quarterTurns == 0;

  PageEdit rotatedClockwise() => copyWith(quarterTurns: (quarterTurns + 1) % 4);

  PageEdit copyWith({
    PageFilter? filter,
    double? brightness,
    double? contrast,
    int? quarterTurns,
  }) => PageEdit(
    filter: filter ?? this.filter,
    brightness: brightness ?? this.brightness,
    contrast: contrast ?? this.contrast,
    quarterTurns: quarterTurns ?? this.quarterTurns,
  );

  /// Colour settings of this edit, keeping [quarterTurns] of [other]'s page.
  PageEdit colorsOnto(PageEdit other) => other.copyWith(
    filter: filter,
    brightness: brightness,
    contrast: contrast,
  );

  /// 4x5 row-major colour matrix, offsets in 0-255 (the format of Flutter's
  /// `ColorFilter.matrix`).
  List<double> get colorMatrix {
    var m = _identity;
    m = switch (filter) {
      PageFilter.original => m,
      PageFilter.grayscale || PageFilter.blackWhite => _multiply(_grayscale, m),
      PageFilter.enhanced => _multiply(
        _contrast(1.2),
        _multiply(_saturation(1.4), m),
      ),
    };
    if (brightness != 0) m = _multiply(_offset(brightness * 96), m);
    if (contrast != 0) {
      final factor = contrast >= 0 ? 1 + contrast * 1.5 : 1 + contrast * 0.75;
      m = _multiply(_contrast(factor), m);
    }
    // A very steep contrast curve around mid-grey acts as a threshold.
    if (filter == PageFilter.blackWhite) m = _multiply(_contrast(12), m);
    return [for (var row = 0; row < 4; row++) ...m[row]];
  }

  @override
  List<Object?> get props => [filter, brightness, contrast, quarterTurns];
}

// 5x5 affine matrices; the last row is always [0, 0, 0, 0, 1].
typedef _Matrix = List<List<double>>;

const _Matrix _identity = [
  [1, 0, 0, 0, 0],
  [0, 1, 0, 0, 0],
  [0, 0, 1, 0, 0],
  [0, 0, 0, 1, 0],
  [0, 0, 0, 0, 1],
];

// Rec. 709 luma weights.
const double _lr = 0.2126;
const double _lg = 0.7152;
const double _lb = 0.0722;

const _Matrix _grayscale = [
  [_lr, _lg, _lb, 0, 0],
  [_lr, _lg, _lb, 0, 0],
  [_lr, _lg, _lb, 0, 0],
  [0, 0, 0, 1, 0],
  [0, 0, 0, 0, 1],
];

_Matrix _saturation(double s) {
  final inv = 1 - s;
  return [
    [_lr * inv + s, _lg * inv, _lb * inv, 0, 0],
    [_lr * inv, _lg * inv + s, _lb * inv, 0, 0],
    [_lr * inv, _lg * inv, _lb * inv + s, 0, 0],
    [0, 0, 0, 1, 0],
    [0, 0, 0, 0, 1],
  ];
}

_Matrix _contrast(double f) {
  final o = 128 * (1 - f);
  return [
    [f, 0, 0, 0, o],
    [0, f, 0, 0, o],
    [0, 0, f, 0, o],
    [0, 0, 0, 1, 0],
    [0, 0, 0, 0, 1],
  ];
}

_Matrix _offset(double o) => [
  [1, 0, 0, 0, o],
  [0, 1, 0, 0, o],
  [0, 0, 1, 0, o],
  [0, 0, 0, 1, 0],
  [0, 0, 0, 0, 1],
];

/// a × b: applies b first, then a.
_Matrix _multiply(_Matrix a, _Matrix b) => [
  for (var i = 0; i < 5; i++)
    [
      for (var j = 0; j < 5; j++)
        a[i][0] * b[0][j] +
            a[i][1] * b[1][j] +
            a[i][2] * b[2][j] +
            a[i][3] * b[3][j] +
            a[i][4] * b[4][j],
    ],
];
