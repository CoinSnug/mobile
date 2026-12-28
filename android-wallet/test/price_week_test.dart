// Deterministic public-market fixtures. No networking or wallet material.
import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/native_rpc.dart' show WatchedToken;
import 'package:coinsnug_btc/price_week.dart';
import 'package:coinsnug_btc/token_prices.dart';
import 'package:flutter_test/flutter_test.dart';

const h = 499548, hour = 3600;
const usd = FiatCurrency.usd, aud = FiatCurrency.aud, eur = FiatCurrency.eur;
final at = DateTime.fromMillisecondsSinceEpoch(h * hour * 1000, isUtc: true);
final rates = FiatRates.decode(
  '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000","EUR":"45000","ETH":"25","SOL":"500","BNB":"100","XRP":"50000","USDT":"50100"}}}',
);
const contract = '0x514910771af9ca656af840dff83e8264ecf986ca';
const token = TokenSpec(
  network: Asset.eth,
  address: contract,
  symbol: 'secret-local-label',
  decimals: 18,
);
List<Map<String, Object>> candles() => [
  for (int i = 0; i < 170; i++)
    {'start': '${(h - i) * hour}', 'close': i == 0 ? '99999' : '${270 - i}'},
];
Map<String, Object> exchange(String pair, {bool fx = false}) => {
  'error': [],
  'result': {
    pair: [
      for (int i = 0; i <= 169; i++)
        [
          (h - i) * hour,
          '',
          '',
          '',
          fx ? '${i == 169 ? 2 : 1}' : '${270 - i}',
          0,
          0,
          1,
        ],
    ],
    'last': h * hour,
  },
};
Map<String, Object> item({double score = .97, int decimals = 18}) => {
  'decimals': decimals,
  'confidence': score,
  'prices': [
    for (int i = 0; i < 169; i++)
      {'timestamp': (h - i) * hour - 15, 'price': (200 - i) * .01},
  ],
};
void main() {
  test(
    'All six symbols select a USD market, discard open hour, rebase on live price',
    () async {
      for (final asset in Asset.values) {
        final calls = <Uri>[];
        final feed = PublicWeek(
          request: (uri) async {
            calls.add(uri);
            return {'candles': candles()};
          },
        );
        final result = await feed.load(asset, usd, h);
        expect(calls.single.host, 'api.coinbase.com');
        expect(
          calls.single.path,
          '/api/v3/brokerage/market/products/${asset.symbol}-USD/candles',
        );
        expect(calls.single.queryParameters, {
          'start': '${(h - 169) * hour}',
          'end': '${h * hour}',
          'granularity': 'ONE_HOUR',
        });
        expect(result!.closes.length, 169);
        expect(result.closes.first, 101);
        expect(result.closes.last, 269);
        final graph = result.at(at, 202)!;
        expect(graph.change, 100);
        expect(graph.values.last, 202);
        expect(graph.values.length, 43);
        expect(graph.currency, 'USD');
        expect(result.at(at, 50.5)!.change, -50);
        feed.close();
      }
    },
  );
  test(
    'The baseline moves with the time of day, without slipping to six days',
    () {
      final history = WeekHistory(
        h,
        usd,
        List.generate(169, (i) => 100 + i.toDouble()),
      );
      final graph = history.at(at.add(const Duration(minutes: 30)), 100.5)!;
      expect(graph.values.first, 100.5);
      expect(graph.values[1], 104.5);
      expect(graph.change, 0);
      expect(history.at(at.add(const Duration(hours: 1)), 123), isNull);
      for (final invalid in <double?>[
        null,
        0,
        -2,
        double.nan,
        double.infinity,
      ]) {
        expect(history.at(at, invalid), isNull);
      }
      expect(
        () => WeekHistory(h, usd, List.filled(168, 1)),
        throwsFormatException,
      );
    },
  );
  test(
    'Unit spot pricing is unrounded, including unpegged USDT and absent rates',
    () {
      expect(rates.unitPrice(Asset.btc, usd), 50000);
      expect(rates.unitPrice(Asset.eth, aud), 3000);
      expect(rates.unitPrice(Asset.sol, eur), 90);
      expect(rates.unitPrice(Asset.bnb, usd), 500);
      expect(rates.unitPrice(Asset.xrp, usd), 1);
      expect(rates.unitPrice(Asset.usdt, usd), closeTo(50000 / 50100, 1e-12));
      final noEth = FiatRates.decode(
        '{"data":{"currency":"BTC","rates":{"USD":"1","AUD":"2","EUR":"3"}}}',
      );
      expect(noEth.unitPrice(Asset.eth, usd), isNull);
    },
  );
  test(
    'AUD and EUR use the matching exchange rate at each historical hour',
    () async {
      for (final currency in [aud, eur]) {
        final feed = PublicWeek(
          request: (uri) async => uri.host == 'api.kraken.com'
              ? exchange(currency == aud ? 'AUDUSD' : 'ZEURZUSD', fx: true)
              : {'candles': candles()},
        );
        final history = await feed.load(Asset.sol, currency, h);
        expect(history!.closes.first, 50.5);
        expect(history.closes[1], 102);
        expect(history.at(at, 101)!.change, 100);
        feed.close();
      }
    },
  );
  test('No currency substitution when FX is unavailable', () async {
    final feed = PublicWeek(
      request: (uri) async =>
          uri.host == 'api.kraken.com' ? null : {'candles': candles()},
    );
    expect(await feed.load(Asset.btc, eur, h), isNull);
    feed.close();
  });
  test(
    'Incomplete, off-hour or invalid candles never make a false seven-day line',
    () async {
      for (final variant in [
        'missing',
        'duplicate',
        'misaligned',
        'NaN',
        '0',
        '-2',
        '1e400',
        '0xF',
      ]) {
        final rows = candles();
        switch (variant) {
          case 'missing':
            rows.removeAt(70);
          case 'duplicate':
            rows.add(rows[35]);
          case 'misaligned':
            rows[55]['start'] = '${(h - 55) * hour + 1}';
          default:
            rows[75]['close'] = variant;
        }
        final feed = PublicWeek(
          request: (uri) async =>
              uri.host == 'api.coinbase.com' ? {'candles': rows} : null,
        );
        expect(await feed.load(Asset.sol, usd, h), isNull, reason: variant);
        feed.close();
      }
    },
  );
  test(
    'Kraken fallback uses the correct pair and ignores its unfinished candle',
    () async {
      for (final pair in {
        Asset.btc: 'XXBTZUSD',
        Asset.eth: 'XETHZUSD',
        Asset.usdt: 'USDTZUSD',
        Asset.bnb: 'BNBUSD',
        Asset.sol: 'SOLUSD',
        Asset.xrp: 'XXRPZUSD',
      }.entries) {
        final calls = <Uri>[];
        final feed = PublicWeek(
          request: (uri) async {
            calls.add(uri);
            if (uri.host == 'api.coinbase.com') throw const FormatException();
            return exchange(pair.value);
          },
        );
        final result = await feed.load(pair.key, usd, h);
        expect(result!.closes.last, 269);
        expect(calls.last.queryParameters['interval'], '60');
        expect(
          calls.last.queryParameters['pair'],
          pair.key == Asset.btc ? 'XBTUSD' : '${pair.key.symbol}USD',
        );
        feed.close();
      }
    },
  );
  test(
    'Contract history sends only public market ID and calendar, never a wallet label',
    () async {
      final calls = <Uri>[];
      final feed = PublicWeek(
        request: (url) async {
          calls.add(url);
          return {
            'coins': {'ethereum:$contract': item()},
          };
        },
      );
      final table = await feed.load(Asset.eth, usd, h, token: token);
      expect(table!.closes.length, 169);
      expect(table.at(at, 0.64)!.change, closeTo(100, .00001));
      expect(calls.single.path, '/chart/ethereum:$contract');
      expect(calls.single.queryParameters, {
        'start': '${(h - 168) * hour}',
        'span': '169',
        'period': '1h',
      });
      expect(calls.single.toString(), isNot(contains(token.symbol)));
      expect(await feed.load(Asset.sol, usd, h, token: token), isNull);
      expect(calls.length, 1);
      feed.close();
    },
  );
  test(
    'Reject unknown issuers, wrong domains, wrong decimals and illiquid histories',
    () async {
      for (final coins in [
        {'bsc:$contract': item()},
        {'ethereum:$contract': item(score: .5)},
        {'ethereum:$contract': item(decimals: 6)},
      ]) {
        final feed = PublicWeek(request: (url) async => {'coins': coins});
        expect(await feed.load(Asset.eth, usd, h, token: token), isNull);
        feed.close();
      }
    },
  );
  test(
    'Token spot follows the exact network and contract and uses current FX',
    () async {
      final asset = WatchedToken.parse(
        network: Asset.eth,
        address: contract,
        symbol: 'LINK',
      );
      final prices = PublicTokenPrices(
        clock: () => at,
        request: (url, body) async => {
          'coins': {
            'ethereum:$contract': {
              'timestamp': h * hour,
              'decimals': 18,
              'confidence': .99,
              'price': 2.25,
            },
          },
        },
      );
      final quotes = <TokenQuote>[];
      await prices.read([asset], quotes.add);
      final quote = quotes.single;
      expect(
        quote.unitPrice(
          TokenSpec(
            network: asset.network,
            address: asset.address,
            symbol: 'ALIAS',
            decimals: 18,
          ),
          rates,
          aud,
        ),
        3.375,
      );
      expect(
        quote.unitPrice(
          TokenSpec(
            network: Asset.bnb,
            address: asset.address,
            symbol: 'LINK',
            decimals: 18,
          ),
          rates,
          aud,
        ),
        isNull,
      );
      expect(
        quote.unitPrice(
          TokenSpec(
            network: Asset.eth,
            address: asset.address,
            symbol: 'LINK',
            decimals: 6,
          ),
          rates,
          aud,
        ),
        isNull,
      );
      prices.close();
    },
  );
  test(
    'Cancellation ends pending requests without a fallback request',
    () async {
      final gate = Completer<Object?>();
      var calls = 0;
      final feed = PublicWeek(
        request: (url) {
          calls++;
          return gate.future;
        },
      );
      final pending = feed.load(Asset.btc, usd, h);
      feed.close();
      expect(await pending, isNull);
      gate.complete({'candles': candles()});
      expect(await feed.load(Asset.btc, usd, h), isNull);
      expect(calls, 1);
    },
  );
}
