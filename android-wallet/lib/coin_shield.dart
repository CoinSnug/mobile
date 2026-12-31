import 'dart:ui';

/// Enamel 01. Paint in local coordinates so the rim and reflection follow
/// the same rotation as the coin. Send supplies a projected edge of its own.
void paintEnamelCoin(
  Canvas canvas,
  Offset centre,
  double radius, {
  bool projectedEdge = false,
}) {
  if (radius <= 0 || !radius.isFinite) return;
  canvas.save();
  canvas.translate(centre.dx, centre.dy);
  canvas.scale(radius / 100);
  if (!projectedEdge) {
    canvas.drawCircle(const Offset(0, 2), 100, _side);
  }
  canvas.drawCircle(Offset.zero, 100, _edge);
  canvas.drawCircle(Offset.zero, 98.9, _lip);
  canvas.drawCircle(Offset.zero, 96.7, _edge);
  canvas.drawCircle(Offset.zero, 95.8, _face);
  canvas.restore();
}

final _side = Paint()
  ..shader = Gradient.linear(
    const Offset(-100, 0),
    const Offset(100, 0),
    const [
      Color(0xffdc9829),
      Color(0xffa75a07),
      Color(0xff703608),
      Color(0xffb36c10),
      Color(0xff87450c),
    ],
    const [0, .3, .56, .78, 1],
  );

final _edge = Paint()
  ..shader = Gradient.linear(
    const Offset(-54, -84),
    const Offset(54, 84),
    const [
      Color(0xffb57723),
      Color(0xffe4a742),
      Color(0xffab6112),
      Color(0xff753909),
    ],
    const [0, .25, .65, 1],
  );

final _lip = Paint()
  ..shader = Gradient.linear(
    const Offset(-70.71, -70.71),
    const Offset(70.71, 70.71),
    const [
      Color(0xfffff9db),
      Color(0xffffdf8c),
      Color(0xfffffcdf),
      Color(0xffffd878),
      Color(0xfffbeab5),
    ],
    const [0, .25, .4, .77, 1],
  );

// Sample the face along the diagonal of the approved 1024 px master.
// The band of reflected light is slightly above and left of the centre.
final _face = Paint()
  ..shader = Gradient.linear(
    const Offset(-70.71, -70.71),
    const Offset(70.71, 70.71),
    const [
      Color(0xfffbd277),
      Color(0xfffacc6b),
      Color(0xfffbd06f),
      Color(0xfffdd87c),
      Color(0xffffe289),
      Color(0xfffddb80),
      Color(0xfff8c766),
      Color(0xfff0ba55),
      Color(0xffe3a846),
      Color(0xffdda03c),
      Color(0xffd59637),
      Color(0xffcd8d2f),
      Color(0xffcd8e2f),
    ],
    const [0, .144, .235, .32, .38, .44, .5, .56, .62, .68, .74, .86, 1],
  );
