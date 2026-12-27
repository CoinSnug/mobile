import 'package:flutter/material.dart';

import 'bitcoin_results.dart';
import 'wallet.dart' show Plan;
import 'assets.dart' show NativeError;
import 'finish.dart';

/// Read-only until the user explicitly chooses to review the *same* payment.
/// The wallet retains authority to validate the live inputs, reconstruct
/// the exact original transaction and require fresh approval before a retry.
class BitcoinRecovery extends StatelessWidget {
  const BitcoinRecovery({
    super.key,
    required this.bitcoin,
    required this.id,
    required this.busy,
    required this.observed,
    required this.closeReceipt,
    this.active,
    this.reviewReturn,
    this.submitReturn,
    this.returnRecord,
  });

  final BitcoinResults bitcoin;
  final String id;
  final bool busy, observed;
  final VoidCallback closeReceipt;
  final bool Function()? active;
  final ReturnReview? reviewReturn;
  final ReturnSubmit? submitReturn;
  final String? returnRecord;

  @override
  Widget build(BuildContext context) {
    final pending = bitcoin.approved[id];
    if (pending == null || pending.id != id || bitcoin.offline) {
      return const SizedBox.shrink();
    }
    final review = bitcoin.reviewOriginal;
    final current = !bitcoin.stale && !bitcoin.history.incomplete;
    final canReview =
        current &&
        !observed &&
        !busy &&
        !bitcoin.refreshing &&
        bitcoin.retryable.contains(id) &&
        review != null;
    final message = !current
        ? 'A complete network check is needed. Keep these funds reserved.'
        : observed
        ? 'The network can see this payment. Wait for confirmation.'
        : 'This payment could still confirm. CoinSnug keeps the funds reserved '
              'until this transaction or another spend of the same inputs confirms.';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Snug.muted,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          if (current &&
              !observed &&
              pending.recipient != null &&
              reviewReturn != null &&
              submitReturn != null)
            _BitcoinReturn(key: ValueKey('return-$id'), parent: this),
          if (canReview && returnRecord == null) ...[
            const SizedBox(height: 8),
            const Text(
              'Only retry if you still want to pay. Approving a retry submits '
              'the original transaction. It does not cancel the payment.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Snug.navy, fontSize: 14, height: 1.4),
            ),
            TextButton(
              key: ValueKey('review-original-btc-$id'),
              onPressed: () {
                closeReceipt();
                review(id);
              },
              child: const Text(
                'Review same transaction',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

typedef ReturnReview =
    Future<BitcoinReturnQuote> Function(String, bool Function());
typedef ReturnSubmit =
    Future<void> Function(BitcoinReturnQuote, bool Function());

final class BitcoinReturnQuote {
  BitcoinReturnQuote(this.original, this.marketRate, this.plan, this.journal)
    : age = Stopwatch()..start();
  final String original, journal;
  final int marketRate;
  final Plan plan;
  final Stopwatch age;
}

class _BitcoinReturn extends StatefulWidget {
  const _BitcoinReturn({super.key, required this.parent});
  final BitcoinRecovery parent;
  @override
  State<_BitcoinReturn> createState() => _BitcoinReturnState();
}

class _BitcoinReturnState extends State<_BitcoinReturn> {
  bool _working = false;
  BitcoinReturnQuote? _review;
  String? _message;
  bool _active() => mounted && (widget.parent.active?.call() ?? true);
  Future<void> _run({BitcoinReturnQuote? quote}) async {
    if (!_active() ||
        _working ||
        widget.parent.busy ||
        widget.parent.bitcoin.refreshing)
      return;
    final host = widget.parent;
    host.bitcoin.onInteraction?.call();
    setState(() {
      _working = true;
      _message = null;
      _review = null;
    });
    try {
      if (quote == null) {
        final next = await host.reviewReturn!(host.id, _active);
        if (_active() && next.original == widget.parent.id) _review = next;
      } else {
        await host.submitReturn!(quote, _active);
        if (_active())
          _message =
              'Return submitted. Wait for confirmation before spending these funds.';
      }
    } catch (error) {
      if (_active())
        _message = error is NativeError
            ? error.message
            : 'Couldn’t verify a safe return. Check the transaction status and keep these funds reserved.';
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final quote = _review;
    final host = widget.parent;
    final blocked = host.busy || host.bitcoin.refreshing;
    const style = TextStyle(fontSize: 14, color: Snug.muted, height: 1.4);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_working)
            const Text('Checking the original Bitcoin inputs…', style: style)
          else if (quote != null) ...[
            const Text('Review Bitcoin return', style: Snug.action),
            const SizedBox(height: 8),
            Text(
              'Return ${bitcoinText(quote.plan.amount)} to your Bitcoin wallet on mainnet',
              style: style,
            ),
            Text(quote.plan.source, style: style),
            const SizedBox(height: 8),
            Text(
              'Network fee  ${bitcoinText(quote.plan.fee)}',
              style: Snug.action,
            ),
            Text(
              'Uses all ${quote.plan.coins.length} original inputs. The original payment may confirm first. Wait for confirmation before spending.',
              style: style,
            ),
            FilledButton(
              onPressed: blocked ? null : () => _run(quote: quote),
              child: const Text('Approve Bitcoin return'),
            ),
            TextButton(
              onPressed: () => setState(() => _review = null),
              child: const Text('Keep waiting'),
            ),
          ] else ...[
            if (host.returnRecord != null)
              const Text(
                'A return attempt is saved. Check both transactions. Any retry must match the saved return exactly.',
                style: style,
              ),
            if (_message != null) Text(_message!, style: style),
            OutlinedButton(
              onPressed: blocked ? null : () => _run(),
              child: Text(
                host.returnRecord == null
                    ? 'Recover funds'
                    : 'Review same return',
              ),
            ),
          ],
        ],
      ),
    );
  }
}
