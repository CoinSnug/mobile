import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:coinsnug_btc/wallet_material.dart';

/// Decorative part of Wallet backup. Only the existence and due state of
/// a saved check reach the painter. The tappable label carries its meaning.
class TidalSeal extends StatefulWidget {
  const TidalSeal({
    super.key,
    required this.checked,
    required this.reduceMotion,
    this.due = false,
  });
  final bool checked, due, reduceMotion;

  @override
  State<TidalSeal> createState() => _TidalSealState();
}

class _TidalSealState extends State<TidalSeal> with WidgetsBindingObserver {
  final _frame = ValueNotifier<int>(0);
  Timer? _timer;
  bool _enabled = false;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _resumed =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  @override
  void didUpdateWidget(TidalSeal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _schedule();
  }

  void _schedule() {
    if (!_enabled || !_resumed || widget.reduceMotion) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_timer != null) return;
    final start = _frame.value;
    // Only this small canvas repaints. A delayed tick skips ahead in the
    // six-second cycle without scheduling work to catch up.
    _timer = Timer.periodic(const Duration(microseconds: 33333), (tick) {
      _frame.value = (start + tick.tick) % 180;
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
          key: const ValueKey('tidal-art'),
          willChange: _timer != null,
          painter: _SealPainter(_frame, widget.checked, widget.due),
        ),
      ),
    ),
  );
}

class _SealPainter extends CustomPainter {
  _SealPainter(this.frame, this.checked, this.due) : super(repaint: frame);
  final ValueListenable<int> frame;
  final bool checked, due;

  @override
  bool shouldRepaint(_SealPainter old) =>
      old.frame != frame || old.checked != checked || old.due != due;

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final phase = (.13 + frame.value / 180) * math.pi * 2;
    c.save();
    c.clipRect(Offset.zero & size);
    c.save();
    c.translate(0, size.height - 133);
    c.scale(size.width / 353, 1);
    _wave(c, phase);
    c.restore();
    // Keep the seal circular, including when the text wraps onto extra lines.
    final scale = (size.width / 393).clamp(.68, 1.14);
    c.translate(
      size.width * (275 / 353),
      size.height / 2 - 7.5 + 2 * math.sin(phase),
    );
    c.scale(scale);
    c.drawCircle(
      Offset.zero,
      64,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, 64, const [
          Color(0x42659dff),
          Color(0x00659dff),
        ]),
    );
    _badge(c);
    _star(c, 44, -30, 5 + math.sin(phase));
    _star(c, -44, -15, 3 + math.sin(phase + 1));
    _star(c, 28, -48, 3 + math.sin(phase + 2));
    c.restore();
  }

  void _wave(Canvas c, double phase) {
    final strands = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .48
      ..shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(338, 0),
        const [Color(0x00487ee7), Color(0x2a487ee7), Color(0x753278ff)],
        const [0, .5, 1],
      );
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0xfffdb531);
    final paths = List.generate(24, (_) => Path());
    final drift = .4 * math.sin(phase);
    for (var x = 0.0; x <= 356; x += 4) {
      final s = ((x - 85) / 142).clamp(0.0, 1.0);
      final t = s * s * (3 - 2 * s);
      final base =
          (1 - t) * (122 + math.sin(x / 67 + phase) * 4) +
          t * (97 + math.sin(x / 53 + phase) * 8);
      final spread = (1 - t) * .38 + t * .65 * math.cos(x / 44 + drift);
      for (var k = 0; k < paths.length; k++) {
        final y =
            base +
            (k - 12) * spread +
            t * 17 * math.sin(x / 32 + k * .08 + phase);
        if (x == 0) {
          paths[k].moveTo(x, y);
        } else {
          paths[k].lineTo(x, y);
        }
      }
    }
    for (var i = 0; i < paths.length; i++) {
      c.drawPath(paths[i], i == 12 ? gold : strands);
    }
  }

  void _badge(Canvas c) {
    c.drawCircle(
      const Offset(0, 4),
      37,
      Paint()
        ..color = const Color(0x331946a4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    c.drawCircle(
      Offset.zero,
      37,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-21, -34),
          const Offset(21, 33),
          const [Color(0xffa5d5ff), Color(0xfffbfdff), Color(0xff668ef1)],
          const [0, .5, 1],
        ),
    );
    c.drawCircle(Offset.zero, 34, Paint()..color = Colors.white);
    c.drawCircle(
      Offset.zero,
      31,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-8, -27),
          const Offset(6, 35),
          const [Color(0xff448dff), Color(0xff1649e8), Color(0xff082794)],
          const [0, .5, 1],
        ),
    );
    c.drawCircle(
      Offset.zero,
      29,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xff8eb9fa)
        ..strokeWidth = .8,
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (due) {
      c.drawCircle(Offset.zero, 13, line);
      c.drawPath(
        Path()
          ..moveTo(0, -7)
          ..lineTo(0, 0)
          ..lineTo(5, 3),
        line,
      );
    } else if (checked) {
      c.drawPath(
        Path()
          ..moveTo(-10, 1)
          ..lineTo(-3, 8)
          ..lineTo(11, -7),
        line..strokeWidth = 5,
      );
    } else {
      c.drawPath(
        Path()
          ..moveTo(0, -14)
          ..lineTo(11, -9.5)
          ..lineTo(11, -1)
          ..quadraticBezierTo(11, 9, 0, 14)
          ..quadraticBezierTo(-11, 9, -11, -1)
          ..lineTo(-11, -9.5)
          ..close(),
        line,
      );
    }
  }

  void _star(Canvas c, double x, double y, double r) {
    c.save();
    c.translate(x, y);
    c.rotate(.18);
    c.scale(r);
    c.drawPath(
      Path()
        ..moveTo(0, -1.2)
        ..quadraticBezierTo(.1, -.11, 1, 0)
        ..quadraticBezierTo(.1, .11, 0, 1.2)
        ..quadraticBezierTo(-.1, .11, -1, 0)
        ..quadraticBezierTo(-.1, -.11, 0, -1.2)
        ..close(),
      Paint()..color = const Color(0xffffb52a),
    );
    c.restore();
  }
}
