import 'package:flutter/foundation.dart' show listEquals;
import 'package:coinsnug_btc/wallet_material.dart';
import 'fiat.dart';
import 'finish.dart';

String shortDay(DateTime date) {
  const names = [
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
  return '${date.day} ${names[date.month - 1]}';
}

/// Tap or scrub an actual observation. Missing closes are never interpolated.
class PortfolioGraph extends StatefulWidget {
  const PortfolioGraph({
    super.key,
    required this.samples,
    required this.today,
    required this.currency,
    required this.changeDays,
    required this.loading,
    required this.offline,
    this.liveTotal,
    this.excluded = const [],
    this.previous = false,
    this.tokenCents,
    this.tokensIncluded = 0,
    this.tokensUnavailable = 0,
    this.tokensWithoutHistory = 0,
    this.listUnavailable = false,
    this.loadingTokens = false,
  });
  final List<BigInt?> samples;
  final int today;
  final FiatCurrency currency;
  final ValueChanged<int> changeDays;
  final bool loading, offline;
  final BigInt? liveTotal, tokenCents;
  final List<String> excluded;
  final bool previous;
  final int tokensIncluded, tokensUnavailable, tokensWithoutHistory;
  final bool listUnavailable, loadingTokens;
  @override
  State<PortfolioGraph> createState() => _PortfolioGraphState();
}

class _PortfolioGraphState extends State<PortfolioGraph> {
  int? index;
  @override
  void didUpdateWidget(PortfolioGraph old) {
    super.didUpdateWidget(old);
    if (widget.offline ||
        old.today != widget.today ||
        old.currency != widget.currency ||
        old.samples.length != widget.samples.length ||
        (index != null && widget.samples.whereType<BigInt>().length < 2)) {
      index = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = widget.samples.isEmpty
        ? const <BigInt?>[null]
        : widget.offline
        ? List<BigInt?>.filled(widget.samples.length, null)
        : widget.samples;
    final days = entries.length - 1;
    final selected = index ?? days;
    // The chart may cover only some assets. Its endpoint must never stand
    // in for a missing current portfolio valuation.
    final amount = selected == days && !widget.offline
        ? widget.liveTotal ??
              (widget.excluded.isEmpty && !widget.previous
                  ? entries.last
                  : null)
        : entries[selected];
    final partial = widget.listUnavailable || widget.tokensUnavailable > 0;
    final limited = !widget.offline && widget.tokensWithoutHistory > 0;
    String count(int n) => '$n custom ${n == 1 ? 'token' : 'tokens'}';
    final coverage = widget.offline || amount == null
        ? null
        : (partial || limited) && widget.loadingTokens
        ? 'Checking custom tokens…'
        : widget.listUnavailable
        ? 'Saved token list unavailable'
        : partial
        ? '${count(widget.tokensUnavailable)} excluded · Missing price or balance'
        : widget.tokensIncluded > 0 && !limited
        ? selected == days
              ? 'Includes ${count(widget.tokensIncluded)}${widget.tokenCents == null ? '' : ' · ${FiatRates.money(widget.tokenCents!, widget.currency)}'}'
              : 'Includes custom token history'
        : null;
    String day(int i) => shortDay(
      DateTime.fromMillisecondsSinceEpoch(
        (widget.today - days + i) * 86400000,
        isUtc: true,
      ),
    );
    final gap = entries.contains(null);
    final countKnown = entries.whereType<BigInt>().length;
    final chart = countKnown > 0;
    final single = countKnown == 1;
    final loading = !chart && widget.loading && !widget.offline;
    final quiet = MediaQuery.disableAnimationsOf(context);
    Widget smoothLabel(Widget child) => quiet || widget.offline
        ? child
        : AnimatedSize(
            duration: const Duration(milliseconds: 230),
            alignment: Alignment.topLeft,
            curve: Curves.easeOutCubic,
            child: child,
          );
    final only = single ? entries.indexWhere((value) => value != null) : -1;
    final note = [
      if (widget.previous) 'Last verified history',
      if (widget.excluded.isNotEmpty)
        'Chart excludes ${widget.excluded.join(', ')}',
    ].join(' · ');
    final label = selected == days
        ? (partial && !widget.offline ? 'Priced assets' : 'Total portfolio')
        : widget.excluded.isNotEmpty || limited || partial
        ? '${day(selected)} · Priced assets'
        : '${day(selected)} · UTC close';
    final total = amount == null
        ? '—'
        : FiatRates.money(amount, widget.currency);
    void select(int i) {
      if (i != (index ?? days)) setState(() => index = i == days ? null : i);
    }

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: _card,
      child: Stack(
        children: [
          const Positioned(
            right: 0,
            top: 0,
            width: 184,
            height: 112,
            child: IgnorePointer(child: CustomPaint(painter: _Contours())),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 13, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(label, style: _caption.copyWith(fontSize: 14)),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0x9c1c389f),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0x55ffffff)),
                      ),
                      child: Text(
                        widget.currency.code,
                        style: _caption.copyWith(
                          color: Colors.white,
                          fontSize: 11.5,
                          letterSpacing: .55,
                        ),
                      ),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      total,
                      key: const ValueKey('portfolio-total'),
                      style: _figures.copyWith(
                        fontSize: 34,
                        letterSpacing: -1.4,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                // Reserve space for the change label from the first frame.
                // Only actual wrapping or extra coverage notes grow this area.
                smoothLabel(
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 23),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (coverage != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(
                              coverage,
                              key: const ValueKey('portfolio-coverage'),
                              style: _caption,
                            ),
                          ),
                        if (chart && note.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              note,
                              key: const ValueKey('portfolio-scope'),
                              style: _caption.copyWith(
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          ),
                        if (single)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              only == days
                                  ? 'First value · Now'
                                  : '${day(only)} · ${FiatRates.money(entries[only]!, widget.currency)}',
                              key: const ValueKey('portfolio-single'),
                              style: _caption,
                            ),
                          )
                        else if (limited &&
                            chart &&
                            !widget.previous &&
                            !widget.excluded.contains('custom tokens'))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              widget.loadingTokens
                                  ? 'Updating chart history…'
                                  : 'Chart excludes ${count(widget.tokensWithoutHistory)} without history.',
                              key: const ValueKey('portfolio-history-note'),
                              style: _caption.copyWith(
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          )
                        else if (loading)
                          const Text(
                            'Loading portfolio history…',
                            key: ValueKey('portfolio-loading'),
                            style: _caption,
                          )
                        else if (!chart)
                          const _PreviewStatus()
                        else if (note.isNotEmpty || partial)
                          const SizedBox.shrink()
                        else if (gap)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              widget.loading
                                  ? 'Checking balances and daily prices…'
                                  : entries.last == null
                                  ? 'Waiting for balances and current prices.'
                                  : 'Gaps indicate missing history or prices.',
                              style: _caption.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                          )
                        else
                          _BalanceChange(
                            start: entries.first!,
                            end: amount!,
                            currency: widget.currency,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                if (single)
                  Column(
                    children: [
                      IgnorePointer(
                        child: SizedBox(
                          width: double.infinity,
                          height: 76,
                          child: _SmoothPlot(entries: entries, selected: only),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (days > 0) Text(day(0), style: _caption),
                          const Text('Now', style: _caption),
                        ],
                      ),
                    ],
                  )
                else if (chart)
                  _Timeline(
                    entries: entries,
                    selected: selected,
                    day: day,
                    select: select,
                    description: '$label, $total',
                  )
                else ...[
                  // A loading graph has guides, never an illustrative curve.
                  const IgnorePointer(
                    child: SizedBox(
                      width: double.infinity,
                      height: 76,
                      child: CustomPaint(
                        key: ValueKey('portfolio-fallback'),
                        painter: _EmptyGrid(),
                      ),
                    ),
                  ),
                  if (loading)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(day(0), style: _caption),
                        const Text('Now', style: _caption),
                      ],
                    )
                  else
                    Text(
                      widget.offline
                          ? 'Unlock online to see your portfolio.'
                          : 'Waiting for balances and current prices.',
                      textAlign: TextAlign.center,
                      style: _caption,
                    ),
                ],
                const SizedBox(height: 3),
                _RangePicker(days: days, change: widget.changeDays),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _caption = TextStyle(
  fontFamily: 'DMSans',
  fontSize: 12,
  height: 1.2,
  color: Color(0xffdae6ff),
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);
const _figures = TextStyle(
  fontFamily: 'SnugFigures',
  fontFamilyFallback: ['DMSans'],
  fontWeight: FontWeight.bold,
  fontFeatures: [FontFeature.tabularFigures()],
  fontSize: 13,
  height: 1.15,
  color: Colors.white,
);

class _BalanceChange extends StatelessWidget {
  const _BalanceChange({
    required this.start,
    required this.end,
    required this.currency,
  });
  final BigInt start, end;
  final FiatCurrency currency;

  @override
  Widget build(BuildContext context) {
    // Compare integer cents. Transfers change the balance too, so this is
    // deliberately not a measure of investment performance.
    final change = end - start;
    final sign = change.isNegative
        ? '−'
        : change == BigInt.zero
        ? ''
        : '+';
    final tint = change.isNegative
        ? const Color(0xffffd0bc)
        : change == BigInt.zero
        ? Snug.mist
        : const Color(0xff83ffe0);
    String? percent;
    if (start > BigInt.zero) {
      final points =
          (change.abs() * BigInt.from(10000) + (start >> 1)) ~/ start;
      final n = points.toString().padLeft(3, '0');
      percent = points == BigInt.zero && change != BigInt.zero
          ? '${change.isNegative ? '↓' : '↑'} <0.01%'
          : '$sign${n.substring(0, n.length - 2)}.${n.substring(n.length - 2)}%';
    }
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        Text(
          'Balance change',
          style: _caption.copyWith(fontWeight: FontWeight.w400, fontSize: 12),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$sign${FiatRates.money(change.abs(), currency)}',
            style: _figures,
          ),
        ),
        if (percent != null)
          Container(
            decoration: BoxDecoration(
              color: const Color(0x6513226b),
              border: Border.all(
                color: tint.withValues(alpha: .33),
                width: .75,
              ),
              borderRadius: BorderRadius.circular(20),
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: 6.25,
              vertical: 3.25,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                percent,
                style: _figures.copyWith(fontSize: 12, color: tint),
              ),
            ),
          ),
      ],
    );
  }
}

const _card = BoxDecoration(
  borderRadius: BorderRadius.all(Radius.circular(26)),
  boxShadow: [
    BoxShadow(
      color: Color(0x30142c95),
      offset: Offset(0, 6),
      blurRadius: 16,
      spreadRadius: -5,
    ),
  ],
  gradient: LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: [Color(0xff355dff), Color(0xff203ed2), Color(0xff112677)],
    stops: [0, .49, 1],
  ),
);

/// A standalone preview for an empty Bitcoin timeline or a private Activity
/// tab. This doesn't construct the portfolio, start any reads or reveal dates.
class ActivityGraphPreview extends StatelessWidget {
  const ActivityGraphPreview({super.key, this.concealed = false});
  final bool concealed;

  @override
  Widget build(BuildContext context) => Container(
    decoration: _card,
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PreviewStatus(concealed: concealed),
        const SizedBox(height: 4),
        _PreviewPlot(concealed: concealed),
      ],
    ),
  );
}

class _PreviewStatus extends StatelessWidget {
  const _PreviewStatus({this.concealed = false});
  final bool concealed;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(
        concealed ? Icons.lock_outline_rounded : Icons.show_chart_rounded,
        size: 18,
        color: const Color(0xffffd17b),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text(
            concealed ? 'Chart hidden' : 'Not enough data',
            style: _caption.copyWith(color: Colors.white, fontSize: 13),
          ),
        ),
      ),
    ],
  );
}

/// This is artwork, never an input to the amount, date or change calculations.
/// Let vertical swipes pass through to Activity and expose just the status.
class _PreviewPlot extends StatelessWidget {
  const _PreviewPlot({this.concealed = false});
  final bool concealed;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: SizedBox(
      width: double.infinity,
      height: 76,
      child: CustomPaint(
        key: ValueKey(concealed ? 'portfolio-private' : 'portfolio-fallback'),
        painter: const _PreviewLine(),
      ),
    ),
  );
}

void _guides(Canvas canvas, Size size) {
  final guide = Paint()
    ..color = const Color(0x35cfe8ff)
    ..strokeWidth = .75;
  for (final f in [.13, .5, .87]) {
    final y = size.height * f;
    for (double x = 0; x < size.width - 3; x += 7) {
      canvas.drawLine(Offset(x, y), Offset(x + 3, y), guide);
    }
  }
}

class _EmptyGrid extends CustomPainter {
  const _EmptyGrid();
  @override
  void paint(Canvas canvas, Size size) => _guides(canvas, size);
  @override
  bool shouldRepaint(_EmptyGrid old) => false;
}

// A fixed, dashed silhouette with level endpoints. No observation dots,
// current-value marker, trend, hit targets or synthetic price series.
class _PreviewLine extends CustomPainter {
  const _PreviewLine();
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    _guides(canvas, size);
    final w = size.width, h = size.height;
    final path = Path()
      ..moveTo(0, h * .55)
      ..cubicTo(w * .05, h * .56, w * .07, h * .33, w * .12, h * .34)
      ..cubicTo(w * .16, h * .35, w * .18, h * .53, w * .21, h * .51)
      ..cubicTo(w * .25, h * .50, w * .28, h * .71, w * .32, h * .70)
      ..cubicTo(w * .37, h * .68, w * .39, h * .33, w * .44, h * .34)
      ..cubicTo(w * .48, h * .35, w * .48, h * .19, w * .52, h * .20)
      ..cubicTo(w * .56, h * .21, w * .57, h * .43, w * .61, h * .45)
      ..cubicTo(w * .67, h * .47, w * .68, h * .72, w * .73, h * .70)
      ..cubicTo(w * .77, h * .68, w * .79, h * .48, w * .82, h * .49)
      ..cubicTo(w * .87, h * .51, w * .88, h * .30, w * .91, h * .32)
      ..cubicTo(w * .95, h * .34, w * .96, h * .55, w, h * .55);
    final fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xb33beaff), Color(0x6633d7ff), Color(0x001fbaff)],
        stops: [.2, .55, 1],
      ).createShader(Offset.zero & size);
    canvas.drawPath(
      Path.from(path)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close(),
      fill,
    );
    final stroke = Paint()
      ..color = const Color(0xcce0faff)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.9;
    final segments = Path();
    for (final metric in path.computeMetrics()) {
      for (var x = 0.0; x < metric.length; x += 8) {
        segments.addPath(metric.extractPath(x, x + 4), Offset.zero);
      }
    }
    canvas.drawPath(segments, stroke);
  }

  @override
  bool shouldRepaint(_PreviewLine old) => false;
}

class _Timeline extends StatelessWidget {
  const _Timeline({
    required this.entries,
    required this.selected,
    required this.day,
    required this.select,
    required this.description,
  });
  final List<BigInt?> entries;
  final int selected;
  final String Function(int) day;
  final ValueChanged<int> select;
  final String description;

  @override
  Widget build(BuildContext context) {
    final days = entries.length - 1;
    return Column(
      children: [
        Semantics(
          label: 'Portfolio value, last $days days',
          value: description,
          increasedValue: selected == days
              ? null
              : selected == days - 1
              ? 'Now'
              : day(selected + 1),
          decreasedValue: selected > 0 ? day(selected - 1) : null,
          onIncrease: selected == days ? null : () => select(selected + 1),
          onDecrease: selected == 0 ? null : () => select(selected - 1),
          child: LayoutBuilder(
            builder: (context, box) {
              void point(Offset p) {
                const inset = _ValueLine.inset;
                final width = box.maxWidth - inset * 2;
                if (width <= 0) return;
                final value = ((p.dx - inset) * days / width).round();
                select(value.clamp(0, days));
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) => point(d.localPosition),
                onHorizontalDragStart: (d) => point(d.localPosition),
                onHorizontalDragUpdate: (d) => point(d.localPosition),
                onDoubleTap: () => select(days),
                child: SizedBox(
                  width: box.maxWidth,
                  height: 76,
                  child: _SmoothPlot(entries: entries, selected: selected),
                ),
              );
            },
          ),
        ),
        Row(
          children: [
            Expanded(child: Text(day(0), style: _caption)),
            if (MediaQuery.textScalerOf(context).scale(13) <= 16)
              Text(day(days ~/ 2), style: _caption),
            Expanded(
              child: Semantics(
                button: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => select(days),
                  child: Text(
                    'Now',
                    textAlign: TextAlign.right,
                    style: _caption.copyWith(
                      color: selected == days ? _caption.color : Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RangePicker extends StatelessWidget {
  const _RangePicker({required this.days, required this.change});
  final int days;
  final ValueChanged<int> change;

  @override
  Widget build(BuildContext context) {
    const options = [7, 30, 90];
    const rounded = BorderRadius.all(Radius.circular(60));
    return Stack(
      children: [
        const Positioned.fill(
          top: 3,
          bottom: 3,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0x57101b66),
              borderRadius: rounded,
            ),
          ),
        ),
        if (options.contains(days))
          Positioned.fill(
            top: 6,
            bottom: 6,
            left: 3,
            right: 3,
            child: AnimatedAlign(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Snug.normal,
              curve: Snug.ease,
              alignment: AlignmentDirectional(options.indexOf(days) - 1.0, 0),
              child: const FractionallySizedBox(
                widthFactor: 1 / 3,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: rounded,
                  ),
                ),
              ),
            ),
          ),
        Material(
          color: Colors.transparent,
          child: Row(
            children: [
              for (final d in options)
                Expanded(
                  child: Semantics(
                    selected: days == d,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: days == d ? Snug.navy : Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 13,
                        ),
                        minimumSize: const Size(0, 44),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: _caption.copyWith(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () => change(d),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('${d}D'),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Contours extends CustomPainter {
  const _Contours();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .75
      ..shader = const LinearGradient(
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
        colors: [Color(0x004debff), Color(0x3934e8ff), Color(0x69b6fcff)],
      ).createShader(Offset.zero & size);
    for (int i = 0; i < 19; i++) {
      final t = i / 18;
      final curve = Path()
        ..moveTo(5 + 112 * t, -8)
        ..cubicTo(
          78 + 32 * t,
          23 + 24 * t,
          79 + 62 * t,
          115 - 95 * t,
          201,
          81 - 93 * t,
        );
      canvas.drawPath(curve, pen);
    }
  }

  @override
  bool shouldRepaint(_Contours old) => false;
}

// Scale exact cents once per changed dataset. Only screen coordinates
// animate. Hit testing, labels and accessibility always use actual closes.
List<double?> _positions(List<BigInt?> entries) {
  final known = entries.whereType<BigInt>();
  final low = known.reduce((a, b) => a < b ? a : b);
  final high = known.reduce((a, b) => a > b ? a : b);
  final span = (high - low).toDouble();
  return [
    for (final n in entries)
      if (n == null)
        null
      else if (span == 0)
        .5
      else
        (high - n).toDouble() / span,
  ];
}

class _SmoothPlot extends StatefulWidget {
  const _SmoothPlot({required this.entries, required this.selected});
  final List<BigInt?> entries;
  final int selected;
  @override
  State<_SmoothPlot> createState() => _SmoothPlotState();
}

class _SmoothPlotState extends State<_SmoothPlot>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
  );
  late List<double?> _end = _positions(widget.entries);
  List<double?>? _start, _target;
  bool? _quiet;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final quiet = MediaQuery.disableAnimationsOf(context);
    if (quiet) {
      _motion.value = 1;
    } else if (_quiet == null) {
      _motion.forward();
    }
    _quiet = quiet;
  }

  @override
  void didUpdateWidget(_SmoothPlot old) {
    super.didUpdateWidget(old);
    if (_quiet == true ||
        old.selected != widget.selected &&
            old.entries.length == widget.entries.length) {
      // The cursor stays glued to the actual point during a drag.
      _motion.value = 1;
    }
    if (listEquals(old.entries, widget.entries)) return;
    final next = _positions(widget.entries);
    if (listEquals(_end, next)) return;
    final visible = _frame(_start, _target ?? _end, _motion.value);
    _target = null;
    _end = next;
    if (_quiet == true || widget.selected != next.length - 1) {
      _motion.value = 1;
      _start = null;
      return;
    }
    // Retarget from the visible shape even when the user taps periods
    // rapidly. A gap is never bridged, even for a single frame.
    if (visible.length != next.length &&
        !visible.contains(null) &&
        !next.contains(null)) {
      // Use one common screen grid for both paths. Keeping a dense grid
      // avoids throwing away 90D peaks on the first frame of a 7D change.
      _start = _screenCurve(visible);
      _target = _screenCurve(next);
    } else {
      // Match only existing observations. Each gap in the new scope
      // opens immediately, without blanking the rest of the graph.
      _start = List<double?>.generate(next.length, (i) {
        if (next[i] == null) return null;
        if (next.length == 1) return next[i];
        final j = (i * (visible.length - 1) / (next.length - 1)).round();
        return visible[j] ?? next[i];
      });
    }
    _motion.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: _ValueLine(_start, _target, _end, widget.selected, _motion),
    ),
  );

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }
}

double _tangent(List<double?> values, int i) {
  final before = i == 0 ? null : values[i - 1];
  final after = i == values.length - 1 ? null : values[i + 1];
  final current = values[i]!;
  if (before == null) return (after ?? current) - current;
  if (after == null) return current - before;
  final a = current - before, b = after - current;
  return a * b <= 0 ? 0 : 2 * a * b / (a + b);
}

// Sample the same monotone cubic used by the painter. These coordinates
// exist only during a change of time range, never in the financial model.
List<double?> _screenCurve(List<double?> values) {
  const steps = 180;
  if (values.length == steps + 1) return values;
  return List<double?>.generate(steps + 1, (i) {
    final x = i * (values.length - 1) / steps;
    final j = x.floor(), t = x - j;
    final a = values[j]!;
    if (t == 0) return a;
    final b = values[j + 1]!;
    final u = 1.0 - t;
    return a +
        (b - a) * t * t * (3 - 2 * t) +
        t * u * (u * _tangent(values, j) - t * _tangent(values, j + 1));
  });
}

List<double?> _frame(List<double?>? from, List<double?> to, double progress) {
  if (from == null || progress == 1) return to;
  final t = Curves.easeInOutCubic.transform(progress);
  return [
    for (int i = 0; i < to.length; i++)
      if (to[i] == null) null else from[i]! + (to[i]! - from[i]!) * t,
  ];
}

class _ValueLine extends CustomPainter {
  _ValueLine(this.start, this.target, this.entries, this.index, this.motion)
    : super(repaint: motion);
  final List<double?>? start, target;
  final List<double?> entries;
  final int index;
  final Animation<double> motion;
  static const inset = 8.0;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final progress = motion.value;
    final opacity = start == null
        ? Curves.easeOutCubic.transform(progress)
        : 1.0;
    Color fade(Color c) => c.withValues(alpha: c.a * opacity);
    final frame = progress == 1
        ? entries
        : _frame(start, target ?? entries, progress);
    final cursor = frame.length == entries.length ? index : frame.length - 1;
    final step = frame.length == 1
        ? 0.0
        : (size.width - 2 * inset) / (frame.length - 1);
    double x(int i) =>
        frame.length == 1 ? size.width - inset : inset + step * i;
    _guides(canvas, size);
    if (opacity == 0) return;
    final stroke = Paint()
      ..color = fade(Colors.white)
      ..strokeWidth = 2.15
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final fill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          fade(const Color(0xc13bf5ff)),
          fade(const Color(0x6b38dcff)),
          const Color(0x0015bbff),
        ],
      ).createShader(Offset.zero & size);
    final points = [
      for (final n in frame)
        if (n == null) null else 10 + (size.height - 20) * n,
    ];
    // A monotone tangent through each close avoids invented peaks or dips.
    // Each run of adjacent observations has its own stroke and area.
    var i = 0;
    while (i < frame.length) {
      if (points[i] == null) {
        i++;
        continue;
      }
      final first = i;
      final path = Path()..moveTo(x(i), points[i]!);
      i++;
      while (i < frame.length && points[i] != null) {
        path.cubicTo(
          x(i - 1) + step / 3,
          points[i - 1]! + _tangent(points, i - 1) / 3,
          x(i) - step / 3,
          points[i]! - _tangent(points, i) / 3,
          x(i),
          points[i]!,
        );
        i++;
      }
      if (i == first + 1) {
        canvas.drawCircle(
          Offset(x(first), points[first]!),
          2,
          Paint()..color = fade(Colors.white),
        );
      } else {
        canvas.drawPath(
          Path.from(path)
            ..lineTo(x(i - 1), size.height)
            ..lineTo(x(first), size.height)
            ..close(),
          fill,
        );
        canvas.drawPath(path, stroke);
      }
    }
    final mark = points[cursor];
    if (cursor != frame.length - 1 || frame.whereType<double>().length == 1) {
      canvas.drawLine(
        Offset(x(cursor), 0),
        Offset(x(cursor), size.height),
        Paint()
          ..color = fade(const Color(0x99ffffff))
          ..strokeWidth = 1.25,
      );
    }
    if (mark != null) {
      final p = Offset(x(cursor), mark);
      canvas.drawCircle(p, 9, Paint()..color = fade(const Color(0x44ffda73)));
      canvas.drawCircle(p, 5.75, Paint()..color = fade(Colors.white));
      canvas.drawCircle(p, 4, Paint()..color = fade(Snug.gold));
    }
  }

  @override
  bool shouldRepaint(_ValueLine old) =>
      old.entries != entries || old.start != start || old.index != index;
}
