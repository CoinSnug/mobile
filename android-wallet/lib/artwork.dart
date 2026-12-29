import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show Gradient, PointMode;

import 'package:flutter/widgets.dart';

import 'coin_shield.dart';
import 'inner_arc.dart';

enum PocketScene { empty, paper, success, warning, reconnect }

/// A quiet illustration beside a live, accessible description of the state.
/// The entire composition is static, including the metal reflections.
class PocketArt extends StatelessWidget {
  const PocketArt(this.scene, {super.key, this.size = 100});

  final PocketScene scene;
  final double size;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size.square(size),
      painter: _PocketPainter(scene),
      isComplex: true,
    ),
  );
}

class _PocketPainter extends CustomPainter {
  const _PocketPainter(this.scene);
  final PocketScene scene;

  // All shapes share a 128 unit square and a light source above the left edge.
  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 128;
    if (scale <= 0) return;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.rotate(-.05);
    canvas.translate(-64, -64);

    final back = Path()
      ..moveTo(12, 60)
      ..quadraticBezierTo(12, 48, 25, 46)
      ..lineTo(102, 33)
      ..quadraticBezierTo(116, 31, 116, 46)
      ..lineTo(116, 92)
      ..quadraticBezierTo(116, 110, 98, 110)
      ..lineTo(30, 110)
      ..quadraticBezierTo(12, 110, 12, 92)
      ..close();
    _shade(canvas, back, const Offset(0, 5), 4, 0x35132969);
    canvas.drawPath(
      back,
      _wash(const Offset(60, 40), const Offset(64, 85), const [
        0xff3858fd,
        0xff0e2bb7,
        0xff061454,
        0xff10269d,
      ]),
    );
    canvas.drawPath(back, _line(0xff172f9e, 1));

    if (scene == PocketScene.paper) {
      _paper(canvas);
    } else {
      _coin(canvas);
    }
    _pocket(canvas, back);
    canvas.restore();
  }

  static Paint _wash(Offset from, Offset to, List<int> colours) =>
      Paint()
        ..shader = ui.Gradient.linear(
          from,
          to,
          colours.map(Color.new).toList(),
          List.generate(colours.length, (i) => i / (colours.length - 1)),
        );

  static Paint _line(int colour, double width) => Paint()
    ..color = Color(colour)
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static void _shade(
    Canvas canvas,
    Path path,
    Offset shift,
    double blur,
    int colour,
  ) {
    canvas.drawPath(
      path.shift(shift),
      Paint()
        ..color = Color(colour)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
    );
  }

  // Fixed stippling, shared across sizes. No moving noise during a rebuild.
  static final _grain = (() {
    final random = math.Random(77);
    final points = Float32List(3600);
    for (var i = 0; i < points.length; i += 2) {
      points[i] = 12 + random.nextDouble() * 104;
      points[i + 1] = 54 + random.nextDouble() * 56;
    }
    return points;
  })();

  static final _thread = (() {
    final seam = Path()
      ..moveTo(17, 69)
      ..cubicTo(53, 81, 87, 77, 111, 61)
      ..lineTo(111, 92)
      ..quadraticBezierTo(111, 105, 98, 105)
      ..lineTo(30, 105)
      ..quadraticBezierTo(17, 105, 17, 92)
      ..close();
    final outline = seam.computeMetrics().first;
    final step = outline.length / (outline.length / 5.6).round();
    final stitches = Path();
    for (double start = 0; start < outline.length - 1; start += step) {
      stitches.addPath(
        outline.extractPath(start, start + .57 * step),
        Offset.zero,
      );
    }
    return stitches;
  })();

  static void _pocket(Canvas canvas, Path back) {
    final front = Path()
      ..moveTo(12, 62)
      ..cubicTo(48, 75, 87, 71, 116, 52)
      ..lineTo(116, 92)
      ..quadraticBezierTo(116, 110, 98, 110)
      ..lineTo(30, 110)
      ..quadraticBezierTo(12, 110, 12, 92)
      ..close();
    canvas.save();
    canvas.clipPath(back);
    _shade(canvas, front, const Offset(0, -2), 3, 0x9a060d41);
    _shade(canvas, front, const Offset(0, -1), .8, 0x8a070d36);
    canvas.restore();

    canvas.drawPath(
      front,
      _wash(const Offset(43, 63), const Offset(59, 111), const [
        0xff4569ff,
        0xff2545eb,
        0xff1c39d0,
        0xff132cae,
        0xff091c77,
      ]),
    );
    canvas.save();
    canvas.clipPath(front);
    canvas.drawRawPoints(ui.PointMode.points, _grain, _line(0x22010b4d, .95));
    canvas.translate(-.2, .55);
    canvas.drawRawPoints(ui.PointMode.points, _grain, _line(0x1ccbd8ff, .8));
    canvas.restore();
    canvas.drawPath(
      front,
      _wash(const Offset(50, 64), const Offset(60, 108), const [
          0xff88a5ff,
          0xff1933b6,
          0xff051a75,
        ])
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawPath(_thread.shift(const Offset(0, .6)), _line(0x91071778, 1.5));
    canvas.drawPath(_thread, _line(0xaaa4bbff, 1.05));
  }

  static void _paper(Canvas canvas) {
    canvas.save();
    canvas.translate(63, 48);
    canvas.rotate(-.13);
    final sheet = Path()
      ..addRRect(RRect.fromLTRBR(-36, -33, 25, 36, const Radius.circular(6)));
    canvas.drawPath(
      sheet,
      _wash(const Offset(-32, -32), const Offset(0, -21), const [
        0xffebf1ff,
        0xffb0c5fc,
      ]),
    );
    canvas.drawPath(sheet, _line(0xff9ab2f3, 1));

    canvas.rotate(.285);
    final folded = Path()
      ..moveTo(-23, -37)
      ..lineTo(16, -37)
      ..lineTo(33, -20)
      ..lineTo(33, 35)
      ..lineTo(-29, 35)
      ..lineTo(-29, -31)
      ..quadraticBezierTo(-29, -37, -23, -37)
      ..close();
    _shade(canvas, folded, const Offset(-1, 2), 3, 0x442c3773);
    canvas.drawPath(
      folded,
      _wash(const Offset(-15, -20), const Offset(-5, 25), const [
        0xfffffdf6,
        0xfffbf8ee,
        0xffd3d7e6,
      ]),
    );
    canvas.drawPath(folded, _line(0xffd1c6ac, 1));

    final dogEar = Path()
      ..moveTo(16, -37)
      ..lineTo(16, -25)
      ..quadraticBezierTo(16, -20, 21, -20)
      ..lineTo(33, -20)
      ..close();
    _shade(canvas, dogEar, const Offset(-.5, 1.3), 1.2, 0x43453919);
    canvas.drawPath(
      dogEar,
      _wash(const Offset(19, -25), const Offset(25, -21), const [
        0xffffdf89,
        0xffffb63f,
      ]),
    );
    canvas.drawLine(
      const Offset(-17, -23),
      const Offset(3, -23),
      _line(0xff2545eb, 4),
    );
    for (final y in [-11.0, -2.0, 7.0]) {
      canvas.drawLine(
        Offset(-17, y),
        Offset(y == 7 ? 7 : 20, y),
        _line(0xff9daede, 3),
      );
    }
    canvas.restore();
  }

  void _coin(Canvas canvas) {
    canvas.save();
    canvas.translate(63, 45);
    canvas.rotate(.15);
    const disc = Rect.fromLTRB(-35, -35, 35, 35);
    final rim = Path()..addOval(disc);
    _shade(canvas, rim, const Offset(0, 6), 3, 0x5b10102b);

    // A shallow tilt reveals the reeded edge on the right side of the coin.
    canvas.scale(.94, 1);
    canvas.save();
    canvas.translate(3.5, 1.5);
    canvas.drawPath(
      rim,
      _wash(const Offset(0, -35), const Offset(1, 28), const [
        0xffa76616,
        0xfffbc457,
        0xff984e08,
        0xffffd576,
        0xff9c5207,
      ]),
    );
    final cut = _line(0x997e4100, .75);
    for (int i = -19; i < 15; i++) {
      final point = Offset.fromDirection(i * math.pi / 46, 34.9);
      canvas.drawLine(point - const Offset(4, 2), point, cut);
    }
    canvas.restore();
    canvas.drawPath(
      rim,
      Paint()
        ..shader = const SweepGradient(
          colors: [
            Color(0xffcc7a17),
            Color(0xffffedb7),
            Color(0xffb46708),
            Color(0xffffde8b),
            Color(0xfffff7cf),
            Color(0xffdf8716),
            Color(0xffffd275),
            Color(0xffcc7a17),
          ],
        ).createShader(disc),
    );
    canvas.drawPath(rim, _line(0xffbc700f, .75));
    canvas.drawCircle(
      Offset.zero,
      31.5,
      _wash(const Offset(-23, -23), const Offset(23, 23), const [
        0xffca7617,
        0xfff7b538,
        0xffffd875,
        0xffef9f21,
        0xffc16d0b,
      ]),
    );
    canvas.drawCircle(
      Offset.zero,
      31.5,
      _wash(const Offset(-10, -21), const Offset(3, 26), const [
          0xffab5b05,
          0xfffff2c0,
        ])
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    _relief(canvas);
    canvas.restore();
  }

  // The stationary C and coin use the same coordinates as the wordmark.
  // Draw the die walls first, then catch the light along the upper left lip.
  static void _mint(Canvas canvas) {
    canvas.save();
    canvas.scale(47 / 100);
    const track = Rect.fromLTWH(-35.5, -35.5, 71, 71);
    const dot = Offset(13.25, -10.4);
    void arc(Offset offset, double edge, Paint p) {
      canvas.drawArc(
        track.shift(offset),
        .085,
        4.55,
        false,
        p
          ..style = PaintingStyle.stroke
          ..strokeWidth = 23 + 2 * edge
          ..strokeCap = StrokeCap.round,
      );
    }

    void disc(Offset offset, double edge, Paint p) {
      canvas.drawCircle(dot + offset, 17.4 + edge, p);
    }

    void strike(
      void Function(Offset, double, Paint) stamp,
      Offset centre,
      double radius,
    ) {
      stamp(
        const Offset(1.25, 3.8),
        .5,
        Paint()
          ..color = const Color(0xb3884405)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.8),
      );
      stamp(
        const Offset(.72, 2.65),
        .15,
        Paint()..color = const Color(0xff934b08),
      );
      stamp(
        const Offset(.45, 1.1),
        .25,
        Paint()
          ..shader = const SweepGradient(
            colors: [
              Color(0xffca750e),
              Color(0xffffcf61),
              Color(0xffae5c07),
              Color(0xffda7d13),
              Color(0xffffe292),
              Color(0xfffff3b7),
              Color(0xffeb9a24),
              Color(0xffca750e),
            ],
          ).createShader(Rect.fromCircle(center: centre, radius: radius)),
      );
      stamp(
        const Offset(-.52, -1.22),
        .02,
        Paint()..color = const Color(0xfffff5c4),
      );
      final light = Offset(radius * .43, radius * .87);
      // Keep the bright die lip. A narrow amber shadow under its upper
      // edge gives both the C and the disc a recessed gold face.
      stamp(
        Offset.zero,
        -.8,
        _wash(centre - light, centre + light, const [
          0xffad5808,
          0xffd8891a,
          0xffffdf83,
        ]),
      );
      stamp(
        const Offset(.32, .82),
        -1.75,
        _wash(centre - light, centre + light, const [
          0xfff6b84c,
          0xffffdf83,
          0xffffe595,
          0xffffcc5a,
          0xfff9b23a,
        ]),
      );
    }

    strike(arc, Offset.zero, 47);
    paintInnerArc(
      canvas,
      track: track,
      strokeWidth: 23,
      start: .085,
      sweep: 4.55,
    );
    strike(disc, dot, 17.4);
    paintCoinShield(canvas, dot, 17.4);
    canvas.restore();
  }

  void _relief(Canvas canvas) {
    final strokes = Path();
    final dots = Path();
    double width;
    switch (scene) {
      case PocketScene.empty:
        _mint(canvas);
        return;
      case PocketScene.success:
        canvas.rotate(-.1);
        strokes
          ..moveTo(-15, -.5)
          ..lineTo(-5, 10)
          ..lineTo(16, -12);
        width = 8;
      case PocketScene.warning:
        canvas.rotate(-.1);
        strokes
          ..moveTo(0, -16)
          ..lineTo(0, 2);
        dots.addOval(Rect.fromCircle(center: const Offset(0, 14), radius: 4.8));
        width = 9;
      case PocketScene.reconnect:
        canvas.rotate(-.1);
        strokes
          ..moveTo(-19, -7)
          ..quadraticBezierTo(0, -24, 19, -7)
          ..moveTo(-11, 2)
          ..quadraticBezierTo(0, -8, 11, 2);
        dots.addOval(Rect.fromCircle(center: const Offset(0, 12), radius: 4.2));
        width = 5.8;
      case PocketScene.paper:
        return;
    }
    const unit = 1.0;
    void layer(double y, Paint paint) {
      final offset = Offset(0, y * unit);
      canvas.drawPath(dots.shift(offset), paint);
      canvas.drawPath(
        strokes.shift(offset),
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    layer(
      1.5,
      Paint()
        ..color = const Color(0xa07b3d00)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 1.6 * unit),
    );
    layer(1.8, Paint()..color = const Color(0xff8d3b03));
    layer(-.9, Paint()..color = const Color(0xfffff6cc));
    const centre = Offset.zero;
    final axis = Offset(5, 18) * unit;
    layer(
      0,
      _wash(centre - axis, centre + axis, const [
        0xfff8bc4c,
        0xffffe897,
        0xffffdc78,
        0xffffc453,
      ]),
    );
  }

  @override
  bool shouldRepaint(_PocketPainter oldDelegate) => scene != oldDelegate.scene;
}
