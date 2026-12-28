part of 'transfer_art.dart';

// Orbit uses the QR card's centre as its origin. All geometry here is
// decorative. It is painted underneath the opaque, separately rendered card.
void _paintOrbit(Canvas c, double p, double entry) {
  final q = p * _tau;
  final open = _lift(entry, .01, .96);
  _glow(c, 198, 334, 282, 214, const [
    Color(0x639adaff),
    Color(0x41bbd7ff),
    Color(0x00dbefff),
  ]);
  for (final star in _orbitStars) {
    final v = .5 + .5 * math.sin(star.i * 23 + q * 2);
    final color = star.i % 7 == 0
        ? const Color(0xffffb325)
        : const Color(0xff7eafff);
    if (star.i % 11 == 4) {
      _glint(c, star.x, star.y, 2 + v * 3.1, color, .32 * math.sin(q + star.i));
    } else {
      _orb(
        c,
        star.x,
        star.y,
        star.radius * (.48 + .65 * v),
        color.withAlpha(0x9c),
      );
    }
  }

  if (open > .001) {
    for (var k = 0; k < _tracks.length; k++) {
      _tracks[k].paint(c, k, open, q);
    }
  }
  _ringedPlanet(
    c,
    31 - 3 * math.sin(q),
    342 - 53 * math.sin(q + .12) + (1 - open) * 90,
    q,
  );
  final x = 357 + 8 * math.cos(q);
  final y = 344 + 90 * math.sin(q + .55);
  _glow(c, x, y, 23, 22, const [Color(0x78ffc02b), Color(0x00ffc050)]);
  _satellite(c, x, y, 12.45, 0, q);
  _glint(c, x - 6, y - 8, 4.4, const Color(0xffffc23a), .17);

  // The two trails converge below the card, then fade before restarting.
  for (var j = 0; j < 4; j++) {
    final t = (p + j * .25) % 1;
    final dx = (1 - t) * 159;
    final dy = 496 - 53 * (1 - t) * (1 - t);
    final gold = const Color(
      0xffffb222,
    ).withValues(alpha: math.sin(math.pi * t));
    _glint(c, 196.5 - dx, dy, 5, gold, .2);
    _glint(c, 196.5 + dx, dy, 5, gold, .2);
  }
}

final _orbitStars = [
  for (var i = 0; i < 85; i++)
    (
      i: i,
      x: _rand(i + 98) * 403 - 5,
      y: 178 + 331 * _rand(i + 747),
      radius: .41 + _rand(i + 184) * .74,
    ),
]..removeWhere((star) => star.x > 62 && star.x < 331 && star.y < 467);

Paint _orbitStroke(double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

final _tracks = [
  _OrbitTrack(177, 120, .4),
  _OrbitTrack(188, 153, -.25),
  _OrbitTrack(166, 165, .2, dashed: true),
  _OrbitTrack(206, 88, -.5),
];

class _OrbitTrack {
  _OrbitTrack(this.rx, this.ry, this.tilt, {bool dashed = false}) {
    final oval = Rect.fromLTRB(-rx, -ry, rx, ry);
    if (!dashed) {
      path.addOval(oval);
      return;
    }
    // Cache the dashes once, then rotate the same path as a unit.
    final ring = (Path()..addOval(oval)).computeMetrics().first;
    for (double d = 0; d < ring.length; d += 5.65) {
      path.addPath(ring.extractPath(d, d + 1.35), Offset.zero);
    }
  }

  final double rx, ry, tilt;
  final path = Path();

  void paint(Canvas c, int k, double open, double q) {
    final angle = tilt + .035 * math.sin(q + .9 * k);
    final co = math.cos(angle), si = math.sin(angle);
    // Keep the blue and gold gradients horizontal as each ellipse turns.
    final end = Offset(co, -si) * (196.5 / open);
    final stroke = _orbitStroke((k == 1 ? 1.28 : .86) / open)
      ..shader = ui.Gradient.linear(
        -end,
        end,
        k == 1
            ? const [
                Color(0x22ffd55e),
                Color(0xffffa30e),
                Color(0xffffdf64),
                Color(0xffffa000),
                Color(0x22ffd55e),
              ]
            : const [
                Color(0x61a2d2ff),
                Color(0xdf7eafff),
                Color(0xc72860fe),
                Color(0xb56aa2ff),
                Color(0x6bbef4ff),
              ],
        const [0, .25, .5, .75, 1],
      );
    c.save();
    c.translate(196.5, 334);
    c.rotate(angle);
    c.scale(open);
    c.drawPath(path, stroke);
    c.restore();

    final count = k == 2 ? 9 : 3;
    for (var j = 0; j < count; j++) {
      final a = _tau * (j / count + k * .06) - q;
      final dx = rx * math.cos(a), dy = ry * math.sin(a);
      final x = 196.5 + open * (dx * co - dy * si);
      final y = 334 + open * (dx * si + dy * co);
      if (x > 72 && x < 321 && y < 448) continue;
      final radius =
          (k == 2
              ? 2.4
              : k == 3
              ? 4.6
              : 6.2) *
          (.85 + .2 * math.sin(a));
      final tone = (j + k) % 3;
      if (k != 2) {
        _glow(
          c,
          x,
          y,
          radius * 2.1,
          radius * 2,
          tone == 0
              ? const [Color(0x6affa230), Color(0x00f6f5ff)]
              : const [Color(0x4d155df4), Color(0x00f6f5ff)],
        );
      }
      _satellite(c, x, y, radius, tone, q);
      if (k == 1 && j == 0) {
        _glint(c, x - 1, y - 2, 4.6, const Color(0xffffc74d), .25);
      }
    }
  }
}

// Layer the far half of the rings behind the planet and the near half in front.
final _planetRings = [
  for (var j = 0; j < 4; j++)
    Rect.fromCenter(
      center: Offset.zero,
      width: 86 - j * 4.2,
      height: 21.2 - j * 1.12,
    ),
];
final _ringGold = ui.Gradient.linear(
  const Offset(-41, 0),
  const Offset(41, 0),
  const [
    Color(0xffffb71b),
    Color(0xffe79102),
    Color(0xffffd868),
    Color(0xfffff1b3),
    Color(0xffffc64d),
    Color(0xfff78b00),
    Color(0xffffbf31),
  ],
  const [0, 1 / 6, 2 / 6, .5, 4 / 6, 5 / 6, 1],
);
final _ringStrokes = [
  for (final width in const [.9, 2.5, 1.8, .72])
    _orbitStroke(width)..shader = _ringGold,
];
final _worldDisc = Path()..addOval(const Rect.fromLTRB(-28, -28, 28, 28));
final _worldBlue = Paint()
  ..shader = ui.Gradient.radial(
    const Offset(-13, -18),
    48,
    const [
      Color(0xffcef1ff),
      Color(0xff71c9ff),
      Color(0xff317aff),
      Color(0xff1541dd),
      Color(0xff071c9f),
      Color(0xff234bea),
    ],
    const [0, .2, .4, .6, .8, 1],
  );
final _planetGleam = Path()
  ..moveTo(-20, -14)
  ..quadraticBezierTo(-15, -22, -4, -24);
final _planetRim = Path()
  ..moveTo(18, 12)
  ..quadraticBezierTo(13, 22, -1, 23);

void _ringedPlanet(Canvas c, double x, double y, double q) {
  c.save();
  c.translate(x, y);
  c.scale(17.8 / 28);
  c.rotate(-.32 + .085 * math.sin(q));
  _glow(c, 0, 3, 49, 46, const [
    Color(0x763272fe),
    Color(0x2e4f91ff),
    Color(0x007bbaef),
  ]);
  void rings(double start) {
    for (var i = 0; i < _planetRings.length; i++) {
      c.drawArc(_planetRings[i], start, math.pi, false, _ringStrokes[i]);
    }
  }

  rings(math.pi);
  c.drawPath(_worldDisc, _worldBlue);
  c.save();
  c.clipPath(_worldDisc);
  final line = _orbitStroke(.53);
  final band = Path();
  for (var j = 0; j < 23; j++) {
    final a = .29 * j + q, y = -27 + 2.4 * j;
    band
      ..reset()
      ..moveTo(-31, y)
      ..cubicTo(
        -15,
        y - 3 + 4 * math.sin(a),
        9,
        y + 13 + 6 * math.cos(a),
        31,
        y - 5,
      );
    line
      ..color = j % 3 == 1 ? const Color(0x83a7f2ff) : const Color(0x2d1640b8)
      ..strokeWidth = j % 4 == 2 ? 1.15 : .53;
    c.drawPath(band, line);
  }
  _glow(c, -11, -18, 28, 14, const [Color(0x9bc7fdff), Color(0x00c7fdff)]);
  c.drawPath(
    _planetGleam,
    line
      ..strokeWidth = 1.9
      ..color = const Color(0xcfffffff),
  );
  c.drawPath(
    _planetRim,
    line
      ..strokeWidth = 1.4
      ..color = const Color(0xce669aff),
  );
  c.restore();
  rings(0);
  _satellite(c, 39 * math.cos(q), 10 * math.sin(q), 2.75, 0, q);
  _glint(c, -17, -16, 3.7 + 1.2 * math.sin(2 * q), const Color(0xffbdeeff), q);
  c.restore();
}

final _satelliteColors = [
  for (final ramp in const [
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
        ramp,
        const [0, .21, .56, .78, .951, 1],
        TileMode.clamp,
        null,
        const Offset(-.37, -.49),
        .02,
      ),
];
final _moonDisc = Path()..addOval(const Rect.fromLTRB(-1, -1, 1, 1));
final _moonShine = Paint()
  ..shader = ui.Gradient.linear(
    const Offset(-.15, -.9),
    const Offset(-.15, -.56),
    const [Color(0xecffffff), Color(0x00ffffff)],
  );
final _moonEdge = Path()
  ..moveTo(.32, -.78)
  ..quadraticBezierTo(.87, -.53, .85, .18);
final _moonBase = Path()
  ..moveTo(-.8, .35)
  ..quadraticBezierTo(-.57, .97, .37, .8);
final _edgeLight = _orbitStroke(.04)
  ..shader = ui.Gradient.linear(
    const Offset(0, -.78),
    const Offset(0, .16),
    const [Color(0x00ffffff), Color(0xa5ffffff), Color(0x00ffffff)],
    const [0, .5, 1],
  );
final _baseLight = _orbitStroke(.065)
  ..shader = ui.Gradient.linear(
    const Offset(-.82, .4),
    const Offset(.4, .8),
    const [Color(0x00ffffff), Color(0xa9ffffff), Color(0x00ffffff)],
    const [0, .5, 1],
  );

void _satellite(Canvas c, double x, double y, double r, int tone, double q) {
  c.save();
  c.translate(x, y);
  c.scale(r);
  c.drawPath(_moonDisc, _satelliteColors[tone]);
  c.clipPath(_moonDisc);
  c.rotate(-.5 + .12 * math.sin(q));
  c.drawOval(const Rect.fromLTRB(-.58, -.875, .28, -.565), _moonShine);
  c.drawPath(_moonEdge, _edgeLight);
  c.drawPath(_moonBase, _baseLight);
  _orb(c, -.4, -.6, .064, const Color(0xa3ffffff));
  c.restore();
}
