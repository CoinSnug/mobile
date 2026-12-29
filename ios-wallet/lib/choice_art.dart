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
    final t = p * 1.70;
    final cards = Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: !locked
          ? _orbit(t)
          : silkWave && p < 1
          ? _wave(t)
          : _tuck(p * .90),
    );
    // The new overlap shortens the pair from the left. Recenter it as the
    // orbit contracts, keeping the coin, glint and white card together.
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: locked
              ? cards
              : Transform.translate(
                  offset: Offset(-16.5 * _smooth(t, .632, 1.011), 0),
                  child: cards,
                ),
        ),
      ),
    );
  }

  // Orbit is driven entirely by the entry clock. Coming back from a setup
  // form or using Reduce Motion supplies the settled pose directly.
  List<Widget> _orbit(double t) {
    final back = 1 - _flow(t, .186, .926, 2.34);
    final front = 1 - _flow(t, .308, 1.017, 2.42);
    final position = _OrbitPoint.at(t);
    final trail = t < 1.132 ? _orbitSamples(t, position) : null;
    final coin = _place(
      key: const ValueKey('setup-orbit-coin'),
      x: position.center.dx,
      y: position.center.dy,
      width: 96,
      height: 96,
      scale:
          1 +
          (.27 * position.depth - .025) * position.spread +
          .43 * (1 - _flow(t, 0, .33, 3.3)),
      roll: position.roll,
      alpha: 1,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _sprite(setupAssets.last),
          if (t > .905 && t < 1.28)
            _paint((c) {
              c.translate(48, 48);
              c.clipPath(
                Path()..addOval(const Rect.fromLTRB(-28, -28, 28, 28)),
              );
              _gloss(c, _unit(t, .905, 1.28), 44, strength: .50);
            }),
        ],
      ),
    );

    return [
      if (trail != null)
        _paint((c) {
          if (t < 1.02) _orbitRings(c, t);
          _orbitTrail(c, t, trail, near: false);
        }),
      if (!position.near) coin,
      _card(
        front: false,
        // Keep Orbit's starting point. Settle farther under the white
        // card without moving its coin, the action panel, or the lock art.
        x: 188 + 22 * back,
        y: 379 + 35 * back,
        roll: -.282 - 1.1 * back,
        yaw: 1.31 * back,
        pitch: -.42 * back,
        scale: 1.11 - .45 * back,
        alpha: _smooth(t, .185, .404),
        light: _unit(t, .361, .811),
      ),
      _card(
        front: true,
        x: 241 - 52 * front,
        y: 389 - 51 * front,
        roll: .146 + .92 * front,
        yaw: -1.3 * front,
        pitch: .31 * front,
        scale: 1.14 - .41 * front,
        alpha: _smooth(t, .314, .574),
        dots: _unit(t, .506, .876),
        light: _unit(t, .542, .927),
      ),
      if (trail != null) _paint((c) => _orbitTrail(c, t, trail, near: true)),
      if (position.near) coin,
      if (t > .911 && t < 1.232)
        _paint((c) => _orbitGlint(c, _pulse(t, .911, 1.232))),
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
    // Orbit uses the studio's orthographic card projection. The locked
    // entrance retains the existing camera distance and highlights.
    return _place(
      key: locked ? null : ValueKey(face),
      perspective: locked,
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
              final strength = locked ? .27 : (front ? .61 : .31);
              _gloss(
                c,
                light,
                147,
                strength: strength * math.sin(math.pi * light),
              );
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
  Key? key,
  bool perspective = true,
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
    ..setEntry(3, 2, perspective ? -1 / 715 : 0.0)
    ..rotateZ(roll)
    ..rotateX(pitch)
    ..rotateY(yaw);
  return Positioned(
    key: key,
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

// Sample the same inclined ellipse for the coin and all five trailing lines.
// The sign of the depth puts each piece of the arc on the correct side of
// the cards, even when a frame is skipped during an app switch.
const _orbitCenter = Offset(201.5, 381.5);
const _inclination = -.29;
final _orbitCos = math.cos(_inclination);
final _orbitSin = math.sin(_inclination);

Offset _tiltOrbit(double x, double y) =>
    Offset(x * _orbitCos - y * _orbitSin, x * _orbitSin + y * _orbitCos);

class _OrbitPoint {
  const _OrbitPoint(this.center, this.step, this.depth, this.spread, this.roll);

  final Offset center, step;
  final double depth, spread, roll;
  bool get near => depth >= 0;

  factory _OrbitPoint.at(double t) {
    if (t >= 1.011) {
      return const _OrbitPoint(_orbitCenter, Offset.zero, 1, 0, 0);
    }
    final phase = _unit(t, -.05, 1.02);
    final angle = 1.31 + 6.56 * (.62 * phase + .38 * _smooth(t, -.05, 1.02));
    final depth = math.sin(angle);
    final spread =
        (.11 + .89 * _flow(t, -.028, .423, 2.24)) *
        (1 - _smooth(t, .632, 1.011));
    final x = spread * math.cos(angle);
    final y = spread * depth;
    final center =
        _orbitCenter +
        _tiltOrbit(156 * x, 87 * y) +
        Offset(0, 24 * (1 - _flow(t, 0, .27, 3.3)));
    return _OrbitPoint(center, _tiltOrbit(x, .5 * y), depth, spread, .37 * x);
  }
}

// The studio uses a 425 ms tail. Sample by elapsed time rather than frame
// count so 60 Hz and 120 Hz displays get the same arc and fade.
const _segments = 51;
final _orbitWeights = List<double>.generate(
  _segments + 1,
  (i) => math.pow(i / _segments, 1.1).toDouble(),
  growable: false,
);

List<_OrbitPoint?> _orbitSamples(double t, _OrbitPoint coin) =>
    List<_OrbitPoint?>.generate(_segments + 1, (j) {
      if (j == _segments) return coin;
      final time = t - .425 * (1 - j / _segments);
      return time < 0 ? null : _OrbitPoint.at(time);
    }, growable: false);

void _orbitRings(Canvas c, double t) {
  final a = (1 - _smooth(t, .672, 1.02)) * _smooth(t, -.02, .25);
  final scale = .68 + .32 * _flow(t, 0, .5, 3.3);
  _lamp(c, _orbitCenter, 170, const Color(0xff609cff), .27 * a);
  c.save();
  c.translate(_orbitCenter.dx, _orbitCenter.dy);
  c.rotate(_inclination);
  for (var i = 0; i < 4; i++) {
    final radius = (152 + 8 * i) * scale;
    final ink = _band(const Offset(-170, 0), const Offset(170, 0), [
      const Color(0x004e91ff),
      i == 1
          ? _tone(const Color(0xffeca12e), a * 179 / 255)
          : _tone(const Color(0xff5393f7), a * 161 / 255),
      _tone(_white, a),
      _tone(const Color(0xff5185e8), a * 178 / 255),
      _tone(const Color(0xff4879ee), a * 23 / 255),
    ]);
    c.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: 2 * radius,
        height: 2 * radius * (.53 + .026 * i),
      ),
      _line(ink, i == 1 ? 1.3 : .78),
    );
  }
  c.restore();
}

void _orbitTrail(
  Canvas c,
  double t,
  List<_OrbitPoint?> samples, {
  required bool near,
}) {
  const colors = [
    Color(0xff7db2ff),
    Color(0xffffcf4d),
    Color(0xffe79a13),
    _white,
    Color(0xff7db2ff),
  ];
  final a = (1 - _smooth(t, .847, 1.132)) * _smooth(t, -.014, .18);
  final ink = Paint()..strokeCap = StrokeCap.round;
  final spark = Paint();
  for (var m = -2; m <= 2; m++) {
    ink.strokeWidth = m == 0 ? 2.8 : 1.07;
    spark.color = _tone(m.isEven ? const Color(0xffffb423) : _white, a);
    Offset? previous;
    for (var j = 0; j <= _segments; j++) {
      final sample = samples[j];
      if (sample == null || sample.near != near) {
        previous = null;
        continue;
      }
      final u = j / _segments;
      final point = sample.center + sample.step * (m * (4.2 + 4.7 * (1 - u)));
      if (previous != null) {
        ink.color = _tone(colors[m + 2], a * _orbitWeights[j]);
        c.drawLine(previous, point, ink);
      }
      if (m != 0 && j % 4 == 0 && j < 42) {
        final jitter = math.sin(j * 1223.67 + m * 32.32);
        c.drawCircle(
          point.translate(6 * jitter, 8 * jitter),
          math.max(.4, (1.22 + .55 * jitter) * u),
          spark,
        );
      }
      previous = point;
    }
  }
  final coin = samples.last!;
  if (coin.near == near && coin.spread > 0) {
    _lamp(c, coin.center, 66, const Color(0xffffd868), .55 * coin.spread);
  }
}

void _orbitGlint(Canvas c, double alpha) {
  c.translate(185, 359);
  c.rotate(-.36);
  const size = 18.0;
  _lamp(c, Offset.zero, size * 1.38, const Color(0xffffb714), .67 * alpha);
  _lamp(c, Offset.zero, size * .56, const Color(0xfffff29b), alpha);
  c.save();
  for (final length in [1.0, .68]) {
    c.save();
    c.scale(.08, length);
    _lamp(c, Offset.zero, size * 1.48, _white, alpha);
    c.restore();
    c.rotate(math.pi / 2);
  }
  c.restore();
  const r = size * .87;
  final star = Path()
    ..moveTo(0, -r)
    ..quadraticBezierTo(.05 * r, -.05 * r, .74 * r, 0)
    ..quadraticBezierTo(.05 * r, .05 * r, 0, r)
    ..quadraticBezierTo(-.05 * r, .05 * r, -.74 * r, 0)
    ..quadraticBezierTo(-.05 * r, -.05 * r, 0, -r)
    ..close();
  c.drawPath(star, Paint()..color = _tone(_white, alpha));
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
  // Tidal colours apply only to the silk behind the locked wallet.
  const palette = [
    Color(0xff6499f0),
    Color(0xff83bbff),
    Color(0xff9fc5ff),
    Color(0xffc5deff),
    Color(0xfff0f8ff),
    Color(0xffbce4ff),
    Color(0xff689ef8),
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
