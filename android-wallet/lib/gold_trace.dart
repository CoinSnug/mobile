import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;

import 'dashboard.dart' show WalletShortcut;
import 'finish.dart';
import 'price_week.dart' show PriceWeek;
import 'motion.dart' show wordmark;
import 'token_prices.dart' show TokenQuote;

/// The echo starts at the actual press scale, including a held touch.
/// Retain only geometry, the public market line and the entrance progress.
/// Never cache an image of the wallet, a balance or an old widget tree.
class TraceVisit {
  TraceVisit({
    required this.clock,
    required this.viewport,
    required this.receive,
    required this.sendButton,
    required this.receiveButton,
    required this.panel,
    required this.week,
    required this.loadingWeek,
    this.quotes = const {},
    required this.opening,
    required this.ripple,
  });
  final Animation<double> clock;
  final Rect viewport;
  double get toolbarBottom => viewport.top;
  final bool receive, ripple, loadingWeek;
  final double opening;
  final PriceWeek? week;
  final Map<String, TokenQuote> quotes;
  final Rect panel;
  final ShortcutFace sendButton, receiveButton;
  final target = GlobalKey();
  Rect get origin => (receive ? receiveButton : sendButton).rect;

  // Measure inside PressScale, retaining the unscaled layout box so large
  // text never wraps differently on the first frame of a transition.
  static ShortcutFace? face(GlobalKey key) {
    final context = key.currentContext;
    final visible = bounds(key);
    if (context == null || visible == null) return null;
    final size = context.size;
    if (size == null || size.isEmpty) return null;
    final button = context.findAncestorWidgetOfExactType<WalletShortcut>();
    return (
      rect: Rect.fromCenter(
        center: visible.center,
        width: size.width,
        height: size.height,
      ),
      scale: visible.width / size.width,
      enabled: button?.onPressed != null,
    );
  }

  static Rect? bounds(GlobalKey key, {bool viewport = false}) {
    final render = key.currentContext?.findRenderObject();
    final box = viewport ? RenderAbstractViewport.maybeOf(render) : render;
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    return rect.isFinite && !rect.isEmpty ? rect : null;
  }
}

typedef ShortcutFace = ({Rect rect, double scale, bool enabled});

/// Installed in a fixed position so starting or ending the artwork never
/// remounts a field, changes focus or resets a scroll position.
class GoldTrace extends InheritedWidget {
  const GoldTrace({super.key, required this.visit, required super.child});
  static const duration = Duration(milliseconds: 650);
  final TraceVisit? visit;
  static TraceVisit? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GoldTrace>()?.visit;

  @override
  bool updateShouldNotify(GoldTrace oldWidget) => oldWidget.visit != visit;
}

double _unit(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);
double _smooth(double t, double a, double b) {
  final p = _unit(t, a, b);
  return p * p * (3 - 2 * p);
}

double _flow(double t, double a, double b, double power) {
  final p = _unit(t, a, b);
  return 1 - (1 + power * p) * math.pow(1 - p, power).toDouble();
}

double _pulse(double t, double a, double b) {
  final s = math.sin(math.pi * _unit(t, a, b));
  return s * s;
}

// The timing belongs to each element, independent of any changing notices,
// fee quotes or optional rows inserted while the entry is in progress.
enum TracePart {
  heading(.28, .55, 8),
  amount(.282, .728, 18),
  recipient(.331, .737, 27.9),
  field(.35, .804, 29.8),
  fees(.409, .88, 31.7),
  hint(.48, .938, 33.6),
  review(.532, 1, 35.5),
  network(.305, .676, 18),
  frame(.28, .827, 49),
  code(.37, .61, 0),
  addressLabel(.419, .814, 29.8),
  address(.433, .884, 31.7),
  permanent(.494, .91, 33.6),
  copy(.536, .972, 35.5),
  footnote(.584, 1, 37.4);

  const TracePart(this.start, this.end, this.travel);
  final double start, end, travel;
}

class TraceReveal extends StatelessWidget {
  const TraceReveal(this.part, {super.key, required this.child});
  final TracePart part;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final visit = GoldTrace.of(context);
    if (visit == null) return child;
    final a = part.start, b = part.end;
    final heading = part == TracePart.heading;
    final code = part == TracePart.code;
    return AnimatedBuilder(
      animation: visit.clock,
      child: child,
      builder: (_, body) {
        final t = visit.clock.value;
        final q =
            1 - (heading ? _flow(t, .105, .62, 2.8) : _flow(t, a, b, 2.52));
        final opacity = _smooth(t, a, heading || code ? b : a + .61 * (b - a));
        final scale = switch (part) {
          TracePart.code => 1.0,
          TracePart.frame =>
            1 - .175 * q + .014 * _pulse(t, a + (b - a) * .446, b),
          TracePart.heading => 1 - .04 * q,
          TracePart.amount || TracePart.network => 1 - .044 * q,
          _ => 1 - .019 * q,
        };
        final blocked = opacity < .15 && !heading;
        return IgnorePointer(
          ignoring: blocked,
          child: ExcludeFocus(
            excluding: blocked,
            child: ExcludeSemantics(
              excluding: blocked,
              child: Opacity(
                opacity: opacity,
                child: code
                    ? body
                    : Transform.translate(
                        offset: Offset(0, part.travel * q),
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

/// Echo just the non-interactive artwork of the two shortcuts. Lock and
/// Back stay live for the whole transition, even during the initial press.
class GoldTraceOverlay extends StatelessWidget {
  const GoldTraceOverlay({
    super.key,
    required this.visit,
    required this.leadIn,
  });
  final WidgetBuilder leadIn;
  final TraceVisit visit;

  Widget _button(bool incoming) {
    final selected = incoming == visit.receive;
    final bounds = incoming ? visit.receiveButton : visit.sendButton;
    return Positioned.fromRect(
      rect: bounds.rect.shift(-visit.viewport.topLeft),
      child: AnimatedBuilder(
        animation: visit.clock,
        child: RepaintBoundary(
          child: WalletShortcut.echo(
            icon: incoming ? SnugGlyph.receive : SnugGlyph.send,
            label: incoming ? 'Receive' : 'Send',
          ),
        ),
        builder: (_, child) {
          final t = visit.clock.value;
          final e = _flow(t, .05, .385, 3);
          final scale = selected
              ? (1 - .08 * e) * (1 - .058 * _pulse(t, 0, .235))
              : 1 - .052 * e;
          final fade = selected
              ? _smooth(t, .113, .347)
              : _smooth(t, .082, .339);
          return Opacity(
            opacity: (1 - fade) * (bounds.enabled ? 1 : .55),
            child: Transform.translate(
              offset: Offset(
                selected ? 0 : (incoming ? 7 : -7) * e,
                (selected ? -16 : 12) * e,
              ),
              child: Transform.scale(
                scale:
                    scale * ui.lerpDouble(bounds.scale, 1, _smooth(t, 0, .12))!,
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    // Build only during the first beat. No previous Scaffold, cached pages
    // or screenshots. Remove these elements before any form data appears.
    // A stacked shortcut may already be partly scrolled off screen. Keep
    // its press echo inside the exact viewport used by the live buttons.
    final buttons = Positioned.fromRect(
      rect: visit.viewport,
      child: ClipRect(
        child: Stack(
          clipBehavior: Clip.none,
          children: [_button(false), _button(true)],
        ),
      ),
    );
    final lead = ExcludeFocus(
      child: Material(
        type: MaterialType.transparency,
        child: Builder(builder: leadIn),
      ),
    );
    return AnimatedBuilder(
      animation: visit.clock,
      child: RepaintBoundary(child: CustomPaint(painter: _TracePainter(visit))),
      builder: (_, trail) {
        final t = visit.clock.value;
        if (t >= 1) return const SizedBox.shrink();
        final h = _smooth(t, .079, .326);
        return IgnorePointer(
          key: const ValueKey('gold-trace'),
          child: ExcludeSemantics(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (t < .28) lead,
                if (h < 1)
                  PositionedDirectional(
                    start: 20 + padding.left,
                    top: padding.top + 32 - 136 * (395 / 1800) / 2 - 8 * h,
                    child: Opacity(
                      opacity: 1 - h,
                      child: Transform.scale(
                        scale: 1 - .045 * h,
                        child: const Image(
                          image: wordmark,
                          width: 136,
                          height: 136 * (395 / 1800),
                          filterQuality: FilterQuality.medium,
                        ),
                      ),
                    ),
                  ),
                if (t < .347) buttons,
                if (t > .091 && t < .931) trail!,
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Live slots for the opening beat, clipped to the original scroll viewport.
/// The inherited privacy cover and session reset apply to the entire frame.
class TraceLeadIn extends StatelessWidget {
  const TraceLeadIn({
    super.key,
    required this.visit,
    required this.balance,
    required this.payments,
    required this.rail,
  });
  final TraceVisit visit;
  final Widget balance, payments, rail;

  @override
  Widget build(BuildContext context) {
    final top = visit.toolbarBottom;
    final band = visit.panel;
    final rowsTop = math.max(
      visit.sendButton.rect.bottom,
      visit.receiveButton.rect.bottom,
    );
    final balanceHeight = band.height;
    final content = [balance, payments];
    Widget portion(int i) {
      return Positioned(
        top: (i == 0 ? band.top : rowsTop) - top,
        left: band.left,
        width: band.width,
        child: AnimatedBuilder(
          animation: visit.clock,
          child: content[i],
          builder: (_, child) {
            final t = visit.clock.value;
            final q = i == 0
                ? _flow(t, .061, .427, 2.55)
                : _flow(t, .05, .46, 2.88);
            return Opacity(
              opacity: 1 - _smooth(t, i == 0 ? .051 : .073, .28),
              child: Transform.translate(
                offset: Offset(0, (i == 0 ? -24 : 26) * q),
                child: Transform.scale(
                  alignment: i == 0 ? Alignment.topCenter : Alignment.center,
                  origin: i == 0
                      ? Offset(0, math.max(0.0, balanceHeight - 94) / 2)
                      : null,
                  scale: 1 - (i == 0 ? .051 : .031) * q,
                  child: child,
                ),
              ),
            );
          },
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: top),
        Expanded(
          child: ClipRect(child: Stack(children: [portion(0), portion(1)])),
        ),
        AnimatedBuilder(
          animation: visit.clock,
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: rail,
          ),
          builder: (_, child) {
            final t = visit.clock.value;
            return Opacity(
              opacity: 1 - _smooth(t, .045, .28),
              child: Transform.translate(
                offset: Offset(0, 57 * _flow(t, .05, .385, 3)),
                child: child,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _TracePainter extends CustomPainter {
  _TracePainter(this.visit) : super(repaint: visit.clock);
  final TraceVisit visit;
  // Four connected cubic segments on the 393-point design grid.
  static const _send = [
    Offset(106, 388.5),
    Offset(164, 371),
    Offset(193, 340),
    Offset(196, 310),
    Offset(197, 283),
    Offset(168, 272),
    Offset(132, 278),
    Offset(67, 290),
    Offset(63, 213),
    Offset(103, 199),
    Offset(153, 179),
    Offset(219, 216),
    Offset(275, 205),
  ];
  static const _receive = [
    Offset(287, 388.5),
    Offset(221, 362),
    Offset(161, 302),
    Offset(102, 318),
    Offset(49, 334),
    Offset(38, 409),
    Offset(74, 450),
    Offset(111, 493),
    Offset(313, 484),
    Offset(337, 437),
    Offset(357, 397),
    Offset(346, 275),
    Offset(331, 230),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final t = visit.clock.value;
    final opacity = _smooth(t, .091, .194) * (1 - _smooth(t, .658, .931));
    final amount = _flow(t, .118, .906, 1.72);
    final tail = math.min(amount, .374 * (1 - _smooth(t, .589, .97)));
    final target = TraceVisit.bounds(visit.target);
    if (opacity <= 0 || target == null) return;
    final receive = visit.receive;
    final curve = receive ? _receive : _send;
    final center = target.center;
    final design = Offset(196.5, receive ? 330.5 : 197);
    final scale = receive
        ? target.width / 276.6
        : math.min(1.18, size.width / 393);
    final origin = visit.origin.center;
    // Bend the first segment from the measured tap position. The loop then
    // follows the real field or card on compact and large-type layouts.
    final delta = origin - (center + (curve.first - design) * scale);
    Offset along(double q) {
      final a = q.clamp(0.0, 1.0) * 4;
      final k = math.min(3, a.floor());
      final i = 3 * k;
      final w = a - k, v = 1 - w;
      final pt =
          curve[i] * (v * v * v) +
          curve[i + 1] * (3 * w * v * v) +
          curve[i + 2] * (3 * w * w * v) +
          curve[i + 3] * (w * w * w);
      return center + (pt - design) * scale + delta * (1 - _smooth(q, 0, .40));
    }

    canvas.save();
    canvas.clipRect(
      Rect.fromLTRB(0, visit.toolbarBottom, size.width, size.height),
    );
    if (receive && t >= TracePart.code.start) {
      // Never overdraw any module or the quiet zone, including while the
      // address is fading in. The 9-point card padding stays outside it.
      canvas.clipRect(target.deflate(8), clipOp: ui.ClipOp.difference);
    }
    Color ink(int argb) {
      final color = Color(argb);
      return color.withValues(alpha: color.a * opacity);
    }

    final pos = along(amount), start = along(amount - tail);
    if (tail > 0.0001) {
      final gold = Path()..moveTo(start.dx, start.dy);
      final blue = Path()..moveTo(start.dx, start.dy);
      for (int j = 1; j <= 54; j++) {
        final u = j / 54, p = along(amount - tail * (1 - u));
        gold.lineTo(p.dx, p.dy);
        blue.lineTo(p.dx, p.dy + math.sin(u * math.pi * 1.6) * 3);
      }
      final line = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(
        blue,
        line
          ..strokeWidth = .9
          ..shader = ui.Gradient.linear(
            start,
            pos,
            [ink(0x004563e3), ink(0x54506fee), ink(0x3dfdbb44)],
            const [0, .5, 1],
          ),
      );
      canvas.drawPath(
        gold,
        line
          ..strokeWidth = 1.59
          ..shader = ui.Gradient.linear(
            start,
            pos,
            [
              ink(0x00efbc40),
              ink(0x86ffc443),
              ink(0xffcd801c),
              ink(0xffffdb69),
              ink(0xfffff1a6),
            ],
            const [0, .25, .5, .75, 1],
          ),
      );
      final mote = Paint()..color = ink(0xfffbc359);
      for (int j = 0; j < 5; j++) {
        final p = along(amount - tail * (j + 1) / 6);
        canvas.drawCircle(
          p.translate(0, (j.isEven ? -1 : 1) * (1 + j * .9)),
          1.15 * (1 - j / 6),
          mote,
        );
      }
    }
    canvas.translate(pos.dx, pos.dy);
    canvas.scale(1.08 + .26 * _pulse(t, .18, .64));
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        22,
        [ink(0xfffffef5), ink(0x99ffdf88), ink(0x36ffbd3f), ink(0x00f6a022)],
        const [0, .24, .55, 1],
      );
    canvas.drawCircle(Offset.zero, 22, paint);
    paint.shader = null;
    canvas.drawCircle(Offset.zero, 3.75, paint..color = ink(0xfff9b031));
    canvas.drawCircle(
      const Offset(-.1, -.45),
      2.9,
      paint..color = ink(0xfffff3b6),
    );
    canvas.drawCircle(
      const Offset(-.28, -.57),
      1.85,
      paint..color = ink(0xffffffff),
    );
    final star = Path()
      ..moveTo(-10, 0)
      ..quadraticBezierTo(0, 0, 0, -7)
      ..quadraticBezierTo(0, 0, 7, 0)
      ..quadraticBezierTo(0, 0, 0, 7)
      ..quadraticBezierTo(0, 0, -7, 0)
      ..close();
    canvas.drawPath(star, paint..color = ink(0xfffffcef));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TracePainter oldDelegate) => visit != oldDelegate.visit;
}
