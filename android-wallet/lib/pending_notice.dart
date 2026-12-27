import 'package:coinsnug_btc/wallet_material.dart';

import 'bitcoin_activity.dart';
import 'finish.dart';
import 'pending_sends.dart';

/// Read-only guidance. A local time, or absence from an explorer, never
/// authorises a spend or removes a reservation. Activity omits this
/// widget while balances are hidden and when the session locks.
class PendingNotice extends StatelessWidget {
  const PendingNotice({
    super.key,
    required this.outbox,
    required this.history,
    this.indexing = const {},
    this.now,
  });

  final Outbox outbox;
  final AddressHistory? history;
  final Set<String> indexing;
  final DateTime? now;

  String _age(PendingSend payment, DateTime instant) {
    final start = payment.firstAttemptAt;
    if (start == null) return 'First attempt time unavailable';
    final age = instant.difference(start);
    if (age.isNegative) return 'Check your phone’s clock';
    if (age.inMinutes == 0) return 'First attempt less than a minute ago';
    final (n, unit) = age.inDays > 0
        ? (age.inDays, 'day')
        : age.inHours > 0
        ? (age.inHours, 'hour')
        : (age.inMinutes, 'minute');
    return 'First attempt $n $unit${n == 1 ? '' : 's'} ago';
  }

  @override
  Widget build(BuildContext context) {
    final rows = outbox.items.values;
    if (rows.isEmpty) return const SizedBox.shrink();
    final instant = now ?? DateTime.now();
    final current = history;
    final complete = current != null && Outbox.historyComplete(current);
    final found = <String>{
      if (current != null)
        for (final tx in current.entries)
          if (tx.height == null) tx.txid,
    };
    final unaccounted = rows.where((row) => !found.contains(row.id));
    final propagating =
        unaccounted.isNotEmpty &&
        unaccounted.every((row) => indexing.contains(row.id));
    final unseen = complete && unaccounted.isNotEmpty && !propagating;
    final waiting = rows.any((row) {
      if (indexing.contains(row.id)) return false;
      final start = row.firstAttemptAt;
      return start != null && instant.difference(start).inDays >= 1;
    });
    final caution = (!complete && !propagating) || unseen || waiting;
    final title = propagating && !waiting
        ? (rows.length == 1 ? 'Payment pending' : 'Payments pending')
        : !complete
        ? 'Waiting for a network check'
        : unseen
        ? 'Payment status uncertain'
        : waiting
        ? 'Still waiting for confirmation'
        : 'Funds reserved';
    final colour = caution ? const Color(0xff884900) : Snug.navy;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SnugSurface(
        radius: 18,
        padding: EdgeInsets.zero,
        child: ExpansionTile(
          // The wallet scroll view saves a double in this same bucket.
          // Store the expanded flag under its own key for this unlock.
          key: const PageStorageKey<String>('pending-send-details'),
          title: Text(
            title,
            style: Snug.action.copyWith(fontSize: 15, color: colour),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                rows.length == 1
                    ? _age(rows.single, instant)
                    : '${rows.length} sends · View attempt times',
                style: const TextStyle(color: Snug.muted, fontSize: 14),
              ),
              if (caution)
                Text(
                  'Check the original before sending the same payment again.',
                  style: TextStyle(color: colour, fontSize: 14),
                ),
            ],
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (rows.length > 1)
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '${row.id.substring(0, 8)}…${row.id.substring(56)}'
                    ' · ${_age(row, instant)}',
                    style: const TextStyle(color: Snug.muted, fontSize: 14),
                  ),
                ),
            if (propagating) ...[
              const Text(
                'Submitted. Waiting for the network to show the payment.',
              ),
              const SizedBox(height: 8),
            ] else if (!complete || unseen) ...[
              const Text('A missing transaction may still confirm.'),
              const SizedBox(height: 8),
            ],
            const Text(
              'CoinSnug keeps the original funds reserved until the payment '
              'confirms or a confirmed payment spends the same funds.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Pull down to refresh. Check the transaction ID with the '
              'recipient. If a retry is offered, review only the original '
              'transaction with the same amount, recipient and fee. '
              'Never create a replacement to clear a hold.',
            ),
            const SizedBox(height: 8),
            const Text(
              'If the hold continues, open Settings → Help and support. '
              'Keep this wallet installed. Never share your recovery words.',
            ),
          ],
        ),
      ),
    );
  }
}
