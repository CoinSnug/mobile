import 'dart:math' as math;
import 'dart:typed_data' show Float32List, Int32List, Uint16List;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

part 'infinity_coin.dart';
part 'infinity_silk.dart';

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
    'assets/entry/choice-mark.png',
  ];
  static const lockedAssets = [
    'assets/entry/choice-locked-back.png',
    'assets/entry/choice-locked-front.png',
    'assets/entry/choice-lock.png',
  ];

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final cards = Stack(
      clipBehavior: Clip.none,
      fit: StackFit.expand,
      children: !locked
          ? _infinity(p * 1.80)
          : silkWave && p < 1
          ? _wave(p * 1.70)
          : _tuck(p * .90),
    );
    return IgnorePointer(
      child: ExcludeSemantics(child: RepaintBoundary(child: cards)),
    );
  }

  // Both cards approach the crossing independently. Absolute coordinates
  // keep the two ribbon passes and the coin aligned as the cards settle.
  List<Widget> _infinity(double t) {
    final back = 1 - _flow(t, .187, 1.04, 2.28);
    final front = 1 - _flow(t, .277, 1.11, 2.5);
    final sweep = math.sin(math.pi * back);
    final lift = math.sin(math.pi * front);
    return [
      if (t < 1.124) _paint((c) => _infinitySilk(c, t, true)),
      _card(
        front: false,
        x: 171.5 - 115 * back,
        y: 379 + 24 * back - 17 * sweep,
        roll: -.282 - .54 * back + .19 * sweep,
        yaw: 1.29 * back,
        pitch: -.425 * back,
        scale: 1.11 - .24 * back,
        alpha: _smooth(t, .187, .403),
        light: _unit(t, .35, .795),
      ),
      _card(
        front: true,
        x: 224.5 + 109 * front,
        y: 389 - 48 * front + 9 * lift,
        roll: .146 + .55 * front - .09 * lift,
        yaw: -1.27 * front,
        pitch: .32 * front,
        scale: 1.14 - .29 * front,
        alpha: _smooth(t, .277, .504),
        dots: _unit(t, .559, .983),
        light: _unit(t, .49, .981),
      ),
      if (t < 1.36) _paint((c) => _infinitySilk(c, t, false)),
      ..._infinityCoin(t),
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
    // Infinity uses the studio's orthographic card projection. The locked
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
