import 'dart:convert';

import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:flutter_test/flutter_test.dart';
import 'accounting11821_test.dart' as cases;
import 'fixtures112.dart';

void main() {
  test(
    'Only the exact accepted journal row can restore an offline pending debit',
    () {
      final plan = cases.a;
      final id = plan.txid;
      final accepted = cases.box.items;
      final raw = cases.cache.encode();
      final saved = PaymentLog.decode(raw);
      final attempt = Outbox.empty.reserve(plan);
      expect(saved.entries.first.acknowledged, isFalse);
      expect(
        saved.restorePending(attempt.items).entries.first.acknowledged,
        isFalse,
      );
      final restored = saved.restorePending(accepted).restorePending(accepted);
      expect(restored.entries.first.acknowledged, isTrue);
      expect(restored.encode(), raw);
      expect(restored.afterPendingSends(100000), 94716);
      final repaired = PaymentLog.empty.restorePending(accepted);
      expect(repaired.entries.single.acknowledged, isTrue);
      expect(repaired.afterPendingSends(100000), 94716);
      for (final tx in [
        saved.entries.first.archived(),
        Payment(id, -5284, 283, null, null, false),
        Payment(id, -5285, 284, null, null, false),
        Payment(id, 5284, 284, null, null, false),
        Payment(id, -5284, 284, 950000, 1790000000, false),
      ]) {
        final check = PaymentLog(saved.tip, [
          tx,
        ], false).restorePending(accepted);
        expect(check.entries.single, same(tx));
        expect(check.entries.single.acknowledged, isFalse);
      }
    },
  );

  test(
    'A competing mempool spend shadows the old debit only until it leaves',
    () {
      final box = Outbox.decode(cases.box.raw);
      final ids = box.items.keys.toSet();
      final rival = cases.observed(cases.b, confirmed: false);
      for (final initial in [cases.cache, PaymentLog.empty]) {
        final live = initial.update(rival, ids, pending: box.items);
        expect(live.afterPendingSends(rival.balance), 92716);
        expect(
          live.entries.singleWhere((p) => p.txid == cases.a.txid).missing,
          isTrue,
        );
        expect(box.reconcile(rival).raw, box.raw);
        final recovered = PaymentLog.decode(
          live.encode(),
        ).update(cases.original, ids, pending: box.items);
        expect(recovered.afterPendingSends(cases.original.balance), 94716);
        expect(recovered.entries.first.txid, cases.a.txid);
        expect(recovered.entries.first.missing, isFalse);
        expect(
          recovered.entries.singleWhere((p) => p.txid == cases.b.txid).missing,
          isTrue,
        );
      }
    },
  );
  test(
    'A reorg can restore the original without trusting unverified change',
    () {
      final mined = cases.observed(cases.b);
      final resolved = Outbox.decode(cases.box.raw).reconcile(mined);
      expect(resolved.items, isEmpty);
      final log = cases.cache.update(mined, {}, pending: resolved.items);
      expect(log.afterPendingSends(mined.balance), 92716);
      final pending = cases.observed(cases.a, confirmed: false);
      final reopened = PaymentLog.decode(log.encode()).update(pending, {});
      expect(reopened.afterPendingSends(pending.balance), 94716);
      expect(resolved.available(pending), isEmpty);
      final originalConfirmed = cases.observed(cases.a);
      final corrected = reopened.update(originalConfirmed, {});
      expect(corrected.afterPendingSends(originalConfirmed.balance), 94716);
      expect(resolved.available(originalConfirmed).single.sats, 94716);
    },
  );
  test('Display cache preserves pending rows and never trims live history', () {
    final entries = [
      for (var i = 1; i <= 21000; i++)
        Payment(
          i.toRadixString(16).padLeft(64, '0'),
          1000,
          100,
          950000,
          1765000000,
          false,
        ),
      Payment('a' * 64, -5100, 100, null, null, false),
      Payment('b' * 64, 12000, 300, null, null, false),
      Payment('c' * 64, -2500, 125, null, null, false),
      Payment('d' * 64, -5600, 100, null, null, false, true),
    ];
    final live = PaymentLog(950000, entries, false, {'d' * 64});
    final bytes = live.encode();
    expect(utf8.encode(bytes).length, lessThanOrEqualTo(2000000));
    final saved = PaymentLog.decode(bytes);
    expect(saved.entries.length, lessThan(entries.length));
    expect(saved.incomplete, isTrue);
    expect(saved.entries.take(3).map((p) => p.txid), [
      'a' * 64,
      'b' * 64,
      'c' * 64,
    ]);
    expect(saved.entries[3].txid, 'd' * 64);
    expect(saved.entries[3].missing, isTrue);
    expect(saved.entries[4].txid, entries.first.txid);
    expect(saved.afterPendingSends(20000), 12400);
    expect(live.incomplete, isFalse);
    expect(live.entries, hasLength(21004));
    expect(live.afterPendingSends(20000), 12400);
  });
  test(
    'Only active sends reduce the display, independently of pending receipts',
    () {
      PaymentLog log = PaymentLog(950000, [
        Payment('a' * 64, -5100, 100, null, null, false),
        Payment('b' * 64, 12000, 300, null, null, false),
        Payment('c' * 64, -2000, 200, null, null, false, true),
        Payment('d' * 64, -5000, 300, 949999, 1765000000, false),
        Payment('e' * 64, -2500, 125, null, null, false),
      ], false);
      expect(log.afterPendingSends(20000), 12400);
      expect(log.afterPendingSends(100), 0);
      log = PaymentLog.decode(log.encode()).submitted('a' * 64, 5100, 100);
      expect(log.afterPendingSends(20000), 12400);
      expect(log.entries, hasLength(5));
      expect(log.afterPendingSends(0), 0);
    },
  );
  test(
    'A submission retained through stale updates becomes confirmed once',
    () {
      final a = history112(count: 1, pending: 0);
      final b = history112(count: 2, pending: 0);
      final id = b.entries.last.txid;
      final log = PaymentLog.empty
          .update(a, const <String>{})
          .submitted(id, 5050, 50);
      expect(log.afterPendingSends(a.balance), 94950);
      final persisted = PaymentLog.decode(
        log.encode(),
      ).update(a, {id}).update(a, {id});
      expect(persisted.afterPendingSends(a.balance), 94950);
      expect(persisted.update(b, {id}).afterPendingSends(b.balance), b.balance);
      expect(
        log.update(a, const <String>{}).afterPendingSends(a.balance),
        100000,
      );
    },
  );

  test(
    'A local payment persists through stale responses, then merges by ID',
    () {
      final a = history112(count: 1, pending: 0),
          b = history112(count: 2, pending: 0);
      final id = b.entries.last.txid;
      final local = PaymentLog.empty
          .update(a, const <String>{})
          .submitted(id, 5050, 50);
      final restored = PaymentLog.decode(local.encode()).update(a, {id});
      expect(restored.entries.first.delta, -5050);
      expect(restored.entries.first.height, isNull);
      final result = restored.update(b, {id});
      expect(result.entries.length, 2);
      expect(result.entries.last.height, isNotNull);
      expect(result.entries.last.missing, isFalse);
    },
  );
  test('Withdrawn observations stay visible without claiming confirmation', () {
    final a = history112(count: 2, pending: 0),
        b = history112(count: 1, pending: 0);
    final log = PaymentLog.empty
        .update(a, const <String>{})
        .update(b, const <String>{});
    expect(PaymentLog.decode(log.encode()).entries.last.missing, isTrue);
    expect(log.update(a, const <String>{}).entries.last.missing, isFalse);
  });
  test('Invalid or duplicate saved rows fail closed', () {
    final e = PaymentLog.empty
        .update(history112(), const <String>{})
        .entries
        .first;
    expect(
      () => PaymentLog.decode(PaymentLog(900000, [e, e], false).encode()),
      throwsFormatException,
    );
    expect(() => PaymentLog.decode('[1,false,[]]'), throwsFormatException);
  });
}
