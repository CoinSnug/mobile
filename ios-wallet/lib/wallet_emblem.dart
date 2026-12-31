import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';

import 'coin_shield.dart';
import 'inlay.dart' show paintEnamelArc;

/// Decorative only. No wallet data or deletion progress feeds this artwork.
class WalletEmblem extends StatelessWidget {
  const WalletEmblem({super.key, required this.stage, required this.reduced})
    : assert(stage >= 0 && stage <= 2);

  /// Wallet options, risk review, then removal from this phone.
  final int stage;
  final bool reduced;

  @override
  Widget build(BuildContext context) {
    final still = IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: CustomPaint(painter: _EmblemPainter(stage)),
        ),
      ),
    );
    if (reduced || MediaQuery.disableAnimationsOf(context)) return still;
    return TweenAnimationBuilder<double>(
      key: ValueKey(stage),
      tween: Tween(begin: .92, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutCubic,
      child: still,
      builder: (_, scale, art) => Transform.scale(
        scale: scale,
        alignment: Alignment.bottomCenter,
        child: art,
      ),
    );
  }
}

class _EmblemPainter extends CustomPainter {
  const _EmblemPainter(this.stage);
  final int stage;

  @override
  bool shouldRepaint(_EmblemPainter old) => old.stage != stage;

  Paint _fill(int argb) => Paint()..color = Color(argb);
  Paint _fade(double x, double y, double endX, double endY, List<int> inks) =>
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(x, y),
          Offset(endX, endY),
          inks.map(Color.new).toList(growable: false),
          List<double>.generate(
            inks.length,
            (i) => i / (inks.length - 1),
            growable: false,
          ),
        );
  Paint _line(Paint paint, double width) => paint
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width;
  Paint _shadow(int argb, double sigma) =>
      _fill(argb)..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);
  RRect _box(double l, double t, double r, double b, double radius) =>
      RRect.fromLTRBR(l, t, r, b, Radius.circular(radius));

  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(size.shortestSide / 128);
    c.translate(-64, -64);
    c.drawOval(
      Rect.fromCenter(
        center: const Offset(64, 109),
        width: stage == 2 ? 62 : 88,
        height: 9,
      ),
      _shadow(0x382447b5, 5),
    );
    if (stage == 2) {
      _phone(c);
      c.save();
      c.translate(31.5, 29);
      c.scale(.45);
      _wallet(c);
      c.restore();
      _warning(c);
    } else {
      c.save();
      c.translate(stage == 0 ? -4 : -7, stage == 0 ? 4 : 1);
      c.rotate(-.07);
      _wallet(c);
      c.restore();
      if (stage == 1) _warning(c);
    }
    c.restore();
  }

  // A two-layer billfold with a tonal version of the lock screen's fine waves.
  void _wallet(Canvas c) {
    final back = Path()
      ..moveTo(12, 60)
      ..quadraticBezierTo(12, 40, 28, 36)
      ..lineTo(90, 23)
      ..quadraticBezierTo(104, 20, 104, 34)
      ..lineTo(104, 68)
      ..lineTo(12, 68)
      ..close();
    c.drawPath(
      back,
      _fade(17, 29, 33, 60, [0xff88adff, 0xff254fd6, 0xff06185a]),
    );
    c.drawPath(back, _line(_fill(0xff183eae), 1));
    c.drawRRect(
      _box(23, 39, 99, 65, 6),
      _fade(28, 34, 29, 53, [0xffffffff, 0xffaccaff, 0xff173caa]),
    );
    paintEnamelCoin(c, const Offset(66, 35), 24);
    final front = _box(12, 46, 114, 108, 14);
    c.drawRRect(front.shift(const Offset(0, 4)), _shadow(0x392842bd, 5));
    c.drawRRect(
      front.shift(const Offset(0, 3)),
      _fade(10, 105, 114, 105, [0xff1a3fbf, 0xff0b2fbb, 0xff041660]),
    );
    c.drawRRect(
      front,
      _fade(23, 38, 86, 119, [
        0xff8daeff,
        0xff426fff,
        0xff2148ef,
        0xff102fba,
        0xff0e2197,
      ]),
    );
    c.drawRRect(
      front.deflate(.9),
      _line(_fade(38, 46, 51, 103, [0xb5ffffff, 0x2da0caff, 0x655c8aff]), 1),
    );
    c.save();
    c.clipRRect(front.deflate(1.5));
    for (int i = 0; i < 9; i++) {
      final y = i * 2.25;
      final curve = Path()
        ..moveTo(10, 76 + y)
        ..cubicTo(47, 113 + y, 75, 58 + y * 1.5, 121, 88 + y);
      c.drawPath(
        curve,
        _line(_fill(i == 6 ? 0xffffd171 : 0x79bbdaff), i == 6 ? 1 : .65),
      );
    }
    c.restore();
    // A white keyline separates the blue enamel from the billfold.
    const mark = Rect.fromLTWH(30, 60, 19, 19);
    c.drawArc(
      mark.shift(const Offset(0, 1.1)),
      .08,
      4.55,
      false,
      _line(_fill(0xff0d2eac), 7.1),
    );
    c.drawArc(mark, .08, 4.55, false, _line(_fill(0xfff4faff), 6.7));
    paintEnamelArc(c, track: mark, strokeWidth: 5.6, start: .08, sweep: 4.55);
    const coin = Offset(43.8, 65.7);
    paintEnamelCoin(c, coin, 5.35);
    // A folded porcelain clasp, with a tiny raised brass snap.
    final clasp = _box(83, 62, 117, 88, 12);
    c.drawRRect(clasp.shift(const Offset(-1, 4)), _shadow(0x83050e5d, 3));
    c.drawRRect(clasp.shift(const Offset(0, 2)), _fill(0xff8ba7f0));
    c.drawRRect(
      clasp,
      _fade(85, 64, 118, 78, [0xffffffff, 0xfff8faff, 0xffdfebff, 0xffaec5fa]),
    );
    c.drawRRect(clasp.deflate(.6), _line(_fill(0xbfffffff), 1));
    _gold(c, const Offset(96, 75), 7.1);
  }

  void _gold(Canvas c, Offset o, double r) {
    c.save();
    c.translate(o.dx, o.dy);
    c.scale(r / 20);
    c.drawCircle(const Offset(0, 2), 20, _shadow(0x49182463, 2));
    c.drawCircle(const Offset(0, 1), 20, _fill(0xffa66811));
    c.drawCircle(
      Offset.zero,
      20,
      _fade(-18, -12, 17, 15, [
        0xffd88816,
        0xfffff8c6,
        0xffffb32c,
        0xffca7407,
        0xffffe360,
      ]),
    );
    c.drawCircle(
      Offset.zero,
      18.7,
      _fade(-9, -19, 12, 16, [0xfffff1af, 0xffffce61, 0xffffb129, 0xffee8e0e]),
    );
    c.drawCircle(Offset.zero, 16.2, _line(_fill(0xbafff3ad), 1));
    c.restore();
  }

  void _phone(Canvas c) {
    final rim = _box(29, 8, 92, 116, 14);
    c.drawRRect(rim.shift(const Offset(1, 3)), _shadow(0x542b54cc, 5));
    c.drawRRect(
      rim,
      _fade(30, 20, 64, 106, [0xff8faeee, 0xff183373, 0xff7698e8, 0xff10266a]),
    );
    c.drawRRect(rim.deflate(1.4), _fill(0xff122250));
    c.drawRRect(
      rim.deflate(4.4),
      _fade(50, 18, 74, 110, [0xffffffff, 0xffeff6ff, 0xffc3d8fc]),
    );
    c.drawRRect(_box(50, 15, 71, 20, 3), _fill(0xff11204c));
    c.drawRRect(_box(49, 105, 72, 107, 1), _fill(0xff6f8ac2));
  }

  void _warning(Canvas c) {
    c.save();
    c.translate(stage == 1 ? 97 : 93, stage == 1 ? 84 : 90);
    final badge = stage == 2
        ? (Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 24)))
        : (Path()
            ..moveTo(-22, -12)
            ..quadraticBezierTo(-22, -17, -17, -18)
            ..lineTo(-4, -23)
            ..quadraticBezierTo(0, -25, 4, -23)
            ..lineTo(17, -18)
            ..quadraticBezierTo(22, -17, 22, -12)
            ..cubicTo(22, 6, 18, 17, 3, 24)
            ..quadraticBezierTo(0, 26, -3, 24)
            ..cubicTo(-18, 17, -22, 6, -22, -12)
            ..close());
    c.drawPath(badge.shift(const Offset(-1, 2)), _shadow(0x65091656, 4));
    c.drawPath(badge, _line(_fill(0xffffffff), 5));
    c.drawPath(
      badge,
      _fade(-11, -22, 16, 25, [0xffff947c, 0xffef4a56, 0xffc7193e, 0xff941e45]),
    );
    c.drawPath(badge, _line(_fill(0x73ffffff), 1.8));
    c.drawRRect(_box(-3, -13, 3, 3, 3), _fill(0xffffffff));
    c.drawCircle(const Offset(0, 10), 3.2, _fill(0xffffffff));
    c.restore();
  }
}
