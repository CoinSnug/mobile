import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

import 'coin_shield.dart';
import 'inner_arc.dart';

/// A 100-unit emblem plus 10 units on each side for the contact shadow.
/// The transparent export shares the icon's texture and white-matte lighting.
const inlayMark = AssetImage('assets/inlay.png');

/// Small marks use paths so the arc can open as the gold disc leads it.
/// The same geometry is available synchronously for the welcome panel if
/// the full texture has not decoded yet. Origin is the centre of the mark.
void paintInlay(Canvas canvas, double size, {double turn = 0}) {
  if (size <= 0) return;
  final a = turn * 2 * math.pi;
  final pulse = (1 - math.cos(a)) * .5;
  final sweep = 4.55 - .82 * pulse;
  canvas.save();
  canvas.scale(size / 100);
  canvas.rotate(a - .76 * math.sin(a));
  const track = Rect.fromLTWH(-35.5, -35.5, 71, 71);
  Paint enamel(List<Color> colors) => Paint()
    ..shader = ui.Gradient.linear(
      const Offset(-16, -45),
      const Offset(15, 46),
      colors,
      colors.length == 3 ? const [0, .5, 1] : const [0, .25, .5, .75, 1],
    );
  void arc(double y, double width, Paint p) {
    canvas.drawArc(
      track.shift(Offset(0, y)),
      .085,
      sweep,
      false,
      p
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = width,
    );
  }

  // The porcelain lip catches light below the recessed blue face. Layer
  // the shadow inside its outline so even the smallest loader stays crisp.
  arc(1.35, 25.6, Paint()..color = const Color(0x2115214f));
  arc(
    0,
    25.4,
    enamel(const [Color(0xffaeb2c1), Color(0xfffdfdff), Color(0xffffffff)]),
  );
  arc(
    0,
    23,
    enamel(const [Color(0xff04114e), Color(0xff081e7b), Color(0xff567fff)]),
  );
  arc(
    .7,
    21.35,
    enamel(const [Color(0xff082489), Color(0xff1033b4), Color(0xff1945ec)]),
  );
  arc(
    1.48,
    19.65,
    enamel(const [
      Color(0xff1339c5),
      Color(0xff2555fc),
      Color(0xff1a47ea),
      Color(0xff1136ce),
      Color(0xff2555fa),
    ]),
  );
  paintInnerArc(
    canvas,
    track: track,
    strokeWidth: 23,
    start: .085,
    sweep: sweep,
  );
  canvas.rotate(-.5 * pulse + .16 * math.sin(a));
  final dot = Offset(13.25 + 6.5 * pulse, -10.4 - 6.5 * pulse);
  final r = 17.4 - 2.5 * pulse;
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
  canvas.drawCircle(
    dot + const Offset(0, 1),
    r + .4,
    Paint()..color = const Color(0xffaf6811),
  );
  canvas.drawCircle(
    dot,
    r + .35,
    Paint()
      ..shader = ui.Gradient.linear(
        dot - Offset(0, r),
        dot + Offset(0, r),
        const [Color(0xfffffaf0), Color(0xffef9a19), Color(0xffffe093)],
        const [0, .5, 1],
      ),
  );
  canvas.drawCircle(dot, r - .8, Paint()..color = const Color(0xffcc7711));
  canvas.drawCircle(
    dot + const Offset(.12, .46),
    r - 1.35,
    Paint()
      ..shader = ui.Gradient.radial(
        dot - Offset(r * .52, r * .65),
        1.76 * r,
        const [Color(0xffffd36c), Color(0xffffb63f), Color(0xffee951e)],
        const [0, .5, 1],
      ),
  );
  paintCoinShield(canvas, dot, r);
  canvas.restore();
}
