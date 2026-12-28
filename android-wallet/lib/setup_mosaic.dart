part of 'setup_art.dart';

/// Gold Mosaic. Each row is slightly behind the previous one, so a single
/// highlight travels across all 24 tiles. The pattern uses only the clock.
void _paintMosaic(Canvas c, double p) {
  final q = (p % 1.0) * 2 * math.pi;
  c.save();
  _glow(c, 0, 4, 142, 119, const [
    Color(0x82a0caff),
    Color(0x56c8e8ff),
    Color(0x00e7faff),
  ]);
  _glow(c, 0, 108, 87 + 7 * math.cos(q), 10, const [
    Color(0x39467ceb),
    Color(0x196d9dfa),
    Color(0x00aacdff),
  ]);
  _mosaicFlecks(c, q);

  c.translate(0, -4 + 2 * math.sin(q));
  c.rotate(-.13 + .065 * math.cos(q));
  final tile = _MosaicTile(c);
  for (var row = 0; row < 4; row++) {
    for (var column = 0; column < 6; column++) {
      final x = column - 2.5, y = row - 1.5;
      final a = q - .88 * x - .39 * y;
      final s = math.sin(a), t = math.cos(a);
      final crest = (1 + t) * .5;
      final lift = crest * crest * crest * crest * crest;
      final tilt = (1 + math.cos(a + 1.1)) * .5;
      final turn = tilt * tilt * tilt * tilt;
      c.save();
      c.translate(x * 32.7 + y * 7 + 3 * s, y * 31.5 + 6 * s - 9 * lift + 1);
      _affine(c, .99, .11 * t, .18 + .13 * s, .89 - .70 * turn);
      if (lift > .001) {
        _glow(c, 0, 0, 25, 30, const [
          Color(0xb3ffbc25),
          Color(0x00ffe698),
        ], lift);
      }

      final gold = ((t - .64) / .32).clamp(0.0, 1.0);
      final ice = (column + row * 2) % 5 == 3
          ? 1.0
          : ((math.cos(a - 1.4) - .48) / .39).clamp(0.0, 1.0);
      final shine = 19 * 1.32 * s;
      if (gold < 1 && ice < 1) tile.draw(_MosaicTile.blue, shine, 1);
      if (gold < 1 && ice > 0) tile.draw(_MosaicTile.ice, shine, ice);
      if (gold > 0) tile.draw(_MosaicTile.gold, shine, gold);
      if (lift > .7) {
        _glint(
          c,
          -9,
          -11,
          7 * ((lift - .7) / .3).clamp(0.0, 1.0),
          const Color(0xffffbc20),
          .25 * s,
        );
      }
      c.restore();
    }
  }
  c.restore();
}

class _MosaicGlass {
  _MosaicGlass(List<Color> lip, List<Color> edge, List<Color> surface)
    : side = _linear(-15, 0, 15, 0, lip).shader!,
      rim = _linear(-14, -14, 12, 17, edge).shader!,
      face = _linear(-14, -14, 12, 17, surface).shader!;

  final ui.Shader side, rim, face;
}

/// Share the geometry and shaders across tiles, using two brushes per frame.
/// A translating reflection moves independently of the bevel on each face.
class _MosaicTile {
  _MosaicTile(this.c);

  final Canvas c;
  final _fill = Paint();
  final _pen = _stroke(Paint(), 1);

  static final blue = _MosaicGlass(
    const [
      Color(0xff0835c4),
      Color(0xff558dff),
      Color(0xff204cf3),
      Color(0xff0b299d),
      Color(0xff5ac0ff),
    ],
    const [
      Color(0xff7ec3ff),
      Color(0xffedfaff),
      Color(0xff528dff),
      Color(0xff1036c0),
    ],
    const [
      Color(0xffa4e6ff),
      Color(0xff4f9fff),
      Color(0xff2867ff),
      Color(0xff183fd4),
      Color(0xff2977fa),
    ],
  );
  static final ice = _MosaicGlass(
    const [
      Color(0xff94bcff),
      Color(0xfffaffff),
      Color(0xffbadbff),
      Color(0xff769af0),
      Color(0xffb5deff),
    ],
    const [
      Color(0xffffffff),
      Color(0xffc8e2ff),
      Color(0xfffaffff),
      Color(0xffa8c4ff),
    ],
    const [
      Color(0xfffbffff),
      Color(0xffeef8ff),
      Color(0xffdaeaff),
      Color(0xffc6ddff),
      Color(0xfff7fdff),
    ],
  );
  static final gold = _MosaicGlass(
    const [
      Color(0xffcf7200),
      Color(0xffffe287),
      Color(0xffffa116),
      Color(0xffac4902),
      Color(0xffffdb6b),
    ],
    const [
      Color(0xffffeea9),
      Color(0xffffb027),
      Color(0xfffffbde),
      Color(0xffffb219),
    ],
    const [
      Color(0xfffff6bd),
      Color(0xffffcd40),
      Color(0xffffac0b),
      Color(0xffff9808),
      Color(0xffffcf53),
    ],
  );

  static const _outer = RRect.fromLTRBXY(-14.25, -14.25, 14.25, 14.25, 6, 6);
  static const _face = RRect.fromLTRBXY(-12.9, -12.9, 12.9, 12.9, 5, 5);
  static final _sides = [
    for (var j = 4; j >= 1; j--) _outer.shift(Offset(.22 * j, j.toDouble())),
  ];
  static final _gloss = Path()
    ..moveTo(-15, -15)
    ..lineTo(15, -15)
    ..lineTo(15, -9)
    ..quadraticBezierTo(4, -9, -15, 9)
    ..close();
  static final _bottom = Path()
    ..moveTo(-7, 12)
    ..lineTo(5, 12)
    ..quadraticBezierTo(12, 12, 12, 5);
  static final _top = Path()
    ..moveTo(-12, -6)
    ..quadraticBezierTo(-12, -12, -6, -12)
    ..lineTo(3, -12);
  static final _reflection = _linear(-2, -14, 3, 1, const [
    Color(0x00ffffff),
    Color(0x58ffffff),
  ]).shader!;
  static final _flash = _linear(-9, 0, 6, 6, const [
    Color(0x00ffffff),
    Color(0x65ffffff),
    Color(0x00ffffff),
  ]).shader!;
  static final _lowerEdge = _linear(-14, -14, 12, 17, const [
    Color(0x00ffffff),
    Color(0x45ffffff),
    Color(0xf0ffffff),
  ]).shader!;
  static final _upperEdge = _linear(-12, 0, 3, 0, const [
    Color(0x20ffffff),
    Color(0xffffffff),
    Color(0x1effffff),
  ]).shader!;

  void draw(_MosaicGlass glass, double shine, double opacity) {
    final tint = const Color(0xffffffff).withValues(alpha: opacity);
    _fill
      ..color = tint
      ..shader = glass.side;
    for (final side in _sides) {
      c.drawRRect(side, _fill);
    }
    c.drawRRect(_outer, _fill..shader = glass.rim);
    c.drawRRect(
      _outer,
      _pen
        ..shader = null
        ..color = const Color(0xfff6ffff).withValues(alpha: 199 / 255 * opacity)
        ..strokeWidth = .5,
    );
    c.drawRRect(_face, _fill..shader = glass.face);
    c.save();
    c.clipRRect(_face);
    c.drawPath(_gloss, _fill..shader = _reflection);
    c.save();
    c.translate(shine, 0);
    c.drawRect(Rect.fromLTWH(-14 - shine, -14, 28, 28), _fill..shader = _flash);
    c.restore();
    c.drawPath(
      _bottom,
      _pen
        ..color = tint
        ..strokeWidth = .85
        ..shader = _lowerEdge,
    );
    c.restore();
    c.drawPath(
      _top,
      _pen
        ..strokeWidth = 1.35
        ..shader = _upperEdge,
    );
  }
}

void _mosaicFlecks(Canvas c, double q) {
  for (var j = 0; j < 18; j++) {
    final a = 2 * math.pi * j / 18 + .07 * math.sin(q + j);
    final x = (109 + 19 * _seed(j)) * math.cos(a);
    final y = (91 + 19 * _seed(2 * j + 3)) * math.sin(a);
    if (x.abs() > 60 && y.abs() < 58) continue;
    if (j % 5 == 3) {
      final angle = 2 * q + j;
      final f = .5 + .5 * math.cos(angle);
      _glint(
        c,
        x,
        y,
        5 * (.12 + .88 * f * f),
        const Color(0xffffb32a),
        .28 * math.sin(angle),
      );
      continue;
    }
    final pulse = .5 + .5 * math.sin(2 * q + 2.4 * j);
    final r = (1 + 2.5 * _seed(13 * j)) * (.42 + .6 * pulse);
    c.save();
    c.translate(x, y);
    c.scale(r);
    c.drawCircle(Offset.zero, 1, _mosaicBeads[j % 3]);
    c.rotate(-.5 + .12 * math.sin(q));
    c.drawOval(const Rect.fromLTRB(-.58, -.875, .28, -.565), _mosaicShine);
    c.drawPath(_mosaicRight, _mosaicRightLight);
    c.drawPath(_mosaicLeft, _mosaicLeftLight);
    c.drawCircle(const Offset(-.4, -.6), .064, _mosaicPinpoint);
    c.restore();
  }
}

final _mosaicRight = Path()
  ..moveTo(.32, -.78)
  ..quadraticBezierTo(.87, -.53, .85, .18);
final _mosaicLeft = Path()
  ..moveTo(-.8, .35)
  ..quadraticBezierTo(-.57, .97, .37, .8);
final _mosaicRightLight = _stroke(
  _linear(0, -.78, 0, .16, const [
    Color(0x00ffffff),
    Color(0xa5ffffff),
    Color(0x00ffffff),
  ]),
  .04,
);
final _mosaicLeftLight = _stroke(
  _linear(-.82, .4, .4, .8, const [
    Color(0x00ffffff),
    Color(0xa9ffffff),
    Color(0x00ffffff),
  ]),
  .065,
);
final _mosaicPinpoint = _solid(const Color(0xa3ffffff));
final _mosaicShine = _linear(-.15, -.9, -.15, -.56, const [
  Color(0xecffffff),
  Color(0x00ffffff),
]);
final _mosaicBeads = [
  for (final colors in const [
    [
      Color(0xfffffde1),
      Color(0xffffdc69),
      Color(0xffffb42d),
      Color(0xfff88700),
      Color(0xffffd546),
      Color(0xffad590e),
    ],
    [
      Color(0xfff2fbff),
      Color(0xff66bcff),
      Color(0xff2466ff),
      Color(0xff0932d2),
      Color(0xff4395ff),
      Color(0xff0738a6),
    ],
    [
      Color(0xffffffff),
      Color(0xffffffff),
      Color(0xffeef7ff),
      Color(0xffabc6ff),
      Color(0xffaad1ff),
      Color(0xff568af9),
    ],
  ])
    Paint()
      ..shader = ui.Gradient.radial(
        const Offset(-.12, -.18),
        1.18,
        colors,
        const [0, .21, .56, .78, .951, 1],
        TileMode.clamp,
        null,
        const Offset(-.37, -.49),
        .02,
      ),
];
