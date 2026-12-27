import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

import 'inlay.dart' show inlayMark;
import 'motion.dart' show wordmark, Pace;

part 'nest.dart';

Paint _wash(Offset from, Offset to, List<int> colors, [List<double>? stops]) =>
    Paint()
      ..shader = ui.Gradient.linear(
        from,
        to,
        colors.map(Color.new).toList(growable: false),
        stops ??
            List<double>.generate(
              colors.length,
              (i) => i / (colors.length - 1),
            ),
      );

Paint _halo(Offset centre, double radius, int color) => Paint()
  ..shader = ui.Gradient.radial(centre, radius, [
    Color(color),
    Color(color & 0xffffff),
  ]);

Paint _shadow(int color, double sigma) => Paint()
  ..color = Color(color)
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

Paint _line(Paint paint, double width) => paint
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round;

class WelcomeArt extends StatelessWidget {
  const WelcomeArt({
    super.key,
    this.emblem,
    this.intro = const AlwaysStoppedAnimation(1),
    this.origin = Offset.zero,
  });
  final Widget? emblem;
  final Animation<double> intro;
  final Offset origin;
  static const _width = 393.0, _height = 534.0;
  static const _buttonTop = 480.1506024096386;
  static const aspectRatio = _width / _buttonTop;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'CoinSnug',
    textDirection: TextDirection.ltr,
    excludeSemantics: true,
    child: IgnorePointer(
      child: _NestComposition(intro: intro, origin: origin, emblem: emblem),
    ),
  );
}

/// Draw the Horizon strands directly into the page, fading to its paper
/// colour at both ends. The inlaid emblem shares the launch image asset.
class _Horizon extends CustomPainter {
  const _Horizon();
  static const area = Rect.fromLTWH(0, 0, 393, 534);
  static const paper = Color(0xfff8f9fd);
  Paint line(int col, double width) => Paint()
    ..color = Color(col)
    ..strokeWidth = width
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round;
  void halo(Canvas c, Offset o, double radius, int col) {
    c.drawRect(
      area,
      Paint()
        ..shader = ui.Gradient.radial(o, radius, [
          Color(col),
          Color(col & 0x00ffffff),
        ]),
    );
  }

  Paint band(
    List<Color> colors,
    List<double> stops, [
    Offset a = const Offset(-7, 345),
    Offset b = const Offset(404, 363),
  ]) => Paint()..shader = ui.Gradient.linear(a, b, colors, stops);
  void horizon(Canvas c) {
    halo(c, const Offset(175, 191), 230, 0xfaffffff);
    halo(c, const Offset(252, 164), 131, 0x24ffe1ad);
    halo(c, const Offset(113, 351), 187, 0x4980adff);
    halo(c, const Offset(386, 301), 188, 0x1d1e51c0);
    // Dynamic curves cut from a single guilloche sheet.
    Path wave(double t) => Path()
      ..moveTo(-35, 258 + t * 122)
      ..cubicTo(73, 416 - 117 * t, 145, 407 - 71 * t, 225, 355 + 24 * t)
      ..cubicTo(305, 303 + 119 * t, 341, 242 + 100 * t, 415, 145 + 141 * t);
    final wash = Path()
      ..moveTo(-15, 285)
      ..cubicTo(94, 414, 184, 391, 252, 351)
      ..cubicTo(320, 309, 346, 220, 410, 153)
      ..lineTo(426, 483)
      ..lineTo(-20, 490)
      ..close();
    c.drawPath(
      wash,
      band(
        const [Color(0x003565f7), Color(0x313d6ee5), Color(0x00d8eeff)],
        const [0, .56, 1],
        const Offset(0, 205),
        const Offset(0, 457),
      ),
    );
    c.drawPath(
      wave(.47),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 43
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 23)
        ..color = const Color(0x526799ff),
    );
    final gold =
        band(
            const [
              Color(0xffcb8613),
              Color(0xffffdc74),
              Color(0xffbc7511),
              Color(0xffffce60),
              Color(0xffffe8a4),
              Color(0xffcb8728),
            ],
            const [0, .17, .38, .53, .81, 1],
          )
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.42;
    for (int i = 0; i < 42; i++) {
      final t = i / 41;
      final path = wave(t);
      final alpha = .55 + .42 * math.cos(t * 3.3);
      final p =
          band(
              [
                const Color(0xff3e7bfd),
                Color.lerp(
                  const Color(0xff2156e9),
                  const Color(0xff527dec),
                  t,
                )!,
                const Color(0xff6f9cff),
                const Color(0xff2b62f7),
                const Color(0xff164299),
                const Color(0xff4c7bed),
              ],
              const [0, .2, .38, .56, .71, 1],
            )
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.08 - .44 * t;
      p.color = Color.fromRGBO(255, 255, 255, .25 + alpha * .73);
      c.drawPath(path.shift(const Offset(.3, 1.13)), line(0x92ffffff, .78));
      c.drawPath(path, p);
    }
    c.drawPath(wave(-.046).shift(const Offset(0, -2.3)), gold);
    c.drawPath(wave(-.046).shift(const Offset(0, -3.6)), line(0xf0ffffff, .82));
    c.drawPath(wave(-.046).shift(const Offset(0, -11)), line(0x425f81cd, .84));
  }

  @override
  void paint(Canvas c, Size s) {
    if (s.isEmpty) return;
    c.save();
    c.scale(s.width / WelcomeArt._width, s.height / WelcomeArt._height);
    c.clipRect(area);
    c.drawRect(area, Paint()..color = paper);
    horizon(c);
    const inAt = .18, outAt = .762, end = .9;
    const clear = Color(0x00f8f9fd);
    c.drawRect(
      area,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          area.bottomLeft,
          const [
            paper,
            Color(0xe4f8f9fd),
            Color(0x50f8f9fd),
            clear,
            clear,
            Color(0x45f8f9fd),
            Color(0xdaf8f9fd),
            paper,
            paper,
          ],
          [
            0,
            inAt * .2,
            inAt * .7,
            inAt,
            outAt,
            outAt + .33 * (end - outAt),
            outAt + .75 * (end - outAt),
            end,
            1,
          ],
        ),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_Horizon old) => false;
}

/// Stillwater shares the reference drawing's 393-point horizontal grid.
/// Anchor the wave to the actions so a taller balance or wrapped status
/// adds space above it, never under the text.
class WalletArt extends StatelessWidget {
  const WalletArt({super.key, required this.unlocked});
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    final enter = unlocked && !MediaQuery.disableAnimationsOf(context);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            const RepaintBoundary(child: CustomPaint(painter: _Stillwater())),
            if (enter)
              RepaintBoundary(
                child: TweenAnimationBuilder<double>(
                  duration: const Duration(milliseconds: 890),
                  tween: Tween(begin: 0, end: 1),
                  builder: (_, progress, _) =>
                      CustomPaint(painter: _SilkLight(progress)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Carry the dashboard's wave into the amount or QR panel. The panel keeps
/// its final layout while the artwork alone changes its top and bottom edges.
class GoldTraceBand extends StatelessWidget {
  const GoldTraceBand({
    super.key,
    required this.progress,
    required this.receive,
    required this.offsetToDashboard,
    required this.topToDashboard,
  });

  final Animation<double> progress;
  final bool receive;
  final double offsetToDashboard;
  final double topToDashboard;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return const WalletArt(unlocked: false);
    }
    return ExcludeSemantics(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: progress,
          builder: (_, _) {
            final t = progress.value;
            if (t >= 1) return const WalletArt(unlocked: false);
            double unit(double a, double b) =>
                ((t - a) / (b - a)).clamp(0.0, 1.0);
            double pulse(double a, double b) {
              if (t <= a || t >= b) return 0;
              final s = math.sin(math.pi * unit(a, b));
              return s * s;
            }

            // Fraction of the original offset remaining on the shared clock.
            final u = unit(.12, .897);
            final remaining = (1 + 2.5 * u) * math.pow(1 - u, 2.5);
            final shift = (receive ? -62.0 : 17.0) * pulse(.056, .68);
            final phase = (receive ? -1.34 : 1.34) * pulse(.01, .852);
            final gain = 1 + .54 * pulse(.013, .854);
            final shape = _WaveProfile(
              gain * math.cos(phase),
              gain * math.sin(phase),
            );
            final light = unit(.06, .965);

            // Size the paint boundary to the moving band. On Send the wave
            // briefly extends below the amount panel before settling.
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: remaining * topToDashboard,
                  bottom: -(remaining * offsetToDashboard + shift),
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _Stillwater(shape),
                      foregroundPainter: _SilkLight(
                        receive ? 1 - light : light,
                        shape,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

void _mapWave(Canvas canvas, Size size) {
  canvas.clipRect(Offset.zero & size);
  canvas.translate(0, size.height - 374);
  canvas.scale(size.width / 393, 1);
}

/// The first ordinate of each control point is the resting Stillwater curve.
/// The second is its quarter-cycle displacement for the travelling wave.
class _WaveProfile {
  const _WaveProfile([this.cosine = 1, this.sine = 0]);
  final double cosine, sine;
  double _y(double value, double tangent) => cosine == 1 && sine == 0
      ? value
      : 309 + (value - 309) * cosine + tangent * sine;

  Path crest(double t) => Path()
    ..moveTo(-23, _y(286 + 43 * t, -42 + 76 * t))
    ..cubicTo(
      44,
      _y(365 - 98 * t, 31 - 58 * t),
      121,
      _y(271 + 76 * t, -8 + 13 * t),
      197,
      _y(302 + 14 * t, -15 + 30 * t),
    )
    ..cubicTo(
      272,
      _y(333 - 46 * t, -22 + 47 * t),
      347,
      _y(338 - 79 * t, 20 - 31 * t),
      420,
      _y(256 + 78 * t, 40 - 77 * t),
    );

  Path trim(double t) => Path()
    ..moveTo(-29, _y(281 + 19 * t, -36 + 34 * t))
    ..cubicTo(
      78,
      _y(370 - 68 * t, 48 - 57 * t),
      174,
      _y(256 + 54 * t, -19 + 12 * t),
      295,
      _y(302 + 21 * t, -16 + 11 * t),
    )
    ..quadraticBezierTo(
      368,
      _y(329 + 24 * t, -14.2 + 10.4 * t),
      416,
      _y(293 - 51 * t, 32 + 65 * t),
    );
}

class _Stillwater extends CustomPainter {
  const _Stillwater([this.shape = const _WaveProfile()]);
  final _WaveProfile shape;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    _mapWave(canvas, size);
    void haze(Offset center, double radius, int color) =>
        canvas.drawCircle(center, radius, _halo(center, radius, color));
    Paint line(int color, double width) =>
        _line(Paint()..color = Color(color), width);

    haze(const Offset(196, 183), 206, 0xffffffff);
    // Fade into the plain app bar, including while a refresh is pulled.
    final top = 374 - size.height;
    canvas.drawRect(
      Rect.fromLTWH(0, top, 393, 48),
      _wash(Offset(0, top), Offset(0, top + 48), const [
        0xfff8f9fd,
        0x00f8f9fd,
      ]),
    );
    haze(const Offset(375, 313), 115, 0x39a8bcff);
    haze(const Offset(37, 322), 112, 0x30879eff);
    canvas.drawPath(shape.crest(.46), _line(_shadow(0x546e94ff, 15), 34));

    final strand = _wash(
      Offset.zero,
      const Offset(393, 16),
      const [
        0xff537ff4,
        0xff2750e1,
        0xff80adff,
        0xff356bfc,
        0xff16379b,
        0xff4272ee,
      ],
      const [0, .18, .36, .55, .76, 1],
    );
    final highlight = line(0xb9ffffff, .56);
    for (int i = 21; i >= 0; i--) {
      final t = i / 21;
      final path = shape.crest(t);
      final alpha = (.89 - .65 * math.pow(t, .82)) * .86;
      strand.color = Color.fromRGBO(255, 255, 255, alpha);
      canvas.drawPath(path.shift(const Offset(.25, .86)), highlight);
      canvas.drawPath(path, _line(strand, .8 * (1 - .4 * t)));
    }
    final thread = _line(
      _wash(Offset.zero, const Offset(393, 0), const [
        0x855376f5,
        0x5b7ba7ff,
        0x884469e4,
      ]),
      .58,
    );
    for (int i = 0; i < 14; i++) {
      canvas.drawPath(shape.trim(i / 13), thread);
    }
    final edge = shape.trim(-.16);
    canvas.drawPath(edge.shift(const Offset(.2, 1.1)), line(0xd7ffffff, 1.1));
    canvas.drawPath(
      edge,
      _line(
        _wash(
          const Offset(-6, 0),
          const Offset(392, 0),
          const [
            0xffc47c12,
            0xffffda71,
            0xffbd7918,
            0xffffc755,
            0xfffff0ad,
            0xffcd8213,
          ],
          const [0, .17, .36, .63, .83, 1],
        ),
        1.1,
      )..color = const Color(0xf2ffffff),
    );
    canvas.drawPath(edge.shift(const Offset(0, -1.15)), line(0xdeffffff, .75));
    canvas.drawPath(shape.trim(-.32), line(0x504071ab, .59));
    canvas.drawRect(
      const Rect.fromLTWH(0, 333, 393, 41),
      _wash(const Offset(0, 333), const Offset(0, 370), const [
        0x00f8f9fd,
        0xfff8f9fd,
      ]),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Stillwater old) => shape != old.shape;
}

/// A single glint follows the trim on entry. The static strands and the
/// amount live in separate layers and do not repaint on animation ticks.
class _SilkLight extends CustomPainter {
  const _SilkLight(this.progress, [this.shape = const _WaveProfile()]);
  final double progress;
  final _WaveProfile shape;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || progress <= 0 || progress >= 1) return;
    canvas.save();
    _mapWave(canvas, size);
    final x = -60 + 513 * progress;
    final path = shape.trim(-.16);
    canvas.drawPath(
      path,
      _line(
        _wash(Offset(x - 58, 0), Offset(x + 58, 0), const [
          0x00fff7ca,
          0xbdfff4b5,
          0xffffffff,
          0xbdfff4b5,
          0x00fff7ca,
        ]),
        1.65,
      ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SilkLight old) =>
      progress != old.progress || shape != old.shape;
}
