part of 'setup_art.dart';

// Save and restore use only decorative geometry. Record the unchanging pieces
// once in local coordinates so the moving cards, seams and glass stay sharp.
ui.Picture _keepsakePicture(void Function(Canvas) draw) {
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder, const Rect.fromLTWH(-150, -140, 300, 280));
  c.save();
  draw(c);
  c.restore();
  return recorder.endRecording();
}

Path _keepsakeBox(double x, double y, double w, double h, double radius) =>
    Path()..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(radius),
      ),
    );

Paint _keepsakeGold(double x, double y, double u, double v) =>
    _linear(x, y, u, v, const [
      Color(0xffed9003),
      Color(0xffffdc62),
      Color(0xfffff7b0),
      Color(0xffffbc2f),
      Color(0xffe77e05),
      Color(0xffffce51),
      Color(0xffffef9c),
      Color(0xfffcab1c),
    ]);

void _keepsakeLight(Canvas c, double q, {required bool restoring}) {
  final a = math.sin(q);
  final b = math.cos(q);
  final y = restoring ? 75.0 : 87.0;
  final radius = restoring ? 113.0 : 119.0;
  final opacity = restoring ? .66 - .1 * a : .9 - .09 * a;
  _glow(c, 0, y, radius, 20, const [
    Color(0x44153ebb),
    Color(0x205378de),
    Color(0x0090bcff),
  ], opacity);
  _glow(c, 3, y - 3, radius * .76, 10, const [
    Color(0x50132f9a),
    Color(0x243450cd),
    Color(0x007aa5ff),
  ], opacity);
  final offset = restoring ? 1.3 : 2.0;
  for (final (i, x, base, r) in const [
    (0, -114.0, -28.0, 6.0),
    (1, 103.0, -50.0, 5.0),
    (2, 119.0, 18.0, 3.0),
    (3, -103.0, 36.0, 2.9),
  ]) {
    final z = base + 6 * math.sin(q + 1.7 * i + offset);
    final pulse = math.cos(2 * q + 2 * i + offset);
    final alpha = .68 + .27 * pulse;
    _glint(
      c,
      x,
      z,
      r * (1 + .29 * pulse),
      i.isOdd ? const Color(0xffffaf17) : const Color(0xff5288ff),
      .18 + .19 * a,
      alpha,
    );
    c.drawCircle(
      Offset(x + (x < 0 ? -8 : 9), z + 11),
      .95 + .22 * b,
      _solid(
        i.isOdd ? const Color(0xff639bff) : const Color(0xffffbd25),
        alpha,
      ),
    );
  }
}

// Billfold. Shift successive silhouettes to give the pocket and cards depth.
void _billfoldLayer(
  Canvas c,
  Path path,
  Paint face,
  Paint edge,
  int depth, [
  double dx = 0,
]) {
  for (var j = depth; j > 0; j--) {
    c.save();
    c.translate(dx * j / depth, j.toDouble());
    c.drawPath(path, edge);
    c.restore();
  }
  c.drawPath(path, face);
}

void _billfoldSeam(Canvas c, Path outline, Color tint) {
  final dashes = Path();
  for (final metric in outline.computeMetrics()) {
    for (var d = 0.0; d < metric.length; d += 5.65) {
      dashes.addPath(metric.extractPath(d, d + 2.8), Offset.zero);
    }
  }
  c.drawPath(
    dashes.shift(const Offset(0, .83)),
    _stroke(_solid(const Color(0x2f001d91)), 1.47),
  );
  c.drawPath(dashes, _stroke(_solid(tint), 1.03));
}

final _billfoldCard = _keepsakeBox(-75, 0, 150, 86, 12);

final _billfoldBack = _keepsakePicture((c) {
  final body = _keepsakeBox(-94, -31, 183, 103, 21);
  _billfoldLayer(
    c,
    body,
    _linear(-95, -31, 66, 40, const [
      Color(0xff6bb2ff),
      Color(0xff1759eb),
      Color(0xff0b2784),
      Color(0xff092484),
    ]),
    _solid(const Color(0xff0d248f)),
    6,
    -2,
  );
  c.drawPath(body, _stroke(_solid(const Color(0xff2f67f1)), 1.4));
  c.drawPath(
    _keepsakeBox(-85, -23, 167, 80, 14),
    _linear(0, -24, 0, 32, const [
      Color(0xff1434b5),
      Color(0xff071954),
      Color(0xff1335b7),
    ]),
  );
  for (final (x, y, tilt, fill, edge) in [
    (-6.0, -48.0, -.06, _keepsakeGold(-73, 0, 79, 5), const Color(0xffda861a)),
    (
      2.0,
      -55.0,
      .072,
      _linear(-60, -8, 57, 31, const [
        Color(0xff7aceff),
        Color(0xff376bff),
        Color(0xff213dda),
        Color(0xff79ceff),
      ]),
      const Color(0xff1327b9),
    ),
  ]) {
    c.save();
    c.translate(x, y);
    c.rotate(tilt);
    _billfoldLayer(c, _billfoldCard, fill, _solid(edge), 3);
    c.drawPath(_billfoldCard, _stroke(_solid(const Color(0x95d4edff)), 1.15));
    c.restore();
  }
});

final _billfoldInsert = _keepsakePicture((c) {
  _billfoldLayer(
    c,
    _billfoldCard,
    _linear(-82, -9, 95, 51, const [
      Color(0xffcce8ff),
      Color(0xffffffff),
      Color(0xfff6fcff),
      Color(0xffeef6ff),
      Color(0xffb4ccff),
    ]),
    _solid(const Color(0xff87a6ed)),
    3,
  );
  c.drawPath(_billfoldCard, _stroke(_solid(const Color(0xffb1d2ff)), 1.15));
  c.clipPath(_billfoldCard);
  final fine = _stroke(
    _linear(-79, 0, 76, 0, const [
      Color(0xff77afff),
      Color(0xff3468ff),
      Color(0xffa3dcff),
      Color(0xff225fff),
      Color(0xff4488ff),
    ]),
    .5,
  );
  for (var n = 0; n < 26; n++) {
    final wave = Path()
      ..moveTo(-89, 22 + n * 1.7)
      ..cubicTo(-46, -9 + n * .77, 0, 65 - n * .57, 92, 3 + n * 1.8);
    c.drawPath(
      wave,
      n == 11 ? _stroke(_keepsakeGold(-61, 5, 66, 25), 1.9) : fine,
    );
  }
});

final _billfoldShine = Path()
  ..moveTo(-22, -15)
  ..lineTo(10, -15)
  ..lineTo(-18, 70)
  ..lineTo(-49, 70)
  ..close();

final _billfoldFront = _keepsakePicture((c) {
  final pocket = Path()
    ..moveTo(-93, -7)
    ..quadraticBezierTo(-93, -23, -75, -21)
    ..lineTo(-25, -14)
    ..quadraticBezierTo(-9, -12, 5, -15)
    ..lineTo(72, -25)
    ..quadraticBezierTo(93, -28, 93, -6)
    ..lineTo(93, 55)
    ..quadraticBezierTo(93, 74, 71, 74)
    ..lineTo(-72, 74)
    ..quadraticBezierTo(-93, 74, -93, 53)
    ..close();
  c.drawPath(
    pocket.shift(const Offset(0, -4)),
    _solid(const Color(0x321e3f8d)),
  );
  _billfoldLayer(
    c,
    pocket,
    _linear(-90, -35, 75, 82, const [
      Color(0xff5f9fff),
      Color(0xff2367f8),
      Color(0xff1c4ee8),
      Color(0xff0b38c3),
      Color(0xff1430b6),
    ]),
    _linear(-92, 1, 92, 1, const [
      Color(0xff1933a7),
      Color(0xff0b288b),
      Color(0xff0c289f),
      Color(0xff061d75),
    ]),
    5,
    -1.4,
  );
  c.drawPath(
    pocket,
    _stroke(
      _linear(0, -23, -9, 72, const [
        Color(0xffcaedff),
        Color(0xff427cff),
        Color(0xff365cf0),
      ]),
      1.5,
    ),
  );
  c.clipPath(pocket);
  final grain = Path();
  for (var i = 1; i < 880; i++) {
    final x = 178 * _seed(i) - 89, y = 96 * _seed(i + 909) - 32;
    grain
      ..moveTo(x, y)
      ..lineTo(x + .18 + _seed(i + 133) * .6, y - .16);
  }
  c.drawPath(grain, _stroke(_solid(const Color(0x41092a9e)), .56));
  c.drawPath(
    grain.shift(const Offset(0, -.6)),
    _stroke(_solid(const Color(0x3fe3f7ff)), .51),
  );
  final seam = Path()
    ..moveTo(-85, -6)
    ..quadraticBezierTo(-84, -15, -75, -14)
    ..lineTo(-22, -7)
    ..quadraticBezierTo(-6, -5, 7, -8)
    ..lineTo(71, -17)
    ..quadraticBezierTo(85, -20, 85, -5)
    ..lineTo(85, 53)
    ..quadraticBezierTo(85, 66, 71, 66)
    ..lineTo(-72, 66)
    ..quadraticBezierTo(-85, 66, -85, 53)
    ..close();
  _billfoldSeam(c, seam, const Color(0xdad3edff));
  for (var j = 0.0; j < 7; j++) {
    final wave = Path()
      ..moveTo(-103, 36 + 5 * j)
      ..cubicTo(-57, 90 - 3 * j, -9, -5 + j * 8, 35, 39 + 4 * j);
    c.drawPath(
      wave,
      j == 3
          ? _stroke(
              _linear(-85, 26, 33, 51, const [
                Color(0xfff3c359),
                Color(0xfffff4ae),
                Color(0xfffdac1b),
                Color(0x00ffd66c),
              ]),
              1.2,
            )
          : _stroke(
              _linear(-94, 53, 35, 39, const [
                Color(0xa4c1e6ff),
                Color(0xb087cbff),
                Color(0x0092d4ff),
              ]),
              .67,
            ),
    );
  }
});

final _billfoldClasp = _keepsakePicture((c) {
  _glow(c, 65, 36, 53, 30, const [
    Color(0xcb071f88),
    Color(0x68091681),
    Color(0x001a1990),
  ]);
  final strap = _keepsakeBox(30, 1, 70, 43, 19);
  _billfoldLayer(
    c,
    strap,
    _linear(48, -4, 67, 49, const [
      Color(0xff77baff),
      Color(0xff457dff),
      Color(0xff2255ed),
      Color(0xff2549cc),
    ]),
    _solid(const Color(0xff0b258e)),
    4,
  );
  c.drawPath(strap, _stroke(_solid(const Color(0xff6aabff)), 1.4));
  final seam = Path()
    ..moveTo(87, 7)
    ..lineTo(51, 7)
    ..arcToPoint(
      const Offset(51, 38),
      radius: const Radius.circular(15.5),
      clockwise: false,
    )
    ..lineTo(88, 38);
  _billfoldSeam(c, seam, const Color(0xcfd0edff));
  c.translate(51, 21);
  const r = 12.4;
  final rim = _keepsakeGold(-r, 0, r, 0);
  for (var y = 3.0; y > 0; y--) {
    c.drawCircle(Offset(0, y), r, rim);
  }
  c.drawCircle(Offset.zero, r, _keepsakeGold(-r, -r, r, r));
  c.drawCircle(
    Offset.zero,
    r * .88,
    _linear(-4, -r, 3, r, const [
      Color(0xfffff8b0),
      Color(0xffffcf4c),
      Color(0xffffae0d),
      Color(0xffffc548),
    ]),
  );
  c.drawCircle(
    Offset.zero,
    r * .68,
    _linear(-r, -r, r, r, const [
      Color(0xfffff9af),
      Color(0xffffef80),
      Color(0xffffa219),
      Color(0xffffbb13),
    ]),
  );
  c.drawArc(
    Rect.fromCircle(center: Offset.zero, radius: r * .9),
    3.16,
    2.06,
    false,
    _stroke(_solid(const Color(0xfffffdda)), 1),
  );
});

void _paintBillfold(Canvas c, double p) {
  final q = (p % 1) * 2 * math.pi;
  final a = math.sin(q), b = math.cos(q);
  final slide = math.sin(q + .34);
  _keepsakeLight(c, q, restoring: false);
  c.save();
  c.translate(0, -4 + 2 * math.cos(2 * q));
  _affine(c, 1, .066 - .03 * b, -.036, 1);
  c.drawPicture(_billfoldBack);
  c.save();
  c.translate(-5 + 6 * a, -67 + 19 * slide);
  c.rotate(-.135 + .13 * slide);
  c.drawPicture(_billfoldInsert);
  c.clipPath(_billfoldCard);
  c.translate(45 * b, 0);
  c.drawPath(_billfoldShine, _solid(const Color(0x69ffffff)));
  c.restore();
  c.drawPicture(_billfoldFront);
  c.translate(0, -1.5 * (1 - slide));
  c.drawPicture(_billfoldClasp);
  _glint(
    c,
    52 + 9 * b,
    15 + 3 * a,
    3 + 1.3 * math.sin(q - .45),
    const Color(0xffffdd73),
    .18,
  );
  c.restore();
}

// Keyway. Draw the right half of each ring again over the key. The key can
// then travel through the openings while the glass catches the moving light.
final _keywayGate = _keepsakeBox(-46, -46, 92, 92, 23)
  ..addOval(Rect.fromCircle(center: Offset.zero, radius: 29))
  ..fillType = PathFillType.evenOdd;

final _keywayCrystal = _keepsakePicture((c) {
  final side = _linear(-42, -40, 23, 55, const [
    Color(0xff7cd4ff),
    Color(0xff386cff),
    Color(0xff1649d0),
    Color(0xff2960fa),
    Color(0xff8dd6ff),
    Color(0xff1946d6),
  ]);
  final facet = _stroke(_solid(const Color(0x83d7f7ff)), 1.1);
  for (var j = 0; j < 14; j++) {
    c.save();
    c.translate(-14.0 + j, (14 - j) * .37);
    c.drawPath(_keywayGate, side);
    if (j == 0 || j == 4 || j == 11) c.drawPath(_keywayGate, facet);
    c.restore();
  }
  c.drawPath(
    _keywayGate,
    _linear(-43, -47, 42, 45, const [
      Color(0xffe2f8ff),
      Color(0xff95c8ff),
      Color(0xff3b68f3),
      Color(0xff68b4ff),
      Color(0xffe1faff),
      Color(0xff6699ff),
      Color(0xff2855e7),
    ]),
  );
  c.drawPath(
    _keywayGate,
    _stroke(
      _linear(-33, -44, 16, 48, const [
        Color(0xffffffff),
        Color(0xff85cdff),
        Color(0xfff2feff),
        Color(0xff75aaff),
      ]),
      1.45,
    ),
  );
  c.clipPath(_keywayGate);
  c.drawPath(
    _keepsakeBox(-41, -41, 82, 82, 19),
    _stroke(_solid(const Color(0xa0ffffff)), 1.3),
  );
  c.drawCircle(Offset.zero, 32, _stroke(_keepsakeGold(-19, -24, 26, 37), 2.1));
});

final _keywayReflection = _keepsakePicture((c) {
  final band = Path()
    ..moveTo(-47, -48)
    ..lineTo(49, 8)
    ..lineTo(49, 26)
    ..lineTo(-47, -30)
    ..close();
  final edge = Path()
    ..moveTo(-47, -24)
    ..lineTo(49, 32)
    ..lineTo(49, 34)
    ..lineTo(-47, -22)
    ..close();
  c.drawPath(band, _solid(const Color(0x60ffffff)));
  c.drawPath(edge, _solid(const Color(0x95ffffff)));
});

void _keywayGates(Canvas c, double q, bool front) {
  final phase = 3 * math.sin(q);
  for (var i = 0; i < 2; i++) {
    c.save();
    c.translate((i == 0 ? 16.0 : 60.0) + phase, 0);
    _affine(c, .54, .37, 0, 1);
    if (front) c.clipRect(const Rect.fromLTWH(0, -51, 58, 102));
    c.drawPicture(_keywayCrystal);
    c.clipPath(_keywayGate);
    c.translate(0, 8 * math.sin(q + i));
    c.drawPicture(_keywayReflection);
    c.restore();
  }
}

final _keywayBow = Path()
  ..moveTo(-31, -10)
  ..lineTo(79, -10)
  ..quadraticBezierTo(83, -10, 83, -6)
  ..lineTo(83, 4)
  ..lineTo(79, 8)
  ..lineTo(77, 8)
  ..lineTo(77, 22)
  ..quadraticBezierTo(77, 26, 73, 26)
  ..lineTo(68, 26)
  ..quadraticBezierTo(65, 26, 65, 22)
  ..lineTo(65, 15)
  ..lineTo(58, 15)
  ..lineTo(58, 20)
  ..quadraticBezierTo(58, 23, 56, 23)
  ..lineTo(50, 23)
  ..quadraticBezierTo(47, 23, 47, 20)
  ..lineTo(47, 10)
  ..lineTo(-31, 10)
  ..arcToPoint(
    const Offset(-31, -10),
    radius: const Radius.circular(34),
    largeArc: true,
  )
  ..close()
  ..addOval(Rect.fromCircle(center: const Offset(-63.5, 0), radius: 18.5))
  ..fillType = PathFillType.evenOdd;

final _keywayMetal = _keepsakeGold(-99, -11, 92, -7);

final _keywayFace = _keepsakePicture((c) {
  c.drawPath(
    _keywayBow,
    _linear(-38, -29, 10, 37, const [
      Color(0xfffff5aa),
      Color(0xffffce44),
      Color(0xffff990f),
      Color(0xffffd368),
      Color(0xfffffbbe),
      Color(0xffffaa17),
      Color(0xffed8700),
    ]),
  );
  c.drawPath(_keywayBow, _stroke(_solid(const Color(0xffffec8d)), 1.03));
  const center = Offset(-63.5, 0);
  c.drawCircle(center, 26, _stroke(_solid(const Color(0x6cb96207)), 5));
  c.drawCircle(center, 26, _stroke(_keepsakeGold(-84, -23, -38, 26), 4));
  c.drawLine(
    const Offset(-35, -3),
    const Offset(76, -3),
    _stroke(_solid(const Color(0xffffe899)), 4.5),
  );
  c.drawLine(
    const Offset(-35, -4),
    const Offset(76, -4),
    _stroke(
      _linear(-35, 0, 75, 0, const [
        Color(0xffe08603),
        Color(0xffc25d04),
        Color(0xffffb71a),
        Color(0xffcd6e0d),
      ]),
      2.85,
    ),
  );
  c.drawLine(
    const Offset(-27, 6),
    const Offset(77, 6),
    _stroke(_solid(const Color(0xfffff2a6)), 1.1),
  );
  final collar = _keepsakeBox(-33, -14, 10, 28, 4);
  c.drawPath(
    collar,
    _linear(-34, 0, -22, 0, const [
      Color(0xffc16f01),
      Color(0xfffff1a4),
      Color(0xffffce34),
      Color(0xffc36b05),
    ]),
  );
  c.drawPath(collar, _stroke(_solid(const Color(0xffdb830a)), .64));
});

void _paintKeyway(Canvas c, double p) {
  final q = (p % 1) * 2 * math.pi;
  final a = math.sin(q), b = math.cos(q);
  _keepsakeLight(c, q, restoring: true);
  c.save();
  c.translate(-4, 0);
  c.rotate(-.293 + .043 * a);
  _keywayGates(c, q, false);
  c.save();
  c.translate(3 + 15 * math.sin(q + .4), 0);
  final angle = .88 * math.sin(q - .71);
  final tilt = .36 * math.sin(angle), scale = math.cos(angle);
  for (var side = -6; side <= 6; side++) {
    c.save();
    c.translate(-side * .47, side * .8);
    _affine(c, 1, 0, tilt, scale);
    if (side == 6) {
      c.drawPicture(_keywayFace);
      _glint(
        c,
        -78 + 7 * a,
        -23 + 5 * b,
        4.2 + 1.1 * a,
        const Color(0xffffcf4b),
        .19,
      );
    } else {
      c.drawPath(_keywayBow, _keywayMetal);
      if (side == -6) {
        c.drawPath(_keywayBow, _stroke(_solid(const Color(0xffc37819)), 1.03));
      }
    }
    c.restore();
  }
  c.restore();
  _keywayGates(c, q, true);
  _glint(c, 68, -37, 4 + 1.3 * a, const Color(0xff77b9ff), .16);
  c.restore();
}
