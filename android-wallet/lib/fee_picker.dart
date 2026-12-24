import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:coinsnug_btc/wallet_material.dart';
import 'bitcoin_results.dart' show bitcoinText;
import 'finish.dart';
import 'motion.dart' show Pace;
import 'network_fees.dart';
import 'payment_finish.dart' show QuotedValue;

/// Only public rates and calculated totals reach the sheet. No signed
/// transaction, destination, or list of inputs is held in the UI.
class FeePreview {
  const FeePreview({
    required this.rate,
    required this.cost,
    required this.overBalance,
  });
  final int? rate, cost;
  final bool overBalance;
}

class NetworkFeeRow extends StatelessWidget {
  const NetworkFeeRow({
    super.key,
    required this.speed,
    required this.cost,
    required this.loading,
    required this.onPressed,
  });
  final FeeSpeed speed;
  final int? cost;
  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final value = loading
        ? const SnugLoader(size: 17, label: 'Checking network fee')
        : QuotedValue(cost == null ? '—' : bitcoinText(cost!), strong: false);
    const label = Text(
      'Network fee',
      style: TextStyle(
        color: Color(0xff465572),
        fontSize: 14.7,
        letterSpacing: -.22,
      ),
    );
    Widget button(bool compact, {bool stack = false}) {
      final chip = Container(
        decoration: BoxDecoration(
          color: const Color(0xffecf1ff),
          borderRadius: BorderRadius.circular(22),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 8,
          vertical: stack ? 2 : 5,
        ),
        child: Text(
          'Customise',
          style: Snug.action.copyWith(
            fontSize: compact ? 12 : 12.25,
            letterSpacing: -.28,
            color: Snug.blue,
          ),
        ),
      );
      return Semantics(
        value: speed.label,
        child: PressScale(
          child: TextButton(
            onPressed: onPressed,
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              padding: EdgeInsets.zero,
              textStyle: DefaultTextStyle.of(context).style,
              shape: stack
                  ? RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    )
                  : const StadiumBorder(),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              foregroundColor: Snug.blue,
            ),
            child: stack
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [label, const SizedBox(height: 2), chip],
                  )
                : chip,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, space) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        // Reserve the widest BTC quote, including before a fee arrives.
        // Wrap rather than clipping digits or shrinking accessible type.
        final split =
            space.maxWidth < 282 * scale || MediaQuery.boldTextOf(context);
        final compact = !split && space.maxWidth < 301 * scale;
        final heading = Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: compact ? 4 : 7,
          runSpacing: 2,
          children: [label, button(compact)],
        );
        final stack = split && scale <= 1.05 && !MediaQuery.boldTextOf(context);
        if (split && !stack)
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              heading,
              Align(alignment: Alignment.centerRight, child: value),
              const SizedBox(height: 5),
            ],
          );
        // Fallback fonts can be wider even at a normal text scale. Let
        // Flutter measure both children and move the entire value together.
        return OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          overflowAlignment: OverflowBarAlignment.end,
          spacing: 5,
          children: [stack ? button(true, stack: true) : heading, value],
        );
      },
    );
  }
}

/// Keep this sheet on the existing secure route, like the Folio panels.
/// Locking tears down the animation, its gesture handlers and the form together.
class FeePicker extends StatefulWidget {
  const FeePicker({
    super.key,
    required this.selected,
    required this.quotes,
    required this.isMax,
    required this.pending,
    required this.interact,
    required this.choose,
  });
  final FeeSpeed selected;
  final Map<FeeSpeed, FeePreview> quotes;
  final bool isMax, pending;
  final VoidCallback interact;
  final ValueChanged<FeeSpeed?> choose;
  @override
  State<FeePicker> createState() => _FeePickerState();
}

class _FeePickerState extends State<FeePicker>
    with SingleTickerProviderStateMixin {
  late final slide = AnimationController(
    vsync: this,
    duration: Pace.detail,
    reverseDuration: Snug.normal,
  );
  bool closing = false;
  double drag = 0;
  FeeSpeed? next;
  bool get quiet => MediaQuery.disableAnimationsOf(context);
  @override
  void initState() {
    super.initState();
    slide.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (quiet && !closing) slide.value = 1;
  }

  @override
  void dispose() {
    slide.dispose();
    super.dispose();
  }

  Future<void> dismiss([FeeSpeed? chosen]) async {
    if (closing) return;
    setState(() {
      closing = true;
      next = chosen;
    });
    if (!quiet) await slide.reverse();
    if (mounted) widget.choose(chosen);
  }

  String get details {
    final q = widget.quotes;
    final a = q[FeeSpeed.slow]!,
        b = q[FeeSpeed.standard]!,
        c = q[FeeSpeed.fast]!;
    bool equal(FeePreview x, FeePreview y) =>
        x.rate != null && x.rate == y.rate;
    final same = equal(a, b) && equal(b, c)
        ? 'All three speeds have the same rate right now.'
        : equal(a, b)
        ? 'Slow and Standard have the same rate right now.'
        : equal(b, c)
        ? 'Standard and Fast have the same rate right now.'
        : null;
    final max = widget.isMax && q.values.any((p) => p.cost != null);
    return [
      if (max) 'Fees shown for Max.',
      if (same != null) same,
      'Confirmation times are estimates and can vary.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final panel = Material(
      type: MaterialType.transparency,
      child: Container(
        clipBehavior: Clip.antiAlias,
        constraints: const BoxConstraints(maxWidth: 520),
        width: double.infinity,
        decoration: const BoxDecoration(
          borderRadius: BorderRadius.vertical(top: Radius.circular(36)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.white, Snug.paper, Colors.white],
            stops: [0, .64, 1],
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => drag = 0,
              onVerticalDragUpdate: (e) => drag += e.delta.dy,
              onVerticalDragEnd: (e) {
                if (drag > 35 || (e.primaryVelocity ?? 0) > 500) dismiss();
              },
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: padding - 4),
                child: Column(
                  children: [
                    Container(
                      width: 36,
                      height: 4,
                      margin: const EdgeInsets.only(top: 9, bottom: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xffd3dff5),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 48),
                        Expanded(
                          child: Semantics(
                            header: true,
                            child: Text(
                              'Network fee',
                              textAlign: TextAlign.center,
                              style: Snug.action.copyWith(
                                fontSize: 18.5,
                                letterSpacing: -.55,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Close',
                          onPressed: dismiss,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints.tightFor(
                            width: 48,
                            height: 48,
                          ),
                          icon: const CircleAvatar(
                            radius: 20,
                            backgroundColor: Color(0xffeff3ff),
                            child: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: Snug.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                primary: false,
                padding: EdgeInsets.fromLTRB(padding, 11, padding, 18 + bottom),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final speed in FeeSpeed.values) ...[
                      if (speed != FeeSpeed.slow) const SizedBox(height: 11),
                      _SpeedOption(
                        speed: speed,
                        selected: speed == (next ?? widget.selected),
                        quote: widget.quotes[speed]!,
                        onTap:
                            widget.pending || widget.quotes[speed]!.rate != null
                            ? () => dismiss(speed)
                            : null,
                      ),
                    ],
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 19, 8, 2),
                      child: Text(
                        details,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Snug.muted,
                          fontSize: 13.7,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Listener(
      onPointerDown: (_) => widget.interact(),
      child: BlockSemantics(
        child: Semantics(
          scopesRoute: true,
          namesRoute: true,
          label: 'Customise network fee',
          explicitChildNodes: true,
          child: AnimatedBuilder(
            animation: slide,
            child: panel,
            builder: (_, sheet) {
              final v = (closing ? Curves.easeOutCubic : Pace.settle).transform(
                slide.value,
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  ClipRect(
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(
                        sigmaX: 3.5 * v,
                        sigmaY: 3.5 * v,
                      ),
                      child: ModalBarrier(
                        dismissible: true,
                        onDismiss: dismiss,
                        semanticsLabel: 'Dismiss',
                        color: Snug.ink.withValues(alpha: .34 * v),
                      ),
                    ),
                  ),
                  SafeArea(
                    bottom: false,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: FractionalTranslation(
                        translation: Offset(0, 1 - v),
                        child: sheet,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SpeedOption extends StatelessWidget {
  const _SpeedOption({
    required this.speed,
    required this.selected,
    required this.quote,
    required this.onTap,
  });
  final FeeSpeed speed;
  final bool selected;
  final FeePreview quote;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final time = switch (speed) {
      FeeSpeed.slow => '1 hour',
      FeeSpeed.standard => '30 minutes',
      FeeSpeed.fast => '10 minutes',
    };
    final amount = quote.cost != null ? bitcoinText(quote.cost!) : null;
    final unit = quote.rate == null ? null : '${quote.rate} sat/vB';
    final price =
        amount ??
        (quote.overBalance
            ? 'Over balance'
            : unit ?? (onTap == null ? 'No estimate' : '—'));
    final color = selected ? Snug.blue : Snug.ink;
    const secondary = TextStyle(
      fontSize: 13.55,
      height: 1.33,
      color: Snug.muted,
      letterSpacing: -.15,
    );
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Snug.quick;
    final circle = AnimatedContainer(
      duration: motion,
      width: 21,
      height: 21,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? Snug.blue : Colors.white,
        border: Border.all(
          color: selected ? Snug.blue : const Color(0xffc8d3e7),
          width: 1.4,
        ),
      ),
      child: selected
          ? const Center(
              child: SnugIcon(SnugGlyph.check, color: Colors.white, size: 14),
            )
          : null,
    );
    return Semantics(
      button: true,
      enabled: onTap != null,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: PressScale(
        enabled: onTap != null,
        child: AnimatedContainer(
          duration: motion,
          curve: Snug.ease,
          decoration: BoxDecoration(
            color: selected ? const Color(0xffedf2ff) : Colors.white,
            borderRadius: BorderRadius.circular(23),
            border: Border.all(
              color: selected ? Snug.blue : const Color(0xffe2e8f6),
              width: 1.3,
            ),
            boxShadow: [
              BoxShadow(
                color: Snug.blue.withValues(alpha: selected ? .075 : .035),
                blurRadius: 14,
                offset: const Offset(0, 5),
                spreadRadius: -3,
              ),
            ],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(23),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 16,
                ),
                child: LayoutBuilder(
                  builder: (context, space) {
                    final scale =
                        MediaQuery.textScalerOf(context).scale(15) / 15;
                    final stacked =
                        space.maxWidth < 252 * scale ||
                        MediaQuery.boldTextOf(context);
                    final icon = space.maxWidth >= 303 * scale && !stacked;
                    final name = Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          speed.label,
                          style: Snug.action.copyWith(
                            fontSize: 17,
                            color: color,
                            letterSpacing: -.44,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(time, style: secondary),
                      ],
                    );
                    final quoteText = Column(
                      crossAxisAlignment: stacked
                          ? CrossAxisAlignment.start
                          : CrossAxisAlignment.end,
                      children: [
                        Text(
                          price,
                          style: Snug.action.copyWith(
                            fontFamily: 'SnugFigures',
                            fontFamilyFallback: const ['DMSans'],
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                            fontSize: 14.8,
                            letterSpacing: -.31,
                            color: color,
                          ),
                        ),
                        if (unit != null && price != unit) ...[
                          const SizedBox(height: 4),
                          Text(unit, style: secondary),
                        ],
                      ],
                    );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (icon) ...[
                              ExcludeSemantics(
                                child: Container(
                                  width: 39,
                                  height: 39,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: selected
                                        ? Colors.white
                                        : const Color(0xffedf2ff),
                                  ),
                                  child: CustomPaint(
                                    size: const Size.square(26),
                                    painter: _Gauge(speed),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                            ],
                            Expanded(flex: 5, child: name),
                            if (!stacked) ...[
                              const SizedBox(width: 5),
                              Expanded(flex: 7, child: quoteText),
                            ],
                            const SizedBox(width: 11),
                            circle,
                          ],
                        ),
                        if (stacked) ...[const SizedBox(height: 10), quoteText],
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tiny dial in the same cobalt and gold as the Horizon mark.
class _Gauge extends CustomPainter {
  const _Gauge(this.speed);
  final FeeSpeed speed;
  @override
  void paint(Canvas c, Size size) {
    const origin = Offset(13, 14);
    final ink = Paint()
      ..color = Snug.blue
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.05
      ..strokeCap = StrokeCap.round;
    const start = math.pi * .79, sweep = math.pi * 1.42;
    const bounds = Rect.fromLTWH(3, 4, 20, 20);
    c.drawArc(
      bounds,
      start,
      sweep,
      false,
      ink..color = const Color(0xffc6d3fb),
    );
    final fill = [.245, .5, .755][speed.index];
    c.drawArc(bounds, start, sweep * fill, false, ink..color = Snug.blue);
    final theta = start + sweep * fill;
    c.drawLine(
      origin,
      origin + Offset.fromDirection(theta, 6.1),
      ink..color = Snug.navy,
    );
    c.drawCircle(origin, 2.52, Paint()..color = Snug.gold);
  }

  @override
  bool shouldRepaint(_Gauge other) => speed != other.speed;
}
