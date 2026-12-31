part of 'choice_art.dart';

// q marks a point on the original flight in seconds. t is the current clock.
// Both halves of the figure eight sample the same clock, even after a skipped
// frame. The turns behind the cards meet the front trails at the same q.
const _silkStart = .015, _silkPass = .294, _silkFinish = 1.013;
const _silkTail = .375;

void _infinitySilk(Canvas c, double t, bool behind) {
  if (t <= .012 || t >= 1.36) return;
  if (behind) {
    final glow = _smooth(t, .012, .226) * (1 - _smooth(t, .601, 1.124));
    _lamp(c, const Offset(197, 376), 211, const Color(0xff69acff), .41 * glow);
  }
  final life = _silkTail + .341 * (1 - _smooth(t, .58, .958));
  final from = math.max(t - life, behind ? _silkStart : _silkPass);
  final to = math.min(t, behind ? _silkPass : _silkFinish);
  if (to - from > .0001) {
    final grid = behind ? _backSilkGrid : _frontSilkGrid;
    grid.paint(c, t, life, from, to);
  }
  if (!behind) {
    _silkRings(c, t);
    _silkSparks(c, t, life);
  }
}

Offset _silkPosition(double q, double t, bool aqua) {
  if (q < .598) {
    final h = _unit(q, _silkStart, .598);
    final angle = math.pi * h;
    final size = .79 + .21 * _smooth(h, 0, .28);
    final side = aqua ? -1.0 : 1.0;
    final s = math.sin(angle);
    return Offset(
      196 - side * 152 * size * s,
      381 - size * 75 * math.sin(2 * angle) - 12 * (1 - h) + 6 * s * s * side,
    );
  }

  // The two trails share the three ascending cubics. Only the aqua strand
  // reflects and lifts at the second crossing.
  Offset cubic(double u, Offset a, Offset b, Offset d, Offset e) {
    final v = 1 - u;
    final p = v * v * v, r = 3 * v * v * u, s = 3 * v * u * u, w = u * u * u;
    return Offset(
      p * a.dx + r * b.dx + s * d.dx + w * e.dx,
      p * a.dy + r * b.dy + s * d.dy + w * e.dy,
    );
  }

  final Offset point;
  if (q <= .747) {
    point = cubic(
      _unit(q, .598, .747),
      const Offset(196, 381),
      const Offset(300, 321),
      const Offset(357, 361),
      const Offset(347, 277),
    );
  } else if (q <= .892) {
    point = cubic(
      _unit(q, .747, .892),
      const Offset(347, 277),
      const Offset(337, 194),
      const Offset(58, 269),
      const Offset(46, 209),
    );
  } else {
    point = cubic(
      _unit(q, .892, _silkFinish),
      const Offset(46, 209),
      const Offset(43, 195),
      const Offset(57, 180),
      const Offset(41, 169),
    );
  }
  final x = aqua ? 392 - point.dx : point.dx;
  final y = aqua
      ? point.dy + 27 * _pulse(q, .677, .909) - 15 * _pulse(q, .84, 1.011)
      : point.dy;
  final wind = _smooth(t - q, .008, .407) * (1 - _smooth(q, .887, 1.013));
  return Offset(x + .19 * wind * (195 - x), y - 26 * wind);
}

// A cross section has a tangent, a rolling normal and a slight bow through
// its centre. The gold edge stays on one side even as the normal turns over.
class _SilkSection {
  _SilkSection(this.q, double t, double life, bool aqua)
    : at = _silkPosition(q, t, aqua) {
    final low = _silkPosition(math.max(_silkStart, q - .0006), t, aqua);
    final high = _silkPosition(math.min(_silkFinish, q + .0006), t, aqua);
    final tangent = high - low;
    axis = tangent / math.max(.000001, tangent.distance);
    final age = t - q;
    final phase = aqua ? 2.34 : -.25;
    final angle = phase + 14.64 * (q - _silkStart) - 3.63 * (t - _silkStart);
    cs = math.cos(angle);
    sn = math.sin(angle);
    shade = .51 + .49 * math.sin((q - .527) * 26 - t * 4.7 + phase);
    fade =
        _smooth(q, _silkStart, .054) *
        _smooth(age, -.005, .043) *
        (1 - _smooth(age, life * .57, life - .025)) *
        (1 - _smooth(q, .953, _silkFinish));
    radius =
        17.1 *
        _smooth(q, _silkStart, .069) *
        _smooth(age, -.005, .09) *
        (1 - _smooth(age, life * .46, life)) *
        (1 - _smooth(q, .952, _silkFinish)) *
        (1 + .137 * math.cos(23 * q - 8 * t)) *
        (1 - .39 * _smooth(q, .732, 1.02)) *
        (.64 + .36 * _smooth(q, .03, .41));
  }

  final double q;
  final Offset at;
  late final Offset axis;
  late final double cs, sn, shade, radius, fade;

  Offset cross(double u) {
    final x = radius * (u * cs + .19 * (1 - u * u) * sn);
    final y = radius * u * .59 * sn;
    return Offset(
      at.dx - axis.dy * x + axis.dx * y,
      at.dy + axis.dx * x + axis.dy * y,
    );
  }
}

const _blueSilk = [
  0x1632b6,
  0x2f66ff,
  0x45a0ff,
  0xb7e0ff,
  0xf0fcff,
  0x7cceff,
  0x3889ff,
  0x1f4fea,
  0x133fd0,
];
const _aquaSilk = [
  0x0d7ccf,
  0x07a8f0,
  0x49c4fe,
  0xaeebff,
  0xf6ffff,
  0x88eaff,
  0x28bbf7,
  0x1c7bf6,
  0x1855da,
];
const _silkStride = 9;

final _backSilkGrid = _SilkGrid([
  for (var j = 0; j < 56; j++) _silkStart + (_silkPass - _silkStart) * j / 56,
  _silkPass,
]);
final _frontSilkGrid = _SilkGrid([
  for (var j = 0; j < 60; j++) _silkPass + (.598 - _silkPass) * j / 60,
  for (var j = 0; j < 36; j++) .598 + (.747 - .598) * j / 36,
  for (var j = 0; j < 46; j++) .747 + (.892 - .747) * j / 46,
  for (var j = 0; j < 26; j++) .892 + (_silkFinish - .892) * j / 26,
  _silkFinish,
]);

// Depth depends on flight time alone. Sort the two strands once, then send
// both as a single indexed mesh per pass, clipping to the live tail.
class _SilkGrid {
  _SilkGrid(this.times) {
    for (var j = 0; j < times.length - 1; j++) {
      final depth = math.cos(((times[j] + times[j + 1]) * .5 - .58) * 14.5);
      order.add((j, false, depth));
      order.add((j, true, -depth));
    }
    order.sort((a, b) => a.$3.compareTo(b.$3));
  }

  final List<double> times;
  final order = <(int, bool, double)>[];

  void paint(Canvas c, double t, double life, double from, double to) {
    var first = 0, last = times.length - 1;
    while (times[first + 1] <= from) {
      first++;
    }
    while (times[last - 1] >= to) {
      last--;
    }
    final count = last - first + 1;
    final total = count * _silkStride * 2;
    final xy = Float32List(total * 2);
    final argb = Int32List(total);
    final indices = Uint16List((count - 1) * 2 * (_silkStride - 1) * 6);
    final blue = <_SilkSection>[], aqua = <_SilkSection>[];
    var v = 0;
    for (final right in const [false, true]) {
      final table = right ? _aquaSilk : _blueSilk;
      final strand = right ? aqua : blue;
      for (var j = first; j <= last; j++) {
        final q = j == first ? from : (j == last ? to : times[j]);
        final row = _SilkSection(q, t, life, right);
        strand.add(row);
        final shade = row.shade;
        final shadow = (1 - shade) * .14 + .08 * row.sn.abs();
        final light = .43 * shade * shade + .21 * (1 - row.cs.abs());
        final opacity = ((.86 + .1 * shade) * row.fade * 255).round() << 24;
        for (var i = 0; i < _silkStride; i++) {
          final u = i / 4 - 1;
          final point = row.cross(u);
          xy[v * 2] = point.dx;
          xy[v * 2 + 1] = point.dy;
          final f = .5 + .5 * math.cos(q * 66 - 9.6 * t + u * .88);
          final cube = f * f * f;
          final dim = 1 - light - .26 * cube * cube;
          final rgb = table[i];
          final r = (255 - (255 - (rgb >> 16)) * 1.04) * (1 - shadow * 1.45);
          final g = ((rgb >> 8) & 255) * (1 - shadow * .96);
          final b = (rgb & 255) * (1 - shadow * .38);
          argb[v] =
              opacity |
              ((255 - (255 - r) * dim).round() << 16) |
              ((255 - (255 - g) * dim).round() << 8) |
              (255 - (255 - b) * dim).round();
          v++;
        }
      }
    }
    var z = 0;
    for (final (row, right, _) in order) {
      if (row < first || row >= last) continue;
      final a = (row - first + (right ? count : 0)) * _silkStride;
      for (var i = a; i < a + _silkStride - 1; i++) {
        final next = i + _silkStride;
        indices[z++] = i;
        indices[z++] = i + 1;
        indices[z++] = next;
        indices[z++] = i + 1;
        indices[z++] = next + 1;
        indices[z++] = next;
      }
    }
    assert(v == total && z == indices.length);
    final mesh = ui.Vertices.raw(
      ui.VertexMode.triangles,
      xy,
      colors: argb,
      indices: indices,
    );
    try {
      c.drawVertices(mesh, BlendMode.srcOver, Paint()..color = _white);
    } finally {
      mesh.dispose();
    }
    _silkEdges(c, t, blue, -1);
    _silkEdges(c, t, aqua, 1);
  }
}

void _silkEdges(Canvas c, double t, List<_SilkSection> rows, double side) {
  final first = rows.first, head = rows.last;
  final active = _smooth(t, _silkStart, .079) * (1 - _smooth(t, 1.027, 1.3055));
  if (head.q - first.q < .003 || active <= .001) return;
  Path threads(List<double> edges) {
    final path = Path();
    for (final edge in edges) {
      final start = first.cross(edge);
      path.moveTo(start.dx, start.dy);
      for (var j = 1; j < rows.length; j++) {
        final p = rows[j].cross(edge);
        path.lineTo(p.dx, p.dy);
      }
    }
    return path;
  }

  void stroke(Path path, double width, double alpha, [Color color = _white]) {
    final ink = _line(Paint()..color = _tone(color, alpha * active), width)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    c.drawPath(path, ink);
  }

  stroke(threads(const [-1, 1]), .82, .74);
  stroke(threads([for (var j = 1; j < 9; j++) -1 + 2 * j / 9]), .49, .45);
  stroke(threads(const [-1.18, 1.28]), .64, .88);
  stroke(threads(const [1.57]), .41, .48);
  final seam = threads([side * 1.052]);
  stroke(seam, 2.72, .59, const Color(0xfffff7ce));
  final gold = _band(first.at, head.at, [
    for (final rgb in const [
      0xffeb840f,
      0xffffca3e,
      0xffffffdc,
      0xffffd965,
      0xffed9415,
      0xfffff9bd,
      0xfff7a300,
    ])
      _tone(Color(rgb), active),
  ]);
  c.drawPath(
    seam,
    _line(gold, 1.4)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
  for (var j = 0; j < 4; j++) {
    final fraction = (t * 2.18 + .25 * j) % 1;
    final row = rows[(fraction * rows.length).floor()];
    if (row.radius < 2) continue;
    final pos = row.cross(side * 1.08);
    final shine = active * .9 * math.sin(fraction * math.pi);
    _coinGleam(c, pos.dx, pos.dy, 4.9, shine, -.43);
  }
  if ((head.q - math.min(t, _silkFinish)).abs() < .001) {
    final bright =
        _smooth(t, _silkStart, .104) * (1 - _smooth(t, 1.013, 1.107));
    final radius = 16.5 + 3.8 * _smooth(t, .893, 1.034);
    _coinGleam(c, head.at.dx, head.at.dy, radius, bright, -.53 + t * .41);
  }
}

void _silkRings(Canvas c, double t) {
  final d = _unit(t, .908, 1.247);
  if (d <= 0 || d >= 1) return;
  final p = 1 - (1 - d) * (1 - d) * (1 - d);
  final fade = _smooth(d, 0, .137) * (1 - _smooth(d, .11, .953));
  c.save();
  c.translate(185, 381.5);
  c.rotate(-.18);
  for (var j = 0; j < 3; j++) {
    final u = math.max(0.0, p - j * .06);
    final alpha = fade * (.66 - j * .095);
    final edge = _tone(Color(j == 1 ? 0xffffb12b : 0xff8dc5fe), alpha);
    final shine = _tone(_white, alpha);
    final ink = _band(const Offset(-75, 0), const Offset(75, 0), [
      const Color(0x0085c7ff),
      edge,
      shine,
      shine,
      edge,
      const Color(0x0086c2ff),
    ]);
    c.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: 64 + 208 * u,
        height: 54 + 82 * u,
      ),
      _line(ink, j == 1 ? 1.22 : .87),
    );
  }
  c.restore();
}

// The spark positions belong to the flight, independent of refresh rate.
// The few symbols at the tips are small reusable paths so no text layouts or
// offscreen images are needed while the ribbons move.
double _silkNoise(double id) {
  final value = math.sin(id * 13.8245 + 43.37) * 5421.651;
  return value - value.floor();
}

class _SilkSpark {
  _SilkSpark(this.index, this.aqua) {
    final id = index * 119.0 + (aqua ? 113 : 108) * 21;
    r = _silkNoise(id + 1);
    k = _silkNoise(id + 2);
    h = _silkNoise(id + 14);
    born = _silkStart + (_silkFinish - _silkStart) * _silkNoise(id + 5);
  }

  final int index;
  final bool aqua;
  late final double r, k, h, born;
}

final _silkEmbers = [
  for (final aqua in const [false, true])
    for (var i = 0; i < 228; i++) _SilkSpark(i, aqua),
];

final _silkMarks = [
  Path()..addOval(const Rect.fromLTRB(-.21, -.34, .21, .34)),
  Path()
    ..moveTo(-.15, -.2)
    ..lineTo(.02, -.34)
    ..lineTo(.02, .34)
    ..moveTo(-.17, .34)
    ..lineTo(.2, .34),
  for (final s in const [-1.0, 1.0]) ...[
    Path()
      ..moveTo(-.21 * s, -.24)
      ..lineTo(.21 * s, 0)
      ..lineTo(-.21 * s, .24),
    Path()
      ..moveTo(-.1 * s, -.35)
      ..lineTo(.13 * s, -.35)
      ..lineTo(.13 * s, .35)
      ..lineTo(-.1 * s, .35),
  ],
  Path()
    ..moveTo(0, -.26)
    ..lineTo(0, .26)
    ..moveTo(-.26, 0)
    ..lineTo(.26, 0),
  Path()
    ..moveTo(-.22, -.09)
    ..lineTo(.22, -.09)
    ..moveTo(-.22, .09)
    ..lineTo(.22, .09),
];

void _silkSparks(Canvas c, double t, double life) {
  if (t <= _silkStart || t >= _silkFinish + .331) return;
  final point = Paint();
  final symbol = _line(Paint(), .094)
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final seed in _silkEmbers) {
    final z = (t - seed.born) / (.14 + seed.r * .191);
    if (z <= 0 || z >= 1) continue;
    final section = _SilkSection(seed.born, t, life, seed.aqua);
    final pos = section.cross((seed.k > .5 ? 1.0 : -1.0) * (1 + 1.23 * seed.h));
    final x = pos.dx + (seed.h - .53) * z * 52 + section.axis.dx * 13 * z;
    final y =
        pos.dy -
        (seed.r * 24 + 4) * z +
        5 * math.sin(z * 2 * math.pi + seed.index);
    final alpha =
        _smooth(z, 0, .18) *
        (1 - _smooth(z, .38, 1)) *
        (.6 + .4 * seed.k) *
        _smooth(y, 119, 145) *
        (1 - _smooth(y, 496, 536));
    if (alpha < .005) continue;
    final ink = seed.k < .36
        ? const Color(0xffed9908)
        : (seed.aqua ? const Color(0xff079ee7) : const Color(0xff2657f5));
    if (seed.index % 4 == 0 && seed.born > .71) {
      final step = (t * 15 + _silkNoise((seed.index + 27) * 6.0) * .96).floor();
      final key = _silkNoise(129 + (seed.index + 27) * 4.03 + step * 23.7);
      final glyph = _silkMarks[(key * _silkMarks.length).floor()];
      symbol.color = _tone(ink, alpha * .66);
      c.save();
      c.translate(x, y);
      c.rotate(.81 * math.sin(3.5 * z + seed.index));
      c.scale(5.2 + 6.5 * seed.r);
      c.drawPath(glyph, symbol);
      c.restore();
    } else if (seed.index % 17 == 0) {
      _coinGleam(c, x, y, 4.8 * seed.h + 2.8, alpha * .96, -.47);
    } else {
      point.color = _tone(seed.k > .75 ? _white : ink, .74 * alpha);
      c.drawCircle(Offset(x, y), .35 + 1.08 * seed.r, point);
    }
  }
}
