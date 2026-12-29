import 'dart:math' as math;
import 'dart:ui';

/// The animated equivalents of the C · Inner Arc artwork. Its blue C is
/// 702 px across on the 1024 px master. Follow the live sweep and keep both
/// ends tapered, so opening the C never leaves a stationary gold segment.
void paintInnerArc(
  Canvas canvas, {
  required Rect track,
  required double strokeWidth,
  required double start,
  required double sweep,
}) {
  final width = (track.width + strokeWidth) * 21 / 702;
  final radius = (track.width - strokeWidth) * .5;
  final centre = track.center;
  final end = start + sweep;
  final first = start + sweep * .18;
  final last = end - sweep * .16;
  Rect ring(double r) => Rect.fromCircle(center: centre, radius: r);
  final head = centre + Offset.fromDirection(start, radius);
  final tail = centre + Offset.fromDirection(end, radius);

  // Join the circular section to a point at each tip. The quadratic control
  // points lie on the tangent at the join, keeping the edge smooth.
  Path band(double outer, double inner) {
    final path = Path()..moveTo(head.dx, head.dy);
    void taper(double angle, double r, double tip, Offset destination) {
      final control =
          centre +
          Offset.fromDirection(angle, r) +
          Offset.fromDirection(
            angle + math.pi / 2,
            r * math.tan((tip - angle) / 2),
          );
      path.quadraticBezierTo(
        control.dx,
        control.dy,
        destination.dx,
        destination.dy,
      );
    }

    final a = radius + width * outer;
    final b = radius + width * inner;
    taper(first, a, start, centre + Offset.fromDirection(first, a));
    path.arcTo(ring(a), first, last - first, false);
    taper(last, a, end, tail);
    taper(last, b, end, centre + Offset.fromDirection(last, b));
    path.arcTo(ring(b), last, first - last, false);
    taper(first, b, start, head);
    return path..close();
  }

  final box = ring(radius);
  final gold = Paint()
    ..shader = Gradient.linear(
      box.topLeft,
      box.bottomRight,
      const [Color(0xffb55c0c), Color(0xffffdd80), Color(0xffb45508)],
      const [0, .45, 1],
    );
  canvas.drawPath(band(.26, -.74), gold);
  gold.shader = Gradient.linear(
    box.topLeft,
    box.bottomRight,
    const [
      Color(0xffffb733),
      Color(0xffffefad),
      Color(0xffffb025),
      Color(0xffffdf7a),
      Color(0xffea8a0c),
    ],
    const [0, .22, .55, .8, 1],
  );
  canvas.drawPath(band(.16, -.63), gold);
  // Only resolve the fine specular line on larger marks.
  final transform = canvas.getTransform();
  final scale = math.sqrt(
    transform[0] * transform[0] + transform[1] * transform[1],
  );
  if (width * scale >= 2) {
    canvas.drawArc(
      ring(radius - .47 * width),
      first,
      last - first,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width * .14
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xfffff5c1),
    );
  }
}
