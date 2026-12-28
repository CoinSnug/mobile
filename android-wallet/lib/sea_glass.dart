import 'dart:async';
import 'dart:math' as math;

import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart';
import 'send_stack.dart';

/// A single acknowledged broadcast. Its lifetime belongs to the wallet visit,
/// not to the payment list, whose pending items may survive many visits.
class SeaGlassSent extends StatefulWidget {
  const SeaGlassSent({super.key});

  @override
  State<SeaGlassSent> createState() => _SeaGlassSentState();
}

class _SeaGlassSentState extends State<SeaGlassSent>
    with SingleTickerProviderStateMixin {
  // 0–1 lands the tiles and clears the last sparkles. 1–2 lifts it out. The clock sleeps during the hold.
  static const _drawMs = 1280;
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
      _clock.animateTo(1, duration: const Duration(milliseconds: _drawMs));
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
          'Payment sent',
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
          final ms = _drawMs * math.min(1.0, _clock.value);
          final exit = _smooth(_clock.value - 1);
          final entry = _ease(ms / 420);
          return Semantics(
            container: true,
            liveRegion: true,
            excludeSemantics: true,
            label: 'Payment sent',
            child: Opacity(
              opacity: _ease(ms / 220) * (1 - exit),
              child: Transform.translate(
                offset: Offset(0, 12 * (1 - entry) - 7 * exit),
                child: Transform.scale(
                  scale:
                      .84 +
                      .16 * entry +
                      .043 * math.sin(entry * math.pi) -
                      .09 * exit,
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
                              key: const ValueKey('sent-tiles'),
                              painter: _SentTiles(ms / 1000),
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
    return 1 - q * q * q;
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

class _SentTiles extends CustomPainter {
  const _SentTiles(this.seconds);
  final double seconds;

  @override
  void paint(Canvas canvas, Size size) => paintSentTiles(canvas, size, seconds);

  @override
  bool shouldRepaint(_SentTiles old) => old.seconds != seconds;
}
