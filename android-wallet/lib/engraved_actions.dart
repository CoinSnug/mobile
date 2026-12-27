import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

import 'finish.dart' show PressScale;

enum EngravedAction {
  unlock('Unlock wallet'),
  create('Create wallet'),
  delete('Delete wallet'),
  restore('Restore wallet');

  const EngravedAction(this.label);
  final String label;
  bool get primary => this == unlock || this == create;
  Color get foreground => switch (this) {
    delete => const Color(0xffaa3b4e),
    restore => const Color(0xff284cc3),
    _ => Colors.white,
  };
}

/// Silk actions keep native button semantics, press feedback and text scaling.
class EngravedActionButton extends StatelessWidget {
  const EngravedActionButton({
    super.key,
    required this.kind,
    required this.onPressed,
  });
  final EngravedAction kind;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final primary = kind.primary;
    final active = onPressed != null;
    final contents = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        ExcludeSemantics(
          child: CustomPaint(
            size: Size.square(primary ? 22 : 18),
            painter: EngravedGlyph(kind),
          ),
        ),
        SizedBox(width: primary ? 9.7 : 7),
        Flexible(
          child: Text(
            kind.label,
            textAlign: TextAlign.start,
            style: DefaultTextStyle.of(context).style.copyWith(
              inherit: false,
              fontFamily: 'DMSans',
              fontSize: primary ? 17.1 : 14.65,
              fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
              height: 1.18,
              letterSpacing: primary ? -.35 : -.16,
              color: kind.foreground,
            ),
          ),
        ),
      ],
    );
    final style = ButtonStyle(
      backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
      foregroundColor: WidgetStatePropertyAll(kind.foreground),
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
      minimumSize: WidgetStatePropertyAll(Size(0, primary ? 57 : 52)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
    return PressScale(
      enabled: active,
      child: Opacity(
        opacity: active ? 1 : .48,
        child: primary
            ? CustomPaint(
                painter: const SilkSurface(),
                child: FilledButton(
                  style: style,
                  onPressed: onPressed,
                  child: contents,
                ),
              )
            : TextButton(style: style, onPressed: onPressed, child: contents),
      ),
    );
  }
}

Paint _solid(Color color) => Paint()
  ..isAntiAlias = true
  ..color = color;
Paint _stroke(Color color, double w) => _solid(color)
  ..strokeWidth = w
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;
Paint _mix(Offset a, Offset b, List<Color> c, [List<double>? stops]) => Paint()
  ..shader = ui.Gradient.linear(
    a,
    b,
    c,
    stops ?? List.generate(c.length, (i) => i / (c.length - 1)),
  );
Paint _blur(int color, double sigma) => Paint()
  ..color = Color(color)
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, sigma);

class EngravedGlyph extends CustomPainter {
  const EngravedGlyph(this.kind);
  final EngravedAction kind;

  @override
  void paint(Canvas c, Size s) {
    final color = kind.foreground;
    c.save();
    c.scale(s.width / 24);
    final edge = _stroke(color, 1.8);
    void pop(Path p) => c.drawPath(p, _stroke(color, 1.95));
    switch (kind) {
      case EngravedAction.unlock:
        final shackle = Path()
          ..moveTo(7.1, 11.4)
          ..lineTo(7.1, 7.3)
          ..cubicTo(7.1, .7, 16.3, .4, 16.9, 6.05);
        pop(shackle);
        final r = RRect.fromLTRBR(
          3.85,
          9.45,
          20.15,
          21.45,
          const Radius.circular(3.45),
        );
        c.drawRRect(r, edge);
        c.drawCircle(const Offset(12, 14.72), 1.53, _solid(color));
        c.drawLine(
          const Offset(12, 15.0),
          const Offset(12, 17.6),
          _stroke(color, 1.65),
        );
      case EngravedAction.create:
        final top = Path()
          ..moveTo(2.7, 8.6)
          ..quadraticBezierTo(2.7, 6.6, 4.65, 6.04)
          ..lineTo(15.3, 2.85)
          ..quadraticBezierTo(17.55, 2.14, 17.6, 4.6)
          ..lineTo(17.6, 7.3);
        pop(top);
        final card = RRect.fromLTRBR(
          2.55,
          7.5,
          21.45,
          21.05,
          const Radius.circular(3.42),
        );
        c.drawRRect(card, edge);
        final bar = _stroke(color, 1.85);
        c.drawLine(const Offset(9.03, 14.25), const Offset(14.97, 14.25), bar);
        c.drawLine(const Offset(12, 11.28), const Offset(12, 17.22), bar);
      case EngravedAction.delete:
        final path = Path()
          ..moveTo(5.5, 6.5)
          ..lineTo(6.47, 19.42)
          ..quadraticBezierTo(6.6, 21.2, 8.55, 21.2)
          ..lineTo(15.45, 21.2)
          ..quadraticBezierTo(17.4, 21.2, 17.53, 19.42)
          ..lineTo(18.5, 6.5)
          ..moveTo(3.6, 6.35)
          ..lineTo(20.4, 6.35)
          ..moveTo(9.0, 6.15)
          ..lineTo(9.0, 4.6)
          ..quadraticBezierTo(9, 2.7, 10.9, 2.7)
          ..lineTo(13.1, 2.7)
          ..quadraticBezierTo(15, 2.7, 15, 4.6)
          ..lineTo(15, 6.15)
          ..moveTo(10.02, 10.4)
          ..lineTo(10.26, 17.16)
          ..moveTo(13.98, 10.4)
          ..lineTo(13.74, 17.16);
        c.drawPath(path, edge..strokeWidth = 1.78);
      case EngravedAction.restore:
        final clock = Path()
          ..moveTo(3.1, 4.35)
          ..lineTo(3.1, 9.15)
          ..lineTo(7.85, 9.15)
          ..moveTo(12.02, 7.34)
          ..lineTo(12.02, 12.26)
          ..lineTo(15.14, 14.23);
        c.drawPath(clock, edge);
        c.drawArc(
          Rect.fromCircle(center: const Offset(12, 12), radius: 8.86),
          3.57,
          5.48,
          false,
          edge,
        );
    }
    c.restore();
  }

  @override
  bool shouldRepaint(EngravedGlyph old) => kind != old.kind;
}

class SilkSurface extends CustomPainter {
  const SilkSurface({this.light = false});
  final bool light;
  @override
  void paint(Canvas c, Size size) {
    final rect = Offset.zero & size, w = size.width, h = size.height;
    final radius = h * .5;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    void shade(double dy, double sigma, int col, double shrink) => c.drawRRect(
      shape.deflate(shrink).shift(Offset(0, dy)),
      _blur(col, sigma),
    );
    void rim(double pad, double weight, Paint p) => c.drawRRect(
      shape.deflate(pad + weight * .5),
      p
        ..style = PaintingStyle.stroke
        ..strokeWidth = weight,
    );
    final start = rect.topCenter, end = rect.bottomCenter;
    if (light) {
      shade(5, 7, 0x22162969, .75);
      shade(1, 1.4, 0x193949aa, 0);
      c.drawRRect(
        shape,
        _mix(start, end + const Offset(12, 0), const [
          Color(0xffffffff),
          Color(0xfffbfcff),
        ]),
      );
      rim(
        0,
        .85,
        _mix(start, end, const [Color(0xffffffff), Color(0xffd5e1fb)]),
      );
      return;
    }
    shade(6, 6.5, 0x332243d5, 2);
    shade(1.8, 1.2, 0x320924a6, .5);
    c.drawRRect(
      shape,
      _mix(const Offset(22, 0), Offset(w * .84, h * 1.37), const [
        Color(0xff184de2),
        Color(0xff0d3dd1),
        Color(0xff062db3),
      ]),
    );
    rim(
      0,
      .65,
      _mix(start, end, const [
        Color(0x9c7399ff),
        Color(0x003358f9),
        Color(0x992035aa),
      ]),
    );
  }

  @override
  bool shouldRepaint(SilkSurface old) => light != old.light;
}
