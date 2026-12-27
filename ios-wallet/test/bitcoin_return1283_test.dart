import 'dart:convert';
import 'dart:typed_data';

import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_recovery.dart';
import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

// Synthetic agreed histories for the original or a conflicting spend.
AddressHistory _observed(Plan p, {required bool confirmed}) {
  final owner = BitcoinAddress.parse(vector.a)!;
  final stats = stats112(address: owner, pending: 0);
  final rows = page112(address: owner, pending: 0);
  final section = stats[confirmed ? 'chain_stats' : 'mempool_stats'] as Map;
  section['tx_count']++;
  section['spent_txo_count'] += p.coins.length;
  section['spent_txo_sum'] += p.amount + p.change + p.fee;
  final credit = p.recipient == p.source ? p.amount : p.change;
  if (credit > 0) {
    section['funded_txo_count']++;
    section['funded_txo_sum'] += credit;
  }
  Map<String, dynamic> output(int value, String address) => {
    'value': value,
    'scriptpubkey': BitcoinAddress.parse(address)!.scriptHex,
    'scriptpubkey_address': address,
  };
  rows.insert(0, {
    'txid': p.txid,
    'fee': p.fee,
    'status': confirmed
        ? rows.first['status']
        : <String, dynamic>{'confirmed': false},
    'vin': [
      for (final c in p.coins)
        <String, dynamic>{
          'txid': c.txid,
          'vout': c.vout,
          'prevout': output(c.sats, p.source),
          'is_coinbase': false,
        },
    ],
    'vout': [
      output(p.amount, p.recipient),
      if (p.change > 0) output(p.change, p.source),
    ],
  });
  return AddressHistory.reconcile(
    address: owner,
    tip: tip112,
    firstStats: stats,
    secondStats: stats,
    firstPage: rows,
    secondPage: rows,
  );
}

void main() {
  final owner = BitcoinAddress.parse(vector.a)!;
  final history = history112(address: owner, pending: 0);
  final coins = spendable(history);
  final max = Plan.maximum(vector.a, coins, vector.b, 2);
  final ordinary = Plan.make(vector.a, coins, vector.b, 5000, 2);
  final dust = Plan.make(vector.a, coins, vector.b, 99400, 2);
  final journal = Outbox.empty.prepare(max, now: DateTime.utc(2023));
  final held = Outbox.decode(journal.dispatch.raw);

  test(
    'Missing Max, change and dust return the exact ordered inputs to one wallet output',
    () {
      expect(ordinary.change, greaterThan(0));
      expect(dust.change, 0);
      expect(dust.fee, 600);
      for (final payment in [max, ordinary, dust]) {
        final box = Outbox.empty.reserve(payment);
        final result = box.returnPlan(history, payment.txid, 1);
        final inputHex = (5 + 41 * payment.coins.length) * 2;
        expect(result.coins, payment.coins);
        expect(
          result.raw.substring(0, inputHex),
          payment.raw.substring(0, inputHex),
        );
        final amount = ByteData(8)..setUint64(0, result.amount, Endian.little);
        final amountHex = amount.buffer
            .asUint8List()
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        expect(
          result.raw.substring(inputHex),
          '01${amountHex}16${owner.scriptHex}00000000',
        );
        expect(result.recipient, owner.text);
        expect(result.source, owner.text);
        expect(result.change, 0);
        expect(
          result.amount + result.fee,
          payment.amount + payment.fee + payment.change,
        );
        expect(result.txid, isNot(payment.txid));
        expect(result.rate, greaterThan(payment.rate));
        expect(
          result.fee,
          greaterThanOrEqualTo(payment.fee + 42 + payment.coins.length * 69),
        );
        expect(box.returnPlan(history, payment.txid, 10).rate, 10);
        expect(() => box.prepare(result), throwsFormatException);
        expect(() => Outbox.empty.reserve(result), throwsFormatException);
        expect(() => Plan.returnToSelf(result, 20), throwsFormatException);
      }
    },
  );

  test(
    'Return approval binds the original ID even when two return transactions would match',
    () async {
      final alt = Plan.maximum(
        vector.a,
        coins,
        '1BoatSLRHtKNngkdXEeobR76b53LETtpyT',
        2,
      );
      final result = held.returnPlan(history, max.txid, 10);
      final other = Outbox.empty.reserve(alt).returnPlan(history, alt.txid, 10);
      expect(result.txid, other.txid);
      expect(result.binding, isNot(other.binding));
      final entropy = vector.fixture();
      final signed = signBitcoinReturn(entropy, result, result.binding);
      expect(entropy, everyElement(0));
      final wire = await signed;
      expect(
        wire.startsWith(
          '020000000001${result.raw.substring(8, result.raw.length - 8)}',
        ),
        isTrue,
      );
      expect(wire.endsWith('00000000'), isTrue);
      final raw = [
        for (var i = 0; i < result.raw.length; i += 2)
          int.parse(result.raw.substring(i, i + 2), radix: 16),
      ];
      final id = sha256
          .convert(sha256.convert(raw).bytes)
          .bytes
          .reversed
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      expect(id, result.txid);
      expect(
        () => Plan.make(vector.a, coins, vector.a, result.amount, result.rate),
        throwsFormatException,
      );
      await expectLater(
        signPayment(vector.fixture(), result, result.binding),
        throwsFormatException,
      );
      await expectLater(
        signBitcoinReturn(vector.fixture(), max, max.binding),
        throwsFormatException,
      );
      await expectLater(
        signBitcoinReturn(vector.fixture(), result, other.binding),
        throwsFormatException,
      );
      final wrongOwner = Uint8List.fromList(vector.fixture().reversed.toList());
      await expectLater(
        signBitcoinReturn(wrongOwner, result, result.binding),
        throwsFormatException,
      );
      expect(wrongOwner, everyElement(0));
    },
  );

  test(
    'Mempool conflicts never release the hold. Only confirmation resolves the race',
    () {
      final result = held.returnPlan(history, max.txid, 3);
      expect(held.available(history), isEmpty);
      expect(held.reconcile(history).raw, journal.dispatch.raw);
      for (final winner in [result, max]) {
        final pending = _observed(winner, confirmed: false);
        expect(
          () => held.returnPlan(pending, max.txid, 5),
          throwsFormatException,
        );
        final waiting = held.reconcile(pending);
        expect(waiting.items.keys, [max.txid]);
        expect(waiting.available(pending), isEmpty);
        final complete = _observed(winner, confirmed: true);
        expect(
          () => waiting.returnPlan(complete, max.txid, 5),
          throwsFormatException,
        );
        final settled = waiting.reconcile(complete);
        expect(settled.items, isEmpty);
        final available = settled.available(complete);
        if (winner == result) {
          expect(available.single.txid, result.txid);
          expect(available.single.vout, 0);
          expect(available.single.sats, result.amount);
        } else {
          expect(available, isEmpty);
        }
      }
    },
  );

  test(
    'Incomplete history, staged, legacy, altered or reordered journals cannot authorize a return',
    () {
      final partial = history112(address: owner, count: 26, pending: 0);
      expect(
        () => held.returnPlan(partial, max.txid, 5),
        throwsFormatException,
      );
      final truncated = history112(address: owner, pending: 51);
      expect(
        () => held.returnPlan(truncated, max.txid, 5),
        throwsFormatException,
      );
      expect(
        () => held.returnPlan(history, ordinary.txid, 5),
        throwsFormatException,
      );
      final inputs = PendingSend.plan(max).inputs;
      Outbox decode(List<Object?> row) => Outbox.decode(jsonEncode([row]));
      for (final bad in [
        journal.staged,
        Outbox.decode(max.txid, legacyRate: max.rate),
        decode(PendingSend.plan(max).data()..removeLast()),
        decode(
          PendingSend.plan(max).data()
            ..[2] = Map.fromEntries(inputs.entries.toList().reversed),
        ),
        decode(
          PendingSend.plan(max).data()
            ..[7] = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT',
        ),
      ]) {
        expect(
          () => bad.returnPlan(history, max.txid, 3),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'Even trusted unconfirmed change and parents with descendants remain ineligible',
    () {
      final withChange = Outbox.empty
          .reserve(ordinary)
          .acknowledge(ordinary.txid);
      final child = Plan.make(
        vector.a,
        [
          (
            txid: ordinary.txid,
            vout: 1,
            sats: ordinary.change,
            script: owner.scriptHex,
          ),
        ],
        vector.b,
        2000,
        2,
      );
      final chain = withChange.reserve(child);
      expect(
        () => chain.returnPlan(history, ordinary.txid, 5),
        throwsFormatException,
      );
      final unconfirmed = _observed(ordinary, confirmed: false);
      expect(chain.originalPayment(unconfirmed, child.txid)!.txid, child.txid);
      expect(
        () => chain.returnPlan(unconfirmed, child.txid, 5),
        throwsFormatException,
      );
      final confirmed = _observed(ordinary, confirmed: true);
      expect(chain.returnPlan(confirmed, child.txid, 5).coins, child.coins);
    },
  );

  test(
    'Unreasonable fees and returns that would consume the payment fail closed',
    () {
      for (final rate in [-1, 0, 600, 1001]) {
        expect(
          () => held.returnPlan(history, max.txid, rate),
          throwsFormatException,
        );
      }
      final small = Plan.make(vector.a, coins, vector.b, 546, 1);
      expect(
        () => Outbox.empty.reserve(small).returnPlan(history, small.txid, 5),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'Activity separates Bitcoin return review, approval, and original payment retry',
    (t) async {
      final back = held.returnPlan(history, max.txid, 5);
      var visible = true;
      final calls = <String>[];
      Future<void> show({
        bool saved = false,
        bool observed = false,
        bool stale = false,
        bool offline = false,
        bool busy = false,
        bool refreshing = false,
        bool incomplete = false,
      }) => t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BitcoinRecovery(
                id: max.txid,
                busy: busy,
                observed: observed,
                closeReceipt: () => calls.add('close'),
                active: () => visible,
                bitcoin: BitcoinResults(
                  history: PaymentLog(tip112.height, const [], incomplete),
                  stale: stale,
                  offline: offline,
                  owner: owner.text,
                  approved: held.items,
                  retryable: {max.txid},
                  reviewOriginal: (_) => calls.add('retry'),
                  sats: false,
                  refresh: () async {},
                  refreshing: refreshing,
                ),
                returnRecord: saved ? '${back.txid}:5' : null,
                reviewReturn: (id, active) async {
                  expect(active(), isTrue);
                  expect(id, max.txid);
                  calls.add('review');
                  return BitcoinReturnQuote(id, 5, back, held.raw);
                },
                submitReturn: (quote, active) async {
                  expect(active(), isTrue);
                  expect(quote.original, max.txid);
                  expect(quote.journal, held.raw);
                  expect(quote.plan.binding, back.binding);
                  calls.add('submit');
                },
              ),
            ),
          ),
        ),
      );
      final recover = find.text('Recover funds');
      final approve = find.text('Approve Bitcoin return');
      Future<void> tap(Finder target) async {
        await t.ensureVisible(target);
        await t.tap(target);
        await t.pumpAndSettle();
      }

      for (final state in <Future<void> Function()>[
        () => show(stale: true),
        () => show(offline: true),
        () => show(incomplete: true),
        () => show(observed: true),
      ]) {
        await state();
        expect(recover, findsNothing);
      }
      await show(busy: true);
      await tap(recover);
      await show(refreshing: true);
      await tap(recover);
      expect(calls, isEmpty);
      await show();
      expect(find.text('Review same transaction'), findsOneWidget);
      await tap(recover);
      expect(calls, ['review']);
      expect(find.text(owner.text), findsOneWidget);
      expect(find.textContaining(bitcoinText(back.amount)), findsOneWidget);
      expect(find.textContaining(bitcoinText(back.fee)), findsOneWidget);
      expect(find.textContaining('may confirm first'), findsOneWidget);
      await tap(find.text('Keep waiting'));
      expect(approve, findsNothing);
      expect(calls, ['review']);
      await tap(recover);
      visible = false;
      await tap(approve);
      expect(calls, ['review', 'review']);
      visible = true;
      await tap(approve);
      expect(calls, ['review', 'review', 'submit']);
      await show(saved: true);
      expect(recover, findsNothing);
      expect(find.text('Review same transaction'), findsNothing);
      await tap(find.text('Review same return'));
      expect(calls, ['review', 'review', 'submit', 'review']);
      await show(observed: true, saved: true);
      expect(approve, findsNothing);
      expect(held.available(history), isEmpty);
    },
  );
}
