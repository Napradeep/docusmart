// Draws the DocuSmart logo and writes the source images used by
// flutter_launcher_icons and flutter_native_splash.
//
// Run from the project root:
//   dart run tool/generate_brand_assets.dart
//   dart run flutter_launcher_icons
//   dart run flutter_native_splash:create
//
// The logo is a white document with a folded corner and three text lines,
// with an amber magnifying glass for search. Every shape is drawn from a
// signed distance function, so edges are anti-aliased without supersampling.
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

const _blue = _Rgb(0x30, 0x56, 0xD3);
const _white = _Rgb(0xFF, 0xFF, 0xFF);
const _fold = _Rgb(0xC7, 0xD3, 0xFA);
const _amber = _Rgb(0xFF, 0xB0, 0x20);
const _lens = _Rgb(0xEA, 0xF0, 0xFF);

const _outputDir = 'branding';

void main() {
  Directory(_outputDir).createSync(recursive: true);

  // iOS and legacy Android icon: full-bleed blue square. iOS applies its
  // own rounded mask and rejects icons with transparency.
  _write(
    'app_icon.png',
    _render(size: 1024, artScale: 0.78, background: _Background.square),
  );

  // Android adaptive icon foreground. flutter_launcher_icons insets it by
  // 16% on each side of the 108 dp canvas, so 0.79 here becomes about 0.54
  // of the canvas: inside the 66 dp safe zone, so no launcher mask clips it.
  _write(
    'app_icon_foreground.png',
    _render(size: 1024, artScale: 0.79, background: _Background.none),
  );

  // Android 13 themed icon: only the alpha channel is used, so the text
  // lines, fold and lens are cut out as holes.
  _write(
    'app_icon_monochrome.png',
    _render(
      size: 1024,
      artScale: 0.79,
      background: _Background.none,
      monochrome: true,
    ),
  );

  // Splash logo for iOS and Android 11 and lower: a rounded blue tile.
  // flutter_native_splash treats it as 4x, so 512 px shows at 128 dp.
  _write(
    'splash_logo.png',
    _render(size: 512, artScale: 0.78, background: _Background.roundedTile),
  );

  // In-app logo (Home app bar, Settings). Bundled with the app.
  Directory('assets/images').createSync(recursive: true);
  final logo = File('assets/images/app_logo.png');
  logo.writeAsBytesSync(
    img.encodePng(
      _render(size: 192, artScale: 0.78, background: _Background.roundedTile),
    ),
  );
  stdout.writeln('Wrote ${logo.path} (192x192)');

  // Android 12+ splash icon: 1152 px canvas with the visible circle being
  // the middle 768 px. The blue circle comes from icon_background_color.
  _write(
    'splash_android12.png',
    _render(size: 1152, artScale: 0.56, background: _Background.none),
  );
}

void _write(String name, img.Image image) {
  final file = File('$_outputDir/$name');
  file.writeAsBytesSync(img.encodePng(image));
  stdout.writeln('Wrote ${file.path} (${image.width}x${image.height})');
}

enum _Background { none, square, roundedTile }

final class _Rgb {
  const _Rgb(this.r, this.g, this.b);

  final int r;
  final int g;
  final int b;
}

/// One drawing step: paint [color] where [sdf] is negative, or clear the
/// pixel when [clear] is true.
final class _Layer {
  const _Layer(this.sdf, this.color, {this.clear = false});

  final double Function(double x, double y) sdf;
  final _Rgb color;
  final bool clear;
}

img.Image _render({
  required int size,
  required double artScale,
  required _Background background,
  bool monochrome = false,
}) {
  final layers = <_Layer>[
    if (background == _Background.square)
      _Layer((x, y) => -1, _blue)
    else if (background == _Background.roundedTile)
      _Layer((x, y) => _roundedRect(x, y, 0, 0, 1, 1, 0.22), _blue),
    ..._logoLayers(artScale: artScale, monochrome: monochrome),
  ];

  final image = img.Image(width: size, height: size, numChannels: 4);
  // Width of one pixel in unit coordinates, used for anti-aliasing.
  final pixel = 1 / size;
  for (var py = 0; py < size; py++) {
    for (var px = 0; px < size; px++) {
      final x = (px + 0.5) * pixel;
      final y = (py + 0.5) * pixel;
      // Straight (non-premultiplied) colour, starting fully transparent
      // white so edges blend towards white rather than black.
      var r = 255.0;
      var g = 255.0;
      var b = 255.0;
      var a = 0.0;
      for (final layer in layers) {
        final coverage = (0.5 - layer.sdf(x, y) / pixel).clamp(0.0, 1.0);
        if (coverage == 0) {
          continue;
        }
        if (layer.clear) {
          a *= 1 - coverage;
          continue;
        }
        final outA = coverage + a * (1 - coverage);
        r = (layer.color.r * coverage + r * a * (1 - coverage)) / outA;
        g = (layer.color.g * coverage + g * a * (1 - coverage)) / outA;
        b = (layer.color.b * coverage + b * a * (1 - coverage)) / outA;
        a = outA;
      }
      image.setPixelRgba(
        px,
        py,
        r.round(),
        g.round(),
        b.round(),
        (a * 255).round(),
      );
    }
  }
  return image;
}

/// The logo, drawn in a 0..1 "art box" that is scaled by [artScale] and
/// centred on the canvas.
List<_Layer> _logoLayers({required double artScale, required bool monochrome}) {
  // The artwork's own bounds are about x 0.20–0.935 and y 0.12–0.955;
  // these offsets centre it inside the art box.
  const offsetX = -0.0675;
  const offsetY = -0.0375;
  final origin = (1 - artScale) / 2;

  double Function(double, double) art(double Function(double, double) sdf) {
    return (x, y) {
      final ax = (x - origin) / artScale - offsetX;
      final ay = (y - origin) / artScale - offsetY;
      return sdf(ax, ay) * artScale;
    };
  }

  const root2 = math.sqrt2;
  // Fold line through (0.54, 0.12) and (0.70, 0.28): x - y = 0.42.
  double sheet(double x, double y) => math.max(
    _roundedRect(x, y, 0.20, 0.12, 0.70, 0.86, 0.06),
    (x - y - 0.42) / root2,
  );
  double fold(double x, double y) =>
      math.max(math.max((x - y - 0.42) / root2, 0.54 - x), y - 0.28);

  const lineRadius = 0.028;
  double line1(double x, double y) =>
      _capsule(x, y, 0.29, 0.36, 0.61, 0.36, lineRadius);
  double line2(double x, double y) =>
      _capsule(x, y, 0.29, 0.47, 0.61, 0.47, lineRadius);
  double line3(double x, double y) =>
      _capsule(x, y, 0.29, 0.58, 0.45, 0.58, lineRadius);

  const lensX = 0.67;
  const lensY = 0.69;
  double ringOuter(double x, double y) => _circle(x, y, lensX, lensY, 0.175);
  double lensGlass(double x, double y) => _circle(x, y, lensX, lensY, 0.095);
  double handle(double x, double y) =>
      _capsule(x, y, 0.79, 0.81, 0.89, 0.91, 0.045);

  if (monochrome) {
    return [
      _Layer(art(sheet), _white),
      _Layer(art(fold), _white, clear: true),
      _Layer(art(line1), _white, clear: true),
      _Layer(art(line2), _white, clear: true),
      _Layer(art(line3), _white, clear: true),
      // A thin gap separates the magnifier from the sheet.
      _Layer(art((x, y) => ringOuter(x, y) - 0.03), _white, clear: true),
      _Layer(art(ringOuter), _white),
      _Layer(art(handle), _white),
      _Layer(art(lensGlass), _white, clear: true),
    ];
  }
  return [
    _Layer(art(sheet), _white),
    _Layer(art(fold), _fold),
    _Layer(art(line1), _blue),
    _Layer(art(line2), _blue),
    _Layer(art(line3), _blue),
    _Layer(art(ringOuter), _amber),
    _Layer(art(handle), _amber),
    _Layer(art(lensGlass), _lens),
  ];
}

double _circle(double x, double y, double cx, double cy, double radius) {
  final dx = x - cx;
  final dy = y - cy;
  return math.sqrt(dx * dx + dy * dy) - radius;
}

double _capsule(
  double x,
  double y,
  double x1,
  double y1,
  double x2,
  double y2,
  double radius,
) {
  final vx = x2 - x1;
  final vy = y2 - y1;
  final t = (((x - x1) * vx + (y - y1) * vy) / (vx * vx + vy * vy)).clamp(
    0.0,
    1.0,
  );
  final dx = x - (x1 + vx * t);
  final dy = y - (y1 + vy * t);
  return math.sqrt(dx * dx + dy * dy) - radius;
}

double _roundedRect(
  double x,
  double y,
  double left,
  double top,
  double right,
  double bottom,
  double radius,
) {
  final cx = (left + right) / 2;
  final cy = (top + bottom) / 2;
  final qx = (x - cx).abs() - ((right - left) / 2 - radius);
  final qy = (y - cy).abs() - ((bottom - top) / 2 - radius);
  final ox = math.max(qx, 0.0);
  final oy = math.max(qy, 0.0);
  return math.sqrt(ox * ox + oy * oy) +
      math.min(math.max(qx, qy), 0.0) -
      radius;
}
