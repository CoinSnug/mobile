// All requests are intercepted. These fixed quotes are independent of the
// device clock, the linked wallet and the user's chosen fiat currency.
import 'dart:async';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/token_market_history.dart';
import 'package:flutter_test/flutter_test.dart';

const _today = 20814;
const _day = 86400;
const _contract = '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
const _mint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _issuer = 'rMxCKbEDwqr76QuheSUMdEGf4B9xJ8m5De';
const _issue = '524C555344000000000000000000000000000000';
const _ethKey = 'ethereum:' + _contract;
const _bnbKey = 'bsc:' + _contract;
const _solKey = 'solana:' + _mint;
const _xrpKey = 'ripple:' + _issue + '.' + _issuer;
const _label = 'UserLabel';
const _eth = TokenSpec(
  network: Asset.eth,
  address: _contract,
  symbol: _label,
  decimals: 6,
);
const _bnb = TokenSpec(
  network: Asset.bnb,
  address: _contract,
  symbol: _label,
  decimals: 18,
);
const _sol = TokenSpec(
  network: Asset.sol,
  address: _mint,
  symbol: _label,
  decimals: 6,
);
const _xrp = TokenSpec(
  network: Asset.xrp,
  address: _issuer,
  symbol: _label,
  decimals: 96,
  currency: _issue,
);
final _scale = BigInt.from(10).pow(18);
typedef _Json = Map<String, Object?>;
_Json _row(int offset, Object? price, {int drift = 0}) => {
  'timestamp': (_today + 1 - offset) * _day + drift,
  'price': price,
};
_Json _series({int decimals = 6, List<Object?>? rows}) => {
  'symbol': 'IGNORED',
  'confidence': .99,
  'decimals': decimals,
  'prices': rows ?? [_row(1, 2)],
};
TokenSpec _issued(String code) => TokenSpec(
  network: Asset.xrp,
  address: _issuer,
  symbol: _label,
  decimals: 96,
  currency: code,
);

List<TokenSpec> _contracts(int length) => [
  for (var i = 0; i < length; i++)
    TokenSpec(
      network: Asset.eth,
      address: '0x' + (100000 + i).toRadixString(16).padLeft(40, '0'),
      symbol: _label,
      decimals: 6,
    ),
];

class _History {
  _History(this.coins);
  final _Json coins;
  final calls = <Uri>[];
  Future<Map<String, Map<int, BigInt>>> read([
    List<TokenSpec> tokens = const [_eth],
  ]) async {
    final history = PublicTokenHistory(
      request: (u) async {
        calls.add(u);
        return {'coins': coins};
      },
    );
    try {
      return await history.load(tokens, _today);
    } finally {
      history.close();
    }
  }
}

void main() {
  test(
    'A batch contains public identifiers and identical UTC boundaries for all four chains',
    () async {
      final h = _History({
        _ethKey: _series(),
        _bnbKey: _series(decimals: 18, rows: [_row(1, 4)]),
        _solKey: _series(rows: [_row(1, 6)]),
        _xrpKey: _series(rows: [_row(1, 8)]),
      });
      final quotes = await h.read([_eth, _bnb, _sol, _xrp]);
      final url = h.calls.single;
      expect(url.origin, 'https://coins.llama.fi');
      expect(url.path, '/chart/$_ethKey,$_bnbKey,$_solKey,$_xrpKey');
      expect(url.queryParameters, {
        'start': ((_today - 89) * _day).toString(),
        'span': '90',
        'period': '1d',
      });
      expect(url.toString(), isNot(contains(_label)));
      expect(quotes.map((key, value) => MapEntry(key, value[_today - 1])), {
        _eth.id: _scale * BigInt.two,
        _bnb.id: _scale * BigInt.from(4),
        _sol.id: _scale * BigInt.from(6),
        _xrp.id: _scale * BigInt.from(8),
      });
    },
  );

  test(
    'UTC midnight closes the preceding day and exactly 90 days are returned',
    () async {
      final h = _History({
        _ethKey: _series(
          rows: [
            for (int i = 1; i <= 90; i++)
              _row(i, i, drift: i.isOdd ? -195 : 184),
          ],
        ),
      });
      final table = (await h.read())[_eth.id]!;
      expect(table.length, 90);
      expect(table[_today - 90], _scale * BigInt.from(90));
      expect(table[_today - 1], _scale);
      expect(table.containsKey(_today), isFalse);
      expect(table.containsKey(_today - 91), isFalse);
    },
  );

  test(
    'Off-boundary, duplicate and out-of-window observations stay gaps',
    () async {
      final h = _History({
        _ethKey: _series(
          rows: [
            _row(1, 2, drift: 300),
            _row(2, 3, drift: -300),
            _row(3, 4, drift: 301),
            _row(4, 5, drift: -301),
            _row(5, 1),
            _row(5, 2, drift: 12),
            _row(5, 3),
            _row(0, 12),
            _row(91, 10),
            _row(12, 3, drift: 42000),
            null,
            {},
            {'timestamp': 'invalid', 'price': 10},
          ],
        ),
      });
      expect((await h.read())[_eth.id], {
        _today - 1: _scale * BigInt.two,
        _today - 2: _scale * BigInt.from(3),
      });
    },
  );

  test(
    'Prices are in USD per whole token and preserve 18 fixed decimals',
    () async {
      final h = _History({
        _ethKey: _series(
          rows: [
            _row(1, '1.234567890123456789'),
            _row(2, '3.5e-18'),
            _row(3, '4.49e-18'),
            _row(4, 1e-9),
            _row(5, '1e12'),
            _row(6, '0.00000000000000000001'),
          ],
        ),
      });
      expect((await h.read())[_eth.id], {
        _today - 1: BigInt.parse('1234567890123456789'),
        _today - 2: BigInt.from(4),
        _today - 3: BigInt.from(4),
        _today - 4: BigInt.from(1000000000),
        _today - 5: BigInt.from(10).pow(30),
      });
    },
  );

  test('Bad samples cannot supply zero, a peg or a substitute price', () async {
    final values = <Object?>[
      0,
      -1,
      'NaN',
      double.nan,
      double.infinity,
      null,
      {},
      [],
      true,
      '1e100',
      '1e-100',
      '1e+999',
      '1' * 65,
      '01.2.3',
      ' 1',
      '-2',
      '1e13',
      '0',
    ];
    final h = _History({
      _ethKey: _series(
        rows: [for (var i = 0; i < values.length; i++) _row(i + 1, values[i])],
      ),
    });
    expect(await h.read(), isEmpty);
  });

  test(
    'Missing identity, wrong network, wrong decimals or poor quality affect only that token',
    () async {
      for (final bad in [
        {'confidence': .799},
        {'confidence': 1.5},
        {'confidence': double.nan},
        {'confidence': '1'},
        {'decimals': null},
        {'decimals': 18},
        {'decimals': '6'},
        {'decimals': -1},
        {'prices': false},
        {'prices': List.filled(91, _row(1, 2))},
      ]) {
        final h = _History({
          _ethKey: {..._series(), ...bad},
          _solKey.toLowerCase(): _series(),
          'coingecko:$_label': _series(),
          _bnbKey: _series(decimals: 18),
        });
        final quotes = await h.read([_eth, _bnb, _sol]);
        expect(quotes.keys, [_bnb.id], reason: bad.keys.first);
      }
    },
  );

  test(
    'XRP currency case survives in wire hex and punctuation cannot alter a query',
    () async {
      final upper = _issued('USD'),
          lower = _issued('usd'),
          punct = _issued('U?#');
      String key(String bytes) =>
          'ripple:' + '0' * 24 + bytes + '0' * 10 + '.' + _issuer;
      final keys = [key('555344'), key('757364'), key('553F23')];
      final h = _History({
        for (int i = 0; i < keys.length; i++)
          keys[i]: _series(rows: [_row(1, i + 1)]),
        'ripple:USD.$_issuer': _series(rows: [_row(1, 888)]),
      });
      final quotes = await h.read([upper, lower, punct]);
      expect(h.calls.single.path, '/chart/' + keys.join(','));
      expect(h.calls.single.hasFragment, isFalse);
      expect(h.calls.single.queryParameters.length, 3);
      expect(quotes[upper.id]![_today - 1], _scale);
      expect(quotes[lower.id]![_today - 1], _scale * BigInt.two);
      expect(quotes[punct.id]![_today - 1], _scale * BigInt.from(3));
    },
  );

  test(
    'Malformed, noncanonical and conflicting token specifications never leave the device',
    () async {
      final h = _History({});
      expect(
        await h.read([
          _eth,
          const TokenSpec(
            network: Asset.eth,
            address: _contract,
            symbol: _label,
            decimals: 8,
          ),
          const TokenSpec(
            network: Asset.sol,
            address: '$_mint?x',
            symbol: _label,
            decimals: 6,
          ),
          const TokenSpec(
            network: Asset.btc,
            address: _contract,
            symbol: _label,
            decimals: 8,
          ),
          const TokenSpec(
            network: Asset.xrp,
            address: _issuer,
            symbol: _label,
            decimals: 6,
            currency: _issue,
          ),
          for (final v in [
            'XRP',
            'USD?',
            '../',
            '0' * 40,
            '0' * 24 + '555344' + '0' * 10,
            _issue.toLowerCase(),
          ])
            _issued(v),
        ]),
        isEmpty,
      );
      expect(await h.read(_contracts(33)), isEmpty);
      expect(await h.read([]), isEmpty);
      expect(h.calls, isEmpty);
    },
  );

  test(
    'Seven bounded batches cover 32 tokens and a failed batch does not discard its peers',
    () async {
      final groups = <List<String>>[];
      var active = 0, peak = 0;
      final h = PublicTokenHistory(
        request: (url) async {
          final ids = url.pathSegments.last.split(',');
          groups.add(ids);
          ++active;
          if (active > peak) peak = active;
          await Future<void>.delayed(Duration.zero);
          --active;
          if (identical(ids, groups[1]))
            throw TimeoutException('market unavailable');
          return {
            'coins': {for (final id in ids) id: _series()},
          };
        },
      );
      final all = _contracts(32);
      final prices = await h.load(all, _today);
      h.close();
      expect(peak, 3);
      expect(groups.map((g) => g.length), [5, 5, 5, 5, 5, 5, 2]);
      expect(prices.length, 27);
      for (int i = 0; i < 32; i++) {
        expect(prices.containsKey(all[i].id), i < 5 || i >= 10);
      }
    },
  );

  test(
    'Closing cancels a stalled lookup and drops any delayed price',
    () async {
      final pending = Completer<Object?>();
      int calls = 0;
      final h = PublicTokenHistory(
        request: (_) async {
          calls++;
          return pending.future;
        },
      );
      final prices = h.load(_contracts(32), _today);
      h.close();
      h.close();
      expect(await prices, isEmpty);
      pending.complete({
        'coins': {_ethKey: _series()},
      });
      expect(await h.load([_eth], _today), isEmpty);
      expect(calls, 3);
    },
  );

  testWidgets(
    'A stalled market times out with a gap and does not poison the next read',
    (t) async {
      final pending = Completer<Object?>();
      var attempts = 0;
      final h = PublicTokenHistory(
        request: (_) async {
          if (++attempts == 1) return pending.future;
          return {
            'coins': {_ethKey: _series()},
          };
        },
      );
      final prices = h.load([_eth], _today);
      await t.pump(const Duration(seconds: 10));
      expect(await prices, isEmpty);
      final retry = await h.load([_eth], _today);
      expect(retry.keys, [_eth.id]);
      pending.complete(null);
      h.close();
    },
  );
}
