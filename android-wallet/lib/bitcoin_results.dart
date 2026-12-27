import 'dart:async';
import 'dart:ui' as ui;

import 'flow_chart.dart';
import 'flow_header.dart';
import 'flow_month.dart';
import 'flow_notes.dart';
import 'flow_receipt.dart';

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'artwork.dart';
import 'finish.dart';
import 'motion.dart';
import 'gold_thread.dart';
import 'payment_log.dart';
import 'portfolio_graph.dart' show ActivityGraphPreview;
import 'pending_sends.dart' show PendingSend;
export 'dashboard.dart';

part 'flow_activity.dart';

String _group(int n) => n.toString().replaceAllMapped(
  RegExp(r'(\d)(?=(\d{3})+$)'),
  (m) => '${m[1]},',
);

/// Preserve every satoshi, including the direction of a pending change.
String bitcoinText(int n, {bool signed = false}) {
  final a = n.abs();
  final f = (a % 100000000)
      .toString()
      .padLeft(8, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  final part = f.isEmpty ? '' : '.$f';
  final sign = n < 0 ? '−' : (signed && n > 0 ? '+' : '');
  return '$sign${_group(a ~/ 100000000)}$part BTC';
}

String displayAmount(int n, bool sats, {bool signed = false}) {
  if (!sats) return bitcoinText(n, signed: signed);
  final sign = n < 0
      ? '−'
      : signed && n > 0
      ? '+'
      : '';
  return '$sign${_group(n.abs())} sat';
}

const _jade = Color(0xff007052);
const _amber = Color(0xff915000);
const _digits = [FontFeature.tabularFigures()];
const _caption = TextStyle(
  fontFamily: 'SnugFigures',
  fontFamilyFallback: ['DMSans'],
  fontSize: 13,
  height: 1.35,
  color: Snug.muted,
  letterSpacing: 0,
  fontFeatures: _digits,
);
const _strong = TextStyle(
  fontSize: 16,
  height: 1.3,
  color: Snug.ink,
  fontWeight: FontWeight.bold,
  letterSpacing: -.25,
);

String _date(DateTime time) {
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
  return '${time.day} ${months[time.month - 1]} ${time.year}';
}

String localCheckTime(DateTime time) {
  final local = time.toLocal();
  String digits(int n) => n.toString().padLeft(2, '0');
  return '${_date(local)}, ${digits(local.hour)}:${digits(local.minute)}';
}

String lastCheckText(DateTime? verifiedAt, int tip) {
  final check = verifiedAt == null
      ? 'Last check unavailable'
      : 'Last checked ${localCheckTime(verifiedAt)}';
  return tip > 0 ? '$check · Block ${_group(tip)}' : check;
}

const _walletCaption = TextStyle(
  fontFamily: 'DMSans',
  fontSize: 13,
  height: 1.2,
  letterSpacing: -.14,
  color: Color(0xff556582),
);
const _walletIncome = Color(0xff067453);

class DashboardPayments extends StatelessWidget {
  const DashboardPayments({
    super.key,
    required this.history,
    required this.sats,
    this.onPressed,
    this.justSubmitted,
    this.verifiedAt,
    this.stale = false,
  });
  final String? justSubmitted;
  final DateTime? verifiedAt;
  final bool stale;
  final PaymentLog history;
  final bool sats;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      borderRadius: BorderRadius.all(Radius.circular(25)),
      boxShadow: [
        BoxShadow(
          offset: Offset(0, 5),
          blurRadius: 14,
          spreadRadius: -2,
          color: Color(0x11153583),
        ),
      ],
    ),
    child: Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(25)),
        side: BorderSide(color: Color(0xffe1e7f3), width: .8),
      ),
      child: Column(
        children: [
          for (final (index, tx) in history.entries.take(4).indexed)
            GoldReveal(
              GoldPart.values[GoldPart.row0.index + index],
              key: ValueKey(tx.txid),
              child: _Entry(
                item: tx,
                sats: sats,
                tip: history.tip,
                verifiedAt: verifiedAt,
                stale: stale,
                first: tx == history.entries.first,
                last:
                    tx == history.entries.last ||
                    tx == history.entries.elementAtOrNull(3),
                dashboard: true,
                arrived:
                    tx.txid == justSubmitted &&
                    tx.height == null &&
                    !tx.missing,
                onPressed: onPressed,
              ),
            ),
        ],
      ),
    ),
  );
}

// PageStorage keeps the offset across tabs, but a new payment above the
// viewport can move the text being read. Pin the first visible transaction
// within the same layout pass, before paint. Never move a reader at the top.
class _Timeline extends SliverList {
  const _Timeline(this.rows, {required super.delegate});
  final List<Payment> rows;

  @override
  _TimelineLayout createRenderObject(BuildContext context) => _TimelineLayout(
    childManager: context as SliverMultiBoxAdaptorElement,
    rows: rows,
  );

  @override
  void updateRenderObject(BuildContext context, _TimelineLayout renderObject) {
    renderObject.refresh(rows);
  }
}

class _TimelineLayout extends RenderSliverList {
  _TimelineLayout({required super.childManager, required this.rows});
  List<Payment> rows;
  bool _updated = false;
  ({String id, double y})? _anchor;

  void refresh(List<Payment> next) {
    if (identical(rows, next)) return;
    rows = next;
    _updated = true;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    super.performLayout();
    if (geometry!.scrollOffsetCorrection != null) return;
    final before = _updated ? _anchor : null;
    _updated = false;
    _anchor = null;
    if (constraints.scrollOffset <= 0) return;
    for (var box = firstChild; box != null; box = childAfter(box)) {
      final i = indexOf(box) - 1;
      if (i < 0 || i >= rows.length) continue;
      final y = childScrollOffset(box)! - constraints.scrollOffset;
      final id = rows[i].txid;
      if (before != null && before.id == id && (y - before.y).abs() > .01) {
        geometry = SliverGeometry(scrollOffsetCorrection: y - before.y);
        return;
      }
      if (y + paintExtentOf(box) > 0) _anchor ??= (id: id, y: y);
    }
  }
}

const _edge = BorderSide(color: Color(0xffe1e7f3), width: .8);

class _Entry extends StatefulWidget {
  const _Entry({
    super.key,
    required this.item,
    required this.sats,
    required this.tip,
    required this.verifiedAt,
    required this.stale,
    required this.first,
    required this.last,
    this.dashboard = false,
    this.arrived = false,
    this.onPressed,
    this.note,
  });
  final Payment item;
  final bool stale;
  final DateTime? verifiedAt;
  final bool sats, first, last, dashboard, arrived;
  final int tip;
  final VoidCallback? onPressed;
  final String? note;
  @override
  State<_Entry> createState() => _EntryState();
}

class _EntryState extends State<_Entry> {
  @override
  Widget build(BuildContext context) {
    final tx = widget.item;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final onTap = widget.onPressed;
    final gain = tx.delta > 0;
    final flat = tx.delta == 0;
    final status = FlowMonth.statusOf(tx, widget.tip, stale: widget.stale);
    final direction = FlowMonth.directionOf(tx, status);
    final amount = displayAmount(tx.delta, widget.sats, signed: true);
    final date = status == PaymentStatus.confirmed
        ? _date(DateTime.fromMillisecondsSinceEpoch(tx.timestamp! * 1000))
        : null;
    final wallet = widget.dashboard;
    final neutral = status == PaymentStatus.unknown || flat;
    final accent = neutral
        ? Snug.muted
        : gain
        ? (wallet ? _walletIncome : _jade)
        : (wallet ? const Color(0xff2648d8) : Snug.blue);
    final narrow = MediaQuery.sizeOf(context).width < 360;
    final iconSize = wallet ? (narrow ? 34.0 : 40.5) : (narrow ? 32.0 : 39.0);
    final inset = narrow ? 12.0 : (wallet ? 15.25 : 15.0);
    final spacing = narrow ? 8.0 : (wallet ? 12.25 : 11.0);
    final trailing = wallet && !narrow ? 16.5 : inset;
    final mark = Container(
      width: iconSize,
      height: iconSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: neutral
            ? accent.withValues(alpha: .075)
            : gain
            ? const Color(0xffe5f6f0)
            : const Color(0xffebf0ff),
        shape: BoxShape.circle,
        border: Border.all(
          color: accent.withValues(alpha: wallet ? .095 : .12),
          width: .8,
        ),
      ),
      child: flat
          ? Icon(Icons.swap_horiz_rounded, size: 21, color: accent)
          : SnugIcon(
              gain ? SnugGlyph.receive : SnugGlyph.send,
              size: narrow ? 19 : (wallet ? 20.5 : 21),
              color: accent,
            ),
    );
    // Never translate the amount or re-run the acknowledgement on refresh.
    final leading = widget.arrived && !neutral && !reduced
        ? TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 590),
            curve: Curves.easeOutCubic,
            builder: (_, v, child) => Transform.scale(
              scale: .82 + .18 * v,
              child: Transform.translate(
                offset: Offset(0, (1 - v) * 5),
                child: child,
              ),
            ),
            child: mark,
          )
        : mark;
    final label = Text(
      widget.note ?? direction,
      style: wallet
          ? _strong.copyWith(
              fontSize: narrow ? 14.5 : 16.2,
              letterSpacing: -.36,
              height: 1.2,
            )
          : narrow
          ? _strong.copyWith(fontSize: 14.5)
          : _strong,
    );
    final sum = Text(
      amount,
      style: _strong.copyWith(
        fontFamily: 'SnugFigures',
        fontFamilyFallback: const ['DMSans'],
        fontSize: narrow ? 14 : (wallet ? 15.95 : 15.5),
        letterSpacing: wallet ? -.34 : null,
        height: wallet ? 1.2 : null,
        fontFeatures: _digits,
        color: gain ? accent : Snug.ink,
      ),
    );
    final chevron = SnugIcon(
      SnugGlyph.chevron,
      size: narrow ? 13 : 14,
      color: const Color(0xff7384ae),
    );
    final caption = wallet ? _walletCaption : _caption;
    final meta = OverflowBar(
      alignment: MainAxisAlignment.spaceBetween,
      spacing: 8,
      overflowSpacing: 4,
      children: [
        _Status(tx: tx, status: status, caption: caption),
        if (date != null) Text(date, style: caption),
      ],
    );

    final large = MediaQuery.textScalerOf(context).scale(16) > 19;
    final summary = large
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  leading,
                  const SizedBox(width: 10),
                  Expanded(child: label),
                  if (!widget.dashboard) chevron,
                ],
              ),
              const SizedBox(height: 8),
              sum,
              const SizedBox(height: 5),
              meta,
            ],
          )
        : Row(
            children: [
              leading,
              SizedBox(width: spacing),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: 6,
                      overflowSpacing: 2,
                      children: [label, sum],
                    ),
                    SizedBox(height: wallet ? 5 : 4),
                    meta,
                  ],
                ),
              ),
              if (!widget.dashboard) ...[
                SizedBox(width: narrow ? 4 : 8),
                chevron,
              ],
            ],
          );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          button: true,
          enabled: onTap != null,

          onTap: onTap,
          label: [
            ?widget.note,
            direction,
            amount,
            status.label,
            ?date,
            if (widget.stale) lastCheckText(widget.verifiedAt, widget.tip),
          ].join(', '),
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('tx-${tx.txid}'),
            onTap: onTap,
            child: PressScale(
              enabled: onTap != null,
              child: Container(
                constraints: wallet
                    ? BoxConstraints(minHeight: widget.last ? 75 : 74)
                    : const BoxConstraints(minHeight: 66),
                alignment: wallet ? null : Alignment.center,
                padding: EdgeInsets.fromLTRB(
                  inset,
                  wallet ? 12 : 10,
                  trailing,
                  wallet ? 12 : 10,
                ),
                child: summary,
              ),
            ),
          ),
        ),
        if (!widget.last)
          Divider(
            height: 1,
            indent: inset + iconSize + spacing,
            endIndent: trailing,
            thickness: wallet ? .75 : null,
            color: wallet ? const Color(0xffe3e8f4) : Snug.rule,
          ),
      ],
    );
    // Wallet rows share one clipped surface. Activity rows are separate slivers.
    if (wallet) return content;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(widget.first ? 24 : 0),
          bottom: Radius.circular(widget.last ? 24 : 0),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: widget.first ? _edge : BorderSide.none,
            bottom: widget.last ? _edge : BorderSide.none,
            left: _edge,
            right: _edge,
          ),
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(widget.first ? 24 : 0),
            bottom: Radius.circular(widget.last ? 24 : 0),
          ),
        ),
        child: content,
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.tx,
    required this.status,
    required this.caption,
  });
  final TextStyle caption;
  final Payment tx;
  final PaymentStatus status;

  @override
  Widget build(BuildContext context) {
    final pending = status == PaymentStatus.pending;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (status == PaymentStatus.unknown)
          const Icon(Icons.help_outline_rounded, size: 15, color: Snug.muted)
        else
          RepaintBoundary(
            key: ValueKey('status-${tx.txid}'),
            child: TweenAnimationBuilder<double>(
              duration: reduced ? Duration.zero : Snug.enter,
              tween: Tween(end: pending ? 0.0 : 1.0),
              curve: Snug.ease,
              builder: (context, value, child) => CustomPaint(
                size: const Size.square(15),
                painter: _ClockCheck(value),
              ),
            ),
          ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            status.label,
            style: pending ? caption.copyWith(color: _amber) : caption,
          ),
        ),
      ],
    );
  }
}

// Both states share a rim. Only the three points of the hands change.
// Initial paint always shows the observed state, even after list recycling.
class _ClockCheck extends CustomPainter {
  const _ClockCheck(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = Color.lerp(_amber, _jade, progress)!
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.35;
    canvas.drawCircle(const Offset(7.5, 7.5), 6, stroke);
    final a = Offset.lerp(
      const Offset(7.5, 4.25),
      const Offset(4.7, 7.6),
      progress,
    )!;
    final b = Offset.lerp(
      const Offset(7.5, 7.6),
      const Offset(6.7, 9.55),
      progress,
    )!;
    final c = Offset.lerp(
      const Offset(9.7, 8.9),
      const Offset(10.5, 5.65),
      progress,
    )!;
    canvas.drawPath(
      Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy),
      stroke..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_ClockCheck oldDelegate) =>
      oldDelegate.progress != progress;
}
