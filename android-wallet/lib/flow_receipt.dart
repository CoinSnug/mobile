import 'package:coinsnug_btc/wallet_material.dart';

import 'bitcoin_address.dart' show BitcoinAddress;
import 'bitcoin_results.dart' show displayAmount, lastCheckText, localCheckTime;
import 'coin_art.dart';
import 'finish.dart';
import 'flow_month.dart';
import 'payment_log.dart';
import 'pending_sends.dart' show PendingSend;
import 'wallet.dart' show Plan;

const _jade = Color(0xff007052);
const _amber = Color(0xff8e4a00);
const _muted = Color(0xff485d80);
const _copy = TextStyle(
  fontFamily: 'DMSans',
  fontSize: 14.5,
  height: 1.3,
  color: _muted,
);
const _strong = TextStyle(
  fontFamily: 'DMSans',
  fontSize: 14.5,
  fontWeight: FontWeight.bold,
  fontFeatures: [FontFeature.tabularFigures()],
  height: 1.3,
  color: Snug.ink,
);

String _number(int value) => displayAmount(value, true).split(' ').first;

String _change(int value, {bool signed = true}) =>
    displayAmount(value, true, signed: signed) + (value.abs() == 1 ? '' : 's');

String _date(int seconds) {
  final time = DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
  return '${time.day} ${FlowMonth.abbreviation(time)} ${time.year}';
}

/// Display-only receipt. The owner resolves the current payment by its ID and
/// decides whether explorer and review actions are safe to offer.
class FlowReceipt extends StatelessWidget {
  const FlowReceipt({
    super.key,
    required this.item,
    required this.tip,
    required this.sats,
    required this.label,
    required this.onCopy,
    required this.onExplorer,
    required this.onLabel,
    required this.onReview,
    this.verifiedAt,
    this.stale = false,
    this.approved,
    this.owner,
  });

  final Payment item;
  final DateTime? verifiedAt;
  final bool stale;
  final PendingSend? approved;
  final String? owner;
  final int tip;
  final bool sats;
  final String label;
  final VoidCallback onCopy, onLabel;
  final VoidCallback? onExplorer, onReview;

  // Never infer a recipient from the net wallet movement. Only an exact
  // reconstruction of the local, unsigned plan can describe its intended
  // output. No private keys or network calls are involved.
  PendingSend? _verifiedApproval() {
    final row = approved;
    final source = owner;
    if (row == null ||
        source == null ||
        item.txid != row.id ||
        item.delta != -row.total ||
        item.fee != row.fee ||
        row.recipient == null ||
        row.rate == null) {
      return null;
    }
    try {
      row.check();
      final address = BitcoinAddress.parse(source);
      if (address == null) return null;
      final plan = Plan.make(
        source,
        [
          for (final entry in row.inputs.entries)
            (
              txid: entry.key.substring(0, 64),
              vout: int.parse(entry.key.substring(65)),
              sats: entry.value,
              script: address.scriptHex,
            ),
        ],
        row.recipient!,
        row.total - row.fee,
        row.rate!,
      );
      if (plan.txid != row.id ||
          plan.fee != row.fee ||
          plan.change != row.change ||
          plan.coins.length != row.inputs.length) {
        return null;
      }
      return row;
    } on FormatException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = FlowMonth.statusOf(item, tip, stale: stale);
    final confirmed = state == PaymentStatus.confirmed;
    final depth = confirmed && !stale ? tip - item.height! + 1 : 0;
    final pending = state == PaymentStatus.pending;
    final outgoing = !item.coinbase && item.delta < 0;
    final local = outgoing && !item.missing && item.height == null
        ? _verifiedApproval()
        : null;
    final attempt = local?.firstAttemptAt;
    final approval = pending ? local : null;
    // A local attempt or an offer to retry is not proof of a broadcast.
    final progress =
        !stale &&
        pending &&
        outgoing &&
        onReview == null &&
        (approved == null || approval?.accepted == true);
    final direction = pending && outgoing && !progress && !item.acknowledged
        ? 'Outgoing'
        : FlowMonth.directionOf(item, state);
    final status = state.label;
    final (statusColor, statusIcon) = switch (state) {
      PaymentStatus.confirmed => (_jade, Icons.check_circle_outline_rounded),
      PaymentStatus.pending => (_amber, Icons.schedule_rounded),
      PaymentStatus.unknown => (_muted, Icons.help_outline_rounded),
    };
    final checked = stale || verifiedAt != null
        ? lastCheckText(verifiedAt, tip)
        : null;
    final amount = displayAmount(item.delta, sats, signed: true);
    final (tint, glyph) = item.delta == 0 || (!confirmed && !pending)
        ? (Snug.muted, SnugGlyph.activity)
        : outgoing
        ? (Snug.blue, SnugGlyph.send)
        : (_jade, SnugGlyph.receive);
    final narrow = MediaQuery.sizeOf(context).width < 350;
    final inset = narrow ? 14.0 : 20.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 8, inset, 0),
          child: Semantics(
            container: true,
            liveRegion: true,
            label: '${[direction, amount, status, ?checked].join('. ')}.',
            excludeSemantics: true,
            child: Column(
              children: [
                _title(
                  context,
                  _badge(glyph, tint, size: 32),
                  direction,
                  _strong.copyWith(color: _muted),
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: RichText(
                    textScaler: MediaQuery.textScalerOf(context),
                    textDirection: TextDirection.ltr,
                    text: TextSpan(
                      text: amount.split(' ').first,
                      style: Snug.title.copyWith(
                        fontSize: 32,
                        letterSpacing: -1.05,
                      ),
                      children: [
                        TextSpan(
                          text: ' ${amount.split(' ').last}',
                          style: _strong.copyWith(
                            fontSize: 18,
                            color: _muted,
                            letterSpacing: -.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                _title(
                  context,
                  Icon(statusIcon, color: statusColor, size: 16),
                  status,
                  _strong.copyWith(fontSize: 14, color: statusColor),
                ),
                if (checked != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    checked,
                    textAlign: TextAlign.center,
                    style: _copy.copyWith(color: stale ? _amber : _muted),
                  ),
                ],
              ],
            ),
          ),
        ),
        const _ReceiptWave(),
        Padding(
          padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (progress) ...[const _Progress(), const SizedBox(height: 12)],
              SnugSurface(
                radius: 21,
                padding: const EdgeInsets.fromLTRB(17, 11, 17, 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (confirmed) _fact('Date', _date(item.timestamp!)),
                    _fact(
                      outgoing
                          ? 'Total debit'
                          : item.delta > 0
                          ? 'Wallet credit'
                          : 'Wallet change',
                      _change(item.delta),
                    ),
                    if (outgoing)
                      _fact(
                        'Total network fee',
                        _change(item.fee, signed: false),
                      ),
                    if (approval != null) ...[
                      _fact(
                        'Approved recipient amount',
                        _change(approval.total - approval.fee, signed: false),
                      ),
                      _fact('Approved address', approval.recipient!),
                    ],
                    if (attempt != null)
                      _fact('First attempt', localCheckTime(attempt)),
                    if (confirmed && !stale) ...[
                      _fact('Block', _number(item.height!)),
                      _fact(
                        'Status',
                        '${_number(depth)} ${depth == 1 ? "confirmation" : "confirmations"}',
                      ),
                    ],
                    const SizedBox(height: 8),
                    const Divider(height: 1),
                    OverflowBar(
                      alignment: MainAxisAlignment.spaceBetween,
                      spacing: 6,
                      children: [
                        Text(
                          'Transaction ID',
                          style: _strong.copyWith(fontSize: 14, color: _muted),
                        ),
                        PressScale(
                          child: TextButton.icon(
                            onPressed: onCopy,
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              textStyle: Snug.action.copyWith(fontSize: 14),
                              foregroundColor: Snug.blue,
                            ),
                            icon: const SnugIcon(
                              SnugGlyph.copy,
                              color: Snug.blue,
                              size: 16,
                            ),
                            label: const Text('Copy ID'),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      item.txid,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        fontFamily: 'SnugFigures',
                        fontFamilyFallback: const ['DMSans'],
                        // Keep a complete 64-character ID on two lines at
                        // standard text size, even at 320 points.
                        fontSize: narrow ? 12.5 : 13,
                        // Use the bundled bold face even on wider receipts. Thin
                        // strokes lose their dark centres on low-density displays.
                        fontWeight: FontWeight.bold,
                        letterSpacing: narrow ? 0 : .25,
                        height: 1.52,
                        color: Snug.ink,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 15),
              Text(
                outgoing
                    ? 'The debit includes your share of the fee. This receipt cannot prove an invoice was paid in full.'
                    : 'This receipt shows your wallet’s net change. It cannot prove an invoice was paid in full. Check the address and amount against the invoice.',
                // Keep the invoice caveat readable at low pixel densities.
                style: _strong,
              ),
              const SizedBox(height: 15),
              _actions(),
              if (!stale && pending && outgoing && onReview != null) ...[
                const SizedBox(height: 10),
                PressScale(
                  child: TextButton(
                    onPressed: onReview,
                    child: const Text(
                      'Review same transaction',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _actions() {
    final edit = _pill(
      'label',
      const Icon(Icons.edit_outlined, size: 17),
      label.isEmpty ? 'Add label' : label,
      onLabel,
      hint: label.isEmpty ? null : 'Edit label',
    );
    if (onExplorer == null) return edit;
    final explorer = _pill(
      'explorer',
      const SnugIcon(SnugGlyph.open, color: Snug.blue, size: 17),
      'View on mempool.space',
      onExplorer!,
      hint: 'Opens this transaction outside CoinSnug',
      link: true,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (box.maxWidth < 332 * scale || label.length > 12) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [edit, const SizedBox(height: 9), explorer],
          );
        }
        return Row(
          children: [
            Expanded(flex: 36, child: edit),
            const SizedBox(width: 10),
            Expanded(flex: 64, child: explorer),
          ],
        );
      },
    );
  }

  Widget _pill(
    String id,
    Widget icon,
    String text,
    VoidCallback callback, {
    String? hint,
    bool link = false,
  }) => Semantics(
    link: link,
    hint: hint,
    child: PressScale(
      child: OutlinedButton.icon(
        key: ValueKey('flow-receipt-$id'),
        onPressed: callback,
        style: OutlinedButton.styleFrom(
          shape: const StadiumBorder(),
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 11),
          foregroundColor: Snug.blue,
          iconColor: Snug.blue,
          side: const BorderSide(color: Color(0xffd9e3ff)),
          textStyle: Snug.action.copyWith(fontSize: 14),
        ),
        icon: icon,
        label: Text(text, textAlign: TextAlign.center),
      ),
    ),
  );
}

Widget _fact(String name, String value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 26),
    child: MergeSemantics(
      child: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 10,
        overflowSpacing: 3,
        children: [
          Text(name, style: _copy),
          Text(value, style: _strong),
        ],
      ),
    ),
  ),
);

Widget _title(
  BuildContext context,
  Widget icon,
  String text,
  TextStyle style,
) => Row(
  mainAxisAlignment: MainAxisAlignment.center,
  children: [
    icon,
    const SizedBox(width: 6),
    Flexible(
      child: RichText(
        textScaler: MediaQuery.textScalerOf(context),
        text: TextSpan(text: text, style: style),
        textAlign: TextAlign.center,
      ),
    ),
  ],
);

Widget _badge(SnugGlyph glyph, Color tint, {double size = 28}) => Container(
  alignment: Alignment.center,
  width: size,
  height: size,
  decoration: BoxDecoration(
    shape: BoxShape.circle,
    color: tint == _amber
        ? const Color(0xfffff3db)
        : tint == _jade
        ? const Color(0xffe5f8f1)
        : const Color(0xffedf1ff),
    border: Border.all(color: tint.withValues(alpha: .1)),
  ),
  child: SnugIcon(glyph, size: size * .56, color: tint),
);

// At default type size, 96 points and a 12 point gutter replace the three
// block facts. The ID and actions stay still as an outgoing payment confirms.
class _Progress extends StatelessWidget {
  const _Progress();

  @override
  Widget build(BuildContext context) {
    final text = _strong.copyWith(fontSize: 13);
    return SnugSurface(
      radius: 21,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 78),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                FractionallySizedBox(
                  widthFactor: .5,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : Snug.enter,
                      curve: Snug.ease,
                      builder: (_, scale, child) => Transform.scale(
                        scaleX: scale,
                        scaleY: 1,
                        alignment: Alignment.centerLeft,
                        child: child,
                      ),
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [
                              _jade,
                              Color(0xff8ed9bf),
                              Color(0xffffd696),
                            ],
                          ),
                        ),
                        child: SizedBox(height: 2),
                      ),
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _badge(SnugGlyph.check, _jade),
                    _badge(SnugGlyph.clock, _amber),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                for (final name in ['Sent', 'Confirming'])
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: RichText(
                        textAlign: TextAlign.center,
                        textScaler: MediaQuery.textScalerOf(context),
                        text: TextSpan(text: name, style: text),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 9),
            Text(
              'Waiting for the first confirmation.',
              textAlign: TextAlign.center,
              style: text,
            ),
          ],
        ),
      ),
    );
  }
}

// Retain the dashboard's real linework, including the fine gold strand. Only
// its lower portion is visible and the unlock light never replays here.
class _ReceiptWave extends StatelessWidget {
  const _ReceiptWave();

  @override
  Widget build(BuildContext context) => const SizedBox(
    height: 65,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: -40,
          height: 165,
          child: WalletArt(unlocked: false),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Snug.paper,
                Color(0x00f8f9fd),
                Color(0x00f8f9fd),
                Snug.paper,
              ],
              stops: [0, .27, .72, 1],
            ),
          ),
        ),
      ],
    ),
  );
}
