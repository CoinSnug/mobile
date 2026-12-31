part of 'choice_art.dart';

// All motion uses elapsed seconds from the entry controller. The coin stays
// above both ribbons, including when its two faces exchange at the edge.
List<Widget> _infinityCoin(double t) {
  final rise = 1 - _smooth(t, .398, 1.088);
  final x = 185 + 11.5 * rise;
  final y =
      381.5 -
      24 * rise -
      20 * _pulse(t, .104, .456) -
      11 * _pulse(t, .491, .94) +
      10 * _pulse(t, .813, 1.082);
  final scale = 1 + .514 * rise + .25 * _pulse(t, .267, .77);
  final turn = 2 * math.pi * _smooth(t, .055, .691);
  final tilt = .33 * rise;
  final roll = -.36 * _pulse(t, .342, 1.045);
  final face = math.cos(turn);
  // Keep the transform invertible even at a perfectly edge-on sample.
  final ratio = math.max(.008, face.abs());
  final depth = 6 * math.sin(turn);
  final warmth = 1 - _smooth(t, .75, 1.086);
  return [
    if (warmth > 0)
      _paint((c) {
        c.translate(x, y);
        c.scale(scale);
        _coinHalo(c, 76, const Color(0xffffcc52), .38 * warmth);
        _coinHalo(c, 47, const Color(0xfffff3c3), .59 * warmth);
      }),
    _place(
      key: const ValueKey('setup-infinity-coin'),
      perspective: false,
      x: x,
      y: y,
      width: 96,
      height: 96,
      scale: scale,
      roll: tilt,
      alpha: 1,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (depth.abs() > .1) _paint((c) => _coinRim(c, depth, ratio)),
          Transform.scale(
            scaleX: ratio,
            scaleY: 1,
            child: Transform.rotate(
              angle: roll - tilt,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (face > 0)
                    _sprite(ChoiceArt.setupAssets[2])
                  else
                    _coinReverse(),
                  if (t < 1.33) _paint((c) => _coinSheen(c, t)),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    if (t < .368 || (t > .93 && t < 1.33))
      _paint((c) {
        final angle = -1.46 + t * 8.26;
        _coinGleam(
          c,
          x + scale * ratio * 27.2 * math.cos(angle),
          y + scale * 27.2 * math.sin(angle),
          11.7 * scale,
          _pulse(t, 0, .368) * .81,
          -.26,
        );
        _coinGleam(
          c,
          x + 7 * scale,
          y - 23.4 * scale,
          18.4 * scale,
          _pulse(t, .93, 1.33),
          -.31,
        );
      }),
  ];
}

const _coinRadius = 29.23;

void _coinRim(Canvas c, double depth, double ratio) {
  c.translate(48, 48);
  c.save();
  c.translate(0, 3.4);
  c.scale(ratio + .065, 1);
  c.translate(0, 4);
  _coinHalo(c, 39, const Color(0xff914714), .35 * _smooth(depth.abs(), 0, 3));
  c.restore();

  final metal =
      _band(const Offset(0, -_coinRadius), const Offset(0, _coinRadius), const [
        Color(0xffb2560b),
        Color(0xffe98912),
        Color(0xffffc847),
        Color(0xfffff5c6),
        Color(0xffffdd72),
        Color(0xffe38b13),
        Color(0xffc7700b),
        Color(0xffecac39),
        Color(0xffffdb66),
        Color(0xffa95604),
      ]);
  // The two elliptical faces are connected by their common tangents.
  final width = _coinRadius * ratio;
  final oval = Rect.fromLTRB(-width, -_coinRadius, width, _coinRadius);
  final right = oval.shift(Offset(math.max(0.0, -depth), 0));
  final left = oval.shift(Offset(math.min(0.0, -depth), 0));
  final rim = Path()
    ..arcTo(right, -math.pi / 2, math.pi, true)
    ..arcTo(left, math.pi / 2, math.pi, false)
    ..close();
  c.drawPath(rim, metal);
  final ridge = Paint()..strokeWidth = .28;
  for (int i = 0; i < 68; i++) {
    final a = (i / 68 - .5) * math.pi;
    final h = _coinRadius * math.sin(a);
    final w = -depth.sign * width * math.cos(a);
    ridge.color = _tone(
      i.isOdd ? const Color(0xff985009) : const Color(0xfffff8c0),
      .26 + .58 * math.cos(a),
    );
    c.drawLine(Offset(w - depth * .125, h), Offset(w - depth * .96, h), ridge);
  }
}

Widget _coinReverse() => Stack(
  fit: StackFit.expand,
  children: [
    _paint((c) {
      c.translate(48, 48);
      c.drawCircle(
        Offset.zero,
        _coinRadius,
        _band(const Offset(-29, -22), const Offset(19, 32), const [
          Color(0xfffff7c8),
          Color(0xffffc243),
          Color(0xffdf8105),
          Color(0xfff5ba42),
          Color(0xffb96402),
        ]),
      );
      c.drawCircle(
        Offset.zero,
        _coinRadius - 1.7,
        _band(const Offset(-24, -22), const Offset(20, 28), const [
          Color(0xffdb8013),
          Color(0xfffffabd),
          Color(0xffffc43f),
          Color(0xfffff3a0),
        ]),
      );
      c.drawCircle(
        Offset.zero,
        _coinRadius - 2.8,
        _band(const Offset(-16, -23), const Offset(22, 20), const [
          Color(0xfffff0ac),
          Color(0xffffd76c),
          Color(0xffffbf34),
          Color(0xfff89409),
        ]),
      );
    }),
    Positioned(
      left: 22,
      top: 22,
      width: 52,
      height: 52,
      child: _sprite(ChoiceArt.setupAssets[3]),
    ),
    _paint((c) {
      c.translate(48, 48);
      c.drawCircle(
        const Offset(6.7, -3.9),
        5.9,
        _band(const Offset(3, -9), const Offset(11, 2), const [
          Color(0xffa64d04),
          Color(0xffe58a07),
          Color(0xfffff5b7),
        ]),
      );
    }),
    Positioned(
      left: 49.5,
      top: 38.9,
      width: 10.4,
      height: 10.4,
      child: _sprite('assets/entry/period.png'),
    ),
  ],
);

final _coinDisc = Path()
  ..addOval(const Rect.fromLTRB(-28.4, -28.4, 28.4, 28.4));

void _coinSheen(Canvas c, double t) {
  c.translate(48, 48);
  c.clipPath(_coinDisc);
  c.rotate(.56);
  final finish = _unit(t, .938, 1.339);
  final u = finish > 0 ? finish : (t * 2.06 + .071) % 1;
  final x = (u - .5) * 94;
  c.drawRect(
    Rect.fromLTWH(x - 20, -30, 40, 60),
    _band(Offset(x - 19, 0), Offset(x + 19, 0), const [
      Color(0x00ffffff),
      Color(0x31fff2a0),
      Color(0x79ffffff),
      Color(0x2cfffacb),
      Color(0x00ffffff),
    ]),
  );
}

void _coinHalo(Canvas c, double r, Color tint, double alpha) {
  if (alpha < .002) return;
  c.drawCircle(
    Offset.zero,
    r,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        r,
        [_tone(tint, alpha), _tone(tint, alpha * 135 / 255), _tone(tint, 0)],
        const [0, .43, 1],
      ),
  );
}

final _coinStar = Path()
  ..moveTo(0, -1)
  ..cubicTo(.03, -.08, .09, -.035, .81, 0)
  ..cubicTo(.09, .025, .03, .08, 0, 1)
  ..cubicTo(-.03, .08, -.09, .025, -.81, 0)
  ..cubicTo(-.09, -.035, -.03, -.08, 0, -1)
  ..close();

void _coinGleam(
  Canvas c,
  double x,
  double y,
  double radius,
  double alpha,
  double angle,
) {
  if (alpha < .004) return;
  c.save();
  c.translate(x, y);
  c.rotate(angle);
  _coinHalo(c, radius * 1.57, const Color(0xffffd566), alpha * .53);
  _coinHalo(c, radius * .59, const Color(0xfffff6ac), alpha * .91);
  for (var i = 0; i < 2; i++) {
    c.save();
    c.scale(1, .081);
    _coinHalo(c, radius * (1 - .28 * i), _white, alpha);
    c.restore();
    c.rotate(math.pi / 2);
  }
  final r = radius * .68;
  c.scale(r);
  c.drawPath(_coinStar, Paint()..color = _tone(const Color(0xfffffefa), alpha));
  c.restore();
}
