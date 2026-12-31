part of 'tidal.dart';

/// A · Sky. The 1024 × 238 strip is the first ribbon in the design gallery.
/// Both shortcut transitions use this same surface and its current light phase.
const skyRibbon = ExactAssetImage('assets/confluence-sky.png');

class _ConfluencePainter extends CustomPainter {
  _ConfluencePainter(this.time, this.phase, this.image) : super(repaint: phase);

  final double time;
  final ValueNotifier<double> phase;
  final ui.Image? image;
  static const _bounds = Rect.fromLTWH(0, 0, 393, 91);

  @override
  bool shouldRepaint(_ConfluencePainter old) =>
      time != old.time || phase != old.phase || image != old.image;

  // The foreground inlay passes behind the sky band at the centre.
  // Samples use the strip's own display coordinates, independent of text size.
  static const _rail = <double>[
    59,
    60,
    61,
    61,
    60,
    59,
    58,
    56,
    54,
    51,
    49,
    47,
    45,
    43,
    41,
    40,
    39,
    38,
    38,
    38,
    39,
    40,
    42,
    44,
    46,
    50,
    60,
    58,
    55,
    52,
    50,
    47,
    44,
    42,
    40,
    37,
    36,
    34,
    33,
    32,
    31,
    30,
    30,
    31,
    32,
    33,
    35,
    37,
    39,
  ];

  double _height(double x) {
    final u = (x / 393).clamp(0.0, 1.0) * (_rail.length - 1);
    final i = math.min(_rail.length - 2, u.floor());
    return ui.lerpDouble(_rail[i], _rail[i + 1], u - i)!;
  }

  // Reveal the cooler backlight from the right. The warm enamel and its
  // leading spark cross it from the left, with no dark fallback artwork.
  static const _cool = ColorFilter.matrix(<double>[
    0,
    1.55,
    0,
    0,
    -140.25,
    0,
    1,
    0,
    0,
    0,
    0,
    .44,
    0,
    0,
    142.8,
    0,
    0,
    0,
    1,
    0,
  ]);

  double _travel(double from, double to) {
    final u = _unit(time, from, to);
    return .46 * u + .54 * u * u * (3 - 2 * u);
  }

  @override
  void paint(Canvas c, Size size) {
    final sky = image;
    if (sky == null || size.isEmpty || time <= .022) return;
    c.save();
    c.scale(size.width / 393, size.height / 91);
    c.clipRect(_bounds);
    final angle = _turn * (phase.value + (time - .85) / 6);
    c.translate(0, 1.25 * math.sin(angle));
    // Match the gallery's centred, aspect-preserving crop at every phone width.
    final h = sky.height * 393 / sky.width;
    final src = Rect.fromLTWH(
      0,
      0,
      sky.width.toDouble(),
      sky.height.toDouble(),
    );
    final dest = Rect.fromLTWH(0, (91 - h) / 2, 393, h);
    final brush = Paint()..filterQuality = FilterQuality.medium;
    void sweep(double u, bool warm) {
      if (u <= 0) return;
      c.save();
      if (u < 1) {
        final x = warm ? -8 + 463 * u : 401 - 463 * u;
        final y = warm ? _height(x) : 45.0;
        final edge = warm ? -2.0 : 395.0;
        final dx = warm ? -58.0 : 58.0;
        c.clipPath(
          Path()
            ..moveTo(edge, -2)
            ..lineTo(x + dx, -2)
            ..cubicTo(x + .68 * dx, y - 16, x, y - 7, x, y)
            ..cubicTo(x, y + 7, x + .68 * dx, y + 16, x + dx, 93)
            ..lineTo(edge, 93)
            ..close(),
        );
      }
      c.drawImageRect(sky, src, dest, brush..colorFilter = warm ? null : _cool);
      c.restore();
    }

    final front = _travel(.049, .840);
    final back = _travel(.022, .688);
    if (front < 1) sweep(back, false);
    if (back > 0 && back < 1)
      _glint(c, Offset(401 - 463 * back, 45), 5.5, _white);
    sweep(front, true);
    final x = -8 + 463 * front;
    if (x < 415 && front > 0) {
      final power = _smooth(front, 0, .075) * (1 - _smooth(x, 375, 415));
      final slope = (_height(x + 2) - _height(x - 2)) / 4;
      _spark(c, Offset(x, _height(x)), math.atan(slope), power);
    }
    // A soft reflection runs along the crest once per six-second cycle.
    // No resampling of the dashboard or of the text above it is involved.
    if (time > .70) {
      final light = _smooth(time, .70, .85);
      final shine = (1 - math.cos(angle)) * .5 * light;
      final p = Offset(197 - 169 * math.sin(angle), 43);
      _glow(c, p, 53, 29, [
        _white.withValues(alpha: .29 * shine),
        _white.withValues(alpha: .10 * shine),
        _clear,
      ]);
      final glintX = 340 + 18 * math.sin(angle);
      _glint(
        c,
        Offset(glintX, _height(glintX)),
        3.1,
        _white.withValues(alpha: light * (.12 + .66 * shine)),
      );
    }
    c.restore();
  }

  void _spark(Canvas c, Offset p, double angle, double power) {
    if (power <= 0) return;
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(angle);
    final paint = Paint();
    const gold = Color(0xffffb90e);
    for (var i = 0; i < 16; i++) {
      final age = (_seed(i + 22) + time * 1.88) % 1;
      final q = Offset(
        -.54 * (6 + age * (25 + 63 * _seed(i + 37))),
        (2 * _seed(i + 378) - 1) * (2 + math.sin(age * _pi) * 19),
      );
      final alpha = power * (.16 + .8 * _seed(i + 392)) * (1 - age);
      if (i % 9 == 0) {
        _glint(c, q, 1.5 + 2 * _seed(i), gold.withValues(alpha: alpha));
      } else {
        final tint = i % 4 == 0 ? gold : const Color(0xff48aeff);
        c.drawCircle(
          q,
          .32 + .68 * _seed(i + 11),
          paint..color = tint.withValues(alpha: alpha),
        );
      }
    }
    _glow(c, Offset.zero, 24, 24, [
      gold.withValues(alpha: .78 * power),
      gold.withValues(alpha: .36 * power),
      gold.withValues(alpha: 0),
    ]);
    c.drawCircle(
      Offset.zero,
      6,
      paint
        ..shader = _gradient(const Offset(0, -6), const Offset(0, 6), [
          Color(0xffffdf5f).withValues(alpha: power),
          Color(0xfff29a04).withValues(alpha: power),
        ]),
    );
    _glow(c, Offset.zero, 5.5, 5.5, [
      _white.withValues(alpha: power),
      const Color(0xfffffbac).withValues(alpha: .8 * power),
      _clear,
    ]);
    c.scale(1.32, .77);
    _glint(c, Offset.zero, 6.7, _white.withValues(alpha: power));
    c.restore();
  }
}
