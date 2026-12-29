import 'dart:ui';

/// The relief on the Option O coin, in the same local coordinates as the
/// coin face. Keeping the paths synchronous lets the loaders paint from
/// frame one, including when the image cache is cold.
void paintCoinShield(Canvas canvas, Offset centre, double radius) {
  if (radius <= 0 || !radius.isFinite) return;
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  canvas.scale(radius / 78);
  canvas.drawPath(_relief, _shade);
  canvas.drawPath(_outline, _gold);
  canvas.drawPath(_right, _amber);
  canvas.drawPath(_outline, _edge);
  canvas.drawLine(const Offset(0, -50), const Offset(0, 55), _ridge);
  canvas.restore();
}

// The shield spans 94 of the source disc's 156 units. Its top edge
// follows both shoulders to the middle ridge.
final _right = Path()
  ..moveTo(0, -51)
  ..quadraticBezierTo(17, -42, 44, -39)
  ..quadraticBezierTo(47, -39, 47, -36)
  ..cubicTo(48, 6, 39, 33, 0, 56)
  ..close();
final _outline = Path()
  ..moveTo(0, -51)
  ..quadraticBezierTo(17, -42, 44, -39)
  ..quadraticBezierTo(47, -39, 47, -36)
  ..cubicTo(48, 6, 39, 33, 0, 56)
  ..cubicTo(-39, 33, -48, 6, -47, -36)
  ..quadraticBezierTo(-47, -39, -44, -39)
  ..quadraticBezierTo(-17, -42, 0, -51)
  ..close();
final _relief = _outline.shift(const Offset(1, 4));
final _shade = Paint()..color = const Color(0xb7733200);

Paint _metal(Color light, Color mid, Color dark) => Paint()
  ..shader = Gradient.linear(
    const Offset(-8, -48),
    const Offset(13, 56),
    [light, mid, dark],
    const [0, .55, 1],
  );
final _gold = _metal(
  const Color(0xfffff5b8),
  const Color(0xffffd25a),
  const Color(0xffefa31e),
);
final _amber = _metal(
  const Color(0xffffc047),
  const Color(0xffd99016),
  const Color(0xffa85905),
);
final _edge =
    _metal(
        const Color(0xfffffbe0),
        const Color(0xffb66a00),
        const Color(0xff783704),
      )
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 2.8;
final _ridge = _metal(
  const Color(0xffffffff),
  const Color(0xffffed94),
  const Color(0xffffb534),
)..strokeWidth = 2.4;
