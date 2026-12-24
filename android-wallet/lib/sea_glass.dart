import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';

/// A single acknowledged broadcast. Its lifetime belongs to the wallet visit,
/// not to the payment list, whose pending items may survive many visits.
class SeaGlassSent extends StatefulWidget {
  const SeaGlassSent({super.key});

  @override
  State<SeaGlassSent> createState() => _SeaGlassSentState();
}

class _SeaGlassSentState extends State<SeaGlassSent>
    with SingleTickerProviderStateMixin {
  // 0–1 draws the seal. 1–2 lifts it out. The clock sleeps during the hold.
  late final _clock = AnimationController(vsync: this, upperBound: 2);
  late final Timer _hold;
  bool _quiet = false;

  @override
  void initState() {
    super.initState();
    _hold = Timer(const Duration(milliseconds: 2120), () {
      if (_quiet || _clock.value < 1) {
        _clock.value = 2;
      } else {
        _clock.animateTo(2, duration: const Duration(milliseconds: 340));
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _quiet = true;
      _clock.value = _hold.isActive ? 1 : 2;
    } else if (!_quiet && !_clock.isAnimating && _clock.value == 0) {
      _clock.animateTo(1, duration: const Duration(milliseconds: 690));
    }
  }

  @override
  void dispose() {
    _hold.cancel();
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: AnimatedBuilder(
        animation: _clock,
        child: const Text(
          'Bitcoin sent',
          maxLines: 1,
          style: TextStyle(
            color: Snug.ink,
            fontFamily: 'DMSans',
            fontWeight: FontWeight.bold,
            fontSize: 18.6,
            height: 1.2,
            letterSpacing: -.49,
          ),
        ),
        builder: (_, label) {
          if (_clock.value >= 2) return const SizedBox.shrink();
          final ms = 690 * math.min(1.0, _clock.value);
          final exit = _smooth(_clock.value - 1);
          final lift =
              (1 - _ease(ms / 500)) *
              (.99 - 1.28 * math.sin(math.pi * math.min(1.0, ms / 300)));
          final ring = _ease((ms - 120) / 570);
          final check = _smooth((ms - 200) / 300);
          return Semantics(
            container: true,
            liveRegion: true,
            excludeSemantics: true,
            label: 'Bitcoin sent',
            child: Opacity(
              opacity: _smooth(ms / 200) * (1 - exit),
              child: Transform.translate(
                offset: Offset(0, 14 * lift - 7 * exit),
                child: Transform.scale(
                  scale: 1 - .13 * lift - .11 * exit,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DecoratedBox(
                      key: const ValueKey('sea-glass-pill'),
                      decoration: _glass,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 188,
                          minHeight: 54,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(width: 12.5),
                            CustomPaint(
                              size: const Size.square(35),
                              painter: _Seal(ring, check),
                            ),
                            const SizedBox(width: 11.5),
                            Padding(
                              padding: const EdgeInsets.only(
                                right: 25,
                                top: 8,
                                bottom: 10,
                              ),
                              child: Transform.translate(
                                offset: Offset(
                                  0,
                                  4 * (1 - _ease((ms - 80) / 450)),
                                ),
                                child: label,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  static double _smooth(double t) {
    final p = t.clamp(0.0, 1.0);
    return p * p * (3 - 2 * p);
  }

  static double _ease(double t) {
    final q = 1 - t.clamp(0.0, 1.0);
    return 1 - q * q * q * q;
  }

  static const _glass = ShapeDecoration(
    shape: StadiumBorder(
      side: BorderSide(color: Color(0xefffffff), width: 1.05),
    ),
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Colors.white, Colors.white, Color(0xfff2f9ff)],
    ),
    shadows: [
      BoxShadow(
        color: Color(0x1b0a296c),
        offset: Offset(0, 8),
        blurRadius: 21,
        spreadRadius: -1.5,
      ),
      BoxShadow(
        color: Color(0x08062760),
        offset: Offset(0, 1.7),
        blurRadius: 4,
      ),
    ],
  );
}

class _Seal extends CustomPainter {
  const _Seal(this.ring, this.check);
  final double ring, check;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(.78 + .22 * ring);
    canvas.drawCircle(
      Offset.zero,
      17.4,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-12, -15),
          const Offset(8, 13),
          const [Color(0xffe0fff7), Color(0xffe2f8f2), Color(0xffdbf6eb)],
          const [0, .5, 1],
        ),
    );
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    if (ring > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: 17.4),
        -math.pi / 2,
        2 * math.pi * ring,
        false,
        stroke
          ..color = const Color(0x18139878)
          ..strokeWidth = .9,
      );
      canvas.drawArc(
        Rect.fromCircle(center: Offset.zero, radius: 12),
        -.45,
        2 * math.pi * .86 * ring,
        false,
        stroke
          ..color = Colors.white
          ..strokeWidth = 1.5
          ..shader = ui.Gradient.linear(
            const Offset(-11, -14),
            const Offset(5, 11),
            const [Color(0xff31c296), Color(0xff008262)],
          ),
      );
    }
    if (check > 0) {
      const start = Offset(-6.66, -1.27),
          elbow = Offset(-1.135, 4.255),
          tip = Offset(9.915, -7.475);
      final path = Path()..moveTo(start.dx, start.dy);
      final joint = Offset.lerp(start, elbow, math.min(1.0, check / .335))!;
      path.lineTo(joint.dx, joint.dy);
      if (check > .335) {
        final end = Offset.lerp(elbow, tip, (check - .335) / .665)!;
        path.lineTo(end.dx, end.dy);
      }
      canvas.drawPath(
        path,
        stroke
          ..shader = null
          ..strokeWidth = 2.65
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xff007859),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Seal old) => ring != old.ring || check != old.check;
}
