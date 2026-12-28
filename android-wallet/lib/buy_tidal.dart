import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

import 'asset_rows.dart';
import 'assets.dart';

/// The asset picker owns the label and tap target. The decoration only needs
/// the public coin mark, never an amount, address or checkout session.
class TidalBuyWave extends StatefulWidget {
  const TidalBuyWave({super.key, required this.asset, required this.review});
  final Asset asset;
  final bool review;

  @override
  State<TidalBuyWave> createState() => _TidalBuyWaveState();
}

class _TidalBuyWaveState extends State<TidalBuyWave>
    with WidgetsBindingObserver {
  // Start near the first crest so reduced motion also shows the gold bead.
  final _frame = ValueNotifier<int>(37);
  Timer? _timer;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _schedule(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _schedule(state);

  void _schedule(AppLifecycleState? state) {
    if (!_enabled || (state != null && state != AppLifecycleState.resumed)) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    final start = _frame.value;
    _timer = Timer.periodic(const Duration(microseconds: 33333), (t) {
      _frame.value = (start + t.tick) % 180;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review ? 28.0 : 32.0;
    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            width: double.infinity,
            height: widget.review ? 74 : 78,
            child: CustomPaint(
              painter: _Tide(_frame),
              willChange: _enabled,
              child: Center(
                child: ValueListenableBuilder<int>(
                  valueListenable: _frame,
                  child: SizedBox.square(
                    dimension: r * 1.68,
                    child: CoinMark(asset: widget.asset, selected: false),
                  ),
                  builder: (_, frame, mark) {
                    final p = frame * _turn / 180;
                    return Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..translateByDouble(0, -4 + 3 * math.sin(p), 0, 1)
                        ..rotateZ(-.16 + .08 * math.cos(p))
                        ..scaleByDouble(1 - .075 * math.cos(p), 1, 1, 1),
                      child: CustomPaint(
                        painter: _Rim(r),
                        foregroundPainter: _Glint(p, r),
                        child: Center(child: mark),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const _turn = math.pi * 2;
final _star = Path()
  ..moveTo(0, -1.2)
  ..quadraticBezierTo(.1, -.11, 1, 0)
  ..quadraticBezierTo(.1, .11, 0, 1.2)
  ..quadraticBezierTo(-.1, .11, -1, 0)
  ..quadraticBezierTo(-.1, -.11, 0, -1.2)
  ..close();

void _spark(Canvas c, Offset at, double r, Color color) {
  c.save();
  c.translate(at.dx, at.dy);
  c.scale(r);
  c.drawPath(_star, Paint()..color = color);
  c.restore();
}

class _Tide extends CustomPainter {
  _Tide(this.frame) : super(repaint: frame);
  final ValueNotifier<int> frame;
  final _row = Float32List(132 * 2);

  @override
  bool shouldRepaint(_Tide old) => old.frame != frame;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final t = frame.value / 180, p = t * _turn;
    c.save();
    c.clipRect(Offset.zero & size);
    c.translate(0, size.height / 2 - 52);
    c.scale(size.width / 393, 1);
    // Batch the two mirrored sheets in 40 calls, reusing the same row.
    final pen = Paint()..strokeCap = StrokeCap.round;
    for (final back in [true, false]) {
      pen.color = back ? const Color(0x7a67a8ff) : const Color(0xc9397afd);
      for (int j = 0; j < 20; j++) {
        final f = j / 19;
        pen.strokeWidth =
            (back ? 1.18 : 1.34) * (.86 + .14 * math.cos(j * .24 + p));
        for (int i = 0; i < 132; i++) {
          final x = back ? 392 - i * 3.0 : i * 3.0;
          final y =
              13.5 * math.sin(x * .025 - 1.5 + p + f * 1.5) +
              7 * math.sin(x * .039 - p + f * .7) +
              (f - .5) * 34 * (.65 + .27 * math.sin(x * .044 + p));
          _row[2 * i] = i * 3.0;
          _row[2 * i + 1] = back ? 50 - y : 50 + y;
        }
        c.drawRawPoints(ui.PointMode.points, _row, pen);
      }
    }
    double thread(double x) =>
        51 + 11 * math.sin(x * .028 + p - .3) + 3 * math.cos(p - x * .035);
    final path = Path()..moveTo(0, thread(0));
    for (double x = 2; x <= 394; x += 2) {
      path.lineTo(x, thread(x));
    }
    c.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.45
        ..shader = ui.Gradient.linear(
          Offset.zero,
          const Offset(393, 0),
          const [
            Color(0x00f4b93d),
            Color(0xffffc447),
            Color(0xfff5a30a),
            Color(0xffffbc0d),
            Color(0x00f4b93d),
          ],
          const [0, .25, .5, .75, 1],
        ),
    );
    final x = 28 + 338 * t;
    final bead = Offset(x, thread(x));
    // Fade the travelling highlight at the ends for a seamless six-second loop.
    final fade = (math.min(t, 1 - t) * 16).clamp(0.0, 1.0);
    c.drawCircle(
      bead,
      14,
      Paint()
        ..shader = ui.Gradient.radial(bead, 14, [
          const Color(0xffffb000).withValues(alpha: .51 * fade),
          const Color(0x00ffb000),
        ]),
    );
    c.drawCircle(
      bead,
      3.3,
      Paint()..color = Colors.white.withValues(alpha: fade),
    );
    c.drawCircle(
      bead,
      2.3,
      Paint()..color = const Color(0xffffb111).withValues(alpha: fade),
    );
    const stars = [
      Offset(157, 25),
      Offset(236, 38),
      Offset(257, 25),
      Offset(139, 76),
      Offset(95, 37),
      Offset(296, 72),
    ];
    for (int i = 0; i < stars.length; i++) {
      final lift = math.sin(p + i);
      _spark(
        c,
        stars[i].translate(0, 4 * lift),
        (i.isOdd ? 3 : 5) * (1 + .28 * lift),
        i.isOdd ? const Color(0xff3c7afa) : const Color(0xffffbb19),
      );
    }
    c.restore();
  }
}

class _Rim extends CustomPainter {
  const _Rim(this.r);
  final double r;
  static const _steel = LinearGradient(
    colors: [
      Color(0xff7baeff),
      Color(0xff2a49bb),
      Color(0xffb2cbff),
      Color(0xfff1fcff),
      Color(0xff3b61d1),
    ],
  );
  static const _sheen = LinearGradient(
    begin: Alignment(-.5, -1),
    end: Alignment(.8, 1),
    colors: [
      Color(0xfff8feff),
      Color(0xff94b3ff),
      Color(0xfffcffff),
      Color(0xff7598fa),
      Color(0xffb5deff),
    ],
  );

  @override
  bool shouldRepaint(_Rim old) => r != old.r;

  @override
  void paint(Canvas c, Size size) {
    final center = size.center(Offset.zero);
    final box = Rect.fromCircle(center: center, radius: r);
    final steel = Paint()..shader = _steel.createShader(box);
    final edge = Paint()
      ..color = const Color(0xa0ffffff)
      ..strokeWidth = .55;
    c.drawCircle(
      center.translate(0, 9),
      r * 1.42,
      Paint()
        ..shader = ui.Gradient.radial(center.translate(0, 9), r * 1.42, const [
          Color(0x880a36ba),
          Color(0x000a36ba),
        ]),
    );
    c.drawCircle(center.translate(0, r * .112), r, steel);
    for (int i = 0; i < 30; i++) {
      final a = (i + .24) * math.pi / 30;
      final start = center.translate(r * math.cos(a), r * math.sin(a));
      c.drawLine(start, start.translate(0, r * .102), edge);
    }
    c.drawCircle(center, r, Paint()..shader = _sheen.createShader(box));
    edge
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = const Color(0xceffffff);
    c.drawCircle(center, r, edge);
    c.drawCircle(center, .88 * r, steel);
    c.drawCircle(center, .88 * r, edge);
  }
}

class _Glint extends CustomPainter {
  const _Glint(this.phase, this.r);
  final double phase, r;
  @override
  bool shouldRepaint(_Glint old) => phase != old.phase || r != old.r;
  @override
  void paint(Canvas c, Size size) {
    final center = size.center(Offset.zero);
    c.save();
    c.translate(center.dx, center.dy);
    c.rotate(.44);
    final x = r * 1.65 * math.sin(phase);
    c.drawCircle(
      Offset.zero,
      r * .84,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x - r * .65, 0),
          Offset(x + r * .65, 0),
          const [Color(0x00ffffff), Color(0x49ffffff), Color(0x00ffffff)],
          const [0, .5, 1],
        ),
    );
    c.restore();
    _spark(
      c,
      center.translate(r * .66, -r * .69),
      2.8 + .85 * math.sin(phase * 2),
      Colors.white,
    );
  }
}
