import 'dart:math' as math;

import 'package:coinsnug_btc/wallet_material.dart';

enum SnugGlyph {
  send,
  receive,
  copy,
  open,
  chevron,
  clock,
  check,
  retry,
  activity,
  wallet,
  lock,
  scan,
  settings,
  eye,
  hidden,
  back,
  privacy,
  reviewWarning,
  plus,
  unlock,
}

/// A 24-unit grid with rounded terminals and optical insets. The surrounding
/// control provides the action label, focus, tooltip and hit area.
class SnugIcon extends StatelessWidget {
  const SnugIcon(this.glyph, {super.key, this.size, this.color});
  final SnugGlyph glyph;
  final double? size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    return CustomPaint(
      size: Size.square(size ?? theme.size ?? 24),
      painter: _Glyph(glyph, color ?? theme.color ?? Colors.black),
    );
  }
}

class _Glyph extends CustomPainter {
  const _Glyph(this.icon, this.color);
  final SnugGlyph icon;
  final Color color;
  @override
  void paint(Canvas c, Size s) {
    final u = s.shortestSide / 24;
    c.translate((s.width - 24 * u) / 2, (s.height - 24 * u) / 2);
    c.scale(u);
    final ink = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.85;
    void line(List<double> p) {
      final path = Path()..moveTo(p.first, p[1]);
      for (int i = 2; i < p.length; i += 2) {
        path.lineTo(p[i], p[i + 1]);
      }
      c.drawPath(path, ink);
    }

    void box(double x, double y, double w, double h, double r) => c.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
      ink,
    );
    void dot(double x, double y, double r) =>
        c.drawCircle(Offset(x, y), r, Paint()..color = color);
    void rotate(double a) {
      c.translate(12, 12);
      c.rotate(a);
      c.translate(-12, -12);
    }

    switch (icon) {
      case SnugGlyph.send:
      case SnugGlyph.receive:
        if (icon == SnugGlyph.receive) rotate(math.pi);
        ink.strokeWidth = 2.15;
        line([5, 19, 19, 5]);
        line([7, 5, 19, 5, 19, 17]);
      case SnugGlyph.plus:
        line([8, 12, 16, 12]);
        line([12, 8, 12, 16]);
      case SnugGlyph.copy:
        box(8, 8, 13, 13, 3);
        c.drawPath(
          Path()
            ..moveTo(4.4, 15.8)
            ..quadraticBezierTo(2.8, 15.3, 2.8, 13)
            ..lineTo(2.8, 6)
            ..quadraticBezierTo(2.8, 2.8, 6, 2.8)
            ..lineTo(13, 2.8)
            ..quadraticBezierTo(15.1, 2.8, 15.9, 4.3),
          ink,
        );
      case SnugGlyph.open:
        line([13, 3, 21, 3, 21, 11]);
        line([20, 4, 11, 13]);
        c.drawPath(
          Path()
            ..moveTo(8, 4)
            ..lineTo(6, 4)
            ..quadraticBezierTo(3, 4, 3, 7)
            ..lineTo(3, 18)
            ..quadraticBezierTo(3, 21, 6, 21)
            ..lineTo(17, 21)
            ..quadraticBezierTo(20, 21, 20, 18)
            ..lineTo(20, 16),
          ink,
        );
      case SnugGlyph.chevron:
        line([9, 5.5, 15.5, 12, 9, 18.5]);
      case SnugGlyph.back:
        line([11, 4.5, 3.5, 12, 11, 19.5]);
        line([4, 12, 20.5, 12]);
      case SnugGlyph.clock:
        c.drawCircle(const Offset(12, 12), 9, ink);
        line([12, 6.8, 12, 12, 15.4, 14.1]);
      case SnugGlyph.check:
        ink.strokeWidth = 2.35;
        line([4, 12.4, 9.4, 17.5, 20, 6.5]);
      case SnugGlyph.retry:
        c.drawArc(const Rect.fromLTWH(3.5, 3.5, 17, 17), .28, 5.29, false, ink);
        line([19, 2.6, 19, 8.2, 13.4, 8.2]);
      case SnugGlyph.activity:
        c.drawArc(const Rect.fromLTWH(3, 3, 18, 18), 3.65, 5.50, false, ink);
        line([3, 3, 3, 8, 8, 8]);
        line([12, 7.8, 12, 12.3, 15.4, 14.4]);
      case SnugGlyph.wallet:
        c.drawPath(
          Path()
            ..moveTo(19, 7)
            ..lineTo(5, 7)
            ..cubicTo(2, 7, 2, 3.8, 5, 3.6)
            ..lineTo(16, 2.6)
            ..quadraticBezierTo(18, 2.4, 18, 4.6)
            ..lineTo(18, 7)
            ..moveTo(2.85, 5.5)
            ..lineTo(2.85, 18)
            ..quadraticBezierTo(2.85, 21, 6, 21)
            ..lineTo(18, 21)
            ..quadraticBezierTo(21, 21, 21, 18)
            ..lineTo(21, 10)
            ..quadraticBezierTo(21, 7, 19, 7),
          ink,
        );
        dot(16.6, 14, 1.45);
      case SnugGlyph.lock:
      case SnugGlyph.unlock:
        box(4.4, 10, 15.2, 11.2, 2.8);
        c.drawPath(
          Path()
            ..moveTo(7.5, 10)
            ..lineTo(7.5, 7)
            ..cubicTo(7.5, .9, 16.5, .9, 16.5, 7)
            ..lineTo(16.5, icon == SnugGlyph.lock ? 10 : 7),
          ink,
        );
        line([12, 14.5, 12, 16.8]);
      case SnugGlyph.scan:
        for (var i = 0; i < 4; i++) {
          c.drawPath(
            Path()
              ..moveTo(3, 7.3)
              ..lineTo(3, 5.5)
              ..quadraticBezierTo(3, 3, 5.5, 3)
              ..lineTo(7.3, 3),
            ink,
          );
          rotate(math.pi / 2);
        }
        ink.strokeWidth = 1.55;
        box(7.4, 7.4, 3, 3, .5);
        box(13.6, 7.4, 3, 3, .5);
        box(7.4, 13.6, 3, 3, .5);
        line([13.6, 16.6, 13.6, 13.6, 16.6, 13.6]);
        dot(16.6, 16.6, 1);
      case SnugGlyph.settings:
        final p = Path()
          ..moveTo(9.2, 4.3)
          ..lineTo(10, 2.3)
          ..lineTo(14, 2.3)
          ..lineTo(14.8, 4.3)
          ..lineTo(17.2, 5.7)
          ..lineTo(19.4, 5.4)
          ..lineTo(21.5, 9)
          ..lineTo(20, 10.7)
          ..lineTo(20, 13.3)
          ..lineTo(21.5, 15)
          ..lineTo(19.4, 18.6)
          ..lineTo(17.2, 18.3)
          ..lineTo(14.8, 19.7)
          ..lineTo(14, 21.7)
          ..lineTo(10, 21.7)
          ..lineTo(9.2, 19.7)
          ..lineTo(6.8, 18.3)
          ..lineTo(4.6, 18.6)
          ..lineTo(2.5, 15)
          ..lineTo(4, 13.3)
          ..lineTo(4, 10.7)
          ..lineTo(2.5, 9)
          ..lineTo(4.6, 5.4)
          ..lineTo(6.8, 5.7)
          ..close();
        c.drawPath(p, ink);
        c.drawCircle(const Offset(12, 12), 3.35, ink);
      case SnugGlyph.eye:
      case SnugGlyph.hidden:
        c.drawPath(
          Path()
            ..moveTo(1.7, 12)
            ..cubicTo(6.8, 2.9, 17.2, 2.9, 22.3, 12)
            ..cubicTo(17.2, 21.1, 6.8, 21.1, 1.7, 12)
            ..close(),
          ink,
        );
        c.drawCircle(const Offset(12, 12), 3, ink);
        if (icon == SnugGlyph.hidden) line([4, 3.5, 20, 20.5]);
      case SnugGlyph.privacy:
      case SnugGlyph.reviewWarning:
        c.drawPath(
          Path()
            ..moveTo(12, 2)
            ..lineTo(20, 5.3)
            ..lineTo(20, 10)
            ..quadraticBezierTo(20, 18, 12, 22)
            ..quadraticBezierTo(4, 18, 4, 10)
            ..lineTo(4, 5.3)
            ..close(),
          ink,
        );
        if (icon == SnugGlyph.reviewWarning) {
          line([12, 8, 12, 12.8]);
          dot(12, 16.1, 1);
        } else {
          line([8.5, 11.6, 11, 14.2, 15.7, 9.5]);
        }
    }
  }

  @override
  bool shouldRepaint(_Glyph old) => old.icon != icon || old.color != color;
}
