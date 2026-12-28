part of 'tidal.dart';

/// The water surface is already in place. Draw at the caller's waterline,
/// with the rear halves of the rings behind the drop and the front halves
/// crossing its reflection.
void _drop(Canvas c, double t) {
  if (t <= .15 || t >= .766) return;
  c.save();
  c.translate(196.5, 0);
  final age = t - .35;
  final fall = _unit(t, .16, .35);
  final drop = _RippleDrop(c);
  if (age < .17) drop.contact(t, age, fall);
  if (age > 0) {
    for (var j = 0; j < 3; j++) {
      drop.ring(j, age, front: false);
    }
    if (age < .24) drop.crown(age / .24);
  }
  if (age < .047) drop.bead(t, age, fall);
  if (age > 0) {
    for (var j = 2; j >= 0; j--) {
      drop.ring(j, age, front: true);
    }
    if (age < .31) drop.spray(age);
  }
  c.restore();
}

class _RippleDrop {
  _RippleDrop(this.c);
  final Canvas c;
  final _fill = Paint();
  final _pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  static double _out(double x) {
    final v = 1 - _unit(x, 0, 1);
    return 1 - v * v * v;
  }

  static Color _fade(Color color, double opacity) =>
      color.withValues(alpha: color.a * opacity);

  void _light(
    Offset center,
    double rx,
    double ry,
    double opacity,
    List<Color> colors,
  ) {
    _glow(c, center, rx, ry, [
      for (final color in colors) _fade(color, opacity),
    ]);
  }

  void contact(double t, double age, double fall) {
    final opacity = _smooth(t, .17, .315) * (1 - _smooth(age, .03, .17));
    if (opacity <= 0) return;
    _light(
      Offset.zero,
      49 - 18 * fall + 210 * math.max(0.0, age),
      7 + 3 * math.sin(math.pi * fall),
      opacity,
      const [Color(0x77becaf2), Color(0x42afceff), Color(0x00bcd7ff)],
    );
    _light(
      Offset.zero,
      20 + 18 * (1 - fall),
      3.8 + 3 * (1 - fall),
      opacity,
      const [Color(0xaaecaa48), Color(0x45fcd980), Color(0x00ffd370)],
    );
  }

  // Delay, life and final radial displacement of each concentric wave.
  static const _ripples = [
    (0.0, .416, 220.0, 26.0),
    (.029, .34, 149.0, 20.0),
    (.065, .29, 99.0, 13.5),
  ];
  static const _amber = [
    Color(0xffec930b),
    Color(0xffffe69c),
    Color(0xfffff7b6),
    Color(0xfff3a30a),
    Color(0xffffcf4e),
    Color(0xfff39d12),
    Color(0xfffff7c0),
    Color(0xffffa31a),
  ];
  static const _azure = [
    Color(0xff2865ee),
    Color(0xff8bbdff),
    Color(0xffcaeeff),
    Color(0xff3594ff),
    Color(0xff76cdff),
    Color(0xff1555ed),
    Color(0xff8ebbff),
    Color(0xff2865ee),
  ];
  // Each pair of half rings shares its shader within this frame.
  final _reflections = List<ui.Shader?>.filled(3, null);

  void ring(int j, double age, {required bool front}) {
    final (delay, life, width, height) = _ripples[j];
    final u = (age - delay) / life;
    if (u <= 0 || u >= 1) return;
    final spread = 1 - (1 - u) * math.sqrt(1 - u);
    final rx = 6 + spread * width, ry = 1.2 + spread * height;
    final opacity =
        _out(u * 10) * (1 - _smooth(u, .24, 1)) * (front ? .98 : .67);
    final gold = j == 1;
    final surface = _reflections[j] ??= _gradient(
      Offset(-rx, 0),
      Offset(rx, 0),
      gold ? _amber : _azure,
    );
    void trace(
      double dy,
      double weight,
      Color color, {
      ui.Shader? ink,
      double? start,
      double length = math.pi,
    }) {
      _pen
        ..color = _fade(color, opacity)
        ..shader = ink
        ..strokeWidth = weight;
      c.drawArc(
        Rect.fromLTRB(-rx, dy - ry, rx, dy + ry),
        start ?? (front ? 0 : math.pi),
        length,
        false,
        _pen,
      );
    }

    trace(
      .4,
      6.1 - 2.5 * u,
      gold ? const Color(0x44ffdc77) : const Color(0x42adcfff),
    );
    trace(.28, 3.1 - 1.3 * u, const Color(0xdbffffff));
    trace(.68, 1.26 - .42 * u, Colors.white, ink: surface);
    trace(-.83, .46, Colors.white, ink: surface);
    if (!gold) {
      final q = math.pi * (front ? .62 : 1.58);
      trace(-.38, .72, const Color(0xedffffff), start: q - .66, length: .74);
      trace(2.3, .53, const Color(0x9c73b4ff), start: q - .71, length: .90);
    }
    if (j != 2) {
      final phi = math.pi * (front ? .24 : .998) + .55 * u + (gold ? .78 : 0);
      _glint(
        c,
        Offset(math.cos(phi) * rx, math.sin(phi) * ry),
        (gold ? 2.65 : 2.08) * (1.1 - .45 * u),
        _fade(
          gold ? const Color(0xffffad14) : const Color(0xff559bff),
          opacity,
        ),
      );
    }
  }

  static final _splash = Path()
    ..moveTo(-44, 2)
    ..quadraticBezierTo(-30, 0, -22, -9)
    ..quadraticBezierTo(-19, -12, -19.4, -9)
    ..cubicTo(-19, -2, -12, -2, -9, -10)
    ..quadraticBezierTo(-8, -14, -6, -13)
    ..quadraticBezierTo(-4, -12, -3, -18)
    ..quadraticBezierTo(0, -25, 3, -15)
    ..cubicTo(6, -2, 13, -3, 16, -9)
    ..quadraticBezierTo(21, -17, 21, -10)
    ..quadraticBezierTo(22, -1, 44, 2)
    ..quadraticBezierTo(15, 7, 0, 7)
    ..quadraticBezierTo(-23, 7, -44, 2)
    ..close();
  static final _inlay = Path()
    ..moveTo(-10, 1)
    ..quadraticBezierTo(0, 0, -1, -16)
    ..quadraticBezierTo(3, -1, 12, 2)
    ..quadraticBezierTo(5, 4, -10, 1);
  static final _crests = Path()
    ..moveTo(-20, -6)
    ..quadraticBezierTo(-17, 0, -10, -2)
    ..moveTo(4, -7)
    ..quadraticBezierTo(8, 6, 16, -4)
    ..moveTo(-23, 2)
    ..quadraticBezierTo(-2, 7, 24, 1);
  static final _glass =
      _gradient(const Offset(-21, -6), const Offset(24, 1), const [
        Color(0x9179b5fe),
        Color(0xffeefbff),
        Color(0xff95d7ff),
        Color(0xfffff7d8),
        Color(0xff6faeff),
        Color(0xfffcffff),
        Color(0x9e75b7fc),
      ]);
  static final _edge =
      _gradient(const Offset(-24, 0), const Offset(18, 0), const [
        Color(0x4f9bcaff),
        Color(0xcf4e94e7),
        Color(0xffffd681),
        Color(0xffbcdfff),
        Color(0xd967b7fe),
      ]);
  static final _gold = _gradient(
    const Offset(-4, 0),
    const Offset(4, 1),
    const [
      Color(0x00ffd751),
      Color(0xffffb429),
      Color(0xfffff2b4),
      Color(0x4dfda914),
    ],
  );

  void crown(double k) {
    final swell = math.sin(math.pi * math.sqrt(k));
    final height = math.sin(math.pi * math.pow(k, .65));
    final opacity = _out(k / .18) * (1 - _smooth(k, .5, 1));
    _light(const Offset(0, 1), 22 + 63 * swell, 5 + 9 * swell, opacity, const [
      Color(0x8675b4fd),
      Color(0x66b3dbff),
      Color(0x00eaffff),
    ]);
    _light(Offset.zero, 25, 3.8, opacity, const [
      Color(0x7af79c17),
      Color(0x5affcd54),
      Color(0x00ffdc8f),
    ]);
    c.save();
    c.scale(.31 + 1.12 * math.sqrt(k), .02 + height);
    _fill.color = _pen.color = Colors.white.withValues(alpha: opacity);
    c.drawPath(_splash, _fill..shader = _glass);
    c.drawPath(
      _splash,
      _pen
        ..strokeWidth = .6
        ..shader = _edge,
    );
    c.drawPath(_inlay, _fill..shader = _gold);
    c.drawPath(
      _crests,
      _pen
        ..strokeWidth = 1.1
        ..shader = null,
    );
    c.restore();
  }

  static final _enamel = ui.Gradient.radial(
    const Offset(-1, 0),
    13.4,
    const [
      Color(0xfffff8b6),
      Color(0xffffdf64),
      Color(0xffffb21b),
      Color(0xfff48905),
      Color(0xffffca29),
      Color(0xff9f4c06),
    ],
    const [0, .2, .5, .77, .9, 1],
    TileMode.clamp,
    null,
    const Offset(-4.2, -5.8),
    .6,
  );
  static final _rim = _gradient(
    const Offset(-8, -16),
    const Offset(7, 13),
    const [
      Color(0xffffea89),
      Color(0xffef8c0a),
      Color(0xffffca45),
      Color(0xffa95302),
    ],
  );
  static final _reflection = Path()
    ..moveTo(-13, 2)
    ..quadraticBezierTo(-9, -1, -5, 0)
    ..cubicTo(1, 1, 3, -3, 13, -5)
    ..lineTo(13, 5)
    ..cubicTo(6, 0, 0, 9, -7, 4)
    ..quadraticBezierTo(-10, 2, -13, 6)
    ..close();
  static final _lower = Path()
    ..moveTo(-10, 2)
    ..quadraticBezierTo(-7, 13, 4, 9.4);
  static final _upper = Path()
    ..moveTo(3, -13)
    ..quadraticBezierTo(10, -5, 10, 1);
  static final _reflected = _gradient(
    const Offset(-12, 2),
    const Offset(12, 3),
    const [Color(0x3ae98009), Color(0x3dfff3a3), Color(0x4dac4f00)],
  );
  static final _lowLight = _gradient(
    const Offset(-11, 3),
    const Offset(4, 10),
    const [
      Color(0x00fff3b9),
      Color(0xbdffeda1),
      Color(0xfffffcbe),
      Color(0x00fffabc),
    ],
  );
  static final _highLight = _gradient(
    const Offset(3, -13),
    const Offset(10, 2),
    const [Color(0x00fff9c9), Color(0xe6ffffff), Color(0x00fff9a4)],
  );
  static final _skylight = _gradient(
    const Offset(-4, -16),
    const Offset(-4, -2),
    const [Color(0x42fffddd), Color(0xfffffde3), Color(0x33fff7ad)],
  );

  void bead(double t, double age, double fall) {
    final squash = _smooth(age, 0, .047);
    final energy = _out((t - .15) / .055);
    final r =
        (13.85 - 2.95 * fall * fall) *
        energy *
        (1 + .055 * math.sin(math.pi * energy));
    final y = -132 + 121.1 * (.085 * fall + .915 * fall * fall);
    final rx = r * (1 + .76 * squash);
    final ry = r * (1 + .078 * fall) * (1 - .95 * squash);
    final tip = 1.18 + 1.36 * math.pow(fall, 1.38);
    final opacity = _smooth(t, .15, .188) * (1 - squash * squash);

    c.save();
    // As the sphere deforms, keep its lower contact point on the water.
    c.translate(0, age < 0 ? y : -ry + .7);
    _light(const Offset(0, 1), rx * 2.55, ry * (tip + 1.3), opacity, const [
      Color(0x66f9bf4a),
      Color(0x26ffdc77),
      Color(0x00fff7d3),
    ]);
    c.scale(rx / 12, ry / 12);
    final top = -12 * tip;
    final shoulder = top + 3 + 6.4 * fall;
    final body = Path()
      ..moveTo(0, top)
      ..cubicTo(-.32, shoulder, -12, -8, -12, 0)
      ..cubicTo(-12, 7, -6, 12, 0, 12)
      ..cubicTo(6.7, 12, 12, 6.8, 12, 0)
      ..cubicTo(12, -8, .32, shoulder, 0, top)
      ..close();
    _fill.color = _pen.color = Colors.white.withValues(alpha: opacity);
    c.drawPath(body, _fill..shader = _enamel);
    c.drawPath(
      body,
      _pen
        ..strokeWidth = .6
        ..shader = _rim,
    );
    c.save();
    c.clipPath(body);
    _fill.shader = ui.Gradient.linear(
      Offset(0, top),
      const Offset(0, -3),
      const [
        Color(0xfffff8ae),
        Color(0xffffb321),
        Color(0xe1ffac20),
        Color(0x00ffab0c),
      ],
      const [0, .38, .58, 1],
    );
    c.drawRect(Rect.fromLTRB(-12, top, 12, 0), _fill);
    c.drawPath(_reflection, _fill..shader = _reflected);
    c.drawPath(
      _lower,
      _pen
        ..strokeWidth = 1.08
        ..shader = _lowLight,
    );
    c.drawPath(
      _upper,
      _pen
        ..strokeWidth = .88
        ..shader = _highLight,
    );
    final highlight = Path()
      ..moveTo(-.48, -tip * 10.9)
      ..cubicTo(-1.6, -11, -9, -9, -8.9, -3.6)
      ..cubicTo(-9, -1, -6.2, -3, -4, -7.3)
      ..quadraticBezierTo(-1, -10, -.48, -tip * 10.9);
    c.drawPath(highlight, _fill..shader = _skylight);
    _fill.shader = null;
    c.drawCircle(
      const Offset(-6.4, -6.2),
      1.27,
      _fill..color = _fade(const Color(0xfffffdf2), opacity),
    );
    c.drawCircle(
      const Offset(-8.1, -3.2),
      .67,
      _fill..color = _fade(const Color(0xcfffffff), opacity),
    );
    c.restore();
    c.save();
    c.translate(5.9, -8);
    c.rotate(.22);
    _glint(
      c,
      Offset.zero,
      1.5 + math.sin(math.pi * fall) * 1.7,
      _fade(const Color(0xffffdb5d), opacity),
    );
    c.restore();
    c.restore();
  }

  // Horizontal travel, peak height, flight time, material and radius.
  static const _beads = [
    (-78.0, 16.0, .244, 1, 2.05),
    (-52.0, 26.0, .213, 0, 2.68),
    (-28.0, 18.0, .177, 2, 1.8),
    (10.0, 32.0, .225, 0, 2.4),
    (49.0, 21.0, .20, 1, 2.07),
    (80.0, 24.0, .27, 0, 1.9),
    (99.0, 13.0, .282, 1, 1.55),
    (-113.0, 9.0, .257, 0, 1.35),
    (32.0, 13.0, .155, 0, 1.52),
  ];

  void spray(double age) {
    for (var i = 0; i < _beads.length; i++) {
      final (run, height, duration, tone, radius) = _beads[i];
      final b = (age - .004 * (i % 5)) / duration;
      if (b <= 0 || b >= 1) continue;
      final x = run * (.11 + .89 * b);
      final y = -4 * height * b * (1 - b) + 3 * b;
      final opacity = _out(7 * b) * (1 - _smooth(b, .66, 1));
      final slope = 2 * b - 1;
      c.save();
      c.translate(x, y);
      c.rotate(math.atan2(4 * height * slope, .89 * run));
      c.scale(1 + .52 * slope * slope, 1);
      _sphere(c, Offset.zero, radius, tone, opacity);
      c.restore();
    }
  }
}
