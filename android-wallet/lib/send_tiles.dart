part of 'transfer_art.dart';

// Five staggered lanes of glass tiles. Keep the colours, gaps and tile sizes
// fixed between visits. Only the wave, highlights and entrance use the clock.
final _tilePattern = _buildTilePattern();

typedef _TileSeed = ({double u, int lane, double weight, _TileGlass glass});

List<_TileSeed> _buildTilePattern() {
  final tiles = <_TileSeed>[];
  for (var lane = -2; lane <= 2; lane++) {
    final m = lane.abs();
    for (var j = -1; j <= 20; j++) {
      final k = _rand(412 + j * 5 + lane), n = _rand(157 + j + 19 * lane);
      if ((m == 2 && k < .42) || (m == 1 && n < .12)) continue;
      final gold =
          (lane == 0 && k > .71) ||
          (lane == -1 && k < .21) ||
          (m == 2 && k > .88);
      final glass = switch (m) {
        _ when gold => _TileGlass.gold,
        2 => n > .67 ? _TileGlass.sky : _TileGlass.ice,
        1 when k > .6 => _TileGlass.ice,
        1 => n > .67 ? _TileGlass.pearl : _TileGlass.sky,
        _ => n < .27 ? _TileGlass.sky : _TileGlass.cobalt,
      };
      final weight = switch (m) {
        0 => 1.0,
        1 => .80,
        _ => .48,
      };
      tiles.add((
        u: (j + .5 * (m % 2)) / 19,
        lane: lane,
        weight: weight * (.8 + .3 * n),
        glass: glass,
      ));
    }
  }
  return tiles;
}

typedef _TilePose = ({
  double x,
  double y,
  double scale,
  double tilt,
  double opacity,
  double flash,
  _TileGlass glass,
});

void _paintMosaic(Canvas c, double p, double entry) {
  final q = p * _tau, start = _lift(entry, 0, .98);
  for (var j = 0; j < 4; j++) {
    _glow(c, 34.0 + j * 108, 303 + 9 * math.sin(q - 2 * j), 108, 43, const [
      Color(0x4584afff),
      Color(0x2bbbe2ff),
      Color(0x00ffffff),
    ]);
  }

  // Sort by the animated vertical position to overlap the bevels front to back.
  final poses = <_TilePose>[];
  final sway = .2 * math.sin(q);
  for (final tile in _tilePattern) {
    final u = tile.u, lane = tile.lane;
    final a = _tau * (1.55 * u - p);
    final near = (1 + math.cos(a - .22 * lane)) * .5;
    final intro = entry >= 1 ? 1.0 : _lift(entry, .32 * u, .57 + .35 * u);
    final x = u * 393 - (1 - intro) * 28;
    final scale = (.68 + .32 * near) * tile.weight * (.15 + .85 * intro);
    if (x < -21 * scale || x > 393 + 21 * scale) continue;
    poses.add((
      x: x,
      y:
          304 +
          10 * math.sin(a - .25 + lane * .40) -
          6 * math.cos(5 * u + sway) +
          lane * 13,
      scale: scale,
      tilt: .12 * math.sin(a - 1) + .12 * math.cos(q + 4 * u) - .07,
      opacity: math.min(1.0, intro + .04),
      flash: tile.glass == _TileGlass.gold
          ? near * near * near * near * near
          : 0.0,
      glass: tile.glass,
    ));
  }
  poses.sort((a, b) => a.y.compareTo(b.y));
  final brush = _TileBrush();
  for (final pose in poses) {
    brush.draw(c, pose);
  }

  for (var j = 0; j < 25; j++) {
    final a = _rand(9 + j), u = (p + _rand(j + 31)) % 1;
    final x = a * 393;
    final y = 290 + math.sin(a * _tau * 1.55 - q) * 9 - u * 24;
    final opacity = math.sin(math.pi * u) * .9 * start;
    if (j % 5 == 0) {
      _glint(
        c,
        x,
        y,
        4.2,
        const Color(0xffffb326).withValues(alpha: opacity),
        q * .5,
      );
    } else {
      final tint = j % 3 == 0
          ? const Color(0xffffba39)
          : const Color(0xff93baff);
      _orb(c, x, y, 1.6 * _rand(45 + j) + .42, tint.withValues(alpha: opacity));
    }
  }
}

class _TileGlass {
  _TileGlass(List<Color> top, Color edge, Color shade, Color lip)
    : face = ui.Gradient.linear(
        const Offset(-8, -10),
        const Offset(10, 10),
        top,
        const [0, 1 / 3, 2 / 3, 1],
      ),
      side = ui.Gradient.linear(
        const Offset(-13, 3),
        const Offset(13, 3),
        [edge, shade, edge, shade, lip],
        const [0, .25, .5, .75, 1],
      );

  final ui.Shader face, side;

  static final cobalt = _TileGlass(
    const [
      Color(0xffbacffd),
      Color(0xff4c8fff),
      Color(0xff1a65ed),
      Color(0xff1041d7),
    ],
    const Color(0xff2150ec),
    const Color(0xff0a35c8),
    const Color(0xff65acff),
  );
  static final ice = _TileGlass(
    const [
      Color(0xffffffff),
      Color(0xffdaebff),
      Color(0xffbde1ff),
      Color(0xff69aaff),
    ],
    const Color(0xff9fc5ff),
    const Color(0xff649aff),
    const Color(0xffebfcff),
  );
  static final gold = _TileGlass(
    const [
      Color(0xfffff4c5),
      Color(0xffffd55a),
      Color(0xffffb62f),
      Color(0xfff99105),
    ],
    const Color(0xfff6a207),
    const Color(0xffdc6e04),
    const Color(0xffffe770),
  );
  static final pearl = _TileGlass(
    const [
      Color(0xffffffff),
      Color(0xffeff6ff),
      Color(0xffeff9ff),
      Color(0xffdce9ff),
    ],
    const Color(0xffb8d9ff),
    const Color(0xff97b4fa),
    const Color(0xffffffff),
  );
  static final sky = _TileGlass(
    const [
      Color(0xffc9efff),
      Color(0xff66cfff),
      Color(0xff83caff),
      Color(0xff328dff),
    ],
    const Color(0xff4491ff),
    const Color(0xff1e66ec),
    const Color(0xffc2f3ff),
  );
}

// Geometry and gradients are shared across every tile and frame. Use local
// brush opacity for the staggered reveal, avoiding a compositing layer per tile.
class _TileBrush {
  final _fill = Paint();
  final _pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;

  static final _face = Path()
    ..moveTo(0, -9)
    ..quadraticBezierTo(2, -9, 3.5, -8)
    ..lineTo(13, -2)
    ..quadraticBezierTo(16, .1, 13, 2.2)
    ..lineTo(3, 8.4)
    ..quadraticBezierTo(.2, 10.3, -3, 8.4)
    ..lineTo(-13, 2.2)
    ..quadraticBezierTo(-16, .1, -13, -2)
    ..lineTo(-3.5, -8)
    ..quadraticBezierTo(-2, -9, 0, -9)
    ..close();
  static final _side = Path()
    ..moveTo(-14.5, 0)
    ..lineTo(14.5, 0)
    ..lineTo(14.5, 5)
    ..quadraticBezierTo(14.5, 6.4, 13, 7.2)
    ..lineTo(3, 13.4)
    ..quadraticBezierTo(0, 15.5, -3, 13.4)
    ..lineTo(-13, 7.2)
    ..quadraticBezierTo(-14.5, 6, -14.5, 5)
    ..close();
  static final _top = Path()
    ..moveTo(-12.3, 1)
    ..quadraticBezierTo(-1, -6, 0, -6.4)
    ..quadraticBezierTo(1.5, -7, 4, -5.3)
    ..lineTo(10.5, -1);
  static final _bottom = Path()
    ..moveTo(-12, 4)
    ..lineTo(-3, 10)
    ..quadraticBezierTo(0, 12, 3, 10)
    ..lineTo(12, 4);
  static final _reflection = Path()
    ..moveTo(-9, -4)
    ..lineTo(4, -6.5)
    ..lineTo(-2, 7.5)
    ..lineTo(-11, 2)
    ..close();

  static final _blueGlow = ui.Gradient.radial(Offset.zero, 1, const [
    Color(0x36165aff),
    Color(0x00529aff),
  ]);
  static final _goldGlow = ui.Gradient.radial(Offset.zero, 1, const [
    Color(0x44ed9c19),
    Color(0x00529aff),
  ]);

  void draw(Canvas c, _TilePose pose) {
    final glass = pose.glass, alpha = pose.opacity;
    c.save();
    c.translate(pose.x, pose.y);
    c.rotate(pose.tilt);
    c.scale(pose.scale);
    c.save();
    c.translate(0, 6);
    c.scale(20, 13);
    _fill
      ..color = Colors.white.withValues(alpha: alpha)
      ..shader = glass == _TileGlass.gold ? _goldGlow : _blueGlow;
    c.drawCircle(Offset.zero, 1, _fill);
    c.restore();
    c.drawPath(_side, _fill..shader = glass.side);
    c.drawPath(_face, _fill..shader = glass.face);
    _pen
      ..color = Colors.white.withValues(alpha: alpha * 184 / 255)
      ..strokeWidth = .72;
    c.drawPath(_face, _pen);
    _pen
      ..color = Colors.white.withValues(alpha: alpha * 133 / 255)
      ..strokeWidth = .65;
    c.drawPath(_top, _pen);
    c.drawPath(
      _bottom,
      _pen..color = Colors.white.withValues(alpha: alpha * 71 / 255),
    );
    _fill
      ..shader = null
      ..color = Colors.white.withValues(alpha: alpha * 30 / 255);
    c.drawPath(_reflection, _fill);
    final f = pose.flash;
    if (f > .1) {
      _glint(
        c,
        -3,
        -5,
        4.5,
        const Color(0xffffce47).withValues(alpha: f * f * f * alpha),
        .13,
      );
    }
    c.restore();
  }
}
