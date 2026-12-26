import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';
import 'motion.dart' show wordmark;

/// One visit clock. Nodes inserted later by a live balance update join it at
/// its current time. No captured wallet surface or outgoing route is kept.
class GoldThread extends InheritedWidget {
  const GoldThread({super.key, required this.clock, required super.child});

  static const duration = Duration(milliseconds: 850);
  final Animation<double> clock;
  static Animation<double> of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GoldThread>()?.clock ??
      kAlwaysCompleteAnimation;

  @override
  bool updateShouldNotify(GoldThread oldWidget) => oldWidget.clock != clock;
}

double _unit(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

double _smooth(double t, double a, double b) {
  final p = _unit(t, a, b);
  return p * p * (3 - 2 * p);
}

double _flow(double t, double a, double b, double exponent) {
  final p = _unit(t, a, b);
  return 1 - (1 + exponent * p) * math.pow(1 - p, exponent).toDouble();
}

double _pulse(double t, double a, double b) {
  final s = math.sin(math.pi * _unit(t, a, b));
  return s * s;
}

enum GoldPart {
  toolbar,
  lock,
  balance,
  actions,
  content,
  navigation,
  row0,
  row1,
  row2,
  row3,
}

/// Keep the child mounted through the entire transition. Only the local
/// transform, opacity and access to currently visible controls change.
class GoldReveal extends StatelessWidget {
  const GoldReveal(this.part, {super.key, required this.child});
  final GoldPart part;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clock = GoldThread.of(context);
    return AnimatedBuilder(
      animation: clock,
      child: child,
      builder: (_, body) {
        final t = clock.value;
        final (offset, travel) = switch (part) {
          GoldPart.lock => (.045, 15.0),
          GoldPart.actions => (.09, 25.0),
          GoldPart.content => (.155, 22.0),
          GoldPart.navigation => (.21, 23.0),
          GoldPart.row0 => (.17, 28.0),
          GoldPart.row1 => (.214, 28.0),
          GoldPart.row2 => (.26, 28.0),
          GoldPart.row3 => (.31, 28.0),
          _ => (0.0, 0.0),
        };
        final start = .292 + offset * .708;
        final end = 1 - (.31 - offset) * .708 * .7;
        // Start the shortcut travel just ahead of the ink.
        final rest =
            1 - _flow(t, part == GoldPart.actions ? .27 : start, end, 2.4);
        final (opacity, dy, scale) = switch (part) {
          GoldPart.toolbar => (t >= .75 ? 1.0 : 0.0, 0.0, 1.0),
          GoldPart.balance => (
            _smooth(t, .5, .822),
            14.0 * (1 - _flow(t, .49, .93, 2.45)),
            1.0,
          ),
          _ => (
            _smooth(t, start, start + .708 * .36),
            rest * travel * 1.06,
            1 - .047 * rest * 1.06,
          ),
        };
        // Keep the shortcuts available at the existing 350 ms mark,
        // even if the first network read is still pending. Invisible
        // controls must never intercept a touch on the outgoing cover.
        final blocked = opacity < (part == GoldPart.actions ? .10 : .25);
        return IgnorePointer(
          ignoring: blocked,
          child: ExcludeFocus(
            excluding: blocked,
            child: ExcludeSemantics(
              excluding: blocked,
              child: Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, dy),
                  child: Transform.scale(scale: scale, child: body),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Match the Android privacy cover, then hand the very same decoded image to
/// the left-aligned 64 pt toolbar. The cover's loader keeps its phase.
class GoldThreadMark extends StatelessWidget {
  const GoldThreadMark({super.key, this.loaderKey});
  final Key? loaderKey;

  @override
  Widget build(BuildContext context) {
    final clock = GoldThread.of(context);
    final insets = MediaQuery.paddingOf(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (_, box) {
            final mid = box.biggest.center(Offset.zero);
            final target = Offset(
              rtl ? box.maxWidth - insets.right - 88 : insets.left + 88,
              insets.top + 32,
            );
            return AnimatedBuilder(
              animation: clock,
              builder: (_, _) {
                final t = clock.value;
                if (t >= .75) return const SizedBox.shrink();
                final progress = _flow(t, 0, .682, 2.01);
                final arc = _pulse(t, 0, .75);
                final center =
                    Offset.lerp(mid, target, progress)! +
                    Offset((rtl ? -28 : 28) * arc, 0);
                final width = 192 - 56 * progress;
                final height = ui.lerpDouble(42, 136 * 395 / 1800, progress)!;
                return Stack(
                  key: const ValueKey('gold-thread-flight'),
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: center.dx - 109,
                      top: center.dy - 122,
                      width: 290,
                      height: 290,
                      child: Opacity(
                        opacity: .22 * arc,
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              colors: [Color(0xff9dbaff), Color(0x009dbaff)],
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (t < .145)
                      Positioned(
                        left: mid.dx - 14,
                        top: mid.dy + 52 - 66 * _flow(t, 0, .543, 2.39),
                        width: 28,
                        height: 28,
                        child: Opacity(
                          opacity: 1 - _smooth(t, 0, .145),
                          child: loaderKey == null
                              ? const Image(
                                  image: AssetImage('assets/inlay.png'),
                                )
                              : SnugLoader(
                                  key: loaderKey,
                                  size: 28,
                                  label: 'Unlocking wallet',
                                ),
                        ),
                      ),
                    Positioned(
                      left: center.dx - width / 2,
                      top: center.dy - height / 2,
                      width: width,
                      height: height,
                      child: const Image(
                        key: ValueKey('gold-thread-wordmark'),
                        image: wordmark,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.medium,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Paint inside the real WalletArt band, behind the receipt. Geometry is
/// measured at paint time so a notice, a scroll, or dynamic type can move
/// the wave without breaking the join. The canvas may extend into the body.
class GoldThreadWave extends StatelessWidget {
  const GoldThreadWave({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final clock = GoldThread.of(context);
    final start = MediaQuery.sizeOf(context).center(const Offset(0, 66));
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.none,
          children: [
            AnimatedBuilder(
              animation: clock,
              child: child,
              builder: (_, art) {
                final t = clock.value;
                return Opacity(
                  opacity: _smooth(t, .37, .681),
                  child: Transform.translate(
                    offset: Offset(0, (1 - _smooth(t, .32, .79)) * 36),
                    child: art,
                  ),
                );
              },
            ),
            AnimatedBuilder(
              animation: clock,
              builder: (ctx, _) {
                if (clock.value >= 1) return const SizedBox.shrink();
                return CustomPaint(
                  key: const ValueKey('gold-thread'),
                  painter: _ThreadPainter(clock.value, () {
                    final box = ctx.findRenderObject()! as RenderBox;
                    return box.globalToLocal(start);
                  }),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The gold edge is the dashboard's _trim(-.16) curve in a 393 pt grid.
/// Tabulate y(x) once, inverting the cubic and quadratic outside the frame loop.
class _ThreadPainter extends CustomPainter {
  const _ThreadPainter(this.t, this.origin);
  final double t;
  final Offset Function() origin;

  static final _edge = List<double>.generate(446, (i) {
    final x = i - 29;
    final cubic = x < 295;
    double lo = 0, hi = 1, y = 0;
    for (int n = 0; n < 15; n++) {
      final u = (lo + hi) * .5, q = 1 - u;
      final px = cubic
          ? -29 * q * q * q +
                234 * q * q * u +
                522 * q * u * u +
                295 * u * u * u
          : 295 * q * q + 736 * q * u + 416 * u * u;
      y = cubic
          ? 277.96 * q * q * q +
                3 * 380.88 * q * q * u +
                3 * 247.36 * q * u * u +
                298.64 * u * u * u
          : 298.64 * q * q + 2 * 325.16 * q * u + 301.16 * u * u;
      if (px < x) {
        lo = u;
      } else {
        hi = u;
      }
    }
    return y;
  }, growable: false);

  static double _trim(double x) {
    final f = (x + 29).clamp(0.0, 445.0);
    final k = f.floor();
    return ui.lerpDouble(_edge[k], _edge[f.ceil()], f - k)!;
  }

  void _spark(Canvas c, Offset at, double strength, {bool coin = false}) {
    if (strength <= 0) return;
    c.save();
    c.translate(at.dx, at.dy);
    final glow = Paint()
      ..shader = ui.Gradient.radial(Offset.zero, 16, [
        const Color(0xffffc140).withValues(alpha: .63 * strength),
        const Color(0x00ffc140),
      ]);
    c.drawCircle(Offset.zero, 16, glow);
    if (coin) {
      c.save();
      c.rotate(-.1);
      c.scale(.15 + .85 * math.cos(3 * t).abs(), 1);
      final r = 7 * strength;
      final rim = Paint()..color = const Color(0xffc5821a);
      c.drawCircle(const Offset(0, .7), r, rim);
      c.drawCircle(
        Offset.zero,
        r,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(-r, -r),
            Offset(r, r),
            const [Color(0xfffff4bd), Color(0xffffbf4b), Color(0xffe69117)],
            const [0, .5, 1],
          ),
      );
      c.restore();
    }
    final flare = Paint()
      ..color = Colors.white.withValues(alpha: strength)
      ..strokeWidth = 1.15
      ..strokeCap = StrokeCap.round;
    c.drawLine(const Offset(-6, 0), const Offset(6, 0), flare);
    c.drawLine(const Offset(0, -4), const Offset(0, 4), flare);
    c.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || t <= 0 || t >= 1) return;
    final sx = size.width / 393;
    final base = size.height - 374;
    final originPoint = origin();
    final start = Offset(originPoint.dx / sx, originPoint.dy - base);
    canvas.save();
    canvas.translate(0, base);
    canvas.scale(sx, 1);
    final envelope = _pulse(t, .015, .812);
    final opacity = _smooth(t, 0, .132) * (1 - _smooth(t, .61, .866));
    if (t > .023 && opacity > 0 && envelope > .0001) {
      final rise = _flow(t, .01, .68, 2.1);
      final extent =
          196.5 * _flow(t, .023, .617, 2) + 32 * _smooth(t, .32, .79);
      final center = ui.lerpDouble(start.dx, 196.5, rise)!;
      final left = center - extent;
      final right = center + extent;
      const n = 72;
      final ys = List<double>.generate(
        n + 1,
        (j) => ui.lerpDouble(start.dy, _trim(left + 2 * extent * j / n), rise)!,
      );
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      for (int i = 20; i >= 0; i--) {
        final path = Path();
        for (int j = 0; j <= n; j++) {
          final u = j / n;
          final y =
              ys[j] +
              envelope *
                  (math.sin(
                            u * math.pi * 2 +
                                t * 4 +
                                i * .05 * math.sin(math.pi * u),
                          ) *
                          32 +
                      math.sin(2 * math.pi * u) * i * 1.58 +
                      math.sin(math.pi * u) * i * .9);
          final x = left + 2 * extent * u;
          if (j == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        line.strokeWidth = i == 0 ? 1.9 : .78;
        if (i > 0) {
          line.color = const Color(
            0xff315bf5,
          ).withValues(alpha: opacity * (.1 + .55 * (1 - i / 20)));
        } else {
          line.color = Colors.white.withValues(alpha: opacity);
          line.shader = ui.Gradient.linear(
            Offset(left, 0),
            Offset(right, 0),
            const [
              Color(0xffcf8f1b),
              Color(0xffffdd84),
              Color(0xffbf7019),
              Color(0xffffcf6b),
              Color(0xffe39928),
            ],
            const [0, .25, .5, .75, 1],
          );
        }
        canvas.drawPath(path, line);
      }
      for (final x in [left, right]) {
        final y =
            ui.lerpDouble(start.dy, _trim(x), rise)! +
            envelope * math.sin(t * 4) * 32;
        _spark(canvas, Offset(x, y), envelope * opacity, coin: true);
      }
    }
    if (t > .505) {
      final x = -50 + 493 * _smooth(t, .505, 1);
      final path = Path();
      for (int i = 0; i <= 62; i++) {
        final tx = x - 53 + 106 * i / 62;
        if (i == 0) {
          path.moveTo(tx, _trim(tx));
        } else {
          path.lineTo(tx, _trim(tx));
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..shader = ui.Gradient.linear(
            Offset(x - 53, 0),
            Offset(x + 53, 0),
            const [
              Color(0x00fff6bd),
              Color(0xfffff4b8),
              Colors.white,
              Color(0xfffff5c8),
              Color(0x00ffde84),
            ],
            const [0, .25, .5, .75, 1],
          ),
      );
      _spark(canvas, Offset(x, _trim(x)), .92 * _pulse(t, .505, 1));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThreadPainter oldDelegate) => true;
}
