part of 'portfolio_activity.dart';

/// Lives only in the selected receipt. Closing the receipt or locking the
/// wallet invalidates any outstanding review, including an iOS approval.
class _RecoveryPanel extends StatefulWidget {
  const _RecoveryPanel({
    super.key,
    required this.session,
    required this.record,
    required this.approve,
    required this.disabled,
    required this.active,
    required this.interact,
  });
  final NativeSession session;
  final NativeReservation record;
  final Future<void> Function(CancellationQuote, bool Function())? approve;
  final bool disabled;
  final bool Function() active;
  final VoidCallback interact;
  @override
  State<_RecoveryPanel> createState() => _RecoveryPanelState();
}

class _RecoveryPanelState extends State<_RecoveryPanel> {
  CancellationQuote? _quote;
  String? _message;
  bool _working = false, _signing = false;
  Timer? _expiry;
  bool get _current => mounted && widget.active() && widget.session.connected;

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  Future<void> _run({CancellationQuote? approved}) async {
    if (!_current || _working || widget.disabled) return;
    final session = widget.session;
    final row = widget.record;
    if (approved != null &&
        (approved != _quote ||
            !identical(approved.hold, row) ||
            widget.approve == null))
      return;
    widget.interact();
    _expiry?.cancel();
    setState(() {
      _working = true;
      _signing = approved != null;
      _message = null;
      _quote = null;
    });
    try {
      if (approved == null) {
        final preview = await session.reviewRecovery(row);
        if (!_current ||
            session != widget.session ||
            preview == null ||
            !identical(widget.record, row))
          return;
        _quote = preview;
        _expiry = Timer(const Duration(seconds: 60), () {
          if (_current && preview == _quote)
            setState(() {
              _quote = null;
              _message = 'Fee review expired. Check recovery again.';
            });
        });
      } else {
        await widget.approve!(
          approved,
          () => _current && session == widget.session && _signing,
        );
        if (_current)
          _message =
              'Cancellation submitted. Wait for finality. The original may still confirm first.';
      }
    } catch (e) {
      if (_current)
        _message = e is NativeError
            ? e.message
            : 'Recovery could not be verified. Check both transaction IDs before trying again.';
    } finally {
      if (mounted)
        setState(() {
          _working = false;
          _signing = false;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final quote = _quote;
    final pending = record.replacementId != null;
    final evm = record.asset.evm;
    return Container(
      padding: const EdgeInsets.all(15),
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            quote != null
                ? 'Review cancellation'
                : pending
                ? 'Cancellation attempt saved'
                : 'Funds reserved',
            style: Snug.action,
          ),
          const SizedBox(height: 7),
          if (_working)
            Semantics(
              liveRegion: true,
              child: Text(
                _signing
                    ? 'Checking approval and network…'
                    : 'Checking this payment with two network services…',
                style: _muted,
              ),
            )
          else if (quote == null) ...[
            Text(
              pending
                  ? 'This attempt may still be waiting to reach the network. It uses the original nonce. Wait for finality before sending again.'
                  : evm
                  ? 'CoinSnug has set aside this amount. Check whether it can be released or cancellation is available. Checking is free.'
                  : 'Check whether the payment has expired. CoinSnug only releases the hold when the network checks agree.',
              style: _muted,
            ),
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    _message!,
                    style: _muted.copyWith(
                      color: Snug.navy,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('recover-funds'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: widget.disabled ? null : () => _run(),
              icon: const Icon(Icons.shield_outlined, size: 18),
              label: Text(
                pending ? 'Check cancellation' : 'Recover funds',
                textAlign: TextAlign.center,
              ),
            ),
          ] else ...[
            Text(
              quote.seen
                  ? 'A matching transaction is still pending.'
                  : 'Neither service found a pending transaction. The original could still confirm.',
              style: _muted,
            ),
            const SizedBox(height: 10),
            Text(
              '${quote.network.network} · Mainnet\n0 ${quote.network.symbol} to your own wallet\nSame nonce ${record.nonce}',
              style: _muted,
            ),
            const SizedBox(height: 5),
            Text(quote.from, style: _number.copyWith(fontSize: 13)),
            const SizedBox(height: 10),
            const Text('Network fee if cancellation wins', style: _muted),
            Text(quote.network.format(quote.fee), style: _number),
            const SizedBox(height: 9),
            Text(
              'The original can still win. Only one transaction can use this nonce. The hold stays until finality.${pending ? " Approving again requests a higher fee." : ""}',
              style: _muted.copyWith(color: _amber),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('approve-cancellation'),
              style: FilledButton.styleFrom(
                backgroundColor: Snug.navy,
                minimumSize: const Size(48, 48),
              ),
              onPressed:
                  widget.disabled ||
                      widget.approve == null ||
                      !identical(record, quote.hold)
                  ? null
                  : () => _run(approved: quote),
              child: Text(
                pending ? 'Approve higher fee' : 'Approve cancellation',
                textAlign: TextAlign.center,
              ),
            ),
            TextButton(
              onPressed: () {
                _expiry?.cancel();
                setState(() => _quote = null);
              },
              child: const Text('Keep waiting'),
            ),
          ],
        ],
      ),
    );
  }
}
