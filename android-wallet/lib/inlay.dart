import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

import 'coin_shield.dart';
import 'inner_arc.dart';

/// A 100-unit emblem plus 10 units on each side for the contact shadow.
const inlayMark = AssetImage('assets/inlay.png');

// The long reflection is traced in units of the C's centreline radius.
// Orient its broad end towards the moving tip, even as the gap opens.
final _reflection = Path()
  ..moveTo(.213, -1.156)
  ..cubicTo(.921, -1.017, 1.350, -.324, 1.179, -.027)
  ..cubicTo(1.116, .087, 1.117, .068, 1.089, -.079)
  ..cubicTo(.997, -.506, .513, -1.036, .213, -1.156)
  ..close();

final _gloss = Paint()
  ..shader = ui.Gradient.radial(
    const Offset(1.02, -.63),
    .95,
    const [
      Color(0xffe3f7ff),
      Color(0xff9bd5ff),
      Color(0xe447a5ff),
      Color(0x00367aff),
    ],
    const [0, .38, .77, 1],
  );

/// Enamel 01 on a circular track. Callers retain their own shadow,
/// contrast border and independently moving gold coin.
void paintEnamelArc(
  Canvas canvas, {
  required Rect track,
  required double strokeWidth,
  required double start,
  required double sweep,
}) {
  final radius = track.width / 2;
  final edge = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = strokeWidth
    ..shader = ui.Gradient.linear(
      track.topLeft,
      track.bottomRight,
      const [
        Color(0xff7cbaff),
        Color(0xff0646b3),
        Color(0xff001374),
        Color(0xff49caff),
        Color(0xff042595),
      ],
      const [0, .27, .6, .88, 1],
    );
  canvas.drawArc(track, start, sweep, false, edge);
  edge
    ..strokeWidth = strokeWidth * .93
    ..shader = ui.Gradient.radial(
      track.center,
      radius + strokeWidth / 2,
      const [
        Color(0xff095be2),
        Color(0xff0026bd),
        Color(0xff001cae),
        Color(0xff001184),
      ],
      const [.5, .57, .8, 1],
    );
  canvas.drawArc(track, start, sweep, false, edge);
  canvas.save();
  canvas.translate(track.center.dx, track.center.dy);
  canvas.rotate(start + sweep);
  canvas.scale(radius);
  canvas.drawPath(_reflection, _gloss);
  canvas.restore();
  paintInnerArc(
    canvas,
    track: track,
    strokeWidth: strokeWidth,
    start: start,
    sweep: sweep,
  );
}

/// Small marks use paths so the arc can open as the gold disc leads it.
/// Origin is the centre of the mark.
void paintInlay(Canvas canvas, double size, {double turn = 0}) {
  if (size <= 0) return;
  final a = turn * 2 * math.pi;
  final pulse = (1 - math.cos(a)) * .5;
  final sweep = 4.55 - .82 * pulse;
  canvas.save();
  canvas.scale(size / 100);
  canvas.rotate(a - .76 * math.sin(a));
  const track = Rect.fromLTWH(-35.5, -35.5, 71, 71);
  const start = .085;
  final lip = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 25.6
    ..color = const Color(0x2115214f);
  canvas.drawArc(track.shift(const Offset(0, 1.35)), start, sweep, false, lip);
  lip
    ..strokeWidth = 25.4
    ..color = const Color(0xffffffff)
    ..shader = ui.Gradient.linear(
      const Offset(-16, -45),
      const Offset(15, 46),
      const [Color(0xffaeb2c1), Color(0xfffdfdff), Color(0xffffffff)],
      const [0, .5, 1],
    );
  canvas.drawArc(track, start, sweep, false, lip);
  paintEnamelArc(
    canvas,
    track: track,
    strokeWidth: 23,
    start: start,
    sweep: sweep,
  );
  canvas.rotate(-.5 * pulse + .16 * math.sin(a));
  final dot = Offset(13.25 + 6.5 * pulse, -10.4 - 6.5 * pulse);
  final r = 19.5 - 3 * pulse;
  canvas.drawCircle(
    dot + const Offset(.5, 3.4),
    r + 1.5,
    Paint()..color = const Color(0x27191219),
  );
  canvas.drawCircle(
    dot + const Offset(.4, 2.2),
    r + .4,
    Paint()..color = const Color(0x571f1710),
  );
  paintEnamelCoin(canvas, dot, r);
  canvas.restore();
}
