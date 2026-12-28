part of 'halo.dart';

double _latchBounce(double t) =>
    3.4 * _phase(t, .285, .323) -
    4.1 * _phase(t, .323, .398) +
    .7 * _phase(t, .398, .46);

Paint _glaze(Offset a, Offset b, List<int> stops) =>
    Paint()
      ..shader = ui.Gradient.linear(
        a,
        b,
        stops.map(Color.new).toList(growable: false),
        List<double>.generate(stops.length, (i) => i / (stops.length - 1)),
      );
Paint _stroke(Paint p, double width) => p
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeWidth = width;
Paint _blur(int color, double blur) => Paint()
  ..color = Color(color)
  ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur);

class _LockArtwork extends CustomPainter {
  const _LockArtwork(this.t);
  final double t;
  @override
  void paint(Canvas c, Size size) {
    if (size.isEmpty) return;
    final unit = size.shortestSide / 226;
    c.save();
    c.translate(size.width / 2, size.height / 2);
    c.scale(unit);
    final spring = _latchBounce(t);
    final show = _phase(t, 0, .235);
    final dissolve = _phase(t, .54, .83, const Cubic(.38, 0, .24, 1));
    final ring = _phase(t, .30, .88, Curves.easeOutCubic);
    final alpha = (1 - _phase(t, .51, .79)) * show;
    // A single displaced wave travels out at the moment of contact.
    if (ring > 0 && ring < 1) {
      for (int i = 0; i < 3; i++) {
        final r = math.max(0.0, ring - .055 * i);
        final fade = (1 - ring) * _phase(r, 0, .28);
        c.drawCircle(
          Offset.zero,
          70 + 71 * r,
          _stroke(
            Paint()
              ..color = (i == 1 ? Snug.gold : Snug.blue).withValues(
                alpha: fade * (i == 1 ? .5 : .21),
              ),
            i == 1 ? 1.25 : .83,
          ),
        );
      }
    }
    if (alpha > 0) {
      c.saveLayer(
        const Rect.fromLTWH(-145, -143, 290, 290),
        Paint()..color = Colors.white.withValues(alpha: alpha),
      );
      c.translate(0, 20.55 + spring);
      c.scale(.86 + .14 * show - .29 * dissolve);
      c.translate(0, -20.55);
      // Draw the golden pin behind the body, so the arch slides into its sockets.
      final close = _phase(t, .105, .314, const Cubic(.48, .01, .88, .49));
      final y = -56 - 17 * (1 - close);
      final pin = Path()
        ..moveTo(-39, -3)
        ..lineTo(-39, y)
        ..cubicTo(-39, y - 51, 39, y - 51, 39, y)
        ..lineTo(39, -17 - 33 * (1 - close));
      c.drawPath(
        pin.shift(const Offset(1, 3)),
        _stroke(_blur(0x343e2610, 4), 17),
      );
      for (final (width, colors) in const [
        (18.0, [0xff945111, 0xffd8922a, 0xffffcf6a, 0xffbe6814, 0xff85450b]),
        (16.7, [0xffffce6b, 0xffffe69d, 0xfff2a12e, 0xffffcc69, 0xffb76312]),
        (12.2, [0xfff5a42f, 0xffffce65, 0xfff9aa35, 0xffe9911d, 0xffffb542]),
        (8.4, [0xffffbd42, 0xffffdc77, 0xffffac21, 0xffffbe3f, 0xfffbab34]),
      ]) {
        c.drawPath(
          pin,
          _stroke(
            _glaze(const Offset(-42, -99), const Offset(43, -41), colors),
            width,
          ),
        );
      }
      c.drawPath(
        pin.shift(const Offset(-3, -3)),
        _stroke(
          _glaze(const Offset(-40, -65), const Offset(40, -34), [
            0xfffff5c2,
            0xfffff8cc,
            0x8effe4a3,
            0x37ffffff,
          ]),
          2.7,
        ),
      );
      RRect shape(double inset, [double dy = 0]) => RRect.fromRectAndRadius(
        Rect.fromLTWH(-76, -33 + dy, 152, 107).deflate(inset),
        Radius.circular(29 - inset),
      );
      c.drawRRect(shape(5, 15), _blur(0x362245c9, 11));
      c.drawRRect(shape(1, 6), _blur(0x40112779, 4));
      c.drawRRect(
        shape(.4, 3),
        _glaze(const Offset(-76, 30), const Offset(76, 30), [
          0xff081451,
          0xff1e3fa9,
          0xff192e8a,
          0xff091961,
        ]),
      );
      c.drawRRect(
        shape(0),
        _glaze(const Offset(-64, -36), const Offset(70, 73), [
          0xff8bb4ff,
          0xff4971fb,
          0xff2442c5,
          0xff112896,
          0xff0b1d68,
        ]),
      );
      c.drawRRect(
        shape(2.5),
        _glaze(const Offset(-39, -31), const Offset(5, 80), [
          0xff315aff,
          0xff2547e7,
          0xff2139bd,
          0xff142d9e,
        ]),
      );
      c.drawRRect(
        shape(1.1),
        _stroke(
          _glaze(const Offset(-40, -32), const Offset(23, 68), [
            0xccffffff,
            0x65b5ddff,
            0x243f56bb,
            0x885572ff,
          ]),
          1.2,
        ),
      );
      c.save();
      c.clipRRect(shape(3));
      // Engraved Silk lines follow a single curve across the blue enamel.
      for (int i = 0; i < 13; i++) {
        final f = i / 12;
        final line = Path()
          ..moveTo(-89, 22 + 68 * f)
          ..cubicTo(-26, 99 - 37 * f, 51, 11 + 64 * f, 91, -22 + 27 * f);
        c.drawPath(
          line,
          _stroke(Paint()..color = const Color(0x257da1ff), .73),
        );
      }
      final glint = _phase(t, .29, .61, Curves.easeInOut);
      final x = -142 + 290 * glint;
      c.drawRect(
        const Rect.fromLTWH(-78, -36, 156, 123),
        _glaze(Offset(x - 35, -14), Offset(x + 40, 11), [
          0x00ffffff,
          0x09ffffff,
          0x3affffff,
          0x0cffffff,
          0x00ffffff,
        ]),
      );
      c.restore();
      const centre = Offset(0, 20.55);
      for (final (r, colors) in const [
        (44.0, [0xff081e87, 0xff0d32b2, 0xff819cff]),
        (42.0, [0xff92b2ff, 0xfffafdff, 0xff5679dc]),
        (40.5, [0xffffffff, 0xfff7faff, 0xffdce7ff]),
      ]) {
        c.drawCircle(
          centre,
          r,
          _glaze(const Offset(-18, -21), const Offset(15, 62), colors),
        );
      }
      c.restore();
    }
    c.restore();
  }

  @override
  bool shouldRepaint(_LockArtwork old) => t != old.t;
}
