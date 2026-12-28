import 'dart:math' as math;
import 'dart:ui';

/// Draws one frame of the 2.6 s Send orbit. The caller owns the clock and
/// supplies phase .25 for a still frame when motion is reduced.
void paintSendOrbit(
  Canvas canvas,
  Size size,
  double phase, {
  required bool checking,
}) {
  if (size.isEmpty || !size.isFinite || !phase.isFinite) return;
  final scale = math.min(size.width / 240, size.height / 179);
  canvas.save();
  canvas.translate(size.width / 2, size.height / 2);
  canvas.scale(scale);
  _Orbit(canvas).draw(phase % 1, checking);
  canvas.restore();
}

const _turn = math.pi * 2;

Paint _solid(int argb, [double width = 0]) {
  final paint = Paint()..color = Color(argb);
  if (width > 0) {
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = width;
  }
  return paint;
}

Paint _gradient(
  double x,
  double y,
  double x2,
  double y2,
  List<int> colors, [
  double width = 0,
]) => _solid(0xffffffff, width)
  ..shader = Gradient.linear(
    Offset(x, y),
    Offset(x2, y2),
    colors.map(Color.new).toList(growable: false),
    List.generate(
      colors.length,
      (i) => i / (colors.length - 1),
      growable: false,
    ),
  );

class _Orbit {
  _Orbit(this.c);
  final Canvas c;
  final Paint _trail = _solid(0xff2545eb, 1);

  // The same shapes and metal finishes are reused across frames. Their
  // coordinates are local to the object, so the light rotates with it.
  static final _shadow = Paint()
    ..shader = Gradient.radial(
      Offset.zero,
      1,
      const [Color(0x2e2848b6), Color(0x192848b6), Color(0x002848b6)],
      const [0, .5, 1],
    );
  static final _spark = Path()
    ..moveTo(0, -12)
    ..quadraticBezierTo(1, -1, 10, 0)
    ..quadraticBezierTo(1, 1, 0, 12)
    ..quadraticBezierTo(-1, 1, -10, 0)
    ..quadraticBezierTo(-1, -1, 0, -12)
    ..close();
  static final _amber = _solid(0xffffb339);
  static final _blue = _solid(0xff5272fd);
  static final _sky = _solid(0xff629bff);
  static final _shine = _gradient(-.35, 0, .35, 0, [
    0x00ffffff,
    0x29ffffff,
    0x8affffff,
    0x12ffffff,
    0x00ffffff,
  ]);
  static final _satelliteEdge = _solid(0xeeffffff);
  static final _satellite = _gradient(0, -1, 0, 1, [
    0xff9ed7ff,
    0xff2c58fa,
    0xff1333b4,
  ]);
  static final _jewelEdge = _solid(0xff994913);
  static final _jewelRim = _gradient(0, -20, 0, 20, [
    0xfffffcbd,
    0xffffca5b,
    0xffde7115,
    0xfffff9ac,
  ]);
  static final _jewelFace = Paint()
    ..shader = Gradient.radial(
      const Offset(-8, -12),
      32,
      const [
        Color(0xfffff7ba),
        Color(0xffffc33f),
        Color(0xffffa21f),
        Color(0xffe16a05),
      ],
      const [0, 1 / 3, 2 / 3, 1],
    );
  static final _jewelHighlight = _solid(0xddfff9de, 2);

  void draw(double phase, bool checking) {
    final q = phase * _turn;
    final wave = math.sin(q);
    c.save();
    c.translate(0, 83);
    c.scale(78 + 7 * wave, 10);
    c.drawCircle(Offset.zero, 1, _shadow);
    c.restore();

    c.translate(0, -4 + 5 * wave);
    final tilt = checking ? .33 * wave - .19 : -.33 + .17 * wave;
    final otherTilt = .74 + .15 * math.cos(q);
    // Split at the horizontal axis of each tilted ellipse so its satellites
    // and their trails pass behind the centre and reappear in front of it.
    _band(false, phase + .14, 107, 35, tilt, 1.12, const Color(0xff2545eb));
    if (checking) {
      _shield(phase);
    } else {
      _band(false, .3 - phase, 91, 40, otherTilt, .63, const Color(0xff46a5f8));
      _enamel(q);
      _band(true, .3 - phase, 91, 40, otherTilt, .63, const Color(0xff6497ff));
    }
    _band(true, phase + .14, 107, 35, tilt, 1.12, const Color(0xff2545eb));
    _wink(-85, -54, phase * 2, 11, _amber);
    _wink(76, 52, phase * 2 + .4, 7, _blue);
    _wink(65, -68, phase * 2 + .17, 7, _sky);
  }

  void _wink(double x, double y, double phase, double radius, Paint paint) {
    final p = phase % 1;
    final t = math.sin(p * math.pi);
    final r = radius * t * t * t * t * t;
    if (r < .2) return;
    c.save();
    c.translate(x, y);
    c.rotate(p * .56 - .28);
    c.scale(r / 10);
    c.drawPath(_spark, paint);
    c.restore();
  }

  void _glint(Path shape, double phase, double width, double height) {
    final x = ((phase % 1) * 2 - 1) * width * 1.6;
    if (x.abs() > width * 1.36 + height * .35) return;
    c.save();
    c.clipPath(shape);
    c.skew(-.35, 0);
    c.translate(x, 0);
    c.scale(width, height);
    c.drawRect(const Rect.fromLTRB(-.36, -1, .36, 1), _shine);
    c.restore();
  }

  void _arc(double y, double r, double start, double end, Paint paint) {
    c.drawArc(
      Rect.fromLTRB(-r, y - r, r, y + r),
      start,
      end - start,
      false,
      paint,
    );
  }

  void _band(
    bool front,
    double phase,
    double rx,
    double ry,
    double tilt,
    double scale,
    Color color,
  ) {
    c.save();
    c.rotate(tilt);
    final start = front ? 0.0 : math.pi;
    final end = start + math.pi;
    final oval = Rect.fromLTRB(-rx, -ry, rx, ry);
    c.drawArc(
      oval,
      start,
      math.pi,
      false,
      _trail
        ..color = const Color(0x586988f8)
        ..strokeWidth = 1.55 * scale,
    );
    c.drawArc(
      Rect.fromLTRB(-rx - 6, -ry - 2, rx + 6, ry + 2),
      start,
      math.pi,
      false,
      _trail
        ..color = const Color(0x3875abff)
        ..strokeWidth = .9 * scale,
    );
    for (int i = 0; i < 28; i++) {
      final u = (phase * _turn - i * .046) % _turn;
      if (u < start || u >= end) continue;
      final z = 1 - i / 28;
      final a = math.max(start, u - .056);
      c.drawArc(
        oval,
        a,
        math.min(end, u + .008) - a,
        false,
        _trail
          ..color = color.withValues(alpha: z * z * .925)
          ..strokeWidth = (2.3 + 2.5 * z) * scale,
      );
    }
    for (int j = 0; j < 2; j++) {
      final angle = ((phase + j * .5) % 1) * _turn;
      if (angle < start || angle >= end) continue;
      final r = scale * (j == 0 ? 8 : 5);
      c.save();
      c.translate(math.cos(angle) * rx, math.sin(angle) * ry);
      c.drawCircle(Offset.zero, r + 1, _satelliteEdge);
      if (j == 0) {
        c.scale(r / 20);
        c.drawCircle(const Offset(0, 1), 20.3, _jewelEdge);
        c.drawCircle(Offset.zero, 20, _jewelRim);
        c.drawCircle(Offset.zero, 18.7, _jewelFace);
        _arc(0, 17, 3.76, 4.85, _jewelHighlight);
      } else {
        c.scale(r);
        c.drawCircle(Offset.zero, 1, _satellite);
      }
      c.restore();
    }
    c.restore();
  }

  static final _depth = _gradient(-42, -26, 32, 50, [
    0xff091454,
    0xff1337b7,
    0xff09247e,
    0xff0d226a,
  ], 30);
  static final _rim = _gradient(0, -65, 0, 60, [
    0xffa3d3ff,
    0xff1542de,
    0xff0a37d4,
    0xff729aff,
  ], 30);
  static final _bevel = _gradient(-46, -49, 19, 46, [
    0xff408cff,
    0xff1636cf,
    0xff2227ca,
    0xff1543f0,
    0xff4989ff,
  ], 27);
  static final _face = _gradient(-26, -60, 15, 62, [
    0xff599bff,
    0xff2859ff,
    0xff1a2cd0,
    0xff1747ed,
    0xff357aff,
  ], 23);
  static final _outer = _solid(0xab99d9ff, 1.6);
  static final _inner = _solid(0xa80b1ea8, 2.6);

  void _enamel(double q) {
    c.save();
    c.translate(0, -1);
    c.rotate(-.23 + .14 * math.sin(q));
    final gap = 4.49 - .23 * math.sin(q + .6);
    _arc(5.5, 44, .105, gap, _depth);
    _arc(0, 44, .105, gap, _rim);
    _arc(.3, 44, .105, gap, _bevel);
    _arc(-.4, 44, .105, gap, _face);
    _arc(0, 57, 3.03, 4.58, _outer);
    _arc(0, 31.5, 1.28, 3.1, _inner);
    c.translate(20 + 7 * math.sin(q), -15 - 6 * math.cos(q));
    c.rotate(-.16);
    c.scale(30 / 50);
    _brass(.36 + .68 * math.sin(q - .32), q + .28);
    c.restore();
  }

  static final _edge = _gradient(0, -50, 0, 50, [
    0xff965017,
    0xffffb721,
    0xffffe795,
    0xffa75200,
    0xffffe387,
    0xffd27203,
    0xff963d06,
  ]);
  static final _coin = _gradient(-20, -45, 28, 45, [
    0xfffff3ae,
    0xfffffcce,
    0xffee920e,
    0xffffe885,
    0xffbe5d01,
    0xfffff195,
  ]);
  static final _edgeLine = _solid(0xffd77d10, .9);
  static final _innerRim = _gradient(-20, -45, 26, 45, [
    0xffbb5500,
    0xffed9017,
    0xffffdf79,
    0xffffb019,
    0xffffdd73,
  ]);
  static final _faceLine = _solid(0xffffe99f, 1);
  static final _dots = _solid(0x99a85906);
  static final _dotsPath = _beading();
  static Path _beading() {
    final path = Path();
    for (int i = 0; i < 36; i++) {
      final a = i * _turn / 36;
      final centre = Offset(39 * math.cos(a), 39 * math.sin(a));
      path.addOval(Rect.fromCircle(center: centre, radius: .83));
    }
    return path;
  }

  static final _coinClip = Path()
    ..addOval(const Rect.fromLTRB(-50, -50, 50, 50));
  static final _markLight = _solid(0xfffff8b1, 11.5);
  static final _dotLight = _solid(0xfffff8b1);
  static const _bronze = [0xff8a3704, 0xffed8b02, 0xffae4e04];
  static final _mark = _gradient(0, -25, 0, 25, _bronze, 11.5);
  static final _dot = _gradient(0, -25, 0, 25, _bronze);

  void _brass(double tilt, double shine) {
    final width = math.cos(tilt).abs() * 50;
    final depth = 13 * math.sin(tilt);
    // Viewed edge-on the side is the extrusion between two equal ellipses.
    c.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(
          -width - depth.abs() / 2,
          -50,
          width + depth.abs() / 2,
          50,
        ),
        Radius.elliptical(width, 50),
      ),
      _edge,
    );
    c.translate(depth / 2, 0);
    c.scale(width / 50, 1);
    c.drawCircle(Offset.zero, 50, _coin);
    c.drawCircle(Offset.zero, 50, _edgeLine);
    c.drawCircle(Offset.zero, 45, _innerRim);
    final metal = Paint()
      ..shader = Gradient.radial(
        Offset(-24 + math.sin(shine) * 11, -34),
        90,
        const [
          Color(0xfffff6ae),
          Color(0xffffd257),
          Color(0xffffa51b),
          Color(0xfff2820a),
        ],
        const [0, 1 / 3, 2 / 3, 1],
      );
    c.drawCircle(Offset.zero, 42, metal);
    c.drawCircle(Offset.zero, 42, _faceLine);
    c.drawPath(_dotsPath, _dots);
    _arc(1.6, 20, .075, 4.63, _markLight);
    c.drawCircle(const Offset(7.8, -4.4), 9.7, _dotLight);
    _arc(0, 20, .075, 4.63, _mark);
    c.drawCircle(const Offset(7.8, -6), 9.7, _dot);
    _glint(_coinClip, shine / _turn, 64, 55);
  }

  static final _outline = Path()
    ..moveTo(0, -63)
    ..cubicTo(10, -63, 20, -50, 48, -45)
    ..quadraticBezierTo(57, -43, 57, -33)
    ..lineTo(55, 2)
    ..cubicTo(53, 28, 27, 51, 4, 63)
    ..quadraticBezierTo(0, 65, -4, 63)
    ..cubicTo(-27, 51, -53, 30, -55, 2)
    ..lineTo(-57, -33)
    ..quadraticBezierTo(-57, -43, -48, -45)
    ..cubicTo(-20, -50, -10, -63, 0, -63)
    ..close();
  static final _lock = Path()
    ..moveTo(-7, 1)
    ..arcToPoint(
      const Offset(7, 1),
      radius: const Radius.circular(14),
      largeArc: true,
    )
    ..lineTo(11, 19)
    ..quadraticBezierTo(12, 23, 7, 23)
    ..lineTo(-7, 23)
    ..quadraticBezierTo(-12, 23, -11, 19)
    ..close();
  static final _shieldSide = _gradient(0, -62, 0, 65, [
    0xff1832a8,
    0xff5699ff,
    0xff1529a5,
    0xff081474,
  ]);
  static final _shieldEdge = _gradient(-45, -56, 42, 54, [
    0xffa8dfff,
    0xff538fff,
    0xff183bda,
    0xff769fff,
  ]);
  static final _shieldBase = _solid(0xff1533d6, 1.1);
  static final _shieldFace = _gradient(-20, -56, 24, 61, [
    0xff214cfa,
    0xff418aff,
    0xff2447f1,
    0xff1129be,
    0xff143cda,
  ]);
  static final _shieldLine = _solid(0xffc7e7ff, 1.5);
  static final _shieldInset = _solid(0x80a8dcff, 1.15);
  static final _lockShadow = _solid(0xff0e28a3);
  static final _lockFace = _gradient(-15, -19, 14, 25, [
    0xfffff4a1,
    0xffffd669,
    0xfffc9809,
  ]);

  void _shield(double phase) {
    final q = phase * _turn;
    c.save();
    c.translate(0, -5);
    c.rotate(-.08 + .09 * math.sin(q));
    c.scale(.93 + .07 * math.cos(q), 1);
    for (int i = 6; i > 0; i--) {
      c.save();
      c.translate(-i * .85, i.toDouble());
      c.drawPath(_outline, _shieldSide);
      c.restore();
    }
    c.drawPath(_outline, _shieldEdge);
    c.drawPath(_outline, _shieldBase);
    c.save();
    c.scale(.92);
    c.drawPath(_outline, _shieldFace);
    c.drawPath(_outline, _shieldLine);
    c.restore();
    c.save();
    c.scale(.81);
    c.drawPath(_outline, _shieldInset);
    c.restore();
    _glint(_outline, phase, 82, 72);
    c.translate(0, -1);
    c.drawPath(_lock, _lockShadow);
    c.translate(0, -3);
    c.drawPath(_lock, _lockFace);
    c.restore();
  }
}
