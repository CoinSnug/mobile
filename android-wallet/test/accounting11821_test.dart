// Reproducible 11.82.1 review probes. All data is synthetic. No HTTP,
// signing, submission, native authentication, actual storage or deletion.
// Test contracts express desired behavior. Failing contracts are findings.
import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_probe.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

final owner = BitcoinAddress.parse(vector.a)!;
final to = BitcoinAddress.parse(vector.b)!;
final original = history112(count: 1, pending: 0, address: owner);
final a = Plan.make(vector.a, spendable(original), vector.b, 5000, 2);
final b = Plan.make(vector.a, spendable(original), vector.b, 7000, 2);
final box = Outbox.empty.reserve(a).acknowledge(a.txid);
final cache = PaymentLog.empty
    .update(original, {})
    .submitted(a.txid, a.amount + a.fee, a.fee);

AddressHistory observed(Plan tx, {bool confirmed = true, int deposits = 1}) {
  final summary = stats112(count: deposits, pending: 0, address: owner);
  final rows = page112(
    count: deposits,
    pending: 0,
    address: owner,
    pageSize: deposits,
  );
  final input = tx.coins.single;
  final stats = summary[confirmed ? 'chain_stats' : 'mempool_stats'] as Map;
  stats['tx_count']++;
  stats['spent_txo_count']++;
  stats['spent_txo_sum'] += input.sats;
  stats['funded_txo_count']++;
  stats['funded_txo_sum'] += tx.change;
  final tip = BlockMatch(tip112.height + 1, '00000000000000000000' + 'c' * 44);
  Map<String, Object> output(int sats, BitcoinAddress addr) => {
    'value': sats,
    'scriptpubkey': addr.scriptHex,
    'scriptpubkey_address': addr.text,
  };
  rows.insert(0, {
    'txid': tx.txid,
    'fee': tx.fee,
    'vin': [
      {
        'txid': input.txid,
        'vout': input.vout,
        'prevout': output(input.sats, owner),
        'is_coinbase': false,
      },
    ],
    'vout': [output(tx.amount, to), output(tx.change, owner)],
    'status': {
      'confirmed': confirmed,
      if (confirmed) ...{
        'block_height': tip.height,
        'block_hash': tip.hash,
        'block_time': 1765000600,
      },
    },
  });
  AddressHistory? h;
  var cursorIndex = 0;
  do {
    final page = rows.skip(cursorIndex).take(25).toList();
    h = AddressHistory.reconcile(
      address: owner,
      tip: tip,
      firstStats: summary,
      secondStats: summary,
      firstPage: page,
      secondPage: page,
      previous: h,
    );
    if (h.cursor != null) {
      expect(h.cursor, page.last['txid']);
      cursorIndex += page.length;
    }
  } while (h.cursor != null);
  return h;
}

AddressHistory allPages(int count) {
  AddressHistory? h;
  do {
    h = history112(count: count, pending: 0, previous: h, address: owner);
  } while (h.cursor != null);
  return h;
}

class Simulated extends Live {
  final AddressHistory answer;
  Simulated(this.answer);
  @override
  Future<AddressHistory> sync(String address) async {
    expectSync(address, vector.a);
    return answer;
  }

  @override
  Future<NetworkFees> fees() async => NetworkFees.fromJson({'3': 2});
  @override
  Future<void> broadcast(
    String wire,
    String expected, {
    required Future<void> Function() beforeWrite,
  }) => throw StateError('Never broadcast');
  @override
  void close() {}
}

class Harness {
  Harness(this.chain, this.journal);
  final AddressHistory chain;
  String journal;
  Future<void> open(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 900);
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (call) async {
        switch (call.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'preferences':
            return 0;
          case 'readFolio':
            return [0, 0, 0];
          case 'readBalance':
            return journal.isEmpty
                ? null
                : [original.balance, 1765000000000, cache.encode()];
          case 'writeBalance':
            return true;
          case 'pending':
            return call.arguments != null
                ? journal
                : journal.isEmpty
                ? ''
                : 'pending';
          case 'replacePending':
            expectSync(call.arguments[1], journal);
            journal = call.arguments[2];
            return true;
          default:
            throw StateError(call.method);
        }
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (call) async {
        if (call.method == 'statusBTC') return 'stored';
        expectSync(call.method, 'openBTC');
        return [call.method, call.arguments, vector.fixture()];
      },
    );
    await t.pumpWidget(BitcoinApp(connect: () => Simulated(chain)));
    await t.pumpAndSettle();
    await t.tap(find.text('Unlock wallet'));
    for (int i = 0; i < 150 && find.text('Settings').evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
  }
}

Future<void> tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  test(
    'Unseen after acknowledgement with no conflict: keep one debit and reserve the previously used coin',
    () {
      final state = Outbox.decode(box.raw).reconcile(original);
      expect(state.items.keys, [a.txid]);
      expect(state.available(original), isEmpty);
      final log = PaymentLog.decode(
        cache.encode(),
      ).update(original, state.items.keys.toSet());
      expect(log.afterPendingSends(original.balance), 94716);
    },
  );
  test(
    'Same transaction progresses from mempool to confirmed: exact debit once and cleared reservation',
    () {
      final seen = observed(a, confirmed: false);
      final pending = box.reconcile(seen);
      final log = cache.update(seen, pending.items.keys.toSet());
      expect(log.afterPendingSends(seen.balance), 94716);
      final mined = observed(a);
      final next = pending.reconcile(mined);
      expect(next.raw, isEmpty);
      expect(
        log
            .update(mined, next.items.keys.toSet())
            .afterPendingSends(mined.balance),
        94716,
      );
    },
  );
  test('Another confirmed spend consumes the same output: no phantom debit', () {
    expect(a.txid, isNot(b.txid));
    expect(a.coins.single, b.coins.single);
    final chain = observed(b);
    expect(chain.balance, 92716);
    final next = Outbox.decode(box.raw).reconcile(chain);
    final held = next.items.keys.toSet();
    final log = PaymentLog.decode(cache.encode()).update(chain, held);
    final dashboard = log.afterPendingSends(chain.balance);
    final available = next.available(chain).single.sats;
    print(
      'conflict: chain=${chain.balance}, spendable=$available, dashboard=$dashboard, reservations=${held.length}',
    );
    expect(available, 92716);
    expect(
      dashboard,
      92716,
      reason:
          'A cannot remain a pending debit when B spent the original coin and confirmed.',
    );
  });
  test(
    'Proven conflict clears impossible original and its dependent child',
    () {
      final parent = observed(a, confirmed: false);
      final child = Plan.make(
        vector.a,
        box.available(parent),
        vector.b,
        1000,
        2,
      );
      final state = box.reserve(child).acknowledge(child.txid);
      final chain = observed(b);
      final next = Outbox.decode(state.raw).reconcile(chain);
      print('conflict with child: remaining reservations=${next.items.length}');
      expect(
        next.items,
        isEmpty,
        reason: 'Neither transaction can confirm on the observed chain.',
      );
    },
  );
  for (final count in [500, 501]) {
    test(
      'All $count confirmed deposits can be independently accounted for before a spend',
      () {
        final h = allPages(count);
        expect(h.balance, count * 100000);
        expect(h.cursor, isNull);
        print(
          'history: confirmed=${h.confirmedCount}, loaded=${h.entries.length}, tip=${h.tip.height}, balance=${h.balance}, truncated=${PaymentLog.empty.update(h, {}).incomplete}',
        );
        final inputs = Outbox.empty.available(h);
        expect(inputs.length, count);
        expect(Plan.make(vector.a, inputs, vector.b, 5000, 2).amount, 5000);
      },
    );
  }
  for (final deposits in [499, 500]) {
    test(
      'A single confirmed outgoing payment after $deposits deposits must leave the change usable',
      () {
        final before = allPages(deposits);
        final p = Plan.make(
          vector.a,
          Outbox.empty.available(before),
          vector.b,
          5000,
          2,
        );
        final journal = Outbox.empty.reserve(p).acknowledge(p.txid);
        final h = observed(p, deposits: deposits);
        final next = journal.reconcile(h);
        final log = PaymentLog.empty
            .update(before, {})
            .submitted(p.txid, p.amount + p.fee, p.fee)
            .update(h, next.items.keys.toSet());
        expect(next.items, isEmpty);
        expect(log.afterPendingSends(h.balance), deposits * 100000 - 5284);
        expect(h.confirmedCount, deposits + 1);
        final last = log.entries.firstWhere(
          (v) => v.txid == before.entries.last.txid,
        );
        print(
          'crossing: before=$deposits, confirmed=${h.confirmedCount}, loaded=${h.entries.length}, old receipt marked unknown=${last.missing}, remaining=${h.balance}, reservations=${next.items.length}',
        );
        expect(
          next.available(h).any((c) => c.txid == p.txid && c.sats == 94716),
          isTrue,
        );
      },
    );
  }
  for (final kind in ['original', 'missing', 'conflict']) {
    testWidgets('Wallet and deletion entry after $kind', (t) async {
      final h = Harness(switch (kind) {
        'original' => observed(a),
        'conflict' => observed(b),
        _ => original,
      }, box.raw);
      await h.open(t);
      final amounts = find.byWidgetPredicate(
        (w) => w is Text && (w.textSpan?.toPlainText() ?? '').endsWith(' BTC'),
      );
      final rendered = t
          .widgetList<Text>(amounts)
          .map((w) => w.textSpan!.toPlainText())
          .toList();
      if (kind == 'conflict') {
        await tap(t, 'Send');
        expect(find.text('Available · 0.00092716 BTC'), findsOneWidget);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
      }
      await tap(t, 'Settings');
      await tap(t, 'Delete wallet');
      final blocked = find
          .textContaining('pending payment to confirm before deleting')
          .evaluate()
          .isNotEmpty;
      final reachedWarning = find.text('Delete wallet?').evaluate().isNotEmpty;
      print(
        'UI $kind: dashboard=$rendered, reservations=${Outbox.decode(h.journal).items.length}, blocked=$blocked, entered warning=$reachedWarning',
      );
      await t.pumpWidget(const SizedBox.shrink());
      expect(blocked, kind == 'missing');
      expect(reachedWarning, kind != 'missing');
    });
  }
  testWidgets(
    '501st deposit must not permanently strand a positive wallet balance',
    (t) async {
      final h = Harness(allPages(501), '');
      await h.open(t);
      expect(find.text('0.501 BTC'), findsOneWidget);
      final paused = find
          .text('History incomplete. Spending paused.')
          .evaluate()
          .isNotEmpty;
      await tap(t, 'Send');
      final blocked = find
          .text('Sending requires a complete payment history.')
          .evaluate()
          .isNotEmpty;
      print(
        'UI 501: balance=0.501 BTC, dashboard paused=$paused, send blocked=$blocked',
      );
      await t.pumpWidget(const SizedBox.shrink());
      expect(
        paused || blocked,
        isFalse,
        reason:
            'Complete independently validated data should remain obtainable, never bypass spend checks.',
      );
    },
  );
}
