import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/portfolio.dart';
import 'package:coinsnug_btc/portfolio_prices.dart';
import 'package:flutter_test/flutter_test.dart';

const today = 20700;
const yesterday = today - 1;
const time = yesterday * secondsPerDay;

Object candle(String price) => {
  'candles': [
    {'start': '$time', 'close': price},
  ],
};

class _FinalOnly implements MarketHistory {
  @override
  Future<ClosingPrices> load(FiatCurrency currency, int day) async =>
      ClosingPrices(currency, day, {}, {});

  @override
  void close() {}
}

void main() {
  testWidgets('A stalled ETH price does not block the other markets at 5s', (
    t,
  ) async {
    final eth = Completer<Object?>();
    final snapshots = <ClosingPrices>[];
    final reader = MarketHistory(
      request: (url) async {
        if (url.path.contains('/ETH-USD/')) return eth.future;
        if (url.path.contains('/BTC-USD/')) return candle('100');
        throw const FormatException();
      },
    );
    addTearDown(reader.close);
    var done = false;
    final result = reader.loadProgressively(
      FiatCurrency.usd,
      today,
      snapshots.add,
    )..then((_) => done = true);
    await t.pump(const Duration(seconds: 5));
    expect(done, isFalse);
    final early = snapshots.single;
    expect(early.usd[Asset.eth], isNull);
    expect(
      early.usd[Asset.btc]![yesterday],
      ClosingPrices.scale * BigInt.from(100),
    );

    final units = {for (final a in Asset.values) a: BigInt.zero}
      ..[Asset.btc] = Asset.btc.scale
      ..[Asset.eth] = Asset.eth.scale;
    final plot = early.plot(
      observed: units,
      adjusted: units,
      rows: [
        Movement(
          asset: Asset.btc,
          id: 'a' * 64,
          time: time,
          height: 1,
          delta: Asset.btc.scale,
          fee: BigInt.zero,
        ),
      ],
      logs: [NetworkLog(Asset.eth)],
      bitcoinReady: true,
      days: 1,
      rates: null,
      current: null,
    );
    expect(plot.excluded, containsAll(['ETH', 'USDT']));
    expect(plot.values, [BigInt.from(10000), null]);

    eth.complete(candle('50'));
    await t.pump();
    final complete = await result;
    expect(snapshots, hasLength(2));
    expect(early.usd[Asset.eth], isNull);
    expect(
      complete.usd[Asset.eth]![yesterday],
      ClosingPrices.scale * BigInt.from(50),
    );
    expect(snapshots.last.usd[Asset.btc], early.usd[Asset.btc]);
  });

  testWidgets(
    'A late FX table enables the selected currency without a USD substitution',
    (t) async {
      final fx = Completer<Object?>();
      final snapshots = <ClosingPrices>[];
      final reader = MarketHistory(
        request: (url) async {
          if (url.host == 'api.kraken.com') return fx.future;
          if (url.path.contains('/BTC-USD/')) return candle('100');
          return candle('0');
        },
      );
      addTearDown(reader.close);
      final result = reader.loadProgressively(
        FiatCurrency.aud,
        today,
        snapshots.add,
      );
      await t.pump(const Duration(seconds: 5));
      final units = {for (final a in Asset.values) a: BigInt.zero}
        ..[Asset.btc] = Asset.btc.scale;
      final first = snapshots.single;
      expect(first.cents(units, yesterday), isNull);
      fx.complete({
        'error': [],
        'result': {
          'AUDUSD': [
            [time, '', '', '', '0.5', '', '', 1],
          ],
        },
      });
      await t.pump();
      expect(snapshots, hasLength(2));
      expect(first.fx, isEmpty);
      expect(snapshots.last.cents(units, yesterday), BigInt.from(20000));
      expect((await result).fx, snapshots.last.fx);
    },
  );

  testWidgets('Closing a session suppresses late price callbacks', (t) async {
    final delayed = Completer<Object?>();
    final reader = MarketHistory(request: (_) => delayed.future);
    final snapshots = <ClosingPrices>[];
    final result = reader.loadProgressively(
      FiatCurrency.usd,
      today,
      snapshots.add,
    );
    reader.close();
    delayed.complete(candle('1'));
    await t.pump();
    await result;
    expect(snapshots, isEmpty);
  });

  test('A final-only market reader keeps its existing load contract', () async {
    final prices = await _FinalOnly().loadProgressively(
      FiatCurrency.eur,
      today,
      (_) => fail('Unexpected partial table'),
    );
    expect(prices.currency, FiatCurrency.eur);
    expect(prices.today, today);
  });

  test(
    'An undated page cannot extend ETH coverage through a shared USDT cursor',
    () {
      final log = NetworkLog(Asset.eth)
        ..accept({
          'tip': 123,
          'rows': [
            {
              'asset': 'USDT',
              'id': '0x${'a' * 64}',
              'time': 0,
              'height': 110,
              'delta': '1000000',
              'fee': '0',
              'peer': null,
              'failed': false,
            },
          ],
          'next': 'older',
          'complete': true,
        });
      expect(
        chartStart(
          today: today,
          rows: [],
          observed: {
            for (final a in Asset.values)
              a: a == Asset.eth ? a.scale : BigInt.zero,
          },
          logs: [log],
          bitcoinReady: true,
        ),
        isNull,
      );
    },
  );
}
