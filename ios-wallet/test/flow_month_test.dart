import 'package:coinsnug_btc/flow_month.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 22, 8, 0);
final _dec = DateTime(2026, 12);
final _nov = DateTime(2026, 11);
const _tip = 950000;
Payment _payment(
  String id,
  int change,
  DateTime? date, {
  int fee = 284,
  bool coinbase = false,
  int? height,
}) => Payment(
  id * 64,
  change,
  fee,
  date == null ? null : height ?? _tip,
  date == null ? null : date.millisecondsSinceEpoch ~/ 1000,
  coinbase,
);

PaymentLog _log(List<Payment> entries, {bool incomplete = false}) =>
    PaymentLog(_tip, entries, incomplete);
void main() {
  final pending = _payment('a', -164000, null);
  final invoice = _payment('b', 750000, DateTime(2026, 12, 21));
  final savings = _payment('c', 1900000, DateTime(2026, 12, 16));
  final gift = _payment('d', -120000, DateTime(2026, 12, 12));
  final expense = _payment('e', -130000, DateTime(2026, 12, 8));
  final deposit = _payment('f', 250000, DateTime(2026, 12, 4));
  final prior = _payment('1', -420000, DateTime(2026, 11, 29));
  final log = _log([pending, invoice, savings, gift, expense, deposit, prior]);

  test('Flow monthly totals use signed confirmed changes exactly once', () {
    final result = FlowMonth(log, _dec, _now);
    expect(result.received, 2900000);
    expect(result.sent, 250000);
    expect(result.net, 2650000);
    expect(result.daily, {
      4: 250000,
      8: -130000,
      12: -120000,
      16: 1900000,
      21: 750000,
    });
    expect(result.lastDay, 22);
    expect(result.rows, [pending, invoice, savings, gift, expense, deposit]);
    expect(result.partial, isFalse);
    expect(result.rows.clear, throwsUnsupportedError);
    expect(result.daily.clear, throwsUnsupportedError);
    expect(log.entries.first, same(pending));
    expect(log.afterPendingSends(2650000), 2486000);
  });

  test('Search preserves valid saved confirmations and rejects dubious rows', () {
    final missing = savings.archived();
    final saved = _log([pending, invoice, missing, gift]);
    expect(FlowMonth.search(saved, 'Confirmed', stale: true), [invoice, gift]);
    expect(FlowMonth.search(saved, 'Received', stale: true), [invoice]);
    expect(FlowMonth.search(saved, 'Sent', stale: true), [gift]);
    expect(FlowMonth.search(saved, 'Pending', stale: true), isEmpty);
    expect(FlowMonth.search(saved, 'Status unknown', stale: true), [
      pending,
      missing,
    ]);
    expect(FlowMonth.search(saved, '750000 sat', stale: true), [invoice]);
    expect(FlowMonth.search(saved, 'Confirmed'), [invoice, gift]);
    expect(FlowMonth.search(saved, 'Pending'), [pending]);
    for (final row in [
      invoice.archived(),
      pending.archived(),
      Payment(invoice.txid, 750000, 0, _tip + 1, invoice.timestamp, false),
      Payment(invoice.txid, 750000, 0, 0, invoice.timestamp, false),
      Payment(invoice.txid, 750000, 0, _tip, null, false),
      Payment(invoice.txid, 750000, 0, _tip, 0, false),
      Payment(invoice.txid, 750000, 0, _tip, 0x100000000, false),
      Payment(invoice.txid, 750000, 0, null, invoice.timestamp, false),
    ]) {
      for (final stale in [true, false]) {
        expect(
          FlowMonth.statusOf(row, _tip, stale: stale),
          PaymentStatus.unknown,
        );
      }
    }
  });

  test('A pending debit enters the chart once, only when confirmed', () {
    final paid = _payment('a', -164000, DateTime(2026, 12, 22, 7, 55));
    final fresh = _log([paid, ...log.entries.skip(1)]);
    final confirmed = FlowMonth(fresh, _dec, _now);
    expect(confirmed.net, 2486000);
    expect(confirmed.daily[22], -164000);
    expect(FlowMonth(fresh, _dec, _now).net, 2486000);
    expect(FlowMonth(log, _dec, _now).net, 2650000);
    final reorg = FlowMonth(
      _log([paid.archived(), ...log.entries.skip(1)]),
      _dec,
      _now,
    );
    expect(reorg.partial, isTrue);
    expect(reorg.net, 2650000);
    expect(reorg.daily.containsKey(22), isFalse);
  });

  test(
    'Months descend across years, without gaps and without dating pending items',
    () {
      final old = _payment('2', 700, DateTime(2025, 11, 25));
      final l = _log([prior, invoice, old, pending, deposit]);
      final jan = DateTime(2027, 1, 26);
      expect(FlowMonth.choices(l, jan), [_dec, _nov, DateTime(2025, 11)]);
      final nov = FlowMonth(l, _nov, jan);
      expect(nov.rows, [prior]);
      expect(nov.lastDay, 30);
      expect(nov.net, -420000);
      final dec = FlowMonth(l, _dec, jan);
      expect(dec.rows, [invoice, pending, deposit]);
      expect(dec.lastDay, 31);
      expect(FlowMonth(l, jan, jan).rows, isEmpty);
      expect(FlowMonth.label(_dec), 'December 2026');
      expect(FlowMonth.abbreviation(_nov), 'Nov');
    },
  );

  test('Local month boundaries and leap day follow receipt dates', () {
    final month = DateTime(2024, 2);
    final atMidnight = DateTime(2024, 3, 1);
    final before = _payment('2', 1, DateTime(2024, 2, 29, 23, 59, 59));
    final after = _payment('3', -1, atMidnight);
    final l = _log([after, before]);
    expect(FlowMonth.choices(l, _now), [atMidnight, month]);
    expect(FlowMonth(l, month, _now).daily, {29: 1});
    expect(FlowMonth(l, month, _now).lastDay, 29);
    expect(FlowMonth(l, atMidnight, atMidnight).daily, {1: -1});
    expect(FlowMonth(l, atMidnight, atMidnight).lastDay, 1);
    final ahead = FlowMonth(l, month, DateTime(2024, 2, 28));
    expect(ahead.lastDay, 29);
  });

  test(
    'Same-day deposits, mining rewards and spending keep exact satoshis',
    () {
      final date = DateTime(2026, 12, 4, 18);
      final l = _log([
        _payment('2', -2099999999999999, date),
        _payment('3', 2100000000000000, date, coinbase: true),
        _payment('4', -1, date),
        _payment('5', 0, DateTime(2026, 12, 6)),
      ]);
      final m = FlowMonth(l, _dec, _now);
      expect(m.received, 2100000000000000);
      expect(m.sent, m.received);
      expect(m.net, 0);
      expect(m.daily, {4: 0, 6: 0});
      expect(FlowMonth.search(l, 'mining reward'), [l.entries[1]]);
      expect(FlowMonth.search(l, 'no net change'), [l.entries.last]);
      expect(FlowMonth.search(l, '−20,999,999.99999999 BTC'), [
        l.entries.first,
      ]);
    },
  );

  test('Empty and undated-only views have no invented daily activity', () {
    final missing = pending.archived();
    final l = _log([pending, missing]);
    expect(FlowMonth.choices(l, _now), [_dec]);
    final m = FlowMonth(l, _dec, _now);
    expect(m.daily, isEmpty);
    expect(m.net, 0);
    expect(m.rows, [pending, missing]);
    expect(m.partial, isTrue);
    expect(FlowMonth.choices(PaymentLog.empty, _now), [_dec]);
    expect(FlowMonth(PaymentLog.empty, _dec, _now).rows, isEmpty);
    expect(FlowMonth.search(l, 'Pending'), [pending]);
    expect(FlowMonth.search(l, 'Status unknown'), [missing]);
  });

  test(
    'Incomplete and archived history stays readable without false totals',
    () {
      final lost = prior.archived();
      final l = _log([lost, invoice], incomplete: true);
      expect(FlowMonth.choices(l, _now), [_dec, _nov]);
      final n = FlowMonth(l, _nov, _now);
      expect(n.rows, [lost]);
      expect(n.daily, isEmpty);
      expect(n.net, 0);
      expect(n.partial, isTrue);
      final d = FlowMonth(l, _dec, _now);
      expect(d.partial, isTrue);
      expect(d.net, invoice.delta);
      expect(FlowMonth.search(l, 'Confirmed'), [invoice]);
      expect(FlowMonth.search(l, 'status unknown'), [lost]);
    },
  );

  test(
    'Inconsistent heights or missing block times cannot contribute to totals',
    () {
      final l = _log([
        _payment('2', 5000, _dec, height: _tip + 1),
        Payment('3' * 64, 200, 10, _tip, null, false),
        invoice,
      ]);
      final d = FlowMonth(l, _dec, _now);
      expect(d.partial, isTrue);
      expect(d.rows, l.entries);
      expect(d.daily, {21: 750000});
      expect(d.net, invoice.delta);
      expect(FlowMonth.search(l, 'Confirmed'), [invoice]);
    },
  );

  test(
    'Search understands amounts, direction and units with no floating point conversion',
    () {
      expect(FlowMonth.search(log, '0.007'), [invoice]);
      expect(FlowMonth.search(log, '  +0.00750000 BTC  '), [invoice]);
      expect(FlowMonth.search(log, '−0.00164 BTC'), [pending]);
      expect(FlowMonth.search(log, '-0.00164'), [pending]);
      expect(FlowMonth.search(log, '+0.00164 BTC'), isEmpty);
      expect(FlowMonth.search(log, '1,900,000 sats'), [savings]);
      expect(FlowMonth.search(log, '−420,000 sat'), [prior]);
      expect(FlowMonth.search(log, '164000sat'), [pending]);
      expect(FlowMonth.search(log, '.019 btc'), [savings]);
      expect(FlowMonth.search(log, '7500 sats'), isEmpty);
      expect(FlowMonth.search(log, '-12'), [gift]);
      expect(FlowMonth.search(log, 'Sent pending'), [pending]);
      expect(FlowMonth.search(log, 'received'), [invoice, savings, deposit]);
    },
  );

  test(
    'Search is wallet-wide, ordered and case-insensitive for dates, IDs and labels',
    () {
      final notes = {invoice.txid: 'Invoice #42', prior.txid: 'Invoice #35'};
      expect(FlowMonth.search(log, '   '), log.entries);
      expect(FlowMonth.search(log, ' BBBBB '), [invoice]);
      expect(FlowMonth.search(log, prior.txid), [prior]);
      expect(FlowMonth.search(log, 'invoice', labels: notes), [invoice, prior]);
      expect(FlowMonth.search(log, 'invoice   #35', labels: notes), [prior]);
      expect(FlowMonth.search(log, 'invoice'), isEmpty);
      expect(FlowMonth.search(log, '29 nov 2026'), [prior]);
      expect(FlowMonth.search(log, '21 December'), [invoice]);
      expect(FlowMonth.search(log, '2026-12-12'), [gift]);
      expect(
        FlowMonth.search(log, 'block 950,000'),
        log.entries.skip(1).toList(),
      );
      expect(FlowMonth.search(log, 'no such label'), isEmpty);
    },
  );
}
