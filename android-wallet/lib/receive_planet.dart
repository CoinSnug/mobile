part of 'transfer_art.dart';

// Silk uses the same six-second clock as Mosaic. The reference design has
// two 58 pt gutters. Fit each fan to its own gutter so that the threads
// always finish behind the white card, including on wide or compact views.
void _paintSilk(Canvas c, double p, double width, double cardSide) {
  final stretch = (width - cardSide) / (2 * 58);
  if (stretch <= 0) return;
  final q = p * _tau;
  for (int side = 0; side < 2; side++) {
    c.save();
    if (side == 1) {
      c.translate(width, 661);
      c.rotate(math.pi);
    }
    c.scale(stretch, 1);
    final v = q + side * .88;
    final sway = math.sin(v);
    final y = 300 + 11 * sway;
    _glow(c, 37, y + 18, 114, 118, const [
      Color(0x5591d8ff),
      Color(0x2dbad8ff),
      Color(0x00d3dcff),
    ]);

    // All strokes across a fan sample the same moving curves. Calculate
    // the shared part of each point once per side, not once per thread.
    final samples = List.generate(62, (i) {
      final x = i * 1.5 - 1;
      final t = x / 88;
      final f = math.sin(v - .5 + 1.4 * t);
      final h = math.sin(v + 1.8 - 2 * t);
      return (
        x: x,
        rear: 1.55 + 1.10 * t,
        rearOffset: .2 * f,
        rearDrift: 11 * h,
        middle: y - 94 + 132 * t - 37 * t * t + 30 * math.sin(2 * t + .23 * f),
        spread: 29 + 23 * math.cos(t * 4 - .3 + f * .7),
        middleDrift: 13 * h,
        front: y + 74 - 97 * t,
        frontPhase: 4 * t + .48 * f - 1.7,
        frontDrift: 16 * f,
      );
    }, growable: false);

    Path thread(int layer, double u) {
      final path = Path();
      for (int i = 0; i < samples.length; i++) {
        final a = samples[i];
        final yy = switch (layer) {
          0 =>
            y +
                25 +
                73 * math.cos(a.rear + .42 * u + a.rearOffset) +
                33 * u +
                a.rearDrift,
          1 => a.middle + u * a.spread + a.middleDrift,
          _ =>
            a.front -
                18 * math.sin(a.frontPhase + u * 1.64) +
                u * 38 +
                a.frontDrift,
        };
        if (i == 0) {
          path.moveTo(a.x, yy);
        } else {
          path.lineTo(a.x, yy);
        }
      }
      return path;
    }

    void fan(int layer, int n, Color color, Color light) {
      final brush = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i <= n; i++) {
        final u = i / n;
        final k = .5 + .5 * math.sin(1.84 * math.pi * u - .8 + .34 * sway);
        final shade = Color.lerp(light, color, k)!;
        final a =
            (.40 +
            .23 * math.sin(math.pi * u) +
            .12 * math.cos(u * _tau * 2 + v));
        brush
          ..color = shade.withValues(alpha: a)
          ..strokeWidth = (i % 6 == 0 ? 1.05 : .68);
        c.drawPath(thread(layer, u), brush);
      }
    }

    fan(0, 19, const Color(0xff52bbfd), const Color(0xffd8ecff));
    fan(1, 36, const Color(0xff175be9), const Color(0xff89eeff));
    fan(2, 26, const Color(0xff1b5dfe), const Color(0xff76d0ff));
    final edge = thread(2, 1.13);
    final x = 25 + 26 * sway;
    c.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.3
        ..color = const Color(0xbfffffff),
    );
    c.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.65
        ..shader = ui.Gradient.linear(
          Offset(x - 40, y),
          Offset(x + 40, y),
          const [
            Color(0xffff9910),
            Color(0xffffc538),
            Color(0xffffec97),
            Color(0xfffb9204),
            Color(0xffffc432),
          ],
          const [0, .30, .5, .7, 1],
        ),
    );
    c.drawPath(
      thread(2, 1.28),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .66
        ..color = const Color(0xccffbc2c),
    );
    c.restore();
  }
}
