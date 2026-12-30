import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';

import 'assets.dart';
import 'bitcoin_results.dart' show bitcoinText;
import 'finish.dart';
import 'payment_finish.dart';
import 'review_silk_art.dart';

/// The same deadlines apply during approval. The visible timer never restarts
/// the review, extends a quote, or grants permission to sign.
const bitcoinReviewWindow = Duration(seconds: 90);
const nativeReviewWindow = Duration(seconds: 45);

/// Only display values from the prepared transaction. Never use a live price,
/// selected dashboard row or editable form value to rebuild a payment.
class ReviewDetails {
  ReviewDetails.bitcoin({
    required this.recipient,
    required int satoshis,
    required int feeSats,
  }) : asset = Asset.btc,
       amount = bitcoinText(satoshis),
       fee = bitcoinText(feeSats),
       total = bitcoinText(satoshis + feeSats),
       level = null,
       tag = null,
       funding = null,
       token = null;

  factory ReviewDetails.native(NativePlan plan) {
    if (plan.trustSet || plan.asset == Asset.btc) {
      throw ArgumentError('Expected a non-Bitcoin transfer');
    }
    final token = plan.token;
    final asset = token?.network ?? plan.asset;
    final feeAsset = asset.feeAsset;
    final rent = token == null ? BigInt.zero : plan.rent ?? BigInt.zero;
    final amount = token?.format(plan.amount) ?? asset.format(plan.amount);
    return ReviewDetails._(
      asset: asset,
      token: token,
      recipient: plan.to,
      tag: plan.tag,
      level: plan.level,
      amount: amount,
      fee: feeAsset.format(plan.fee),
      funding: rent > BigInt.zero ? feeAsset.format(rent) : null,
      total: token != null || asset == Asset.usdt
          ? '$amount + ${feeAsset.format(plan.fee + rent)}'
          : asset.format(plan.amount + plan.fee),
    );
  }
  const ReviewDetails._({
    required this.asset,
    required this.amount,
    required this.recipient,
    required this.level,
    required this.tag,
    required this.fee,
    required this.funding,
    required this.total,
    required this.token,
  });

  final Asset asset;
  final String amount, recipient, fee, total;
  final String? funding;
  final NativeFee? level;
  final int? tag;
  final TokenSpec? token;
  bool get bitcoin => asset == Asset.btc;
  bool get mixed => asset == Asset.usdt || token != null;
  String get network => '${asset.networkLabel} · Mainnet';
  String get feeLabel =>
      mixed && asset.evm ? 'Maximum network fee' : 'Network fee';
  String get totalLabel => bitcoin
      ? 'Total to pay'
      : funding != null
      ? 'Estimated total'
      : mixed
      ? 'Maximum total'
      : 'Total including fee';

  String get warning {
    final custom = token;
    final missingTag = asset == Asset.xrp && tag == null;
    final check = custom != null
        ? 'The symbol is your label. Check the full ${custom.identifier.toLowerCase()}, network and recipient address.${asset.evm ? ' Token contracts can charge their own transfer fees.' : ''}'
        : switch (asset) {
            Asset.xrp => 'Check the full address and destination tag.',
            Asset.usdt => 'Check the address and Ethereum network.',
            Asset.btc => 'Check every character of the Bitcoin address.',
            _ => 'Check the network and full address.',
          };
    return '$check${missingTag ? ' No destination tag is set. Only continue if the recipient confirms they do not need one.' : ''}\nYou can’t undo this payment.';
  }
}

/// Stays inside the wallet's single secure route, including the address view.
class SilkReview extends StatefulWidget {
  const SilkReview({
    super.key,
    required this.details,
    required this.clock,
    required this.edit,
    required this.confirm,
    this.retry = false,
    this.notice,
    this.warnings = const [],
  });
  final ReviewDetails details;
  final Stopwatch clock;
  final VoidCallback edit, confirm;
  final bool retry;
  final Widget? notice;
  final List<Widget> warnings;
  @override
  State<SilkReview> createState() => SilkReviewState();
}

class SilkReviewState extends State<SilkReview> {
  bool _expanded = false;
  bool dismissPanel() {
    if (!_expanded) return false;
    setState(() => _expanded = false);
    return true;
  }

  @override
  void didUpdateWidget(SilkReview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.clock != oldWidget.clock ||
        widget.details.recipient != oldWidget.details.recipient) {
      _expanded = false;
    }
  }

  Widget _header(double margin, bool tight) {
    final d = widget.details;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.notice != null)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: widget.notice,
          ),
        ReviewSilkArt(asset: d.asset, tokenSymbol: d.token?.symbol),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: margin),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                d.token == null ? 'Recipient gets' : 'Token amount',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Snug.muted,
                  fontSize: 15,
                  height: 1.34,
                ),
              ),
              const SizedBox(height: 1),
              _Amount(d.amount),
              const SizedBox(height: 5),
              Text(
                d.network,
                textAlign: TextAlign.center,
                style: Snug.action.copyWith(
                  fontSize: 15,
                  color: const Color(0xff2845be),
                ),
              ),
              SizedBox(height: tight ? 14 : 21),
              _ReviewCard(
                d,
                tight: tight,
                expand: () => setState(() => _expanded = true),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _warnings(double margin) => Padding(
    padding: EdgeInsets.symmetric(horizontal: margin + 9, vertical: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: SnugIcon(
                SnugGlyph.reviewWarning,
                size: 21,
                color: Snug.blue,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.details.warning,
                style: const TextStyle(
                  fontSize: 14.5,
                  color: Color(0xff424f6b),
                  height: 1.45,
                  letterSpacing: -.05,
                ),
              ),
            ),
          ],
        ),
        ...widget.warnings,
      ],
    ),
  );

  Widget _body(BuildContext context, BoxConstraints box) {
    final d = widget.details;
    final margin = box.maxWidth < 360 ? 14.0 : 19.0;
    final tight = d.asset == Asset.xrp || d.mixed || box.maxHeight < 680;
    final actions = _ReviewActions(
      key: ObjectKey(widget.clock),
      clock: widget.clock,
      window: d.bitcoin ? bitcoinReviewWindow : nativeReviewWindow,
      confirm: widget.confirm,
      edit: widget.edit,
      retry: widget.retry,
    );
    return SingleChildScrollView(
      key: const ValueKey('silk-review-scroll'),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 520, minHeight: box.maxHeight),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _header(margin, tight),
              _warnings(margin),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: margin + 2),
                child: actions,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.details;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.white, Color(0xfff4f8ff), Color(0xfffcfdff)],
          stops: [.06, .43, 1],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: _expanded,
            child: ExcludeFocus(
              excluding: _expanded,
              child: IgnorePointer(
                ignoring: _expanded,
                child: LayoutBuilder(builder: _body),
              ),
            ),
          ),
          if (_expanded) ...[
            ModalBarrier(
              color: const Color(0x80081131),
              dismissible: true,
              onDismiss: dismissPanel,
              semanticsLabel: 'Close address',
            ),
            Center(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 410),
                  child: _AddressPanel(d, onDismiss: dismissPanel),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount(this.value);
  final String value;
  @override
  Widget build(BuildContext context) {
    final split = value.lastIndexOf(' ');
    // For long token amounts reduce the display size before wrapping. Do not
    // clip, round, abbreviate or scale down accessibility text.
    final size = value.length <= 10
        ? 45.0
        : value.length <= 14
        ? 35.0
        : value.length <= 22
        ? 27.0
        : 22.0;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: value.substring(0, split)),
          TextSpan(
            text: value.substring(split),
            style: TextStyle(
              color: Snug.navy,
              fontSize: size * .74,
              letterSpacing: -size * .025,
            ),
          ),
        ],
      ),
      key: const ValueKey('silk-review-amount'),
      style: Snug.title.copyWith(
        fontSize: size,
        height: 1.17,
        letterSpacing: -size * .042,
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    );
  }
}

const _rule = Color(0xffe0e7f3);
const _mono = TextStyle(
  fontFamily: 'DMMono',
  color: Color(0xff132041),
  fontSize: 18,
  letterSpacing: .36,
  height: 1.46,
);

class _ReviewCard extends StatelessWidget {
  const _ReviewCard(this.d, {required this.tight, required this.expand});
  final ReviewDetails d;
  final VoidCallback expand;
  final bool tight;
  @override
  Widget build(BuildContext context) {
    final token = d.token;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: Colors.white,
        border: Border.all(color: const Color(0xffe2e9f6)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0d284ea7),
            offset: Offset(0, 8),
            blurRadius: 24,
          ),
          BoxShadow(
            color: Color(0x07274ba3),
            offset: Offset(0, 1),
            blurRadius: 3,
          ),
        ],
      ),
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 360 ? 15 : 20,
        vertical: tight ? 16 : 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            hint: 'Enlarge the full recipient address',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              key: const ValueKey('silk-review-address'),
              onTap: expand,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          d.bitcoin ? 'Bitcoin address' : 'Recipient address',
                          style: Snug.action,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.open_in_full_rounded,
                        color: Snug.blue,
                        size: 17,
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  _Address(d.recipient),
                ],
              ),
            ),
          ),
          if (d.asset == Asset.xrp) ...[
            const SizedBox(height: 6),
            _Cost('Destination tag', d.tag?.toString() ?? 'None'),
          ],
          if (token != null) ...[
            const SizedBox(height: 12),
            const Divider(height: 1, color: _rule),
            if (token.currency.isNotEmpty) _Cost('Currency', token.currency),
            const SizedBox(height: 10),
            Text(token.identifier, style: Snug.action),
            const SizedBox(height: 5),
            _Address(token.address),
          ],
          SizedBox(height: tight ? 11 : 16),
          const Divider(height: 1, color: _rule),
          const SizedBox(height: 9),
          if (d.level case final level?) _Cost('Fee setting', level.label),
          _Cost(d.feeLabel, d.fee),
          if (d.funding case final funding?)
            _Cost(
              'Estimated recipient account funding',
              funding,
              stacked: true,
            ),
          const SizedBox(height: 10),
          const Divider(height: 1, color: _rule),
          const SizedBox(height: 15),
          _Cost(d.totalLabel, d.total, total: true, stacked: d.mixed),
        ],
      ),
    );
  }
}

/// Balance the two lines of a typical address without injecting formatting
/// characters into it. Longer addresses and Dynamic Type can use more lines.
class _Address extends StatelessWidget {
  const _Address(this.value);
  final String value;
  @override
  Widget build(BuildContext context) {
    final chars = (value.length / 2).ceil();
    final measure = TextPainter(
      text: TextSpan(text: value.substring(0, chars), style: _mono),
      textScaler: MediaQuery.textScalerOf(context),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = measure.width.ceilToDouble() + 1;
    measure.dispose();
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: width,
        child: Text(value, style: _mono, textDirection: TextDirection.ltr),
      ),
    );
  }
}

class _Cost extends StatelessWidget {
  const _Cost(
    this.label,
    this.value, {
    this.total = false,
    this.stacked = false,
  });
  final String label, value;
  final bool total, stacked;
  @override
  Widget build(BuildContext context) {
    final title = Text(
      label,
      style: total
          ? Snug.action
          : TextStyle(
              color: Snug.muted,
              fontSize: label.length > 17 ? 14.5 : 15.5,
              height: 1.34,
            ),
    );
    final number = Text(
      value,
      textDirection: TextDirection.ltr,
      style: Snug.action.copyWith(
        color: total ? Snug.navy : Snug.ink,
        fontSize: total ? (stacked ? 18 : 19.5) : 16,
        letterSpacing: total ? -.6 : -.32,
        height: 1.24,
      ),
    );
    return MergeSemantics(
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: total ? 0 : 36),
        child: Align(
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: double.infinity,
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [title, const SizedBox(height: 4), number],
                  )
                : Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [title, number],
                  ),
          ),
        ),
      ),
    );
  }
}

class _AddressPanel extends StatelessWidget {
  const _AddressPanel(this.d, {required this.onDismiss});
  final ReviewDetails d;
  final VoidCallback onDismiss;
  @override
  Widget build(BuildContext context) {
    final address = d.recipient;
    final group = (address.length / 6).ceil();
    return BlockSemantics(
      child: Semantics(
        namesRoute: true,
        scopesRoute: true,
        explicitChildNodes: true,
        label: 'Recipient address',
        child: Material(
          key: const ValueKey('silk-review-expanded'),
          color: Colors.white,
          borderRadius: BorderRadius.circular(26),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Recipient address',
                  style: Snug.title.copyWith(fontSize: 24),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Compare every character with the address from the recipient.',
                  style: TextStyle(color: Snug.muted),
                ),
                const SizedBox(height: 18),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xfff3f7ff),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        d.network,
                        style: Snug.action.copyWith(
                          fontSize: 15,
                          color: Snug.navy,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1, color: _rule),
                      const SizedBox(height: 12),
                      Semantics(
                        label: address,
                        excludeSemantics: true,
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          textDirection: TextDirection.ltr,
                          children: [
                            for (int i = 0; i < address.length; i += group)
                              Text(
                                address.substring(
                                  i,
                                  (i + group).clamp(0, address.length),
                                ),
                                textDirection: TextDirection.ltr,
                                style: _mono.copyWith(
                                  fontSize: 24,
                                  color: (i ~/ group) % 3 == 1
                                      ? Snug.blue
                                      : Snug.ink,
                                  letterSpacing: .1,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (d.asset == Asset.xrp) ...[
                        const SizedBox(height: 12),
                        _Cost('Destination tag', d.tag?.toString() ?? 'None'),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                SilkPaymentButton(
                  key: const ValueKey('silk-review-dismiss'),
                  label: 'Back to review',
                  action: onDismiss,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Only this footer rebuilds each second. Time is read from the same monotonic
/// clock as approval, including when an address is expanded or the UI is idle.
class _ReviewActions extends StatefulWidget {
  const _ReviewActions({
    super.key,
    required this.clock,
    required this.window,
    required this.confirm,
    required this.edit,
    required this.retry,
  });
  final Stopwatch clock;
  final Duration window;
  final VoidCallback confirm, edit;
  final bool retry;
  @override
  State<_ReviewActions> createState() => _ReviewActionsState();
}

class _ReviewActionsState extends State<_ReviewActions> {
  Timer? _tick;
  int _remaining = 0;
  @override
  void initState() {
    super.initState();
    _readClock();
  }

  void _readClock() {
    final remaining = widget.window - widget.clock.elapsed;
    _remaining = remaining.isNegative
        ? 0
        : (remaining.inMicroseconds + 999999) ~/ 1000000;
    if (_remaining == 0) return;
    final next = remaining - Duration(seconds: _remaining - 1);
    // Round up to a timer tick. Never spin for a sub-millisecond remainder.
    _tick = Timer(
      Duration(milliseconds: (next.inMicroseconds + 999) ~/ 1000),
      () {
        if (mounted) setState(_readClock);
      },
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _confirm() {
    if (widget.clock.elapsed >= widget.window) {
      _tick?.cancel();
      setState(_readClock);
      return;
    }
    widget.confirm();
  }

  @override
  Widget build(BuildContext context) {
    final expired = _remaining == 0;
    final time =
        '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}';
    final urgent = _remaining <= 10;
    final color = urgent ? const Color(0xff993e00) : const Color(0xff586684);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SilkPaymentButton(
          key: ValueKey(expired ? 'silk-review-again' : 'silk-review-confirm'),
          label: expired
              ? 'Review again'
              : widget.retry
              ? 'Submit same transaction'
              : 'Confirm and send',
          trailing: SnugIcon(
            expired ? SnugGlyph.retry : SnugGlyph.send,
            size: 19,
            color: Colors.white,
          ),
          action: expired ? widget.edit : _confirm,
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 5,
          runSpacing: 4,
          children: [
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: Snug.blue,
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              onPressed: widget.edit,
              icon: const Icon(Icons.edit_outlined, size: 17),
              label: const Text('Edit payment'),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Semantics(
                liveRegion: expired,
                label: expired
                    ? 'Review expired'
                    : 'Review expires in $_remaining ${_remaining == 1 ? 'second' : 'seconds'}',
                excludeSemantics: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SnugIcon(SnugGlyph.clock, size: 16, color: color),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text.rich(
                        key: const ValueKey('silk-review-time'),
                        TextSpan(
                          text: expired
                              ? 'Review expired'
                              : 'Review expires in ',
                          children: [
                            if (!expired)
                              TextSpan(
                                text: time,
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontFamily: 'SnugFigures',
                                  color: urgent
                                      ? color
                                      : const Color(0xff3b4c6a),
                                ),
                              ),
                          ],
                        ),
                        style: TextStyle(
                          color: color,
                          fontSize: 13,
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
        const SizedBox(height: 4),
      ],
    );
  }
}
