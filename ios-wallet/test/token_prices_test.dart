// Fixed public market responses. No wallet account, live request or signing.
import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/native_rpc.dart' show WatchedToken, TokenReading;
import 'package:coinsnug_btc/token_prices.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Json = Map<String, Object?>;
const _now = 1800000000;
const _contract = '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
const _mint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _issuer = 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q';
const _ethKey = 'ethereum:' + _contract;
const _bnbKey = 'bsc:' + _contract;
const _solKey = 'solana:' + _mint;
const _usd = FiatCurrency.usd, _aud = FiatCurrency.aud, _eur = FiatCurrency.eur;
const _rates =
    '{"data":{"currency":"BTC","rates":{"USD":"50000",'
    '"AUD":"75000","EUR":"40000","XRP":"25000"}}}';
final _fx = FiatRates.decode(_rates);
final _eth = _token(Asset.eth, _contract);
final _bnb = _token(Asset.bnb, _contract);
final _sol = _token(Asset.sol, _mint);
final _xrp = _token(Asset.xrp, _issuer);
final _hash = 'A' * 64;

WatchedToken _token(Asset chain, String address) => WatchedToken.parse(
  network: chain,
  address: address,
  symbol: 'MYLABEL',
  currency: chain == Asset.xrp ? 'USD' : '',
);

DateTime _clock() =>
    DateTime.fromMillisecondsSinceEpoch(_now * 1000, isUtc: true);

_Json _market(Object price, {int decimals = 6}) => {
  'symbol': 'IGNORED',
  'price': price,
  'decimals': decimals,
  'timestamp': _now,
  'confidence': .999,
};

_Json _pair(
  String chain,
  String address,
  Object price, {
  num usd = 500000,
  num daily = 20000,
}) => {
  'chainId': chain,
  'baseToken': {'address': address, 'symbol': 'MYLABEL'},
  'quoteToken': {'address': _contract},
  'priceUsd': price,
  'liquidity': {'usd': usd},
  'volume': {'h24': daily},
};

class _Markets {
  _Markets({this.coins = const {}, this.pairs = const []});
  final _Json coins;
  final Object pairs;
  final calls = <(Uri, _Json?)>[];
  Future<Object?> _request(Uri url, _Json? body) async {
    calls.add((url, body));
    return url.host == 'coins.llama.fi' ? {'coins': coins} : pairs;
  }

  Future<List<TokenQuote>> read(List<WatchedToken> tokens) =>
      _read(tokens, _request);
}

Future<List<TokenQuote>> _read(
  List<WatchedToken> tokens,
  MarketRequest request,
) async {
  final prices = PublicTokenPrices(request: request, clock: _clock);
  final quotes = <TokenQuote>[];
  try {
    await prices.read(tokens, quotes.add);
  } finally {
    prices.close();
  }
  return quotes;
}

Future<TokenQuote> _usdQuote(Object price) async => (await _Markets(
  coins: {_ethKey: _market(price, decimals: 18)},
).read([_eth])).single;

_Json _offer(
  bool bid,
  String drops,
  String units, {
  String currency = 'USD',
  String issuer = _issuer,
}) {
  final issued = {'currency': currency, 'issuer': issuer, 'value': units};
  return {
    'LedgerEntryType': 'Offer',
    'TakerGets': bid ? drops : issued,
    'TakerPays': bid ? issued : drops,
  };
}

class _Book {
  final requests = <(Uri, _Json?)>[];
  final bid = <String, Object?>{
    'status': 'success',
    'validated': true,
    'ledger_index': 3500,
    'ledger_hash': _hash,
    'offers': [_offer(true, '5000000', '10')],
  };
  final ask = <String, Object?>{
    'status': 'success',
    'validated': true,
    'ledger_index': 3500,
    'ledger_hash': _hash,
    'offers': [_offer(false, '5200000', '10')],
  };
  Future<List<TokenQuote>> read() => _read([_xrp], (url, body) async {
    requests.add((url, body));
    return {'result': requests.length == 1 ? bid : ask};
  });
}

class _Delayed implements TokenPriceSource {
  final done = Completer<void>();
  late void Function(TokenQuote) send;
  bool closed = false;
  bool failClose = false;
  @override
  Future<void> read(
    List<WatchedToken> tokens,
    void Function(TokenQuote) accept,
  ) {
    send = accept;
    return done.future;
  }

  @override
  void close() {
    closed = true;
    if (failClose) throw StateError('Already disconnected');
  }
}

void main() {
  testWidgets('A token price close error cannot interrupt wallet teardown', (
    t,
  ) async {
    final q = await _usdQuote(1);
    final source = _Delayed()..failClose = true;
    var changes = 0;
    final feed = TokenPriceFeed(() => source, () => changes++);
    feed.track([_eth]);
    source.send(q);
    expect(feed.quote(_eth), same(q));
    feed.close();
    source.send(q);
    source.done.complete();
    await t.pump(const Duration(minutes: 2));
    expect(source.closed, isTrue);
    expect(feed.loading, isFalse);
    expect(feed.quote(_eth), isNull);
    expect(changes, 1);
  });

  test(
    'Public requests use the exact chain and token identifier, never the local label',
    () async {
      final m = _Markets(
        coins: {
          _ethKey: _market('1.25'),
          _bnbKey: _market('4.5'),
          _solKey: _market(2),
        },
      );
      final quotes = await m.read([_eth, _bnb, _sol]);
      expect(
        m.calls.single.$1.toString(),
        'https://coins.llama.fi/prices/current/'
        '$_ethKey,$_bnbKey,$_solKey',
      );
      expect(m.calls.single.$2, isNull);
      expect(quotes.map((q) => q.source), everyElement('DefiLlama'));
      const reading = TokenReading(amount: '2', decimals: 6);
      expect(
        {for (final q in quotes) q.id: q.value(reading, null, _usd)},
        {_eth.id: r'$2.50', _bnb.id: r'$9.00', _sol.id: r'$4.00'},
      );
    },
  );

  test(
    '32 contracts are batched in bounded requests, larger or empty lists do no work',
    () async {
      final tokens = [
        for (var i = 0; i < 32; i++)
          _token(
            Asset.eth,
            '0x' + (100000 + i).toRadixString(16).padLeft(40, '0'),
          ),
      ];
      final coins = {
        for (final t in tokens)
          'ethereum:' + t.address.toLowerCase(): _market(1),
      };
      final m = _Markets(coins: coins);
      expect(await m.read([]), isEmpty);
      expect(await m.read([...tokens, _eth]), isEmpty);
      expect(m.calls, isEmpty);
      expect(
        (await m.read(tokens)).map((q) => q.id),
        unorderedEquals(tokens.map((t) => t.id)),
      );
      expect(m.calls.map((e) => e.$1.pathSegments.last.split(',').length), [
        16,
        16,
      ]);
    },
  );

  test(
    'Stale, future, low-confidence or malformed rows never become zero or a peg',
    () async {
      for (final bad in <_Json>[
        {'timestamp': _now - 901},
        {'timestamp': _now + 61},
        {'timestamp': 'today'},
        {'confidence': .79},
        {'confidence': 1.001},
        {'confidence': double.nan},
        {'confidence': null},
        {'decimals': -1},
        {'decimals': 256},
        {'decimals': '6'},
        for (final p in [
          0,
          -1,
          double.infinity,
          double.nan,
          '0',
          '1e-999',
          '1e13',
          '-4',
          'NaN',
          ' 1.1',
          '0.3x',
          '1' * 65,
          true,
          null,
          [],
          {},
        ])
          {'price': p},
      ]) {
        final m = _Markets(
          coins: {
            _ethKey: {..._market(1), ...bad},
          },
        );
        expect(await m.read([_eth]), isEmpty, reason: bad.toString());
        expect(m.calls.last.$1.host, 'api.dexscreener.com');
      }
    },
  );

  test(
    'A valid quote requires the matching token decimals and a plain nonnegative balance',
    () async {
      final q = await _usdQuote(1);
      for (final decimals in [null, 6, 17, 19]) {
        expect(
          q.value(TokenReading(amount: '2', decimals: decimals), _fx, _usd),
          isNull,
        );
      }
      for (final amount in ['1e10', '-1', '', '1.', '+1', '1,000', '1' * 361]) {
        expect(
          q.value(TokenReading(amount: amount, decimals: 18), _fx, _usd),
          isNull,
        );
      }
    },
  );

  test(
    'USD, AUD and EUR use the same snapshot and round only after converting the entire balance',
    () async {
      final q = await _usdQuote('2.50');
      const row = TokenReading(amount: '10.05', decimals: 18);
      expect(q.value(row, null, _usd), r'$25.13');
      expect(q.value(row, null, _aud), isNull);
      expect(q.value(row, _fx, _aud), r'A$37.69');
      expect(q.value(row, _fx, _eur), '€20.10');
      final precise = await _usdQuote('1e12');
      expect(
        precise.value(
          const TokenReading(amount: '0.000000000001005', decimals: 18),
          null,
          _usd,
        ),
        r'$1.01',
      );
      expect(
        precise.value(
          const TokenReading(amount: '0.000000000001004999', decimals: 18),
          null,
          _usd,
        ),
        r'$1.00',
      );
      final one = await _usdQuote('1');
      expect(
        one.value(
          const TokenReading(amount: '9007199254740993.125', decimals: 18),
          null,
          _usd,
        ),
        r'$9,007,199,254,740,993.13',
      );
      final tiny = await _usdQuote(1e-9);
      expect(tiny.value(row, null, _usd), r'< $0.01');
      expect(
        tiny.value(const TokenReading(amount: '0', decimals: 18), null, _usd),
        r'$0.00',
      );
    },
  );

  test(
    'Only missing quotes go to the correct fallback and the deepest eligible base pool wins',
    () async {
      final m = _Markets(
        coins: {
          _bnbKey: _market(5),
          _ethKey: {..._market(80), 'timestamp': _now - 1000},
        },
        pairs: [
          _pair('ethereum', _contract, '3', usd: 100000, daily: 10000),
          _pair('ethereum', _eth.address, '4.25'),
          _pair('ethereum', _contract, '4.50', usd: 300000),
          _pair('ethereum', _contract, '0', usd: 800000),
          _pair('ethereum', _contract, '9', usd: 900000, daily: 9999),
          _pair('bsc', _contract, '100', usd: 1000000),
          _pair('ethereum', '0x' + 'a' * 40, '50', usd: 3000000),
        ],
      );
      final quotes = await m.read([_eth, _bnb]);
      expect(m.calls, hasLength(2));
      expect(
        m.calls.last.$1.toString(),
        'https://api.dexscreener.com/tokens/v1/ethereum/$_contract',
      );
      expect(m.calls.last.$2, isNull);
      expect(quotes.map((q) => q.source), ['DefiLlama', 'DEX Screener']);
      const reading = TokenReading(amount: '2', decimals: 6);
      expect(quotes.first.value(reading, null, _usd), r'$10.00');
      expect(quotes.last.id, _eth.id);
      expect(quotes.last.value(reading, null, _usd), r'$8.50');
    },
  );

  test(
    'Wrong chain, quote-only match, case-changed mint and thin pools stay unpriced',
    () async {
      final m = _Markets(
        coins: {'solana:' + _mint.toLowerCase(): _market(5)},
        pairs: [
          _pair('bsc', _contract, 3),
          _pair('ethereum', '0x' + 'b' * 40, 2),
          _pair('ethereum', _contract, 2, usd: 99999),
          _pair('ethereum', _contract, 2, daily: double.nan),
          _pair('solana', _mint.toLowerCase(), 2),
          _pair('solana', _mint, 2, usd: double.infinity),
          null,
          {'chainId': 'ethereum', 'baseToken': 0},
        ],
      );
      expect(await m.read([_eth, _sol]), isEmpty);
      expect(
        m.calls.skip(1).map((e) => e.$1.path),
        unorderedEquals([
          '/tokens/v1/ethereum/$_contract',
          '/tokens/v1/solana/$_mint',
        ]),
      );
    },
  );

  test(
    'Primary outage can recover from a liquid pool while oversized data is ignored',
    () async {
      final one = _pair('bsc', _contract, '2.5e-3', usd: 100000, daily: 10000);
      final q = (await _read([_bnb], (url, body) async {
        if (url.host == 'coins.llama.fi') throw TimeoutException('fixture');
        return [one];
      })).single;
      expect(
        q.value(const TokenReading(amount: '100', decimals: 18), null, _usd),
        r'$0.25',
      );
      expect(
        await _Markets(pairs: List.filled(501, one)).read([_bnb]),
        isEmpty,
      );
    },
  );

  test(
    'XRPL uses both directions of the same validated book and no wallet address',
    () async {
      final b = _Book();
      final q = (await b.read()).single;
      expect(q.id, _xrp.id);
      expect(q.source, 'XRP Ledger');
      expect(
        b.requests.map((e) => e.$1.toString()),
        everyElement('https://s1.ripple.com:51234/'),
      );
      const issued = {'issuer': _issuer, 'currency': 'USD'};
      const xrp = {'currency': 'XRP'};
      for (final i in [0, 1]) {
        expect(b.requests[i].$2, {
          'method': 'book_offers',
          'params': [
            {
              if (i == 0) 'ledger_index': 'validated' else 'ledger_hash': _hash,
              'taker_gets': i == 0 ? xrp : issued,
              'taker_pays': i == 0 ? issued : xrp,
              'limit': 15,
            },
          ],
        });
      }
      // Midpoint of 0.50 and 0.52 XRP per issued unit. One XRP is worth USD 2.
      const row = TokenReading(amount: '10');
      expect(q.value(row, _fx, _usd), r'$10.20');
      expect(q.value(row, _fx, _eur), '€8.16');
      expect(q.value(row, _fx, _aud), r'A$15.30');
      expect(q.value(row, null, _usd), isNull);
      final noXrp = FiatRates.decode(_rates.replaceFirst(',"XRP":"25000"', ''));
      expect(q.value(row, noXrp, _usd), isNull);
      expect(q.value(const TokenReading(amount: '-10'), _fx, _usd), r'−$10.20');
      expect(
        q.value(const TokenReading(amount: '-0.001'), _fx, _usd),
        r'> −$0.01',
      );
      expect(q.value(const TokenReading(amount: '-0'), _fx, _usd), r'$0.00');
    },
  );

  test(
    'XRPL uses funded depth and ignores a tiny, unrepresentative first offer',
    () async {
      final first = _offer(true, '6000000', '3')
        ..['taker_gets_funded'] = '2'
        ..['taker_pays_funded'] = {
          'issuer': _issuer,
          'currency': 'USD',
          'value': '0.000001',
        };
      final b = _Book();
      b.bid['offers'] = [first];
      expect(await b.read(), isEmpty);
      expect(b.requests, hasLength(1));
      final enough = _Book();
      enough.bid['offers'] = [first, _offer(true, '5000000', '10')];
      final q = (await enough.read()).single;
      expect(q.value(const TokenReading(amount: '1'), _fx, _usd), r'$1.02');
    },
  );

  test(
    'XRPL rejects insufficient funds, one-sided, crossed, wide or inconsistent books',
    () async {
      for (final bad in <_Json>[
        {'validated': false},
        {'validated': 'false'},
        {'validated': null},
        {'ledger_index': 3501},
        {'ledger_hash': 'B' * 64},
        {'status': 'error'},
        {'offers': []},
        {'offers': null},
        {'offers': List.filled(16, _offer(false, '5000000', '10'))},
        {
          'offers': [_offer(false, '4999999', '9.9')],
        },
        {
          'offers': [_offer(false, '5000000', '11')],
        },
        {
          'offers': [_offer(false, '5250001', '10')],
        },
        {
          'offers': [_offer(false, '5000000', '10', currency: 'usd')],
        },
        {
          'offers': [
            _offer(
              false,
              '5000000',
              '10',
              issuer: 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu',
            ),
          ],
        },
        {
          'offers': [_offer(false, '5000000', '-1')],
        },
        {
          'offers': [
            _offer(false, '5000000', '10')..['taker_pays_funded'] = '1',
          ],
        },
        {
          'offers': [
            _offer(false, '6000000', '12', currency: 'EUR')
              ..['taker_pays_funded'] = '5000000'
              ..['taker_gets_funded'] = {
                'currency': 'USD',
                'issuer': _issuer,
                'value': '10',
              },
          ],
        },
        {
          'offers': [
            _offer(false, '5000000', '10')..['LedgerEntryType'] = 'RippleState',
          ],
        },
      ]) {
        final b = _Book();
        b.ask.addAll(bad);
        expect(await b.read(), isEmpty, reason: bad.toString());
      }
    },
  );

  test(
    'Closing a source from the first result prevents further delivery in the same batch',
    () async {
      final quotes = <TokenQuote>[];
      final source = PublicTokenPrices(
        clock: _clock,
        request: (url, body) async => {
          'coins': {_ethKey: _market(1), _solKey: _market(2)},
        },
      );
      await source.read([_eth, _sol], (q) {
        quotes.add(q);
        source.close();
      });
      expect(quotes.single.id, _eth.id);
    },
  );

  test(
    'Closing a public source drops delayed replies and prevents any fallback',
    () async {
      final pending = Completer<Object?>();
      final calls = <Uri>[];
      final source = PublicTokenPrices(
        clock: _clock,
        request: (url, body) async {
          calls.add(url);
          return pending.future;
        },
      );
      final quotes = <TokenQuote>[];
      final read = source.read([_eth, _sol], quotes.add);
      source.close();
      pending.complete({
        'coins': {_ethKey: _market(1)},
      });
      await read;
      await source.read([_eth], quotes.add);
      expect(calls, hasLength(1));
      expect(quotes, isEmpty);
    },
  );

  testWidgets(
    'Refresh failures expire the previous quote and a later refresh can recover',
    (t) async {
      final q = await _usdQuote(1);
      final clients = <_Delayed>[];
      var changes = 0;
      final feed = TokenPriceFeed(() {
        final c = _Delayed();
        clients.add(c);
        return c;
      }, () => changes++);
      feed.track([_eth]);
      clients.single.send(q);
      clients.single.done.complete();
      await t.pump();
      expect(feed.quote(_eth), same(q));
      expect(feed.quote(_bnb), isNull);
      expect(clients.single.closed, isTrue);
      feed.pull();
      expect(clients, hasLength(1));
      await t.pump(const Duration(seconds: 60));
      clients[1].done.completeError(const FormatException());
      await t.pump();
      await t.pump(const Duration(seconds: 29));
      expect(feed.quote(_eth), same(q));
      await t.pump(const Duration(seconds: 1));
      expect(feed.quote(_eth), isNull);
      expect(changes, 2);
      await t.pump(const Duration(seconds: 30));
      clients[2].send(q);
      clients[2].done.complete();
      await t.pump();
      expect(feed.quote(_eth), same(q));
      feed.close();
      expect(feed.quote(_eth), isNull);
      await t.pump(const Duration(minutes: 3));
      expect(changes, 3);
      expect(clients, hasLength(3));
    },
  );

  testWidgets(
    'Changing token sets isolates cancelled replies, wrong IDs and post-lock callbacks',
    (t) async {
      final q = await _usdQuote(1);
      final bnb = (await _Markets(
        coins: {_bnbKey: _market(2)},
      ).read([_bnb])).single;
      final first = _Delayed(), second = _Delayed();
      final clients = [first, second];
      var changes = 0;
      final feed = TokenPriceFeed(() => clients.removeAt(0), () => changes++);
      feed.track([_eth]);
      first.send(q);
      expect(feed.quote(_eth), same(q));
      feed.track([_bnb]);
      expect(first.closed, isTrue);
      first.send(q);
      first.done.complete();
      second.send(q);
      await t.pump();
      expect(feed.quote(_eth), isNull);
      expect(feed.quote(_bnb), isNull);
      second.send(bnb);
      expect(feed.quote(_bnb), same(bnb));
      feed.close();
      expect(second.closed, isTrue);
      second.send(bnb);
      second.done.complete();
      await t.pump();
      expect(feed.quote(_bnb), isNull);
      expect(changes, 2);
    },
  );

  testWidgets(
    'A multi-token chart waits for one batch, including unavailable quotes',
    (t) async {
      final q = await _usdQuote(1);
      final first = _Delayed(), second = _Delayed();
      final clients = [first, second];
      final states = <bool>[];
      late final TokenPriceFeed feed;
      feed = TokenPriceFeed(
        () => clients.removeAt(0),
        () => states.add(feed.chartWaiting),
      );
      feed.track([_eth, _bnb]);
      first.send(q);
      expect(feed.quote(_eth), q);
      expect(feed.chartWaiting, isTrue);
      first.done.complete();
      await t.pump();
      expect(states, [true, false]);
      expect(feed.quote(_bnb), isNull);
      await t.pump(const Duration(seconds: 60));
      expect(feed.chartWaiting, isTrue);
      second.done.completeError(const FormatException());
      await t.pump();
      expect(feed.chartWaiting, isFalse);
      expect(states.last, isFalse);
      feed.close();
    },
  );

  testWidgets('A stalled feed times out without blocking the next refresh', (
    t,
  ) async {
    final q = await _usdQuote(1);
    final first = _Delayed(), second = _Delayed();
    final clients = [first, second];
    final feed = TokenPriceFeed(() => clients.removeAt(0), () {});
    feed.track([_eth]);
    await t.pump(const Duration(seconds: 45));
    expect(first.closed, isTrue);
    first.send(q);
    first.done.complete();
    expect(feed.quote(_eth), isNull);
    await t.pump(const Duration(seconds: 15));
    second.send(q);
    second.done.complete();
    await t.pump();
    expect(feed.quote(_eth), same(q));
    feed.close();
  });
}
