import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:coinsnug_btc/wallet_material.dart';

part 'send_tiles.dart';
// Preserve the source path across cumulative updates. This part paints Silk.
part 'receive_planet.dart';

const _tau = math.pi * 2;

enum TransferScene { mosaic, silk }

/// Only the space reserved below the balance, or the dimensions of the QR
/// card and its gutters, enter this layer. There is no wallet data here.
class TransferArt extends StatefulWidget {
  const TransferArt.mosaic({super.key, this.height = 103})
    : scene = TransferScene.mosaic,
      cardSide = 0,
      bottom = 0;

  const TransferArt.silk({
    super.key,
    required this.cardSide,
    required bool compact,
  }) : scene = TransferScene.silk,
       height = cardSide + (compact ? 53 : 77),
       bottom = compact ? 38 : 50;

  final TransferScene scene;
  final double height, bottom, cardSide;

  @override
  State<TransferArt> createState() => _TransferArtState();
}

class _TransferArtState extends State<TransferArt> with WidgetsBindingObserver {
  // A frame counter keeps the 840 ms entrance separate from the repeating
  // six-second loop. A delayed tick skips to the appropriate phase.
  final _frame = ValueNotifier<int>(0);
  Timer? _timer;
  bool _quiet = true, _enabled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _quiet = MediaQuery.disableAnimationsOf(context);
    _enabled = TickerMode.valuesOf(context).enabled;
    _schedule(WidgetsBinding.instance.lifecycleState);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _schedule(state);

  void _schedule(AppLifecycleState? state) {
    if (_quiet ||
        !_enabled ||
        (state != null && state != AppLifecycleState.resumed)) {
      _timer?.cancel();
      _timer = null;
      if (_quiet) _frame.value = 36;
      return;
    }
    if (_timer != null) return;
    final first = _frame.value;
    _timer = Timer.periodic(const Duration(microseconds: 33333), (time) {
      _frame.value = first + time.tick;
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
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _TransferPainter(
            widget.scene,
            widget.cardSide,
            widget.bottom,
            _frame,
          ),
          willChange: !_quiet && _enabled,
        ),
      ),
    ),
  );
}

class _TransferPainter extends CustomPainter {
  _TransferPainter(this.scene, this.cardSide, this.bottom, this.frame)
    : super(repaint: frame);
  final TransferScene scene;
  final double cardSide, bottom;
  final ValueListenable<int> frame;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final entry = (frame.value / 25.2).clamp(0.0, 1.0);
    final p = (frame.value % 180) / 180;
    final fade = ((entry - .035) / .485).clamp(0.0, 1.0);
    if (fade == 0) return;
    final bounds = Offset.zero & size;
    c.save();
    c.clipRect(bounds);
    if (scene == TransferScene.silk) {
      // Keep the whole quiet zone clear, even while the frame and the code
      // are still fading in independently on the dashboard transition.
      c.clipRect(
        Rect.fromCenter(
          center: Offset(size.width / 2, size.height - bottom - cardSide / 2),
          width: cardSide - 18,
          height: cardSide - 18,
        ),
        clipOp: ui.ClipOp.difference,
      );
    }
    if (fade < 1) {
      c.saveLayer(
        bounds,
        Paint()
          ..color = Colors.white.withValues(
            alpha: fade * fade * (3 - 2 * fade),
          ),
      );
    }
    c.save();
    if (scene == TransferScene.mosaic) {
      c.scale(size.width / 393, size.height / 103);
      c.translate(0, -256);
      _paintMosaic(c, p, entry);
    } else {
      // The reference card is 277 pt including its padding. Anchor its
      // centre to the actual pixel-snapped card even on a compact phone.
      c.translate(0, size.height - bottom - cardSide / 2);
      c.scale(1, cardSide / 277);
      c.translate(0, -330.5);
      _paintSilk(c, p, size.width, cardSide);
    }
    c.restore();
    if (fade < 1) c.restore();
    final receive = scene == TransferScene.silk;
    final top = receive ? 20.0 : 8.0, tail = receive ? 12.0 : 18.0;
    c.drawRect(
      bounds,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset.zero,
          Offset(0, size.height),
          const [
            Colors.white,
            Color(0x00ffffff),
            Color(0x00ffffff),
            Colors.white,
          ],
          [0, top / size.height, 1 - tail / size.height, 1],
        ),
    );
    c.restore();
  }

  @override
  bool shouldRepaint(_TransferPainter old) =>
      scene != old.scene ||
      frame != old.frame ||
      cardSide != old.cardSide ||
      bottom != old.bottom;
}

double _rand(num n) {
  final v = math.sin(n * 11.1 + 4.823) * 29315.955;
  return v - v.floorToDouble();
}

double _lift(double t, double a, double b) {
  final n = ((t - a) / (b - a)).clamp(0.0, 1.0);
  final v = 1 - n;
  return 1 - v * v * v * (1 + 3 * n);
}

void _orb(Canvas c, double x, double y, double r, Color color) =>
    c.drawCircle(Offset(x, y), r, Paint()..color = color);

void _glow(
  Canvas c,
  double x,
  double y,
  double rx,
  double ry,
  List<Color> colors,
) {
  c.save();
  c.translate(x, y);
  c.scale(rx, ry);
  c.drawCircle(
    Offset.zero,
    1,
    Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        1,
        colors,
        colors.length == 3 ? const [0, .5, 1] : null,
      ),
  );
  c.restore();
}

final _spark = Path()
  ..moveTo(0, -1.22)
  ..quadraticBezierTo(.09, -.08, 1, 0)
  ..quadraticBezierTo(.09, .08, 0, 1.22)
  ..quadraticBezierTo(-.09, .08, -1, 0)
  ..quadraticBezierTo(-.09, -.08, 0, -1.22)
  ..close();

void _glint(Canvas c, double x, double y, double r, Color color, double tilt) {
  if (color.a <= 0) return;
  c.save();
  c.translate(x, y);
  c.scale(r);
  c.rotate(tilt);
  final brush = Paint()
    ..shader = ui.Gradient.radial(Offset.zero, 2.9, [
      color.withValues(alpha: color.a * 82 / 255),
      color.withValues(alpha: 0),
    ]);
  c.drawCircle(Offset.zero, 2.9, brush);
  c.drawPath(
    _spark,
    brush
      ..shader = null
      ..color = color,
  );
  c.scale(.54);
  c.drawPath(_spark, brush..color = Colors.white.withValues(alpha: color.a));
  c.restore();
}
