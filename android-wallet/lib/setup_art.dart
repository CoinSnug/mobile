// Original decorative artwork for the three wallet setup waits.
// Only a design and a repeating, non-progress animation enter this library.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

part 'setup_keepsake.dart';
part 'setup_mosaic.dart';

enum SetupIllustration { goldMosaic, billfold, keyway }

/// Coordinates use the 393 point reference screen. Reserve enough horizontal
/// room for the outer glow without shifting the text or the dashboard entrance.
class SetupPainter extends CustomPainter {
  SetupPainter(this.illustration, this.phase) : super(repaint: phase);

  final SetupIllustration illustration;
  final Animation<double> phase;
  static const double artHeight = 263.31;
  static const double artWidth = 300;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final unit = math.min(size.width / artWidth, size.height / artHeight);
    final t = phase.value % 1;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(unit);
    switch (illustration) {
      case SetupIllustration.goldMosaic:
        _paintMosaic(canvas, t);
      case SetupIllustration.billfold:
        _paintBillfold(canvas, t);
      case SetupIllustration.keyway:
        _paintKeyway(canvas, t);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(SetupPainter oldDelegate) =>
      illustration != oldDelegate.illustration || phase != oldDelegate.phase;
}

// Stable decorative speckles, identical on each pass of the loop.
double _seed(int n) {
  final x = math.sin(n * 11.1 + 4.823) * 29315.955;
  return x - x.floorToDouble();
}

void _affine(Canvas c, double a, double b, double skew, double d) {
  c.transform(
    Float64List.fromList(<double>[
      a,
      b,
      0,
      0,
      skew,
      d,
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
      0,
      1,
    ]),
  );
}

Paint _solid(Color color, [double opacity = 1]) => Paint()
  ..color = opacity >= 1
      ? color
      : color.withValues(alpha: color.a * opacity.clamp(0.0, 1.0));

Paint _stroke(Paint paint, double width) => paint
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

const _positions = <int, List<double>>{
  2: [0, 1],
  3: [0, .5, 1],
  4: [0, 1 / 3, 2 / 3, 1],
  5: [0, .25, .5, .75, 1],
  6: [0, .2, .4, .6, .8, 1],
  7: [0, 1 / 6, 2 / 6, .5, 4 / 6, 5 / 6, 1],
  8: [0, 1 / 7, 2 / 7, 3 / 7, 4 / 7, 5 / 7, 6 / 7, 1],
};
List<double> _stops(int count) =>
    _positions[count] ??
    List<double>.generate(count, (i) => i / (count - 1), growable: false);

Paint _linear(
  double x1,
  double y1,
  double x2,
  double y2,
  List<Color> colors, [
  double opacity = 1,
]) => _solid(Colors.white, opacity)
  ..shader = ui.Gradient.linear(
    Offset(x1, y1),
    Offset(x2, y2),
    colors,
    _stops(colors.length),
  );

void _glow(
  Canvas c,
  double x,
  double y,
  double rx,
  double ry,
  List<Color> colors, [
  double opacity = 1,
]) {
  if (opacity <= 0 || rx <= 0 || ry <= 0) return;
  c.save();
  c.translate(x, y);
  c.scale(rx, ry);
  c.drawCircle(
    Offset.zero,
    1,
    _solid(Colors.white, opacity)
      ..shader = ui.Gradient.radial(
        Offset.zero,
        1,
        colors,
        _stops(colors.length),
      ),
  );
  c.restore();
}

final _spark = Path()
  ..moveTo(0, -1.22)
  ..quadraticBezierTo(.09, -.08, 1, 0)
  ..quadraticBezierTo(.09, .08, 0, 1.22)
  ..quadraticBezierTo(-.09, .08, -1, 0)
  ..quadraticBezierTo(-.09, -.08, 0, -1.22)
  ..close();

void _glint(
  Canvas c,
  double x,
  double y,
  double r,
  Color color,
  double rotation, [
  double opacity = 1,
]) {
  if (opacity <= 0 || r <= 0) return;
  c.save();
  c.translate(x, y);
  c.rotate(rotation);
  c.scale(r);
  _glow(c, 0, 0, 2.9, 2.9, [color.withAlpha(82), color.withAlpha(0)], opacity);
  c.drawPath(_spark, _solid(color, opacity));
  c.scale(.54);
  c.drawPath(_spark, _solid(Colors.white, opacity));
  c.restore();
}
