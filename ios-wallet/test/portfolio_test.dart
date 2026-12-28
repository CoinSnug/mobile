import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/portfolio.dart';
import 'package:coinsnug_btc/portfolio_prices.dart';
import 'package:flutter_test/flutter_test.dart';

const today = 20700;
final rates = FiatRates.decode(
  '{"data":{"currency":"BTC","rates":{"USD":"100","AUD":"150","EUR":"90","ETH":"2","BNB":"4","SOL":"10","XRP":"50","USDT":"100"}}}',
);
Map<String, Object?> row(
  String symbol,
  String digit,
  int day,
  String delta, {
  String fee = '0',
}) => {
  'asset': symbol,
  'id': '0x${digit * 64}',
  'time': day * secondsPerDay + 123,
  'height': 5000 + day - today,
  'delta': delta,
  'fee': fee,
  'peer': null,
  'failed': false,
};
Map<String, Object?> page(
  List<Object?> rows, {
  String? next,
  bool complete = true,
}) => {'tip': 5000, 'rows': rows, 'next': next, 'complete': complete};
final credit = row('ETH', '1', today - 2, Asset.eth.scale.toString());
final gas = row('ETH', '3', today, '-500', fee: '500');
final token = row('USDT', '3', today, '-1000000');
final prices = ClosingPrices(FiatCurrency.usd, today, {
  for (final a in Asset.values)
    a: {
      for (int i = 1; i < 5; i++)
        today - i: ClosingPrices.scale * BigInt.from(a == Asset.eth ? i : 1),
    },
}, {});
NativeReservation _transfer(Asset asset, String digit, {bool legacy = false}) =>
    NativeReservation(
      asset: asset,
      id: '0x${digit * 64}',
      cap: null,
      gasCap: null,
      nonce: null,
      amount: legacy ? null : BigInt.from(1000000),
      fee: legacy ? null : BigInt.from(1000),
      time: legacy ? 0 : today * secondsPerDay,
      to: legacy ? null : 'recipient',
    );

void main() {
  test(
    'Merge every local send by chain and ID, preferring indexed amounts',
    () {
      final first = _transfer(Asset.eth, 'a');
      final second = _transfer(Asset.eth, 'b');
      final sameHash = _transfer(Asset.bnb, 'a');
      final legacy = _transfer(Asset.usdt, 'c', legacy: true);
      final log = NetworkLog(Asset.eth)
        ..accept(page([row('ETH', 'A', today, '-1000030', fee: '30')]));
      final rows = reconcileActivity(
        PaymentLog.empty,
        [log],
        [first, second, sameHash, legacy],
        (a, id) => a == Asset.eth && id == first.id
            ? NativeStatus.success
            : NativeStatus.unknown,
      );
      expect(rows, hasLength(4));
      final indexed = rows.singleWhere((m) => m.key == 'ETH:${first.id}');
      expect(indexed.local, isFalse);
      expect(indexed.fee, BigInt.from(30));
      expect(indexed.delta, BigInt.from(-1000030));
      final pending = rows.singleWhere((m) => m.id == second.id);
      expect(pending.delta, BigInt.from(-1001000));
      expect(pending.peer, 'recipient');
      expect(filteredRows(rows, Asset.bnb).single.local, isTrue);
      expect(filteredRows(rows, Asset.usdt).single.delta, isNull);
      expect(rows.first.local, isTrue);
    },
  );

  test(
    'A missing ETH marker cannot hide a settled local send or its failure',
    () {
      final a = _transfer(Asset.eth, 'a');
      final log = NetworkLog(Asset.eth);
      final missing = Movement.decode(
        Asset.eth,
        row('ETH', 'a', today, '-1000030', fee: '30'),
      ).unverified();
      log.rows[missing.key] = missing;
      for (final state in [NativeStatus.success, NativeStatus.failed]) {
        final m = reconcileActivity(
          PaymentLog.empty,
          [log],
          [a],
          (_, _) => state,
        ).single;
        expect(m.missing, isFalse);
        expect(m.local, isTrue);
        expect(m.failed, state == NativeStatus.failed);
        expect(m.displayAmount, m.failed ? null : a.amount);
        expect(log.rows[missing.key], same(missing));
      }
    },
  );

  test(
    'A mined ETH transfer drops out of the pending group despite a stale hold',
    () {
      final a = _transfer(Asset.eth, 'a');
      final log = NetworkLog(Asset.eth)
        ..accept(
          page([
            row('ETH', 'a', today - 1, '-1000030', fee: '30'),
            credit,
            row('ETH', 'b', today, '10'),
          ]),
        );
      final rows = reconcileActivity(
        PaymentLog.empty,
        [log],
        [a],
        (_, _) => NativeStatus.pending,
      );
      expect(rows, hasLength(3));
      expect(rows[1].id, a.id);
      expect(rows[1].local, isFalse);
    },
  );

  test(
    'A failed USDT attempt moves no token amount and its indexed gas counts once',
    () {
      final paid = Asset.eth.parseAmount('0.125');
      final log = NetworkLog(Asset.eth)
        ..accept(
          page([
            {...gas, 'delta': '-$paid', 'fee': '$paid', 'failed': true},
          ]),
        );
      final rows = reconcileActivity(
        PaymentLog.empty,
        [log],
        [_transfer(Asset.usdt, '3')],
        (a, id) => NativeStatus.failed,
      );
      final all = filteredRows(rows, null).single;
      expect(all.asset, Asset.usdt);
      expect(all.failed, isTrue);
      expect(all.delta, isNull);
      expect(all.fee, BigInt.zero);
      expect(filteredRows(rows, Asset.eth).single.delta, -paid);
      final current = {for (final a in Asset.values) a: BigInt.zero};
      expect(
        prices.series(
          observed: current,
          current: BigInt.zero,
          rows: rows,
          days: 1,
          earliest: today - 1,
        ),
        [BigInt.from(13), BigInt.zero],
      );
    },
  );

  test(
    'Unindexed BTC approvals are informational and never replace a verified receipt',
    () {
      final hash = 'a' * 64;
      final approved = Outbox.decode(hash).items;
      final rows = ledgerRows(PaymentLog.empty, [], null, approved: approved);
      expect(rows.single.local, isTrue);
      expect(rows.single.delta, isNull);
      final indexed = ledgerRows(
        PaymentLog(200, [
          Payment(hash, -1000000, 500, 199, 1234, false),
        ], false),
        [],
        null,
        approved: approved,
      );
      expect(indexed.single.local, isFalse);
      expect(indexed.single.depth(200), 2);
    },
  );

  test(
    'All six assets use the selected fiat rate and one final rounding step',
    () {
      final units = <Asset, BigInt?>{for (final a in Asset.values) a: a.scale};
      for (final pair in [
        (FiatCurrency.usd, 18800),
        (FiatCurrency.aud, 28200),
        (FiatCurrency.eur, 16920),
      ]) {
        expect(rates.portfolioCents(units, pair.$1), BigInt.from(pair.$2));
      }
      units[Asset.bnb] = null;
      expect(rates.portfolioCents(units, FiatCurrency.usd), isNull);
      final tiny = {for (final a in Asset.values) a: BigInt.zero};
      tiny[Asset.usdt] = BigInt.from(4000);
      tiny[Asset.btc] = BigInt.from(4000);
      expect(rates.portfolioCents(tiny, FiatCurrency.usd), BigInt.one);
    },
  );
  test(
    'ETH and USDT count one transfer and one gas charge in the correct filters',
    () {
      final log = NetworkLog(Asset.eth)..accept(page([credit, gas, token]));
      final rows = log.rows.values.toList();
      expect(filteredRows(rows, null).length, 2);
      expect(filteredRows(rows, null, outgoing: true).single.asset, Asset.usdt);
      expect(
        filteredRows(rows, Asset.eth, outgoing: true).single.feeOnly,
        isTrue,
      );
      expect(
        filteredRows(rows, Asset.eth, outgoing: false).single.delta,
        Asset.eth.scale,
      );
      expect(filteredRows(rows, Asset.bnb), isEmpty);
    },
  );
  test(
    'Reject a cross-network row, malformed ID, oversized amount or negative fee atomically',
    () {
      final log = NetworkLog(Asset.eth)..accept(page([credit]));
      for (final bad in [
        {...credit, 'asset': 'BNB'},
        {...credit, 'id': 'not-an-id'},
        {...credit, 'delta': '9' * 79},
        {...credit, 'fee': '-1'},
        {...credit, 'height': 0},
        {...credit, 'peer': 'Bad\nvalue'},
      ]) {
        expect(() => log.accept(page([token, bad])), throwsFormatException);
        expect(log.rows.values.single.asset, Asset.eth);
      }
    },
  );
  test(
    'Paging merges overlap, preserves the loaded tail and rejects loops',
    () {
      final log = NetworkLog(Asset.eth)..accept(page([gas, token], next: 'c1'));
      expect(
        () => log.accept(page([], next: 'c1'), cursor: 'c1'),
        throwsFormatException,
      );
      log.accept(page([token, credit]), cursor: 'c1');
      expect(log.rows.length, 3);
      log.accept(page([gas, token], next: 'c1'));
      expect(log.rows.length, 3);
      expect(log.next, isNull);
      log.accept(page([], complete: false));
      expect(log.reliable, isFalse);
      expect(log.retrying, isTrue);
      expect(log.rows, hasLength(3));
      log.accept(page([gas, token], next: 'c1'));
      expect(log.reliable, isTrue);
      expect(log.next, isNull);
      expect(log.rows, hasLength(3));
    },
  );
  test(
    'Future heights, missing BTC records and unresolved local sends have no final depth',
    () {
      final m = Movement.decode(Asset.eth, credit);
      expect(m.depth(4997), 0);
      expect(m.depth(5000), 3);
      expect(
        Movement(
          asset: Asset.btc,
          id: '1' * 64,
          time: 0,
          height: 1,
          delta: BigInt.one,
          fee: BigInt.zero,
          missing: true,
        ).depth(5),
        0,
      );
      expect(
        Movement(
          asset: Asset.eth,
          id: 'a',
          time: 0,
          height: 0,
          delta: null,
          fee: BigInt.zero,
          local: true,
        ).depth(5),
        0,
      );
    },
  );
  test(
    'UTC closes roll back token, gas, and fee-inclusive debits exactly once',
    () {
      final eth = Asset.eth.scale;
      final half = eth ~/ BigInt.two;
      final log = NetworkLog(Asset.eth)
        ..accept(
          page([
            credit,
            row('ETH', '2', today - 1, '-$half', fee: '100'),
            row('USDT', '4', today - 1, '3000000'),
            gas,
            token,
          ]),
        );
      final amounts = {for (final a in Asset.values) a: BigInt.zero}
        ..[Asset.eth] = half - BigInt.from(500)
        ..[Asset.usdt] = BigInt.from(2000000);
      final rows = log.rows.values.toList();
      final start = chartStart(
        today: today,
        rows: rows,
        observed: amounts,
        logs: [log],
        bitcoinReady: true,
      );
      expect(
        prices.series(
          observed: amounts,
          current: BigInt.from(125),
          rows: rows,
          days: 3,
          earliest: start,
        ),
        [BigInt.zero, BigInt.from(200), BigInt.from(350), BigInt.from(125)],
      );
      log.unavailable = true;
      expect(
        chartStart(
          today: today,
          rows: rows,
          observed: amounts,
          logs: [log],
          bitcoinReady: true,
        ),
        isNull,
      );
    },
  );
  test(
    'Historical USD closes use the corresponding daily AUD and EUR rates',
    () {
      final day = today - 1;
      final closes = ClosingPrices.decode({
        'candles': [
          {'start': '${day * secondsPerDay}', 'close': '1.05'},
          {'start': '${today * secondsPerDay}', 'close': '1000'},
        ],
      }, today);
      expect(closes.length, 1);
      for (final currency in [FiatCurrency.aud, FiatCurrency.eur]) {
        final exchange = ClosingPrices.decode(
          {
            'error': [],
            'result': {
              (currency == FiatCurrency.aud ? 'AUDUSD' : 'ZEURZUSD'): [
                [day * secondsPerDay, '', '', '', '0.7', '', '', 2],
              ],
            },
          },
          today,
          forex: currency,
        );
        final chart = ClosingPrices(currency, today, {
          Asset.usdt: closes,
        }, exchange);
        final amounts = {for (final a in Asset.values) a: BigInt.zero}
          ..[Asset.usdt] = Asset.usdt.scale;
        expect(chart.cents(amounts, day), BigInt.from(150));
        expect(chart.cents(amounts, day - 1), isNull);
      }
    },
  );
  test(
    'Incomplete ledgers or missing prices leave holes in the graph, never a false zero',
    () {
      final amounts = {for (final a in Asset.values) a: a.scale};
      final log = NetworkLog(Asset.eth)..accept(page([credit]));
      expect(
        chartStart(
          today: today,
          rows: log.rows.values.toList(),
          observed: amounts,
          logs: [log],
          bitcoinReady: true,
        ),
        isNull,
      );
      expect(
        prices.series(
          observed: amounts,
          current: BigInt.one,
          rows: [],
          days: 2,
          earliest: null,
        ),
        [null, null, BigInt.one],
      );
      expect(
        prices.series(
          observed: amounts,
          current: null,
          rows: [],
          days: 2,
          earliest: today - 1,
        ),
        [null, BigInt.from(600), null],
      );
    },
  );
  test('Historical prices reject ambiguous, zero and invalid closes', () {
    for (final price in ['1e3', '0', '-1', 'nan', 1]) {
      expect(
        () => ClosingPrices.decode({
          'candles': [
            {'start': '${(today - 1) * secondsPerDay}', 'close': price},
          ],
        }, today),
        throwsFormatException,
      );
    }
  });
  test(
    'FX replies with 720 closed days plus the current open day keep 90 closes',
    () {
      final rates = ClosingPrices.decode(
        {
          'error': [],
          'result': {
            'AUDUSD': [
              for (int i = 0; i <= 720; i++)
                [(today - i) * secondsPerDay, '', '', '', '0.7', '', '', 2],
            ],
          },
        },
        today,
        forex: FiatCurrency.aud,
      );
      expect(rates, hasLength(90));
      expect(rates.containsKey(today), isFalse);
    },
  );

  test(
    'A partial daily price reply fills gaps without wiping successful markets or exchange rates',
    () {
      final yesterday = today - 1;
      final a = ClosingPrices(
        FiatCurrency.aud,
        today,
        {
          Asset.sol: {yesterday: BigInt.one},
          Asset.eth: {yesterday: BigInt.two},
        },
        {yesterday: BigInt.from(7)},
      );
      final b = ClosingPrices(FiatCurrency.aud, today, {
        Asset.sol: {},
        Asset.eth: {yesterday: BigInt.from(3)},
      }, {});
      final merged = b.preserving(a);
      expect(merged.usd[Asset.sol], a.usd[Asset.sol]);
      expect(merged.usd[Asset.eth], b.usd[Asset.eth]);
      expect(merged.fx, a.fx);
      expect(
        ClosingPrices(FiatCurrency.eur, today, {}, {}).preserving(a).usd,
        isEmpty,
      );
      expect(
        ClosingPrices(FiatCurrency.aud, today + 1, {}, {}).preserving(a).fx,
        isEmpty,
      );
    },
  );

  test(
    'Cached historical observations never supply Now and stop at the day, currency, token or unlock boundary',
    () {
      final chart = ChartMemory();
      ChartPlot show(
        ChartPlot plot, {
        int day = today,
        String token = 'one',
        FiatCurrency fiat = FiatCurrency.usd,
      }) => chart.display(
        plot,
        today: day,
        currency: fiat,
        identity: token,
        tokensReady: true,
      );
      final good = ChartPlot([BigInt.one, BigInt.two, BigInt.from(3)]);
      final empty = ChartPlot([null, null, BigInt.from(8)]);
      show(good);
      expect(show(empty).values, [BigInt.one, BigInt.two, null]);
      expect(show(empty, token: 'other').previous, isFalse);
      show(good);
      expect(show(empty, fiat: FiatCurrency.eur).previous, isFalse);
      show(good);
      expect(show(empty, day: today + 1).previous, isFalse);
      show(good);
      chart.clear();
      expect(show(empty).previous, isFalse);
    },
  );

  test(
    'A partial native chart uses one asset group and never appends the full portfolio as its endpoint',
    () {
      final eth = NetworkLog(Asset.eth)..accept(page([credit]));
      final amounts = {for (final a in Asset.values) a: BigInt.zero}
        ..[Asset.eth] = Asset.eth.scale
        ..[Asset.sol] = Asset.sol.scale;
      final total = rates.portfolioCents(amounts, FiatCurrency.usd)!;
      final plot = prices.plot(
        observed: amounts,
        adjusted: amounts,
        rows: eth.rows.values.toList(),
        logs: [eth, NetworkLog(Asset.sol)],
        bitcoinReady: true,
        days: 3,
        rates: rates,
        current: total,
      );
      expect(total, BigInt.from(6000));
      expect(plot.excluded, contains('SOL'));
      expect(plot.excluded, isNot(contains('ETH')));
      expect(plot.values, [
        BigInt.zero,
        BigInt.from(200),
        BigInt.from(100),
        BigInt.from(5000),
      ]);
    },
  );

  test(
    'An unverified sole holding does not turn into a flat zero portfolio',
    () {
      final amounts = {for (final a in Asset.values) a: BigInt.zero}
        ..[Asset.eth] = Asset.eth.scale;
      final current = rates.portfolioCents(amounts, FiatCurrency.usd);
      final plot = prices.plot(
        observed: amounts,
        adjusted: amounts,
        rows: [],
        logs: [NetworkLog(Asset.eth)],
        bitcoinReady: true,
        days: 3,
        rates: rates,
        current: current,
      );
      expect(plot.values, [null, null, null, BigInt.from(5000)]);
      expect(plot.hasHistory, isFalse);
    },
  );
}
