import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// Artwork behind the two full-page payment indicators. Both vertical
/// measurements are relative to this widget, in logical pixels. The parent
/// owns the 5.2 second clock and can supply a fixed value for Reduce Motion.
class SendBackdrop extends StatelessWidget {
  const SendBackdrop({
    super.key,
    required this.clock,
    required this.checking,
    required this.heroCenterY,
    required this.textBottom,
  });

  final Animation<double> clock;
  final bool checking;
  final double heroCenterY;
  final double textBottom;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(
        painter: _SendBackdropPainter(clock, checking, heroCenterY, textBottom),
        willChange: clock.isAnimating,
        size: Size.infinite,
      ),
    ),
  );
}

const _white = Color(0xffffffff);
const _turn = math.pi * 2;

class _SendBackdropPainter extends CustomPainter {
  _SendBackdropPainter(
    this.clock,
    this.checking,
    this.heroCenterY,
    this.textBottom,
  ) : super(repaint: clock);

  final Animation<double> clock;
  final bool checking;
  final double heroCenterY;
  final double textBottom;

  @override
  bool shouldRepaint(_SendBackdropPainter old) =>
      old.clock != clock ||
      old.checking != checking ||
      old.heroCenterY != heroCenterY ||
      old.textBottom != textBottom;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    canvas.drawRect(bounds, Paint()..color = _white);
    canvas.save();
    canvas.clipRect(bounds, doAntiAlias: false);
    // Reference artwork is 393 × 852, with the 180 × 126 loader at y=316.8.
    // Keep its vertical offsets even if the surrounding toolbar changes.
    canvas.scale(size.width / 393, 1);
    final shift = heroCenterY - 316.8;
    final phase = clock.value % 1;
    if (!checking) {
      canvas.save();
      canvas.translate(0, shift);
      _Stardust.aroundLoader(canvas, phase);
      canvas.restore();
    }

    // Preserve the white gap after the last line, including wrapped amounts
    // and warnings. Only the lower artwork compresses on short viewports.
    final start = checking ? 536.0 : 444.0;
    final top = math.max(start + shift, textBottom + (checking ? 2 : 14));
    final room = size.height - top;
    if (room > 0) {
      canvas.translate(0, top);
      canvas.scale(1, math.min(1.0, room / 282));
      canvas.clipRect(const Rect.fromLTWH(0, 0, 393, 284), doAntiAlias: false);
      if (checking) {
        canvas.translate(0, 612 - start);
        _Satin.paint(canvas, phase);
      } else {
        canvas.translate(0, 486 - start);
        _Stardust.trails(canvas, phase);
      }
    }
    canvas.restore();
  }
}

ui.Gradient _linear(
  double x0,
  double y0,
  double x1,
  double y1,
  List<int> argb,
) => ui.Gradient.linear(
  Offset(x0, y0),
  Offset(x1, y1),
  argb.map(Color.new).toList(growable: false),
  List.generate(argb.length, (i) => i / (argb.length - 1), growable: false),
);

abstract final class _Stardust {
  // Identical deterministic distribution on every visit. Calculate the
  // seeds, unit directions and gradient shaders once, outside paint().
  static final _seeds = List<double>.generate(299, (i) {
    final v = math.sin(i * 127.1 + 23.98) * 43758.545;
    return v - v.floor();
  }, growable: false);

  static final _directions = List<Offset>.generate(96, (i) {
    final angle = _seeds[i + 1] * _turn;
    return Offset(math.cos(angle), .85 * math.sin(angle));
  }, growable: false);

  static final _spark = Path()
    ..moveTo(0, -1.22)
    ..quadraticBezierTo(.09, -.08, 1, 0)
    ..quadraticBezierTo(.09, .08, 0, 1.22)
    ..quadraticBezierTo(-.09, .08, -1, 0)
    ..quadraticBezierTo(-.09, -.08, 0, -1.22)
    ..close();

  static void _flake(
    Canvas canvas,
    Paint paint,
    Offset center,
    double radius,
    double tilt,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(tilt);
    canvas.scale(radius);
    canvas.drawPath(_spark, paint);
    canvas.restore();
  }

  static void aroundLoader(Canvas canvas, double phase) {
    final paint = Paint();
    for (var i = 0; i < _directions.length; i++) {
      final f = (_seeds[i + 98] + phase) % 1;
      final delta = _directions[i] * (101 + f * 130);
      final point = const Offset(196.5, 316.8) + delta;
      final alpha =
          ((point.dy - 136) / 74).clamp(0.0, 1.0) *
          ((396 - point.dy) / 47).clamp(0.0, 1.0) *
          ((209 - delta.dx.abs()) / 52).clamp(0.0, 1.0) *
          math.sin(math.pi * f);
      if (alpha < .01) continue;
      final scale = i % 7 == 0 ? 1.35 : 1.0;
      final color = i % 6 == 0
          ? const Color(0xfff3ab25)
          : i % 5 == 0
          ? const Color(0xff2c61ff)
          : const Color(0xff91b8ff);
      paint.color = color.withValues(alpha: alpha);
      if (i % 5 == 0) {
        _flake(
          canvas,
          paint,
          point,
          scale * (3 + _seeds[i] * 3.5),
          .18 * math.sin(phase * _turn + i),
        );
      } else {
        canvas.drawCircle(point, scale * (.6 + _seeds[i] * 1.6), paint);
      }
    }
  }

  static final _haze = ui.Gradient.radial(
    Offset.zero,
    213,
    const [Color(0x60c7dfff), Color(0x66edf5ff), Color(0x00ffffff)],
    const [0, .5, 1],
  );
  static final _fade = _linear(0, -42, 0, 25, [0xffffffff, 0x00ffffff]);
  static final _gold = _TrailInk(0xffb11d);
  static final _blue = _TrailInk(0x356afd);
  static final _ice = _TrailInk(0x92bdff);

  static void trails(Canvas canvas, double phase) {
    final paint = Paint()..shader = _haze;
    for (var j = 0; j < 2; j++) {
      canvas.save();
      canvas.translate(196.5, 95 + j * 50.0);
      canvas.scale(1, .35);
      canvas.drawCircle(Offset.zero, 213, paint);
      canvas.restore();
    }

    for (var i = 0; i < 76; i++) {
      final x = _seeds[i + 139] * 393;
      final f = (_seeds[i + 223] + phase) % 1;
      final y = f * 211 + 20 * math.cos(x * .025 + phase * _turn);
      final r = _seeds[i + 4];
      final ink = i % 11 == 0
          ? _gold
          : i % 4 == 0
          ? _blue
          : _ice;
      final alpha = math.sin(math.pi * f) * (.28 + .66 * r);
      paint
        ..color = ink.color.withValues(alpha: alpha)
        ..shader = ink.tail;
      canvas.save();
      canvas.translate(x, y);
      canvas.save();
      canvas.scale(1, 12 + r * r * 88);
      canvas.drawRect(const Rect.fromLTWH(-.5, -1, 1, 1), paint);
      canvas.restore();
      paint.shader = null;
      if (i % 4 == 0) {
        _flake(canvas, paint, Offset.zero, 2.5 + r * 4.2, .03);
        canvas.drawCircle(Offset.zero, 10, paint..shader = ink.glow);
      } else {
        canvas.drawCircle(Offset.zero, 1 + r * 1.65, paint);
      }
      canvas.restore();
    }
    canvas.drawRect(
      const Rect.fromLTWH(0, -42, 393, 67),
      paint
        ..color = _white
        ..shader = _fade,
    );
  }
}

class _TrailInk {
  _TrailInk(int rgb)
    : color = Color(0xff000000 | rgb),
      tail = _linear(0, -1, 0, 0, [rgb, 0x17000000 | rgb, 0x85000000 | rgb]),
      glow = ui.Gradient.radial(Offset.zero, 10, [
        Color(0x55000000 | rgb),
        Color(rgb),
      ]);
  final Color color;
  final ui.Gradient tail, glow;
}

abstract final class _Satin {
  static final _gilt = _linear(-28, 100, 402, 0, [
    0xfffff1ba,
    0xffed9d27,
    0xffffd87c,
    0xfffff8d3,
    0xffffb42d,
    0xffdc8105,
    0xfffff3c4,
    0xffd98304,
  ]);
  static final _sky = _linear(-35, 15, 444, 110, [
    0xffecf6ff,
    0xffc9e0ff,
    0xff7fa5ff,
    0xff3275ff,
    0xff2446eb,
    0xff132fbd,
    0xff7daeff,
  ]);
  static final _distant = _linear(0, -70, 0, 137, [
    0xffe8f0ff,
    0xfff6faff,
    0xffd6e8ff,
    0xfff2f8ff,
    0xffffffff,
  ]);
  static final _back = _linear(0, -81, 0, 132, [
    0xffdbeaff,
    0xfff6fbff,
    0xffd9eaff,
    0xff99c0ff,
    0xfff3f9ff,
  ]);
  static final _shadow = _linear(130, 28, 128, 97, [
    0x778dd5ff,
    0x77122da2,
    0x111a3ddb,
  ]);
  static final _web = _linear(0, 30, 390, 30, [
    0x00b9e5ff,
    0xb0a3dcff,
    0xc0ffffff,
    0x4a6cbbff,
    0x8ae5faff,
  ]);
  static final _apron = _linear(0, 23, 0, 201, [
    0xffe6f0ff,
    0xff9abeff,
    0xffd4e1ff,
    0xffe5efff,
    0xffffffff,
  ]);
  static final _lip = _linear(-6, 122, 393, 26, [
    0xff1542df,
    0xff4488fe,
    0xff83bfff,
    0xffe1faff,
    0xffffffff,
    0xffc9e7ff,
    0xff78a8ff,
  ]);
  static final _front = _linear(0, 41, 0, 176, [
    0xffe9f3ff,
    0xffffffff,
    0xffedf4ff,
    0xfff9fcff,
    0xffffffff,
  ]);
  static final _fadeIn = _linear(0, -132, 0, -33, [0xffffffff, 0x00ffffff]);
  static final _fadeOut = _linear(0, 112, 0, 207, [0x00ffffff, 0xffffffff]);

  static void paint(Canvas canvas, double phase) {
    final a = math.sin(phase * _turn);
    final b = math.cos(phase * _turn);
    final brush = Paint();
    final pen = Paint()..style = PaintingStyle.stroke;

    void surface(Path edge, ui.Gradient shader) {
      final panel = Path.from(edge)
        ..lineTo(455, 380)
        ..lineTo(-65, 380)
        ..close();
      canvas.drawPath(panel, brush..shader = shader);
    }

    void line(
      Path path,
      double width, {
      Color color = _white,
      ui.Gradient? ink,
    }) {
      pen
        ..strokeWidth = width
        ..color = color
        ..shader = ink;
      canvas.drawPath(path, pen);
    }

    final edge = Path()
      ..moveTo(-48, -64 + 6 * a)
      ..cubicTo(48, -50 + 15 * b, 116, 123 + 10 * a, 248, 72 + 10 * b)
      ..cubicTo(380, 21 + 20 * b - 10 * a, 381, -16 - 9 * b, 458, -3 + 8 * a);
    surface(edge, _distant);
    line(edge, .68, color: const Color(0xffbdd7ff));

    final back = Path()
      ..moveTo(-36, 22)
      ..cubicTo(71, 19 + 12 * b, 124, 105 + 12 * a, 228, 55 + 4 * b)
      ..cubicTo(332, 5 + 8 * b - 12 * a, 363, -86 + 12 * b, 445, -75 - 2 * a);
    surface(back, _back);
    for (var i = 0; i < 12; i++) {
      canvas.save();
      canvas.translate(0, 1 + i * 2.5);
      line(back, .62, color: const Color(0x90ffffff));
      canvas.restore();
    }
    line(back, .7, color: const Color(0xff9abaef));
    canvas.save();
    canvas.translate(0, 4.3);
    line(back, 1.5, ink: _gilt);
    canvas.restore();

    final crest = Path()
      ..moveTo(-35, 24 - 14 * b)
      ..cubicTo(18, -10 + 14 * a, 58, -8 + 3 * b, 120, 24 + 8 * b)
      ..cubicTo(248, 94 + 10 * a, 282, 30 + 10 * b, 440, -3 + 9 * a);
    final reverse = Path.from(crest)
      ..cubicTo(318, 108 + 2 * a, 247, 143 + 6 * b, 118, 65 + 7 * a)
      ..cubicTo(36, 15 + 10 * b, 16, 45, -35, 87)
      ..close();
    canvas.drawPath(reverse, brush..shader = _sky);
    canvas.drawPath(reverse, brush..shader = _shadow);
    final thread = Path();
    for (var i = 0; i < 21; i++) {
      final f = i / 21;
      thread
        ..reset()
        ..moveTo(-40, 28 + f * 46 - 14 * b)
        ..cubicTo(
          16,
          -7 + f * 45 + 14 * a,
          58,
          -7 + f * 27 + 3 * b,
          120,
          25 + f * 40 + 8 * b,
        )
        ..cubicTo(
          248,
          95 + f * 45 + 10 * a,
          282,
          31 + f * 86 + 10 * b,
          440,
          -2 + 9 * a + f * 27,
        );
      line(thread, .48, ink: _web);
    }
    line(crest, 2.5);
    line(crest, 1.14, ink: _gilt);

    final apron = Path()
      ..moveTo(-43, 120 + 12 * b)
      ..cubicTo(55, 128 + 15 * a, 123, 54 + 7 * a, 219, 35 + 6 * b)
      ..cubicTo(312, 14 - 7 * b, 384, 77 + 4 * a, 438, 71 + 5 * a);
    surface(apron, _apron);
    line(apron, 3.7);

    final lip = Path()
      ..moveTo(-43, 134)
      ..cubicTo(78, 128 + 14 * a, 101, 63 + 6 * a, 219, 35 + 6 * b)
      ..cubicTo(312, 14 - 7 * b, 384, 77 + 4 * a, 438, 71 + 5 * a)
      ..cubicTo(351, 110, 312, 30 - 7 * b, 219, 42 + 7 * b)
      ..cubicTo(102, 62 + 11 * a, 49, 166, -43, 192)
      ..close();
    canvas.drawPath(lip, brush..shader = _lip);

    final front = Path()
      ..moveTo(-41, 21 - 3 * a)
      ..cubicTo(80, 83 + 16 * b, 155, 133 + 10 * a, 259, 80 + 9 * b)
      ..cubicTo(363, 27 + 18 * b - 10 * a, 381, 25 + 3 * a, 438, 44 - 7 * b);
    surface(front, _front);
    line(front, 2.6);
    canvas.save();
    canvas.translate(0, 6);
    line(front, 1.15, ink: _gilt);
    for (var j = 1; j <= 7; j++) {
      canvas.translate(0, 4.1);
      line(
        front,
        .7,
        color: const Color(0xff739ff4).withValues(alpha: .17 - j * .019),
      );
    }
    canvas.restore();
    canvas.drawRect(
      const Rect.fromLTWH(0, -132, 393, 99),
      brush..shader = _fadeIn,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 112, 393, 207),
      brush..shader = _fadeOut,
    );
  }
}
