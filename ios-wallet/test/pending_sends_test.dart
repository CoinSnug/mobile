import 'dart:convert';

import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/pending_notice.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'accounting11821_test.dart' show observed;
import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

void main() {
  final owner = BitcoinAddress.parse(vector.a)!;
  final h = history112(address: owner, pending: 0);
  final coins = spendable(h);
  final one = Plan.make(vector.a, [coins.first], vector.b, 5000, 2);
  final two = Plan.make(vector.a, [coins.last], vector.b, 7500, 3);
  final book = Outbox.empty.reserve(one).acknowledge(one.txid).reserve(two);
  final replacement = Plan.make(vector.a, [coins.first], vector.b, 7000, 2);
  test('A confirmed competitor clears only its own chain, in any order', () {
    Coin change(Plan p) =>
        (txid: p.txid, vout: 1, sats: p.change, script: owner.scriptHex);
    final child = Plan.make(vector.a, [change(one)], vector.b, 2000, 2);
    final grandchild = Plan.make(vector.a, [change(child)], vector.b, 3000, 2);
    final before = Outbox.empty
        .reserve(grandchild)
        .reserve(child)
        .acknowledge(child.txid)
        .reserve(two)
        .reserve(one)
        .acknowledge(one.txid);
    final live = observed(replacement, deposits: 2);
    final next = Outbox.decode(before.raw).reconcile(live);
    expect(next.items.keys, [two.txid]);
    expect(next.items[two.txid]!.accepted, isFalse);
    expect(next.available(live), [change(replacement)]);
    expect(Outbox.decode(next.raw).reconcile(live).raw, next.raw);
    expect(() => next.available(live, retry: one.txid), throwsFormatException);
  });
  test('Missing and unconfirmed rivals never clear a reservation', () {
    final competitor = observed(replacement, confirmed: false, deposits: 2);
    final kept = Outbox.decode(book.raw).reconcile(competitor);
    expect(kept.raw, book.raw);
    expect(kept.available(competitor), isEmpty);
    expect(kept.reconcile(h).raw, book.raw);
    final old = Outbox.decode(one.txid, legacyRate: 2);
    expect(old.reconcile(observed(replacement)).raw, old.raw);
  });
  test('A partial page with a rival is insufficient proof for release', () {
    final stats = stats112(address: owner, count: 26, pending: 0);
    final rows = page112(address: owner, count: 26, pending: 0);
    final rival = Plan.make(vector.a, [coins.last], vector.b, 6500, 2);
    final input = coins.last;
    expect(rows[1]['txid'], input.txid);
    final ownOutput = rows[1]['vout'][0] as Map<String, dynamic>;
    final chain = stats['chain_stats'] as Map;
    chain['spent_txo_count'] = 1;
    chain['spent_txo_sum'] = input.sats;
    chain['funded_txo_sum'] += rival.change - input.sats;
    rows[0] = {
      'txid': rival.txid,
      'status': rows.first['status'],
      'fee': rival.fee,
      'vin': [
        {
          'txid': input.txid,
          'vout': input.vout,
          'prevout': ownOutput,
          'is_coinbase': false,
        },
      ],
      'vout': [
        {
          'value': rival.amount,
          'scriptpubkey': BitcoinAddress.parse(vector.b)!.scriptHex,
        },
        {...ownOutput, 'value': rival.change},
      ],
    };
    final partial = AddressHistory.reconcile(
      address: owner,
      tip: tip112,
      firstStats: stats,
      secondStats: stats,
      firstPage: rows,
      secondPage: rows,
    );
    expect(partial.cursor, isNotNull);
    expect(book.reconcile(partial).raw, book.raw);
    final matching = Outbox.empty.prepare(rival).dispatch;
    expect(matching.reconcile(partial).raw, matching.raw);
  });
  test('An unexpected amount for the same outpoint fails closed', () {
    final entries = jsonDecode(book.raw) as List;
    final first = entries.first as List;
    final input = first[2] as Map;
    input[input.keys.single]++;
    first[5]++;
    final mismatch = Outbox.decode(jsonEncode(entries));
    expect(
      () => mismatch.reconcile(observed(replacement)),
      throwsFormatException,
    );
  });
  test(
    'Restore individual reservations, fees and outcomes without signed data',
    () {
      final loaded = Outbox.decode(book.raw);
      expect(loaded.items.keys, [one.txid, two.txid]);
      expect(loaded.items[one.txid]!.accepted, isTrue);
      expect(loaded.items[two.txid]!.accepted, isFalse);
      expect(loaded.items[two.txid]!.rate, 3);
      expect(loaded.items[two.txid]!.total, two.amount + two.fee);
      expect(loaded.available(h), isEmpty);
      expect(loaded.items[one.txid]!.recipient, one.recipient);
      expect(loaded.items[two.txid]!.recipient, two.recipient);
      for (final x in [one.raw, vector.a, two.raw]) {
        expect(loaded.raw, isNot(contains(x)));
      }
      expect(loaded.available(h, retry: one.txid), one.coins);
      expect(loaded.available(h, retry: two.txid), two.coins);
      expect(loaded.reserve(two, retry: two.txid).raw, loaded.raw);
      expect(() => loaded.reserve(one, retry: two.txid), throwsFormatException);
      expect(() => loaded.reserve(two), throwsFormatException);
      expect(
        () => loaded.reserve(
          Plan.make(vector.a, [coins.last], vector.b, 3000, 2),
        ),
        throwsFormatException,
      );
      expect(() => loaded.acknowledge('a' * 64), throwsFormatException);
    },
  );
  test(
    'Missing amounts, duplicate IDs and overlapping input locks never load',
    () {
      final rows = jsonDecode(book.raw) as List;
      String row(int i, Object? value) {
        final copy = List<dynamic>.from(rows.first as List);
        copy[i] = value;
        return jsonEncode([copy]);
      }

      for (final broken in [
        '[',
        '[]',
        '0' * 64,
        'A' * 64,
        'x' * 524289,
        row(0, '123'),
        row(1, 0),
        row(1, 1001),
        row(2, {}),
        row(3, one.amount),
        row(5, -1),
        row(6, null),
        row(2, {'bad:1': 100000}),
        jsonEncode([rows.first, rows.first]),
        jsonEncode([
          rows.first,
          [two.txid, ...(rows.first as List).skip(1)],
        ]),
      ]) {
        expect(() => Outbox.decode(broken), throwsFormatException);
      }
    },
  );
  test(
    'A pre-upgrade payment with no known inputs allows only its own retry until seen',
    () {
      final old = Outbox.decode(one.txid, legacyRate: 2);
      expect(old.reconcile(h).raw, one.txid);
      expect(() => old.available(h), throwsFormatException);
      expect(() => old.reserve(two), throwsFormatException);
      expect(() => old.reserve(two, retry: one.txid), throwsFormatException);
      expect(old.available(h, retry: one.txid), coins);
      final updated = old.reserve(one, retry: one.txid);
      expect(updated.available(h), [coins.last]);
      expect(Outbox.decode(updated.raw).items[one.txid]!.legacy, isFalse);
    },
  );
  test(
    'Prefer independent inputs when the fee is the same and use verified change if needed',
    () {
      final box = Outbox.empty.reserve(one).acknowledge(one.txid);
      final change = (
        txid: one.txid,
        vout: 1,
        sats: one.change,
        script: owner.scriptHex,
      );
      final independent = (
        txid: coins.last.txid,
        vout: 0,
        sats: 60000,
        script: owner.scriptHex,
      );
      final available = [change, independent];
      expect(box.payment(vector.a, available, vector.b, 10000, 2).coins, [
        independent,
      ]);
      expect(box.payment(vector.a, available, vector.b, 80000, 2).coins, [
        change,
      ]);
      expect(
        box.payment(vector.a, available, vector.b, 120000, 2).coins,
        hasLength(2),
      );
    },
  );
  test('A pending receipt neither funds nor blocks another payment', () {
    final incoming = history112(address: owner, pending: 1);
    expect(Outbox.empty.available(incoming), coins);
    expect(Outbox.empty.reserve(one).available(incoming), [coins.last]);
    expect(book.available(incoming), isEmpty);
    expect(
      Outbox.empty.available(history112(address: owner, pending: 1, count: 0)),
      isEmpty,
    );
    expect(
      () => Outbox.empty.available(history112(address: owner, pending: 51)),
      throwsFormatException,
    );
    expect(
      () => Outbox.empty.available(history112(address: owner, count: 26)),
      throwsFormatException,
    );
  });

  final firstAttempt = DateTime.utc(2026, 12, 1, 17, 30);
  final attempt = Outbox.empty.prepare(one, now: firstAttempt);
  test(
    'First attempt survives restart, acknowledgement, absence and retry',
    () {
      final staged = Outbox.decode(attempt.staged.raw);
      expect(staged.beforeDispatch!.raw, isEmpty);
      final sent = Outbox.decode(attempt.dispatch.raw);
      final retry = sent.reserve(one, retry: one.txid);
      final acknowledged = retry.acknowledge(one.txid);
      final pending = acknowledged.reconcile(
        observed(one, confirmed: false, deposits: 2),
      );
      for (final step in [staged, sent, retry, acknowledged, pending]) {
        final row = Outbox.decode(step.raw).items[one.txid]!;
        expect(row.firstAttemptAt!.toUtc(), firstAttempt);
        expect(row.recipient, one.recipient);
      }
      final disappeared = Outbox.decode(pending.raw).reconcile(h);
      expect(
        disappeared.items[one.txid]!.firstAttemptAt!.toUtc(),
        firstAttempt,
      );
      expect(disappeared.available(h), [coins.last]);
      expect(disappeared.originalPayment(h, one.txid)!.binding, one.binding);
      expect(
        () => disappeared.reserve(replacement, retry: one.txid),
        throwsFormatException,
      );
      expect(disappeared.reconcile(observed(one, deposits: 2)).raw, isEmpty);
      expect(
        disappeared.reconcile(observed(replacement, deposits: 2)).raw,
        isEmpty,
      );
    },
  );

  test('Untimed legacy records stay byte-exact in mixed journals', () {
    final row = PendingSend.plan(one).data();
    for (final width in [7, 8]) {
      final old = jsonEncode([row.take(width).toList()]);
      final prior = Outbox.decode(old);
      expect(prior.raw, old);
      expect(prior.items[one.txid]!.firstAttemptAt, isNull);
      final batch = prior.prepare(two, now: firstAttempt);
      expect(Outbox.decode(batch.staged.raw).beforeDispatch!.raw, old);
      final next = Outbox.decode(batch.dispatch.raw);
      expect(next.available(h), isEmpty);
      expect(next.items[one.txid]!.firstAttemptAt, isNull);
      expect(next.items[two.txid]!.firstAttemptAt!.toUtc(), firstAttempt);
      final retry = next.reserve(one, retry: one.txid);
      expect(retry.items[one.txid]!.firstAttemptAt, isNull);
      expect(retry.items[two.txid]!.firstAttemptAt!.toUtc(), firstAttempt);
    }
  });

  test('Reject malformed times without silently removing a reservation', () {
    final row = PendingSend.plan(one).data();
    for (final time in <Object?>[
      null,
      true,
      '1800000000000',
      1800000000000.0,
      0,
      -1,
      1231006504999,
      253402300800000,
    ]) {
      expect(
        () => Outbox.decode(
          jsonEncode([
            [...row, time],
          ]),
        ),
        throwsFormatException,
      );
    }
    final ms = firstAttempt.millisecondsSinceEpoch;
    for (final broken in [
      [...row.take(7), null, ms],
      [...row, ms, ms],
    ]) {
      expect(() => Outbox.decode(jsonEncode([broken])), throwsFormatException);
    }
    expect(Outbox.decode(attempt.dispatch.raw).available(h), [coins.last]);
  });

  Widget notice(Outbox sent, AddressHistory? history, DateTime now) {
    return MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: PendingNotice(outbox: sent, history: history, now: now),
        ),
      ),
    );
  }

  testWidgets(
    'Pending details preserve the wallet scroll position when rebuilt',
    (t) async {
      final bucket = PageStorageBucket();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      final sent = Outbox.decode(attempt.dispatch.raw).reconcile(h);
      Widget wallet(bool show) => MaterialApp(
        home: Scaffold(
          body: PageStorage(
            bucket: bucket,
            child: SingleChildScrollView(
              key: const PageStorageKey<String>('wallet-scroll'),
              controller: controller,
              child: Column(
                children: [
                  const SizedBox(height: 200),
                  if (show)
                    PendingNotice(outbox: sent, history: h, now: firstAttempt),
                  const SizedBox(height: 900),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpWidget(wallet(false));
      controller.jumpTo(180);
      await t.pumpAndSettle();
      await t.pumpWidget(wallet(true));
      expect(t.takeException(), isNull);
      await t.tap(find.text('Payment status uncertain'));
      await t.pumpAndSettle();
      expect(find.textContaining('may still confirm'), findsOneWidget);
      await t.pumpWidget(wallet(false));
      await t.pumpWidget(wallet(true));
      await t.pumpAndSettle();
      expect(controller.offset, 180);
      expect(find.textContaining('may still confirm'), findsOneWidget);
      expect(sent.raw, attempt.dispatch.raw);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Long missing send offers guidance without releasing funds', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 600);
    addTearDown(t.view.reset);
    final later = firstAttempt.add(const Duration(days: 30));
    final sent = Outbox.decode(attempt.dispatch.raw).reconcile(h);
    await t.pumpWidget(notice(sent, h, later));
    expect(find.text('First attempt 30 days ago'), findsOneWidget);
    expect(find.text('Check the original before sending the same payment again.'), findsOneWidget);
    await t.tap(find.text('Payment status uncertain'));
    await t.pumpAndSettle();
    expect(find.textContaining('may still confirm'), findsOneWidget);
    expect(
      find.textContaining('only the original transaction'),
      findsOneWidget,
    );
    expect(find.textContaining('Help and support'), findsOneWidget);
    expect(t.takeException(), isNull);
    expect(sent.raw, attempt.dispatch.raw);
    expect(sent.available(h), [coins.last]);
    await t.pumpWidget(notice(Outbox.empty, h, later));
    expect(find.byType(ExpansionTile), findsNothing);
  });

  testWidgets('No artificial clock for upgraded rows or future timestamps', (
    t,
  ) async {
    await t.pumpWidget(notice(Outbox.empty.reserve(one), null, firstAttempt));
    expect(find.text('First attempt time unavailable'), findsOneWidget);
    expect(find.text('Waiting for a network check'), findsOneWidget);
    final earlier = firstAttempt.subtract(const Duration(days: 1));
    await t.pumpWidget(notice(attempt.dispatch, h, earlier));
    expect(find.text('Check your phone’s clock'), findsOneWidget);
    expect(attempt.dispatch.available(h), [coins.last]);
    final mixed = Outbox.empty.reserve(two).prepare(one, now: firstAttempt);
    await t.pumpWidget(notice(mixed.dispatch, null, firstAttempt));
    expect(find.text('2 sends · View attempt times'), findsOneWidget);
    expect(find.text('Check the original before sending the same payment again.'), findsOneWidget);
    await t.tap(find.text('Waiting for a network check'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('First attempt time unavailable'),
      findsOneWidget,
    );
    expect(find.textContaining('less than a minute ago'), findsOneWidget);
  });

  testWidgets('Observed payments distinguish normal and prolonged waits', (
    t,
  ) async {
    final live = observed(one, confirmed: false, deposits: 2);
    final seen = attempt.dispatch.reconcile(live);
    await t.pumpWidget(notice(seen, live, firstAttempt));
    expect(find.text('Funds reserved'), findsOneWidget);
    final later = firstAttempt.add(const Duration(hours: 24));
    await t.pumpWidget(notice(seen, live, later));
    expect(find.text('First attempt 1 day ago'), findsOneWidget);
    expect(find.text('Still waiting for confirmation'), findsOneWidget);
    await t.pumpWidget(notice(seen, null, later));
    expect(find.text('Waiting for a network check'), findsOneWidget);
    expect(find.text('Payment status uncertain'), findsNothing);
  });
}
