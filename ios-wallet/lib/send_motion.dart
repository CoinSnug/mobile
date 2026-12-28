import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'send_orbit.dart';
import 'send_stack.dart';

/// The five indeterminate indicators have no knowledge of payment data.
/// The acknowledged send has a separate, finite lifetime in SeaGlassSent.
enum SendMotion {
  camera(1250, Size.square(32), 'Starting camera'),
  fee(1600, Size.square(17), 'Checking network fee'),
  prepare(2600, Size(180, 126), 'Preparing payment…'),
  check(2600, Size(180, 126), 'Checking payment…'),
  process(1240, Size.square(24), 'Processing payment');

  const SendMotion(this.milliseconds, this.frame, this.label);
  final int milliseconds;
  final Size frame;
  final String label;
}

/// A single repaint-only clock per visible indicator. Changing a label or
/// redrawing a screen cannot start a second loop.
class SendPainter extends CustomPainter {
  SendPainter(this.stage, this.clock, this.moving)
    : super(repaint: moving ? clock : null);

  final SendMotion stage;
  final Animation<double> clock;
  final bool moving;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final phase = moving ? clock.value : .25;
    switch (stage) {
      case SendMotion.camera:
        paintScanTiles(canvas, size, phase);
      case SendMotion.fee:
        _feeBars(canvas, size, phase);
      case SendMotion.prepare:
      case SendMotion.check:
        paintSendOrbit(
          canvas,
          size,
          phase,
          checking: stage == SendMotion.check,
        );
      case SendMotion.process:
        paintProcessTiles(canvas, size, phase);
    }
  }

  @override
  bool shouldRepaint(SendPainter old) =>
      old.stage != stage || old.clock != clock || old.moving != moving;

  static final _blue = ui.Gradient.linear(
    const Offset(0, -44),
    const Offset(0, 42),
    const [Color(0xff53bbff), Color(0xff2156fa), Color(0xff3026c9)],
    const [0, .5, 1],
  );
  static final _gold = ui.Gradient.linear(
    const Offset(0, -48),
    const Offset(0, 48),
    const [Color(0xffffe986), Color(0xffff9a16)],
  );

  // Silk. Each bar has a constant centre, so the fee row never changes size.
  static void _feeBars(Canvas canvas, Size size, double phase) {
    final paint = Paint();
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(.13 * size.shortestSide / 17);
    for (var i = -2; i <= 2; i++) {
      final h = 35 + 22 * math.sin(phase * math.pi * 2 - i * 1.1);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * 26.0 - 9, -h, 18, h * 2),
          const Radius.circular(9),
        ),
        paint..shader = i == 0 ? _gold : _blue,
      );
    }
    canvas.restore();
  }
}
