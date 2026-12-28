import 'dart:math' as math;
import 'dart:ui';

const _turn = 2 * math.pi;
const _white = Color(0xffffffff);

double _smooth(double t) {
  final p = t.clamp(0.0, 1.0);
  return p * p * (3 - 2 * p);
}

double _out(double t) {
  final q = 1 - t.clamp(0.0, 1.0);
  return 1 - q * q * q;
}

RRect _box(double side, double radius, [double y = 0]) =>
    RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(0, y), width: side, height: side),
      Radius.circular(radius),
    );

final _scanSide = _box(54, 12, 6);
final _scanFace = _box(54, 12);
final _scanCentre = _box(24, 6);
final _scanBlue = Gradient.linear(
  const Offset(-20, -26),
  const Offset(19, 36),
  const [Color(0xff67b9ff), Color(0xff1342f2)],
);
final _scanGold = Gradient.linear(
  const Offset(-22, -30),
  const Offset(20, 40),
  const [Color(0xffffed9c), Color(0xffffa10a)],
);

/// Four corners of the scanner, phased a quarter turn apart. One turn is 1.25 s.
void paintScanTiles(Canvas canvas, Size size, double phase) {
  if (size.isEmpty) return;
  canvas.save();
  canvas.translate(size.width / 2, size.height / 2);
  canvas.scale(.222 * size.shortestSide / 32);
  final solid = Paint();
  final face = Paint();
  for (var i = 0; i < 4; i++) {
    final lift = .5 + .5 * math.sin(_turn * phase - i * math.pi / 2);
    final gold = i == 3;
    canvas.save();
    canvas.translate(i.isEven ? -32 : 32, (i < 2 ? -32 : 32) - 6 * lift);
    canvas.scale(.81 + .18 * lift);
    canvas.drawRRect(
      _scanSide,
      solid..color = gold ? const Color(0xffd2880a) : const Color(0xff1435c0),
    );
    canvas.drawRRect(_scanFace, face..shader = gold ? _scanGold : _scanBlue);
    canvas.drawRRect(_scanCentre, solid..color = _white);
    canvas.restore();
  }
  canvas.restore();
}

// The rounded front half is also the lower lip of the bevel. A solid strip
// connects it to the face, avoiding repeated overdraw at dashboard scale.
final _lip = Path()
  ..moveTo(-83, 0)
  ..quadraticBezierTo(-83, 5, -74, 10)
  ..lineTo(-14, 43)
  ..quadraticBezierTo(0, 50, 14, 43)
  ..lineTo(74, 10)
  ..quadraticBezierTo(83, 5, 83, 0);
final _face = Path.from(_lip)
  ..quadraticBezierTo(83, -5, 74, -10)
  ..lineTo(14, -43)
  ..quadraticBezierTo(0, -50, -14, -43)
  ..lineTo(-74, -10)
  ..quadraticBezierTo(-83, -5, -83, 0)
  ..close();

Gradient _wash(Offset start, Offset end, List<Color> colors) => Gradient.linear(
  start,
  end,
  colors,
  List<double>.generate(colors.length, (i) => i / (colors.length - 1)),
);

final _blueSide = _wash(const Offset(-82, 0), const Offset(81, 0), const [
  Color(0xff112995),
  Color(0xff356df3),
  Color(0xff1638e0),
  Color(0xff2961ff),
  Color(0xff1022a1),
  Color(0xff11259e),
  Color(0xff345ef8),
]);
final _goldSide = _wash(const Offset(-80, 0), const Offset(80, 0), const [
  Color(0xff935006),
  Color(0xfff4a615),
  Color(0xffef8511),
  Color(0xffffdb54),
  Color(0xffbc5408),
  Color(0xffffca54),
  Color(0xffdd7800),
]);
final _blueFace = _wash(const Offset(-37, -41), const Offset(25, 54), const [
  Color(0xff85bbff),
  Color(0xff4885ff),
  Color(0xff305ffd),
  Color(0xff153fea),
  Color(0xff417bff),
]);
final _goldFace = _wash(const Offset(-36, -39), const Offset(21, 45), const [
  Color(0xfffffbc9),
  Color(0xffffd753),
  Color(0xffffac23),
  Color(0xffffe386),
]);

void _tick(Canvas canvas, double progress, Paint edge) {
  if (progress <= 0) return;
  const a = Offset(-18, -1), b = Offset(-5, 12), c = Offset(19, -13);
  final p = Offset.lerp(a, b, math.min(1.0, progress * 3))!;
  final line = Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(p.dx, p.dy);
  if (progress > 1 / 3) {
    final q = Offset.lerp(b, c, progress * 1.5 - .5)!;
    line.lineTo(q.dx, q.dy);
  }
  canvas.save();
  canvas.scale(1.08 * 1.68, 1.08 * 1.68 * .61);
  canvas.drawPath(line, edge..strokeWidth = 8);
  canvas.restore();
}

void _tile(
  Canvas canvas,
  double x,
  double y,
  double scale,
  double depth,
  double phase, {
  bool gold = false,
  bool check = false,
  double opacity = 1,
}) {
  canvas.save();
  canvas.translate(x, y);
  canvas.scale(scale);
  final tint = _white.withValues(alpha: opacity);
  final fill = Paint()
    ..color = tint
    ..shader = gold ? _goldSide : _blueSide;
  final edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..strokeWidth = 1.5
    ..color = (gold ? const Color(0xffaf5903) : const Color(0xff061570))
        .withValues(alpha: opacity * 2 / 3);
  canvas.save();
  canvas.translate(0, depth);
  canvas.drawPath(_face, fill);
  if (opacity < 1) {
    // During the short entrance each translucent slice builds up the colour.
    // Once opaque, a single strip gives the same edge at much lower cost.
    canvas.save();
    for (var d = depth - 1.5; d > 0; d -= 1.5) {
      canvas.translate(0, -1.5);
      canvas.drawPath(_face, fill);
    }
    canvas.restore();
  } else {
    canvas.drawRect(Rect.fromLTRB(-83, -depth, 83, 0), fill);
  }
  canvas.drawPath(_lip, edge);
  canvas.restore();
  canvas.drawPath(_face, fill..shader = gold ? _goldFace : _blueFace);
  canvas.drawPath(
    _face,
    edge
      ..strokeWidth = 2
      ..color = (gold ? const Color(0xfffff0a1) : const Color(0xffbfe2ff))
          .withValues(alpha: opacity),
  );
  canvas.save();
  canvas.scale(.89);
  canvas.drawPath(
    _face,
    edge
      ..strokeWidth = 1
      ..color = (gold ? const Color(0xfffff2c5) : const Color(0xfff2faff))
          .withValues(alpha: opacity * (gold ? 181 : 120) / 255),
  );
  canvas.restore();
  if (check) _tick(canvas, _smooth((phase - .17) / .34), edge..color = tint);

  // Project the moving glint onto x + .35y directly, without a clipping layer.
  final light = ((phase + .26) % 1 * 2 - 1) * 182.4;
  if (light.abs() < 124) {
    final start = Offset(light - 39.9, 0);
    canvas.drawPath(
      _face,
      fill
        ..shader = Gradient.linear(
          start,
          start + const Offset(1, .35) * (79.8 / (1 + .35 * .35)),
          const [
            Color(0x00ffffff),
            Color(0x29ffffff),
            Color(0x8affffff),
            Color(0x12ffffff),
            Color(0x00ffffff),
          ],
          const [0, .25, .5, .75, 1],
        ),
    );
  }
  if (!gold) {
    fill.shader = null;
    final lit = (phase % 1 * 3).floor();
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(
        Offset(48 + 6.0 * i, 26 - 3.4 * i + depth * .5),
        1.65,
        fill
          ..color =
              (i == lit ? const Color(0xffffda59) : const Color(0xff92dbff))
                  .withValues(alpha: opacity),
      );
    }
  }
  canvas.restore();
}

/// The three small wallet tiles pass a wave along the row every 1.24 s.
void paintProcessTiles(Canvas canvas, Size size, double phase) {
  if (size.isEmpty) return;
  canvas.save();
  canvas.translate(size.width / 2, size.height / 2);
  canvas.scale(.154 * size.shortestSide / 24);
  for (var i = 0; i < 3; i++) {
    final lift = math.max(0.0, math.sin(_turn * phase - i * 1.36));
    _tile(
      canvas,
      (i - 1) * 52.0,
      12 - 34 * lift,
      .314,
      18,
      phase * 1.24 / 1.25,
      gold: i == 1,
    );
  }
  canvas.restore();
}

final _spark = Path()
  ..moveTo(0, -12)
  ..quadraticBezierTo(1, -1, 10, 0)
  ..quadraticBezierTo(1, 1, 0, 12)
  ..quadraticBezierTo(-1, 1, -10, 0)
  ..quadraticBezierTo(-1, -1, 0, -12)
  ..close();
final _fleck = _box(8, 1.6);

void _burst(Canvas canvas, double seconds) {
  final p = (seconds - .29) / .99;
  if (p <= 0 || p >= 1) return;
  final paint = Paint();
  for (var i = 0; i < 12; i++) {
    final t = (p - .07 * (i % 3)) / .82;
    if (t <= 0 || t >= 1) continue;
    final angle = i * 2.39996;
    final r = 34 + _out(t) * (35 + i * 41 % 42);
    final point = Offset(math.cos(angle) * r, math.sin(angle) * r + 16 * t * t);
    final star = i % 4 == 1;
    final limit = 25 / .225 - (star ? 12 : 6);
    final spot = point.distance > limit
        ? point * (limit / point.distance)
        : point;
    paint.color =
        (i % 3 == 0 ? const Color(0xff2545eb) : const Color(0xffffb339))
            .withValues(alpha: math.sin(math.pi * math.sqrt(t)));
    canvas.save();
    canvas.translate(spot.dx, spot.dy);
    canvas.rotate(angle + 1.6 * t);
    if (star) {
      canvas.drawPath(_spark, paint);
    } else {
      canvas.drawRRect(_fleck, paint);
    }
    canvas.restore();
  }
}

/// One acknowledged send. The surrounding badge owns its exit and opacity.
void paintSentTiles(Canvas canvas, Size size, double seconds) {
  if (size.isEmpty || seconds <= 0 || seconds >= 2.46) return;
  final p = _out(seconds / .42);
  final bounce = 12 * math.sin(p * math.pi);
  canvas.save();
  canvas.translate(size.width / 2, size.height / 2);
  canvas.scale(.225 * size.shortestSide / 35);
  canvas.save();
  canvas.scale(.7 + .3 * p);
  _tile(canvas, 0, 11, .89, 12, seconds * .6, gold: true, opacity: p);
  _tile(
    canvas,
    0,
    -6 - bounce,
    .92,
    13,
    seconds * .6 + .35,
    check: true,
    opacity: p,
  );
  canvas.restore();
  _burst(canvas, seconds);
  canvas.restore();
}
