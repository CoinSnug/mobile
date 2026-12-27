import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_recovery.dart';
import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

void main() {
  final owner = BitcoinAddress.parse(vector.a)!;
  final history = history112(address: owner, pending: 0);
  final coins = spendable(history);
  final first = Plan.maximum(vector.a, [coins.first], vector.b, 2);
  final other = Plan.maximum(vector.a, [coins.last], vector.b, 2);
  final started = DateTime.utc(2022);
  final dispatch = Outbox.empty.prepare(first, now: started).dispatch;
  final original = Outbox.decode(dispatch.raw);

  test(
    'Lost BTC Max reply blocks duplicate invoices on independent inputs',
    () {
      expect(first.txid, isNot(other.txid));
      expect(first.amount, other.amount);
      expect(original.available(history), [coins.last]);
      expect(original.reconcile(history).raw, dispatch.raw);
      final error = isA<FormatException>().having(
        (e) => e.message,
        'duplicate check',
        contains('unverified'),
      );
      expect(
        () =>
            original.payment(vector.a, [coins.last], vector.b, first.amount, 2),
        throwsA(error),
      );
      expect(() => original.prepare(other), throwsA(error));
      expect(() => original.reserve(other), throwsA(error));
      expect(
        original.originalPayment(history, first.txid)!.binding,
        first.binding,
      );
      expect(
        original
            .payment(vector.a, [coins.first], vector.b, first.amount, 2)
            .txid,
        first.txid,
      );
      final retry = original.reserve(first, retry: first.txid);
      expect(retry.items.keys, [first.txid]);
      expect(retry.items[first.txid]!.firstAttemptAt!.toUtc(), started);
      expect(retry.available(history), [coins.last]);
      expect(
        () => retry.reserve(other, retry: first.txid),
        throwsFormatException,
      );
    },
  );

  test(
    'A changed fee cannot bypass the guard, different new payments remain available',
    () {
      final small = Plan.make(vector.a, [coins.first], vector.b, 25000, 2);
      final pending = Outbox.empty.prepare(small).dispatch;
      final alternate = Plan.make(vector.a, [coins.last], vector.b, 25000, 3);
      expect(alternate.fee, isNot(small.fee));
      expect(() => pending.prepare(alternate), throwsFormatException);
      final next = pending.payment(vector.a, [coins.last], vector.b, 26000, 3);
      expect(pending.prepare(next).dispatch.items.keys, [
        small.txid,
        next.txid,
      ]);
      final different = pending.payment(
        vector.a,
        [coins.last],
        '1BoatSLRHtKNngkdXEeobR76b53LETtpyT',
        25000,
        3,
      );
      expect(pending.prepare(different).dispatch.items.length, 2);
      final acknowledged = pending.acknowledge(small.txid);
      expect(acknowledged.prepare(alternate).dispatch.items.length, 2);
    },
  );

  testWidgets('BTC recovery only reviews an explicitly selected original ID', (
    t,
  ) async {
    final calls = <String>[];
    final selected = first.txid;
    Future<void> display({
      bool stale = false,
      bool incomplete = false,
      bool offline = false,
      bool busy = false,
      bool refreshing = false,
      bool observed = false,
      bool held = true,
      bool eligible = true,
      bool callback = true,
    }) => t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BitcoinRecovery(
              id: selected,
              busy: busy,
              observed: observed,
              closeReceipt: () => calls.add('close'),
              bitcoin: BitcoinResults(
                history: PaymentLog(950000, const [], incomplete),
                stale: stale,
                offline: offline,
                owner: vector.a,
                approved: held ? original.items : const {},
                retryable: {eligible ? selected : other.txid},
                reviewOriginal: callback ? calls.add : null,
                sats: false,
                refresh: () async => calls.add('refresh'),
                refreshing: refreshing,
              ),
            ),
          ),
        ),
      ),
    );

    final action = find.text('Review same transaction');
    await display();
    expect(action, findsOneWidget);
    expect(find.textContaining('still want to pay'), findsOneWidget);
    expect(find.textContaining('could still confirm'), findsOneWidget);
    expect(calls, isEmpty);
    for (final update in <Future<void> Function()>[
      () => display(stale: true),
      () => display(incomplete: true),
      () => display(offline: true),
      () => display(busy: true),
      () => display(refreshing: true),
      () => display(held: false),
      () => display(eligible: false),
      () => display(callback: false),
      () => display(observed: true),
    ]) {
      await update();
      expect(action, findsNothing);
      expect(calls, isEmpty);
    }
    expect(find.textContaining('Wait for confirmation'), findsOneWidget);
    await display();
    await t.tap(action);
    expect(calls, ['close', selected]);
    expect(original.raw, dispatch.raw);
    expect(original.available(history), [coins.last]);
  });
}
