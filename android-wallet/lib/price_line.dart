import 'dart:async';
import 'dart:math' as math;

import 'package:coinsnug_btc/wallet_material.dart';

import 'price_week.dart';

const _blue = Color(0xff184fe7), _slate = Color(0xff4b6082);

/// Public unit prices only. This widget never receives or draws a holding.
/// The badge, plot and accessible summary all come from the same week.
class PriceLine extends StatelessWidget {
  const PriceLine({
    super.key,
    required this.week,
    this.loading = false,
    this.plotKey,
  });
  final Key? plotKey;

  final PriceWeek? week;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final data = week;
    const caption = TextStyle(
      color: _slate,
      fontWeight: FontWeight.w700,
      fontSize: 11.5,
      height: 1,
      letterSpacing: -.12,
    );
    if (data == null ||
        !data.change.isFinite ||
        data.values.length < 2 ||
        !data.values.every((v) => v.isFinite && v > 0)) {
      return Semantics(
        label: loading
            ? 'Loading seven-day prices'
            : 'Seven-day prices unavailable',
        excludeSemantics: true,
        child: SizedBox(
          height: 132,
          width: 112,
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              // Keep the chart slot stable without flashing a filled tile
              // whenever an uncached market replaces the previous plot.
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  const Text('7D price', style: caption),
                  Text(
                    loading ? 'Loading…' : 'Unavailable',
                    style: caption.copyWith(fontWeight: FontWeight.w400),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    final delta = data.change;
    final down = delta < 0, flat = delta == 0;
    final sign = down
        ? '−'
        : flat
        ? ''
        : '+';
    final absolute = delta.abs();
    final tiny = absolute > 0 && absolute < .01;
    final percent = tiny
        ? '<0.01%'
        : '${absolute.toStringAsFixed(absolute > 0 && absolute < 1 ? 2 : 1)}%';
    final direction = flat
        ? 'unchanged'
        : down
        ? 'down'
        : 'up';
    final text = flat
        ? '0.0%'
        : tiny
        ? percent
        : '$sign$percent';
    final spoken = tiny ? 'less than 0.01%' : percent;
    return Semantics(
      label:
          'Seven-day price in ${data.currency}, $direction'
          '${flat ? '' : ' $spoken'}',
      excludeSemantics: true,
      child: SizedBox(
        height: 132,
        width: 112,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 29,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: _ChangeBadge(text: text, flat: flat, down: down),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _Sparkline(
                key: plotKey,
                prices: data.values,
                color: down ? const Color(0xffbc4b35) : _blue,
              ),
            ),
            const SizedBox(height: 4),
            const SizedBox(
              height: 23,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('7D price', style: caption),
                ),
              ),
            ),
            const SizedBox(height: 7),
          ],
        ),
      ),
    );
  }
}

class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({
    required this.text,
    required this.flat,
    required this.down,
  });
  final String text;
  final bool down, flat;

  @override
  Widget build(BuildContext context) {
    final ink = flat
        ? _slate
        : down
        ? const Color(0xffac4223)
        : const Color(0xff00775a);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: flat
            ? const Color(0xffedf2fb)
            : down
            ? const Color(0xfffff0e8)
            : const Color(0xffe0f8ef),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          textDirection: TextDirection.ltr,
          spacing: 3,
          children: [
            CustomPaint(
              size: const Size.square(16),
              painter: _Direction(ink, flat, down),
            ),
            Text(
              text,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: ink,
                fontSize: 13.4,
                fontWeight: FontWeight.w700,
                height: 1,
                letterSpacing: -.28,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Direction extends CustomPainter {
  const _Direction(this.color, this.flat, this.down);
  final Color color;
  final bool flat, down;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    if (flat) {
      path
        ..moveTo(2, 8)
        ..lineTo(14, 8);
    } else {
      double y(double v) => down ? 16 - v : v;
      path
        ..moveTo(2, y(11))
        ..lineTo(6.5, y(6.5))
        ..lineTo(9, y(9))
        ..lineTo(14, y(4))
        ..moveTo(9, y(4))
        ..lineTo(14, y(4))
        ..lineTo(14, y(9));
    }
    canvas.drawPath(
      path,
      Paint()
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_Direction old) =>
      old.color != color || old.flat != flat || old.down != down;
}

class _Sparkline extends StatefulWidget {
  const _Sparkline({super.key, required this.prices, required this.color});
  final List<double> prices;
  final Color color;

  @override
  State<_Sparkline> createState() => _SparklineState();
}

class _SparklineState extends State<_Sparkline> with WidgetsBindingObserver {
  final _phase = ValueNotifier<double>(0);
  Timer? _timer;
  bool _quiet = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _quiet =
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _schedule();

  void _schedule() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (_quiet ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      _timer?.cancel();
      _timer = null;
      if (_quiet) _phase.value = 0;
      return;
    }
    if (_timer != null) return;
    final start = _phase.value;
    _timer = Timer.periodic(const Duration(milliseconds: 60), (tick) {
      _phase.value = (start + tick.tick / 100) % 1;
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    // Expanded and the stretched column supply tight, finite dimensions.
    // Contain the fill and pulsing endpoint even during a relayout.
    child: ClipRect(
      child: CustomPaint(
        key: const ValueKey('price-sparkline'),
        painter: _Plot(widget.prices, widget.color, _phase),
      ),
    ),
  );
}

/// A cubic segment is confined to its endpoints' rectangle. In particular,
/// a peak or trough cannot imply a higher or lower trade than the data.
class _Plot extends CustomPainter {
  _Plot(this.prices, this.color, this.phase) : super(repaint: phase);
  final List<double> prices;
  final Color color;
  final ValueNotifier<double> phase;

  @override
  void paint(Canvas canvas, Size size) {
    if (!size.isFinite || size.width <= 10 || size.height <= 18) return;
    final low = prices.reduce(math.min), high = prices.reduce(math.max);
    final dx = (size.width - 10) / (prices.length - 1);
    final inset = math.min(3.0, dx / 2);
    final dy = size.height - 18;
    double yAt(double price) => low == high
        ? size.height / 2
        : 9 + dy * ((high - price) / (high - low));
    var x = 2.0, y = yAt(prices.first);
    final line = Path()..moveTo(x, y);
    for (int j = 1; j < prices.length; j++) {
      final next = yAt(prices[j]);
      line.cubicTo(x + inset, y, x + dx - inset, next, x + dx, next);
      x += dx;
      y = next;
    }
    final fill = Path.from(line)
      ..lineTo(x, size.height)
      ..lineTo(2, size.height)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: .27), color.withValues(alpha: 0)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.05
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    final end = Offset(x, y);
    canvas.drawCircle(
      end,
      6.5 + math.sin(phase.value * 2 * math.pi),
      Paint()..color = color.withValues(alpha: .12),
    );
    canvas.drawCircle(end, 4, Paint()..color = Colors.white);
    canvas.drawCircle(end, 3.1, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Plot old) => prices != old.prices || color != old.color;
}
