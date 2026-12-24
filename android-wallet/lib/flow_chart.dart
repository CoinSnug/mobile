import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:coinsnug_btc/wallet_material.dart';

/// Daily values are signed wallet changes in satoshis. Only positions are
/// floating point, and a highlight never interpolates between two balances.
class FlowChart extends StatelessWidget {
  const FlowChart({
    super.key,
    required this.month,
    required this.lastDay,
    required this.daily,
    required this.onTap,
  });

  final DateTime month;
  final int lastDay;
  final Map<int, int> daily;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final quiet = MediaQuery.disableAnimationsOf(context);
    final labelSize = MediaQuery.textScalerOf(context).scale(10.7);
    final end = lastDay.clamp(
      1,
      DateUtils.getDaysInMonth(month.year, month.month),
    );
    final title = MaterialLocalizations.of(context).formatMonthYear(month);
    return Semantics(
      button: true,
      label: 'Cumulative wallet changes, $title',
      hint: 'View dates and exact values',
      onTap: onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, limits) {
            final width = limits.hasBoundedWidth
                ? limits.maxWidth
                : MediaQuery.sizeOf(context).width;
            if (width < 40) return const SizedBox.shrink();
            final plot = _Plot(width, end, daily);
            return TweenAnimationBuilder<double>(
              duration: quiet
                  ? Duration.zero
                  : const Duration(milliseconds: 690),
              tween: Tween<double>(begin: quiet ? 1 : 0, end: 1),
              curve: Curves.easeInOutSine,
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size(
                    width,
                    96 + math.max(0.0, labelSize - 10.7) * 1.25,
                  ),
                  painter: _ChartPainter(plot, month.month, labelSize),
                ),
              ),
              builder: (_, t, chart) => CustomPaint(
                foregroundPainter: quiet || t == 1 ? null : _Glint(plot, t),
                child: chart,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Build at most one observation per calendar day. Opening value is zero.
/// A last observation before today stays flat through the end of the period.
class _Plot {
  _Plot(this.width, this.end, Map<int, int> daily) {
    final points = <({int day, int net})>[];
    int sum = 0, low = 0, high = 0;
    for (int day = 1; day <= end; day++) {
      final delta = daily[day];
      if (delta == null) continue;
      sum += delta;
      low = math.min(low, sum);
      high = math.max(high, sum);
      points.add((day: day, net: sum));
    }
    if (points.isEmpty || points.last.day != end)
      points.add((day: end, net: sum));
    double y(int n) => high == low ? 47 : 73 - (n - low) * 52 / (high - low);
    var previous = Offset(18, y(0));
    path
      ..moveTo(-5, previous.dy)
      ..lineTo(previous.dx, previous.dy);
    for (final point in points) {
      final next = Offset(x(point.day), y(point.net));
      final handle = (next.dx - previous.dx) * .43;
      path.cubicTo(
        previous.dx + handle,
        previous.dy,
        next.dx - handle,
        next.dy,
        next.dx,
        next.dy,
      );
      marks.add(next);
      previous = next;
    }
  }

  final double width;
  final int end;
  final path = Path();
  final marks = <Offset>[];

  double x(int day) =>
      end == 1 ? width - 18 : 18 + (day - 1) * (width - 36) / (end - 1);
}

class _ChartPainter extends CustomPainter {
  const _ChartPainter(this.plot, this.month, this.fontSize);
  final _Plot plot;
  final int month;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final last = plot.marks.last;
    final range = plot.path.getBounds();
    final area = Path.from(plot.path)
      ..lineTo(size.width, last.dy)
      ..lineTo(size.width, 96)
      ..lineTo(-5, 96)
      ..close();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      area,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(0, range.top),
          const Offset(0, 96),
          const [Color(0x4a426dff), Color(0x008abaff)],
        ),
    );
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .55;
    for (int i = 0; i < 11; i++) {
      canvas.save();
      canvas.translate(0, 3 + i * 1.53);
      canvas.scale(1, 1 - i * .007);
      canvas.drawPath(
        plot.path,
        pen..color = const Color(0xff5279f6).withValues(alpha: .44 - i * .037),
      );
      canvas.restore();
    }
    canvas.drawPath(
      plot.path,
      pen
        ..strokeWidth = 2.7
        ..color = Colors.white
        ..shader = ui.Gradient.linear(
          const Offset(-5, 0),
          Offset(last.dx, 0),
          const [Color(0xff94b7ff), Color(0xff2953f3), Color(0xff1638cc)],
          const [0, .35, 1],
        ),
    );
    pen
      ..shader = null
      ..color = const Color(0xff3659ed)
      ..strokeWidth = 1.6;
    final fill = Paint()..color = Colors.white;
    for (int i = 0; i < plot.marks.length - 1; i++) {
      canvas.drawCircle(plot.marks[i], 2.9, fill);
      canvas.drawCircle(plot.marks[i], 2.9, pen);
    }
    canvas.drawCircle(last, 11.2, fill..color = const Color(0x192449eb));
    canvas.drawCircle(last, 6.5, fill..color = const Color(0xffffb640));
    canvas.drawCircle(
      last,
      6.5,
      pen
        ..color = Colors.white
        ..strokeWidth = 2.4,
    );
    _dates(canvas, size);
    canvas.restore();
  }

  // Keep the actual last day even when two weekly labels would touch.
  void _dates(Canvas canvas, Size size) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final label = TextPainter(textDirection: TextDirection.ltr, maxLines: 1);
    final style = TextStyle(
      fontFamily: 'DMSans',
      fontSize: fontSize,
      height: 1,
      color: const Color(0xff586c91),
    );
    void measure(String text) {
      label
        ..text = TextSpan(text: text, style: style)
        ..layout();
    }

    void draw(double x) {
      label.paint(
        canvas,
        Offset(
          x,
          size.height -
              label.computeDistanceToActualBaseline(TextBaseline.alphabetic) -
              1,
        ),
      );
    }

    try {
      final end = plot.end;
      measure(end == 1 ? '1 ${months[month - 1]}' : '$end');
      final right = size.width - 18 - label.width;
      draw(right);
      if (end == 1) return;
      measure('1 ${months[month - 1]}');
      if (18 + label.width + 10 > right) return;
      draw(18);
      double left = 18 + label.width;
      for (int day = 8; day < end && day <= 22; day += 7) {
        measure('$day');
        final x = plot.x(day) - label.width / 2;
        if (x < left + 10 || x + label.width + 10 > right) continue;
        draw(x);
        left = x + label.width;
      }
    } finally {
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.month != month || old.fontSize != fontSize || old.plot != plot;
}

/// A single reflection travels over the existing stroke, leaving the chart
/// and its final value visible from the first frame.
class _Glint extends CustomPainter {
  const _Glint(this.plot, this.t);
  final _Plot plot;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final x = (size.width + 100) * t - 50;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawPath(
      plot.path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.3
        ..shader = ui.Gradient.linear(
          Offset(x - 46, 0),
          Offset(x + 46, 0),
          const [Color(0x00ffffff), Color(0xc0ffffff), Color(0x00ffffff)],
          const [0, .5, 1],
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Glint old) => old.t != t || old.plot != plot;
}
