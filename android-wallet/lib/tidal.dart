import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

part 'confluence.dart';
part 'tidal_drop.dart';

enum TidalEntrance { goldTrail, ripple, confluence }

/// Share timing and visibility handling between the dashboard illustration
/// and the original Tidal surface on Wallet options.
class TidalBand extends StatefulWidget {
  const TidalBand({
    super.key,
    required this.entrance,
    required this.clock,
    required this.drift,
    this.showLineStars = false,
  });
  final TidalEntrance entrance;
  final Animation<double> clock;
  final bool drift;
  final bool showLineStars;
  @override
  State<TidalBand> createState() => _TidalBandState();
}

class _TidalBandState extends State<TidalBand> with WidgetsBindingObserver {
  // The entrance runs at display cadence. Only the thin water surface
  // repaints during the six-second idle loop, capped at 24 frames/sec.
  final _phase = ValueNotifier<double>(0);
  ImageStream? _skyStream;
  ImageInfo? _sky;
  late final _listener = ImageStreamListener((info, synchronous) {
    _sky?.dispose();
    _sky = info;
    if (!synchronous && mounted) setState(() {});
  });

  void _resolveSky() {
    if (widget.entrance == TidalEntrance.confluence) {
      if (_skyStream != null) return;
      _skyStream = skyRibbon.resolve(ImageConfiguration.empty)
        ..addListener(_listener);
    } else {
      _releaseSky();
    }
  }

  void _releaseSky() {
    _skyStream?.removeListener(_listener);
    _skyStream = null;
    _sky?.dispose();
    _sky = null;
  }

  Timer? _timer;
  bool _quiet = true;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.clock.addStatusListener(_status);
    _resolveSky();
  }

  @override
  void didUpdateWidget(TidalBand old) {
    super.didUpdateWidget(old);
    if (old.entrance != widget.entrance) _resolveSky();
    if (old.clock != widget.clock) {
      old.clock.removeStatusListener(_status);
      widget.clock.addStatusListener(_status);
    }
    _schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _quiet =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  void _status(AnimationStatus _) => _schedule();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _schedule();

  void _schedule() {
    // A timer is independent of Flutter's frame clock. Stop it immediately
    // when the scene is covered, even if disposal waits for the next frame.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_quiet ||
        !widget.drift ||
        !widget.clock.isCompleted ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    final start = _phase.value;
    _timer = Timer.periodic(const Duration(microseconds: 41667), (tick) {
      _phase.value = (start + tick.tick / 144) % 1;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.clock.removeStatusListener(_status);
    _releaseSky();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = widget.clock;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: clock,
            builder: (_, _) => CustomPaint(
              key: clock.value >= 1 || _quiet
                  ? const ValueKey('tidal-surface')
                  : const ValueKey('gold-thread'),
              willChange: !_quiet && (widget.drift || !clock.isCompleted),
              painter: widget.entrance == TidalEntrance.confluence
                  ? _ConfluencePainter(
                      _quiet ? .85 : clock.value * .85,
                      _phase,
                      _sky?.image,
                    )
                  : _TidalPainter(
                      widget.entrance,
                      _quiet ? .85 : clock.value * .85,
                      _phase,
                      widget.showLineStars,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

const _pi = math.pi, _turn = _pi * 2;
const _clear = Color(0x00ffffff), _white = Colors.white;
double _unit(double x, double a, double b) =>
    ((x - a) / (b - a)).clamp(0.0, 1.0);
double _smooth(double x, double a, double b) {
  final u = _unit(x, a, b);
  return u * u * (3 - 2 * u);
}

double _seed(int i) {
  final a = math.sin(i * 11.1 + 4.823) * 29315.955;
  return a - a.floor();
}

ui.Shader _gradient(Offset a, Offset b, List<Color> colors) =>
    ui.Gradient.linear(
      a,
      b,
      colors,
      List.generate(
        colors.length,
        (i) => i / (colors.length - 1),
        growable: false,
      ),
    );
void _glow(Canvas c, Offset at, double rx, double ry, List<Color> colors) {
  if (rx <= 0 || ry <= 0) return;
  c.save();
  c.translate(at.dx, at.dy);
  c.scale(rx, ry);
  c.drawCircle(
    Offset.zero,
    1,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        1,
        colors,
        List.generate(
          colors.length,
          (i) => i / (colors.length - 1),
          growable: false,
        ),
      ),
  );
  c.restore();
}

final _star = Path()
  ..moveTo(0, -1.22)
  ..quadraticBezierTo(.09, -.08, 1, 0)
  ..quadraticBezierTo(.09, .08, 0, 1.22)
  ..quadraticBezierTo(-.09, .08, -1, 0)
  ..quadraticBezierTo(-.09, -.08, 0, -1.22)
  ..close();
void _glint(Canvas c, Offset at, double radius, Color color) {
  if (color.a <= 0 || radius <= 0) return;
  _glow(c, at, radius * 2.9, radius * 2.9, [
    color.withValues(alpha: color.a * .32),
    color.withValues(alpha: 0),
  ]);
  final paint = Paint()..color = color;
  c.save();
  c.translate(at.dx, at.dy);
  c.rotate(.17);
  c.scale(radius);
  c.drawPath(_star, paint);
  c.scale(.54);
  c.drawPath(_star, paint..color = _white.withValues(alpha: color.a));
  c.restore();
}

void _sphere(
  Canvas c,
  Offset at,
  double radius,
  int tone, [
  double opacity = 1,
]) {
  if (opacity <= 0 || radius <= 0) return;
  const palettes = [
    [0xfffffde1, 0xffffdc69, 0xffffb42d, 0xfff88700, 0xffffd546, 0xffad590e],
    [0xfff2fbff, 0xff66bcff, 0xff2466ff, 0xff0932d2, 0xff4395ff, 0xff0738a6],
    [0xffffffff, 0xffffffff, 0xffeef7ff, 0xffabc6ff, 0xffaad1ff, 0xff568af9],
  ];
  c.save();
  c.translate(at.dx, at.dy);
  c.scale(radius);
  final paint = Paint()
    ..shader = ui.Gradient.radial(
      const Offset(-.3, -.44),
      1.37,
      [for (final v in palettes[tone]) Color(v).withValues(alpha: opacity)],
      const [0, .21, .56, .78, .951, 1],
    );
  c.drawCircle(Offset.zero, 1, paint);
  c.rotate(-.46);
  paint
    ..shader = null
    ..color = _white.withValues(alpha: .72 * opacity);
  c.drawOval(const Rect.fromLTWH(-.58, -.86, .86, .26), paint);
  c.drawArc(
    const Rect.fromLTWH(-.89, -.89, 1.78, 1.78),
    .93,
    1.32,
    false,
    paint
      ..strokeWidth = .075
      ..style = PaintingStyle.stroke,
  );
  c.restore();
}

class _TidalPainter extends CustomPainter {
  _TidalPainter(this.kind, this.time, this.phase, this.showLineStars)
    : super(repaint: phase);
  final TidalEntrance kind;
  final double time;
  final ValueNotifier<double> phase;
  final bool showLineStars;

  @override
  bool shouldRepaint(_TidalPainter old) =>
      old.kind != kind ||
      old.time != time ||
      old.phase != phase ||
      old.showLineStars != showLineStars;
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    c.save();
    c.clipRect(Offset.zero & size);
    c.translate(0, size.height - 59);
    c.scale(size.width / 393, 1);
    final p = (.137 + time / 6 + phase.value) % 1;
    final water = _Surface(p, showLineStars: showLineStars);
    if (time >= .82) {
      water.paint(c);
    } else if (kind == TidalEntrance.goldTrail) {
      water.paint(c);
      water.trail(c, time);
    } else {
      if (time > .35) {
        final k = _unit(time, .35, .82);
        final sy =
            .01 + .99 * _smooth(k, 0, 1) + .35 * math.pow(math.sin(_pi * k), 2);
        final sx = .035 + .965 * (1 - math.pow(1 - k, 2.25));
        c.save();
        c.translate(196.5, 0);
        c.scale(sx, sy);
        c.translate(-196.5, 0);
        water.paint(c);
        c.restore();
        final half = 196.5 * sx, edge = math.min(37.0, half);
        final alpha = 1 - _smooth(k, .63, .95);
        if (alpha > 0) {
          for (final sign in [-1, 1]) {
            final x = 196.5 + sign * half;
            c.drawRect(
              Rect.fromLTRB(
                sign < 0 ? 0 : x - edge,
                -52,
                sign < 0 ? x + edge : 393,
                52,
              ),
              Paint()
                ..shader = _gradient(Offset(x, 0), Offset(x - sign * edge, 0), [
                  _white.withValues(alpha: alpha),
                  _white.withValues(alpha: alpha * .6),
                  _clear,
                ]),
            );
          }
        }
      }
      _drop(c, time);
    }
    c.restore();
  }
}

/// Coordinates match the 393 pt Tidal drawing. The moving bead, the line
/// behind it and the idle wave all evaluate the same filament function.
class _Surface {
  _Surface(this.p, {required this.showLineStars})
    : q = p * _turn,
      sw = .46 * math.sin(p * _turn),
      sway = .27 * math.cos(p * _turn);
  final double p, q, sw, sway;
  final bool showLineStars;
  double water(double x, double f) {
    final t = x / 393, u = 1.75 * t * _turn + sw + f * 2.85 - 1.55;
    return 18 * math.sin(u * .78 + .35 * math.sin(5 * t)) +
        9 * math.sin(t * _turn - 2.9 * f - sway) +
        7.5 * (f - .5) +
        .9 * math.sin(q + 6 * f);
  }

  double filament(double x) => water(x, .83) - 2 + 7 * math.cos(x / 62 + q);
  static final _wave = _gradient(Offset.zero, const Offset(393, 0), const [
    Color(0xff227bff),
    Color(0xff1d5bfe),
    Color(0xff1655ea),
    Color(0xff83bbff),
    Color(0xff2960f4),
    Color(0xff187eff),
    Color(0xff519eff),
  ]);
  static final _gold = _gradient(Offset.zero, const Offset(393, 0), const [
    Color(0xfffdc555),
    Color(0xffe59409),
    Color(0xffffde67),
    Color(0xfff7a915),
    Color(0xffffedaa),
    Color(0xffef9c11),
    Color(0xffffcd42),
  ]);
  static final _mesh = Float32List(2 * 134);
  // Each row rewrites the same point buffer. Keep the eight views into it
  // instead of creating them for all 21 rows on every frame.
  static final _runs = [
    for (var i = 0; i < 134; i += 17)
      Float32List.sublistView(_mesh, i * 2, math.min(134, i + 17) * 2),
  ];

  void paint(Canvas c) {
    for (var j = 0; j < 9; j++) {
      final x = j * 49.1;
      _glow(c, Offset(x, water(x, .41)), 70, 28, const [
        Color(0x439fc5ff),
        Color(0x1ebce4ff),
        _clear,
      ]);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..shader = _wave
      ..strokeWidth = .5;
    for (var j = 0; j < 34; j++) {
      final f = j / 33;
      final path = Path()..moveTo(-1, water(-1, f));
      for (double x = 2; x <= 397; x += 3) {
        path.lineTo(x, water(x, f));
      }
      c.drawPath(
        path,
        pen..color = _white.withValues(alpha: .078 + math.sin(_pi * f) * .12),
      );
    }
    // Batch round mesh points by row so the six second swell doesn't need
    // thousands of individual draw calls or widget rebuilds per frame.
    pen.strokeCap = StrokeCap.round;
    for (var j = 0; j < 21; j++) {
      final f = j / 20;
      for (int i = 0; i < 134; i++) {
        final x = (i - 8) * 3.56 + f * 22;
        _mesh[2 * i] = x;
        _mesh[2 * i + 1] = water(x, f);
      }
      pen.color = _white.withValues(alpha: .2 + .5 * f);
      // Divide each row into short runs to track the articulated dot sizes.
      for (final points in _runs) {
        final x = points[0] + 28;
        pen.strokeWidth =
            2 *
            (.32 +
                .44 * (.51 + .49 * math.cos(x / 56 + f * 2.2 + .91)) +
                .19 * f);
        c.drawRawPoints(ui.PointMode.points, points, pen);
      }
    }
    final strand = Path()..moveTo(-2, filament(-2));
    for (double x = 0; x <= 396; x += 2) {
      strand.lineTo(x, filament(x));
    }
    c.drawPath(
      strand,
      pen
        ..shader = null
        ..color = const Color(0xc9ffffff)
        ..strokeWidth = 3.2,
    );
    c.drawPath(
      strand,
      pen
        ..color = _white
        ..shader = _gold
        ..strokeWidth = 1.16,
    );
    if (showLineStars) {
      for (var j = 0; j < 4; j++) {
        final x = 36 + j * 105 + 18 * math.sin(q + j);
        _glint(
          c,
          Offset(x, filament(x)),
          j == 1 ? 4.2 : 3,
          const Color(0xffffa816),
        );
      }
    }
    final fill = Paint();
    for (var i = 0; i < 32; i++) {
      final x = _seed(94 + i) * 393, f = (_seed(i + 536) + p) % 1;
      final y = water(x, .53) - f * 24;
      final alpha = _unit(y, -39, -29) * math.sin(_pi * f) * .85;
      fill.color = Color(
        i % 6 == 0 ? 0xffedab1a : 0xff75a1ff,
      ).withValues(alpha: alpha);
      c.drawCircle(Offset(x, y), .48 + 1.07 * _seed(i), fill);
    }
    c.drawRect(
      const Rect.fromLTRB(0, -62, 393, -33),
      fill
        ..color = _white
        ..shader = ui.Gradient.linear(
          const Offset(0, -45),
          const Offset(0, -33),
          const [_white, _clear],
        ),
    );
    c.drawRect(
      const Rect.fromLTRB(0, 29, 393, 59),
      fill
        ..shader = ui.Gradient.linear(
          const Offset(0, 29),
          const Offset(0, 45),
          const [_clear, _white],
        ),
    );
  }

  void trail(Canvas c, double t) {
    final a = _unit(t, .04, .73);
    final lead = -15 + 447 * (_smooth(a, 0, 1) * .64 + a * .36),
        start = lead - 155;
    final mask = 1 - _smooth(t, .50, .82);
    c.drawRect(
      const Rect.fromLTRB(0, -64, 393, 58),
      Paint()
        ..shader = _gradient(Offset(lead - 107, 0), Offset(lead + 5, 0), [
          _clear,
          _white.withValues(alpha: .66 * mask),
          _white.withValues(alpha: mask),
        ]),
    );
    final strength = _smooth(t, .018, .115) * (1 - _smooth(t, .6, .8));
    if (strength <= 0) return;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..color = _white.withValues(alpha: strength)
      ..shader = _gradient(Offset(start, 0), Offset(lead, 0), const [
        Color(0x00216eff),
        Color(0x9c3883ff),
        Color(0xff8fdaff),
        Color(0xff1656fe),
      ]);
    for (int j = 0; j < 12; j++) {
      final path = Path();
      for (int i = 0; i <= 155; i++) {
        final x = start + i, h = _unit(lead - x, 0, 113);
        final z =
            filament(x) * (1 - h) +
            h * water(x, j / 11) +
            (j - 5.5) * 5.6 * math.sin(_pi * h);
        if (i == 0) {
          path.moveTo(x, z);
        } else {
          path.lineTo(x, z);
        }
      }
      c.drawPath(path, pen..strokeWidth = j % 4 == 0 ? 1.14 : .58);
    }
    final line = Path()..moveTo(start - 24, filament(start - 24));
    for (int i = 1; i <= 179; i++) {
      final x = start - 24 + i;
      line.lineTo(x, filament(x));
    }
    c.drawPath(
      line,
      pen
        ..strokeWidth = 4.5
        ..shader = _gradient(Offset(start, 0), Offset(lead, 0), const [
          _clear,
          Color(0xe5ffffff),
          _white,
        ]),
    );
    c.drawPath(
      line,
      pen
        ..strokeWidth = 2.4
        ..shader = _gradient(Offset(start, 0), Offset(lead, 0), const [
          Color(0x00ffaa00),
          Color(0xffffe693),
          Color(0xffffa10b),
          Color(0xffe59707),
        ]),
    );
    final particle = Paint();
    for (int i = 0; i < 178; i++) {
      final m = (_seed(i + 267) + t * 1.58) % 1;
      final x = lead - m * 177 + 14 * _seed(i + 53),
          spread = _seed(i + 30) * 2 - 1;
      if (x < -10 || x > 403) continue;
      final y =
          filament(x) +
          spread * (2 + 53 * math.sin(m * _pi)) +
          m * 15 * math.sin(t * 10 + i * 2);
      final alpha =
          strength *
          (1 - m) *
          (.34 + .66 * _seed(i + 8)) *
          _smooth(y, -56, -37) *
          (1 - _smooth(y, 34, 45));
      if (alpha <= 0) continue;
      if (i % 9 == 0) {
        _glint(
          c,
          Offset(x, y),
          2.5 + 3 * _seed(i + 188),
          const Color(0xffffad09).withValues(alpha: alpha),
        );
      } else {
        c.drawCircle(
          Offset(x, y),
          .55 + 1.28 * _seed(169 + i),
          particle
            ..color = Color(
              i % 3 == 0 ? 0xfffbb223 : 0xff2d72ff,
            ).withValues(alpha: alpha),
        );
      }
    }
    final bead = Offset(lead, filament(lead));
    _glow(c, bead, 47, 41, [
      const Color(0xffffbe46).withValues(alpha: .675 * strength),
      const Color(0xffffe092).withValues(alpha: .345 * strength),
      const Color(0x00fff2a2),
    ]);
    _glow(c, bead + const Offset(5, -5), 22, 21, [
      _white.withValues(alpha: strength),
      _clear,
    ]);
    _sphere(c, bead, 9.2 + 1.2 * math.cos(13 * t), 0, strength);
    _glint(
      c,
      bead - const Offset(4, 5),
      5.4,
      const Color(0xfffff8e5).withValues(alpha: strength),
    );
  }
}
