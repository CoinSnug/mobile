import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

/// Only the independent decorative layers. Never captures or reads the wallet.
class ChoiceArt extends StatelessWidget {
  const ChoiceArt({
    super.key,
    required this.progress,
    required this.locked,
    this.silkWave = false,
  }) : assert(!silkWave || locked);

  final double progress;
  final bool locked;

  /// Startup and genuine returns share the same locked pose as dashboard Tuck.
  final bool silkWave;

  static const setupAssets = [
    'assets/entry/choice-setup-back.png',
    'assets/entry/choice-setup-front.png',
    'assets/entry/choice-mark.png',
    'assets/entry/choice-drop.png',
    'assets/entry/choice-coin.png',
  ];
  static const lockedAssets = [
    'assets/entry/choice-locked-back.png',
    'assets/entry/choice-locked-front.png',
    'assets/entry/choice-lock.png',
  ];

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: !locked
                ? _drop(p * 1.70)
                : silkWave && p < 1
                ? _wave(p * 1.70)
                : _tuck(p * .90),
          ),
        ),
      ),
    );
  }

  List<Widget> _drop(double t) {
    final launch = _flow(t, .047, .42, 2.23);
    final fall = math.pow(_unit(t, .385, .823), 2.22).toDouble();
    final roll = _ease(t, .115, .834);
    final radius =
        31.1 + 15.9 * _smooth(t, .074, .43) - 19 * _smooth(t, .428, .843);
    final x =
        219.96 -
        18.46 * _smooth(t, .076, .81) +
        25 * math.sin(2 * math.pi * roll) * math.sin(math.pi * roll);
    final y =
        408.24 - 141.3 * launch + 114.56 * fall - 6.2 * _pulse(t, .824, .973);
    final spread = _flow(t, .19, .718, 2.43);
    final markAlpha = 1 - _smooth(t, .068, .603);
    final contact = _pulse(t, .80, .984);
    final back = 1 - _smooth(t, .305, .877);
    final front = 1 - _flow(t, .334, 1.009, 3.27);
    final land = _smooth(t, .813, .976);
    final turn = roll * 2 * math.pi;
    final tilt = -.29 * math.sin(math.pi * _smooth(t, .1, .811));
    final facing = math.cos(turn).abs();

    return [
      if (markAlpha > 0) ...[
        _paint((c) => _rings(c, t, spread, markAlpha)),
        _place(
          x: 196.5 - 18 * spread,
          y: 426 + 17 * spread,
          width: 210,
          height: 210,
          scale: 1 + 175 * spread / 210,
          roll: .75 * spread,
          alpha: markAlpha,
          child: _sprite(setupAssets[2]),
        ),
      ],
      _card(
        front: false,
        x: 155 - 129 * back,
        y: 370 + 52 * back + 4 * contact,
        scale: 1.11 - .244 * back,
        roll: -.282 - .61 * back,
        yaw: .887 * back,
        pitch: -.39 * back,
        alpha: _smooth(t, .254, .526),
        light: _unit(t, .489, .923),
      ),
      _card(
        front: true,
        x: 241 + 169 * front,
        y: 389 + 39 * front + 6.2 * contact,
        scale: 1.14 - .18 * front,
        roll: .146 + .579 * front - .027 * contact,
        yaw: -1.067 * front,
        pitch: -.55 * front,
        alpha: _smooth(t, .339, .596),
        dots: _unit(t, .538, .879),
        light: _unit(t, .771, 1.262),
      ),
      if (t < 1.276) _paint((c) => _trails(c, t, x, y, radius, roll)),
      _place(
        x: x,
        y: y,
        width: 96,
        height: 96,
        scale: radius / 28,
        alpha: land,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _sprite(setupAssets[4]),
            if (t > .977 && t < 1.315)
              _paint((c) {
                c.translate(48, 48);
                c.clipPath(
                  Path()..addOval(const Rect.fromLTRB(-28, -28, 28, 28)),
                );
                _gloss(c, _unit(t, .977, 1.315), 46);
              }),
          ],
        ),
      ),
      if (land < 1)
        _place(
          x: x,
          y: y,
          width: 96,
          height: 96,
          scale: radius / 47,
          roll: tilt,
          alpha: 1 - land,
          child: Stack(
            fit: StackFit.expand,
            clipBehavior: Clip.none,
            children: [
              _paint((c) => _edge(c, turn)),
              // Rotate the printed face about the vertical diameter. The
              // reeded edge remains visible even when the face is edge on.
              Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(0, 0, math.max(.001, facing))
                  ..setEntry(
                    1,
                    0,
                    .255 * math.sin(turn) * (math.cos(turn) < 0 ? -1 : 1),
                  )
                  ..setEntry(
                    0,
                    3,
                    6 * math.sin(turn) * (math.cos(turn) < 0 ? -1 : 1),
                  ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _sprite(setupAssets[3]),
                    _paint((c) {
                      c.translate(48, 48);
                      c.clipPath(
                        Path()..addOval(const Rect.fromLTRB(-45, -45, 45, 45)),
                      );
                      _gloss(
                        c,
                        .5 + .52 * math.sin(turn),
                        70,
                        strength: .26 * (1 - facing),
                      );
                      _stamp(
                        c,
                        _smooth(facing, .11, .7) * _smooth(t, .464, .629),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
      if (t > .783 && t < 1.044)
        _paint((c) => _glint(c, 186, 359, 16, _pulse(t, .783, 1.044))),
    ];
  }

  List<Widget> _wave(double t) {
    final glide = _flow(t, .31, 1.155, 2.0);
    final rise = _flow(t, .493, 1.355, 2.61);
    final crest = math.sin(math.pi * glide);
    final wake = math.sin(math.pi * rise);
    final pulse = _pulse(t, .68, 1.46);
    return [
      if (t < 1.16) _paint((c) => _ribbon(c, t, false)),
      _card(
        front: false,
        x: 158 - 174 * (1 - glide),
        y: 403 + 23 * (1 - glide) - 33 * crest,
        roll: -.241 + .504 * (1 - glide) - .186 * crest,
        yaw: .41 * (1 - glide),
        pitch: .66 * (1 - glide),
        scale: 1.17 + .25 * crest,
        alpha: _smooth(t, .317, .648),
        light: _unit(t, .49, .94),
      ),
      _card(
        front: true,
        x: 228 - 127 * (1 - rise) + 16 * wake,
        y: 425 + 80 * (1 - rise) - 23 * wake,
        scale: 1.23 - .376 * (1 - rise) + .072 * wake,
        roll: .118 - .386 * (1 - rise) - .133 * wake,
        yaw: .45 * (1 - rise),
        pitch: -1.11 * (1 - rise),
        alpha: _smooth(t, .514, .773),
        dots: _unit(t, .774, 1.227),
        lock: _smooth(t, 1.081, 1.298),
        light: _unit(t, .872, 1.487),
      ),
      if (t < 1.16) _paint((c) => _ribbon(c, t, true)),
      if (pulse > .01)
        _paint((c) {
          final a = _smooth(t, .88, 1.39);
          c.save();
          c.translate(228, 425);
          c.rotate(.118);
          c.clipRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTRB(-99, -59, 99, 61),
              const Radius.circular(20),
            ),
          );
          _lamp(
            c,
            Offset(-134 + 306 * a, 53 - 80 * a),
            44,
            _white,
            .55 * pulse,
          );
          c.restore();
        }),
    ];
  }

  List<Widget> _tuck(double t) {
    // These six decorative points stand in for the concealment marks from
    // frame one. No balance text, snapshot or dashboard underlay is retained.
    final m = _flow(t, .015, .568, 3.31);
    final turn = _ease(t, .097, .533);
    final arc = math.sin(math.pi * m);
    final x = 196.5 + 31.5 * m - 15 * arc;
    final y = 207 + 218 * m + 33 * arc;
    final scale = 1.23 + .74 * (1 - m);
    final roll = .118 * m + .07 * arc;
    final cover = _pulse(t, .151, .612);
    final back = 1 - _flow(t, .001, .691, 2.51);
    final pose = 1 - _flow(t, .036, .67, 2.45);
    final pitch =
        1.31 * math.pow(math.sin(math.pi * turn).abs(), 1.9) + .09 * pose;
    return [
      _card(
        front: false,
        x: 158 + 50 * back - 26 * cover,
        y: 403 + 159 * back - 36 * cover,
        scale: 1.17 + .482 * back,
        roll: -.241 + .385 * back - .115 * cover,
        yaw: -.228 * back,
        pitch: .81 * back,
        alpha: _smooth(t, 0, .232),
        light: _unit(t, .306, .75),
      ),
      _card(
        front: true,
        x: x,
        y: y,
        scale: scale,
        roll: roll,
        yaw: .284 * pose,
        pitch: pitch,
        alpha: _smooth(t, .036, .193),
        light: _unit(t, .374, .70),
        dots: _smooth(t, .231, .485),
        lock: _smooth(t, .385, .524),
      ),
      if (t < .301)
        _paint((c) {
          final alpha = 1 - _smooth(t, .212, .301);
          for (int i = 0; i < 6; i++) {
            final k = _smooth(t, .003 + i * .004, .226 + i * .007);
            final u = 196.5 + (i - 2.5) * 17.56;
            final a = -55.0 + i * 13;
            final px = u + (x + scale * a - u) * k;
            final py =
                181 +
                (y + scale * (22 * math.cos(roll) + a * math.sin(roll)) - 181) *
                    k +
                27 * math.sin(math.pi * k);
            c.drawCircle(
              Offset(px, py),
              5.53 * (1 - .28 * k),
              Paint()
                ..color = Color(
                  i == 5 ? 0xfff1ae2f : 0xff0e1b38,
                ).withValues(alpha: alpha),
            );
          }
        }),
      if (t > .487 && t < .66)
        _paint((c) => _glint(c, 294, 448, 20, _pulse(t, .487, .66))),
    ];
  }

  Widget _card({
    required bool front,
    required double x,
    required double y,
    required double scale,
    required double roll,
    required double yaw,
    required double pitch,
    required double alpha,
    required double light,
    double dots = 1,
    double lock = 1,
  }) {
    final images = locked ? lockedAssets : setupAssets;
    final face = images[front ? 1 : 0];
    final side = math.sin(yaw).abs() + math.sin(pitch).abs();
    return _place(
      x: x,
      y: y,
      width: 224,
      height: 172,
      scale: scale,
      roll: roll,
      yaw: yaw,
      pitch: pitch,
      alpha: alpha,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (side > .001)
            _paint((c) {
              c.translate(112, 86);
              c.drawRRect(
                _edgeBox.shift(Offset(-3 * math.sin(yaw), 4 * math.sin(pitch))),
                Paint()..color = Color(front ? 0xffadbfdd : 0xff183599),
              );
            }),
          _sprite(face),
          if (front)
            _paint((c) {
              c.translate(112, 86);
              if (locked) {
                for (int i = 0; i < 5; i++) {
                  final v = _smooth(dots, i * .148, .40 + i * .148);
                  c.drawCircle(
                    Offset(-55.0 + i * 13, 22),
                    3.3 * v + .54 * math.sin(math.pi * v),
                    Paint()
                      ..color = const Color(0xff5477da).withValues(alpha: v),
                  );
                }
              } else {
                for (int row = 0; row < 3; row++) {
                  for (int col = 0; col < 3; col++) {
                    final delay = (row + col) * .146;
                    final u = _smooth(dots, delay, .414 + delay);
                    if (u == 0) continue;
                    c.save();
                    c.translate(
                      -44.5 + col * 47,
                      -22.0 + row * 25 + 7 * (1 - u),
                    );
                    c.scale(.79 + .21 * u);
                    c.drawRRect(
                      RRect.fromRectAndRadius(
                        const Rect.fromLTWH(-18.5, -7, 37, 14),
                        const Radius.circular(4.75),
                      ),
                      Paint()
                        ..color = const Color(0xffeff3ff).withValues(alpha: u),
                    );
                    for (int p = -1; p <= 1; p++) {
                      c.drawCircle(
                        Offset(p * 5.0, 0),
                        1.32,
                        Paint()
                          ..color = const Color(
                            0xff8298cd,
                          ).withValues(alpha: u),
                      );
                    }
                    c.restore();
                  }
                }
              }
            }),
          if (front && locked)
            Positioned(
              left: 154,
              top: 92,
              width: 24,
              height: 24,
              child: Opacity(opacity: lock, child: _sprite(lockedAssets[2])),
            ),
          if (side > .001 || (light > 0 && light < 1))
            _paint((c) {
              c.translate(112, 86);
              c.clipRRect(_edgeBox);
              final shade = 1 - math.cos(pitch) * math.cos(yaw);
              c.drawRect(
                _edgeBox.outerRect,
                Paint()
                  ..color = const Color(
                    0xff08123c,
                  ).withValues(alpha: .34 * shade),
              );
              _gloss(c, light, 147, strength: .27 * math.sin(math.pi * light));
            }),
        ],
      ),
    );
  }
}

final _edgeBox = RRect.fromRectAndRadius(
  const Rect.fromLTWH(-81, -48, 162, 98),
  const Radius.circular(16),
);

double _unit(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0).toDouble();
double _smooth(double t, double a, double b) {
  final p = _unit(t, a, b);
  return p * p * (3 - 2 * p);
}

double _ease(double t, double a, double b) {
  final p = _unit(t, a, b);
  return p * p * p * (10 + p * (-15 + 6 * p));
}

double _flow(double t, double a, double b, double power) {
  final p = _unit(t, a, b);
  return 1 - (1 + power * p) * math.pow(1 - p, power);
}

double _pulse(double t, double a, double b) {
  final p = math.sin(math.pi * _unit(t, a, b));
  return p * p;
}

Widget _sprite(String path) => Image.asset(
  path,
  fit: BoxFit.fill,
  filterQuality: FilterQuality.medium,
  excludeFromSemantics: true,
);

Widget _place({
  required double x,
  required double y,
  required double width,
  required double height,
  required double scale,
  required double alpha,
  required Widget child,
  double roll = 0,
  double yaw = 0,
  double pitch = 0,
}) {
  final projection = Matrix4.identity()
    ..setEntry(3, 2, -1 / 715)
    ..rotateZ(roll)
    ..rotateX(pitch)
    ..rotateY(yaw);
  return Positioned(
    left: x - width / 2,
    top: y - height / 2,
    width: width,
    height: height,
    child: Opacity(
      opacity: alpha,
      child: Transform(
        alignment: Alignment.center,
        transform: projection,
        child: Transform.scale(scale: scale, child: child),
      ),
    ),
  );
}

Widget _paint(void Function(Canvas) draw) => CustomPaint(painter: _Layer(draw));

class _Layer extends CustomPainter {
  const _Layer(this.draw);
  final void Function(Canvas) draw;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    draw(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Layer oldDelegate) => draw != oldDelegate.draw;
}

Paint _band(Offset a, Offset b, List<Color> colors) => Paint()
  ..shader = ui.Gradient.linear(
    a,
    b,
    colors,
    List.generate(
      colors.length,
      (i) => i / (colors.length - 1),
      growable: false,
    ),
  );
Paint _line(Paint ink, double width) => ink
  ..style = PaintingStyle.stroke
  ..strokeWidth = width;

void _lamp(Canvas c, Offset point, double radius, Color color, double opacity) {
  if (opacity <= 0) return;
  c.drawCircle(
    point,
    radius,
    Paint()
      ..shader = ui.Gradient.radial(point, radius, [
        color.withValues(alpha: opacity),
        color.withValues(alpha: 0),
      ]),
  );
}

void _gloss(Canvas c, double fraction, double extent, {double strength = .54}) {
  if (fraction <= 0 || fraction >= 1 || strength <= 0) return;
  c.save();
  c.rotate(.48);
  final x = extent * (2 * fraction - 1);
  final w = .38 * extent;
  c.drawRect(
    Rect.fromLTWH(x - w, -extent, 2 * w, 2 * extent),
    _band(Offset(x - w, 0), Offset(x + w, 0), [
      const Color(0x00ffffff),
      const Color(0xffffffff).withValues(alpha: strength),
      const Color(0x00ffed8e),
    ]),
  );
  c.restore();
}

void _rings(Canvas c, double t, double spread, double alpha) {
  _lamp(c, const Offset(196.5, 435), 250, const Color(0xff739bff), alpha * .38);
  c.translate(196.5, 426);
  c.rotate(.23 + t * .61);
  c.scale(1, .88);
  for (int i = 0; i < 12; i++) {
    final radius = 115 + 7.75 * i + 109 * spread;
    final line = _band(
      const Offset(-188, -63),
      const Offset(163, 111),
      i == 3
          ? const [
              Color(0x00edb950),
              Color(0xffd1962b),
              Color(0xaaffdaa8),
              Color(0x20ffc773),
            ]
          : const [
              Color(0x32366bff),
              Color(0x856392ff),
              Color(0x26ffffff),
              Color(0x67325be7),
            ],
    );
    line.color = const Color(
      0xffffffff,
    ).withValues(alpha: alpha * (.82 - .06 * i));
    c.drawCircle(Offset.zero, radius, _line(line, .74));
  }
}

void _trails(Canvas c, double t, double x, double y, double r, double roll) {
  final centre = Offset(x, y);
  final alpha = _pulse(t, .111, .816);
  _lamp(c, centre, 117, const Color(0xffffe595), .55 * alpha);
  if (alpha > .001) {
    c.save();
    c.translate(x, y);
    c.rotate(.39);
    for (int i = 0; i < 3; i++) {
      final line = _band(Offset(-r, -21), Offset(r, 10), const [
        Color(0x00f5ac23),
        Color(0xb9efa727),
        Color(0x19ffd874),
      ])..color = const Color(0xffffffff).withValues(alpha: alpha);
      c.drawArc(
        Rect.fromCenter(
          center: Offset.zero,
          width: 2 * (r + 8 + i * 7),
          height: 2 * (r + 7 + i * 9),
        ),
        roll * 5 + i * .53,
        3.16,
        false,
        _line(line, 1.3 - i * .31),
      );
    }
    c.restore();
  }
  if (t < .819) return;
  final wave = 1 - _unit(t, .819, 1.276);
  final k = 1 - wave * wave;
  for (int i = 0; i < 4; i++) {
    final f = i / 3;
    final radius = 27.7 + 71.3 * k + f * (1 + 27.2 * k);
    final line =
        _band(
            Offset(201.5 - radius, 381.5 - radius),
            Offset(201.5 + radius, 381.5 + radius),
            const [
              Color(0x16ffd873),
              Color(0x90eea01a),
              Color(0x4df8d47d),
              Color(0x26ffd973),
            ],
          )
          ..color = const Color(
            0xffffffff,
          ).withValues(alpha: .88 * (1 - _smooth(t, .819, 1.276)));
    c.drawCircle(const Offset(201.5, 381.5), radius, _line(line, 1 - f * .6));
  }
}

void _glint(Canvas c, double x, double y, double r, double alpha) {
  c.translate(x, y);
  _lamp(c, Offset.zero, r * 1.18, const Color(0xffffc94c), alpha * .47);
  _lamp(c, Offset.zero, r * .51, const Color(0xfffffaa8), alpha * .87);
  c.rotate(-.34);
  for (final w in [1.0, .67]) {
    c.save();
    c.scale(w, .07);
    _lamp(c, Offset.zero, r, const Color(0xffffffff), alpha);
    c.restore();
    c.rotate(math.pi / 2);
  }
  c.drawCircle(
    Offset.zero,
    r * .085,
    Paint()..color = const Color(0xfffffff3).withValues(alpha: alpha),
  );
}

void _edge(Canvas c, double turn) {
  final facing = math.cos(turn).abs();
  final depth = math.sin(turn).abs();
  c.save();
  c.translate(50, 55);
  c.scale(.28 + .72 * facing, .98);
  _lamp(c, Offset.zero, 60, const Color(0xff603914), .38);
  c.restore();
  if (depth < .001) return;
  c.translate(48, 48);
  final half = 45 * facing + 6 * depth;
  final body = Path()
    ..addRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(-half, -46, half, 46),
        Radius.elliptical(45 * facing, 46),
      ),
    );
  c.drawPath(
    body,
    _band(const Offset(0, -46), const Offset(0, 46), const [
      Color(0xffd6790f),
      Color(0xfffcda91),
      Color(0xffb36909),
      Color(0xffeda038),
      Color(0xffa35406),
      Color(0xffca7911),
      Color(0xffffd890),
      Color(0xffad5102),
    ]),
  );
  if (depth < .33) return;
  c.clipPath(body);
  final ribs = Paint()
    ..color = const Color(0xff813905).withValues(alpha: .36 * depth)
    ..strokeWidth = .66;
  for (int i = -30; i <= 30; i++) {
    final y = 46 * math.sin(i * .052);
    c.drawLine(Offset(-half, y), Offset(half, y), ribs);
  }
}

void _stamp(Canvas c, double alpha) {
  if (alpha <= 0) return;
  c.scale(2);
  c.translate(-12, -12);
  final ink = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = const Color(0xff552604).withValues(alpha: alpha)
    ..strokeWidth = 1.86;
  c.drawPath(
    Path()
      ..moveTo(2.7, 9)
      ..quadraticBezierTo(2.7, 6.6, 4.65, 6.04)
      ..lineTo(15.3, 2.85)
      ..quadraticBezierTo(17.55, 2.14, 17.6, 4.6)
      ..lineTo(17.6, 7.3)
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(2.55, 7.5, 18.9, 13.55),
          const Radius.circular(3.42),
        ),
      )
      ..moveTo(9.03, 14.25)
      ..lineTo(14.97, 14.25)
      ..moveTo(12, 11.28)
      ..lineTo(12, 17.22),
    ink,
  );
}

const _gold = Color(0xffffbb32),
    _ice = Color(0xfff1f6ff),
    _white = Color(0xffffffff);
Color _tone(Color c, double a) => c.withValues(alpha: a.clamp(0, 1).toDouble());

// The grid connectivity and transverse colours stay fixed while the wave
// travels. Reuse them instead of rebuilding 4,256 triangles on every tick.
const _waveRows = 19, _waveSteps = 112;
final _waveIndices = _triangleIndices();
List<int> _triangleIndices() {
  final indices = <int>[];
  const stride = _waveRows + 1;
  for (var j = 0; j < _waveSteps; j++) {
    for (var i = 0; i < _waveRows; i++) {
      final z = j * stride + i;
      indices.addAll([z, z + 1, z + stride, z + 1, z + stride + 1, z + stride]);
    }
  }
  return indices;
}

final _waveColors = List.generate(_waveRows + 1, (i) {
  const palette = [
    Color(0xff122ba6),
    Color(0xff2038d9),
    Color(0xff2a59ff),
    Color(0xff6293ff),
    Color(0xffb8d9ff),
    Color(0xff547afa),
    Color(0xff1937d6),
  ];

  final v = (i / _waveRows) * (palette.length - 1);
  final q = math.min(palette.length - 2, v.floor());
  return Color.lerp(palette[q], palette[q + 1], v - q)!;
}, growable: false);
final _waveLights = List.generate(
  _waveRows + 1,
  (i) => .37 + .63 * math.sin((i / _waveRows) * math.pi),
  growable: false,
);

// A travelling ruled surface. Offset edge waves create a real fold where the
// two edges exchange depth. The gold selvedge stays on the same physical side.
void _ribbon(Canvas c, double t, bool top) {
  final p = _unit(t, .024, 1.16);
  final head = -47 + 760 * _smooth(t, .029, .781);
  final tail = -319 + 783 * _smooth(t, .30, 1.167);
  final a = _smooth(t, .018, .206) * (1 - _smooth(t, .67, 1.13));
  if (head < 0 || a <= .001) return;
  final pass = _smooth(t, .13, .94);
  final phase = p * 5.4;
  double center(double x) =>
      421 +
      39 * math.sin(x * .0124 - phase + 1.37) +
      18 * math.cos(x * .0065 + phase) +
      16 * pass;
  Offset point(double x, double u) {
    final width =
        _smooth(x, tail, tail + 152) * (1 - _smooth(x, head - 168, head));
    final ang = x * .012 + 1.42 - phase * 1.08;
    final h = width * (47 + 10 * math.sin(phase)) * (1 - .36 * pass);
    final v = 2 * u - 1;
    return Offset(
      x + v * width * 12 * math.sin(ang),
      center(x) + h * (v * math.cos(ang) + .25 * (1 - v * v) * math.sin(ang)),
    );
  }

  final from = math.max(-36.0, tail), through = math.min(head, 429.0);
  if (from >= through) return;
  if (!top) {
    _lamp(c, Offset(head - 54, center(head - 54)), 124, _ice, .81 * a);
    final vertex = <Offset>[], tones = <Color>[];
    for (int j = 0; j <= _waveSteps; j++) {
      final x = from + (through - from) * j / _waveSteps;
      final shimmer =
          .35 * math.pow(.5 + .5 * math.cos(x * .024 - phase * 1.94), 4);
      for (int i = 0; i <= _waveRows; i++) {
        final u = i / _waveRows;
        final lit = Color.lerp(
          _waveColors[i],
          _white,
          shimmer * _waveLights[i],
        )!;
        vertex.add(point(x, u));
        tones.add(_tone(lit, a));
      }
    }
    final mesh = ui.Vertices(
      ui.VertexMode.triangles,
      vertex,
      colors: tones,
      indices: _waveIndices,
    );
    try {
      c.drawVertices(mesh, BlendMode.srcOver, Paint()..color = _white);
    } finally {
      mesh.dispose();
    }
  }
  final glimmer = top
      ? _band(Offset(from, 0), Offset(through, 0), [
          _tone(_gold, 0),
          _tone(_gold, .66 * a),
          _tone(_white, .94 * a),
          _tone(_gold, a),
          _tone(_gold, .17 * a),
        ])
      : null;
  for (int i = 0; i <= (top ? 2 : 15); i++) {
    final f = top ? (1.05 + i * .116) : i / 15;
    final path = Path();
    for (int k = 0; k <= 92; k++) {
      final pt = point(from + (through - from) * k / 92, f);
      if (k == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    c.drawPath(
      path,
      _line(
        glimmer != null && i == 0
            ? glimmer
            : (Paint()..color = _tone(_white, (top ? .74 : .31) * a)),
        top ? (i == 0 ? 1.58 : .85) : .58,
      ),
    );
  }
  if (top && head < 413 && head > 0) {
    _glint(c, head, center(head), 12, a);
  }
}
