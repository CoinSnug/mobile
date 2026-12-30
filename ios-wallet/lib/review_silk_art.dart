import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'asset_rows.dart';
import 'assets.dart';

/// The payment details below the artwork supply the accessible identity.
/// The strands stay still, including while the review timer changes.
class ReviewSilkArt extends StatelessWidget {
  const ReviewSilkArt({super.key, required this.asset, this.tokenSymbol});

  final Asset asset;
  final String? tokenSymbol;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox(
          height: 104,
          width: double.infinity,
          child: CustomPaint(
            painter: const _SilkStrands(),
            child: Center(
              child: _Medallion(asset: asset, tokenSymbol: tokenSymbol),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Medallion extends StatelessWidget {
  const _Medallion({required this.asset, required this.tokenSymbol});

  final Asset asset;
  final String? tokenSymbol;

  @override
  Widget build(BuildContext context) {
    final network = CoinMark(asset: asset, selected: false);
    final symbol = tokenSymbol;
    return SizedBox.square(
      dimension: 72,
      child: Stack(
        alignment: Alignment.center,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xffffffff),
                  Color(0xff9fb8fa),
                  Color(0xffffffff),
                  Color(0xffc8d3f7),
                ],
              ),
              border: Border.fromBorderSide(
                BorderSide(color: Color(0xffffffff), width: .72),
              ),
              boxShadow: [
                BoxShadow(
                  color: Color(0x214272e9),
                  offset: Offset(0, 8),
                  blurRadius: 20,
                ),
                BoxShadow(
                  color: Color(0x311c3787),
                  offset: Offset(0, 4),
                  blurRadius: 4.3,
                ),
              ],
            ),
            child: SizedBox.square(dimension: 71.28),
          ),
          SizedBox.square(
            dimension: 64.8,
            child: symbol == null
                ? network
                : DecoratedBox(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xff587cff), Color(0xff172c87)],
                      ),
                    ),
                    child: Center(
                      child: Text(
                        RegExp('[A-Za-z0-9]').firstMatch(symbol)?[0] ?? '·',
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                          fontFamily: 'DMSans',
                          fontSize: 32,
                          height: 1,
                          fontWeight: FontWeight.bold,
                          color: Color(0xffffffff),
                        ),
                      ),
                    ),
                  ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.fromBorderSide(
                BorderSide(color: Color(0xa6ffffff), width: .58),
              ),
            ),
            child: SizedBox.square(dimension: 62.32),
          ),
          // A custom symbol is a local label. Show its network separately.
          if (symbol != null)
            Positioned(
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0xffffffff),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(1.5),
                  child: SizedBox.square(dimension: 23, child: network),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SilkStrands extends CustomPainter {
  const _SilkStrands();

  static const _blue = [
    Color(0xff80adff),
    Color(0xff0346dd),
    Color(0xff5dbeff),
    Color(0xff1a4ae1),
    Color(0xff79aeff),
  ];
  static const _gold = [
    Color(0xffed8b08),
    Color(0xffffcf3a),
    Color(0xfffff1a5),
    Color(0xfffaad13),
    Color(0xffffce45),
    Color(0xfffc8d18),
  ];

  // Expand the reflected control points of the two SVG curves explicitly.
  static Path _rear(double t) => Path()
    ..moveTo(-10, 83 - 41 * t)
    ..cubicTo(72, 76 - 65 * t, 126, 10 + 74 * t, 209, 47 + 12 * t)
    ..cubicTo(292, 84 - 50 * t, 307, 95 - 97 * t, 405, 46 + 33 * t);
  static Path _front(double t) => Path()
    ..moveTo(-15, 14 + 62 * t)
    ..cubicTo(80, 99 - 98 * t, 128, 93 - 65 * t, 201, 54 + 5 * t)
    ..cubicTo(274, 15 + 75 * t, 327, -12 + 119 * t, 407, 86 - 73 * t);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || !size.isFinite) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.scale(size.width / 393, size.height / 104);
    canvas.save();
    canvas.translate(196.5, 54.08);
    canvas.scale(294.75, 52);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, 1, const [
          Color(0xadc8e6ff),
          Color(0x00c8e6ff),
        ]),
    );
    canvas.restore();

    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..shader = ui.Gradient.linear(
        const Offset(-10, 0),
        const Offset(405, 0),
        _blue,
        const [0, .25, .5, .75, 1],
      )
      ..color = const Color(0x40ffffff)
      ..strokeWidth = .7;
    for (var i = 0; i < 38; i++) {
      canvas.drawPath(_rear(i / 37), stroke);
    }
    stroke.shader = ui.Gradient.linear(
      const Offset(-15, 0),
      const Offset(407, 0),
      _blue,
      const [0, .25, .5, .75, 1],
    );
    for (var i = 0; i < 42; i++) {
      final t = i / 41;
      stroke
        ..color = const Color(
          0xffffffff,
        ).withValues(alpha: .18 + .6 * math.sin(math.pi * t))
        ..strokeWidth = i % 5 == 0 ? .9 : .62;
      canvas.drawPath(_front(t), stroke);
    }

    final edge = _front(.07);
    stroke
      ..shader = null
      ..color = const Color(0xffffffff)
      ..strokeWidth = 3.5;
    canvas.drawPath(edge, stroke);
    stroke
      ..shader = ui.Gradient.linear(
        const Offset(-15, 0),
        const Offset(407, 0),
        _gold,
        const [0, .2, .4, .6, .8, 1],
      )
      ..strokeWidth = 1.7;
    canvas.drawPath(edge, stroke);
    canvas.drawPath(_front(.016), stroke..strokeWidth = .65);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SilkStrands oldDelegate) => false;
}
