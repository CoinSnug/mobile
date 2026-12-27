import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/movement.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/portfolio_prices.dart';
import 'package:coinsnug_btc/token_ledger.dart';
import 'package:coinsnug_btc/token_portfolio.dart';
import 'package:coinsnug_btc/token_prices.dart';
import 'package:coinsnug_btc/token_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const today = 20111;
final rates = FiatRates.decode(
  '{"data":{"currency":"BTC","rates":{"USD":"10000","AUD":"15000","EUR":"8000","XRP":"5000"}}}',
);
final empty = {for (final a in Asset.values) a: BigInt.zero};
final one = ClosingPrices.scale;
final coins = [
  for (final network in [Asset.eth, Asset.bnb])
    WatchedToken.parse(
      network: network,
      address: '0x${'1' * 40}',
      symbol: 'MATCH',
    ),
];

class _Watch implements TokenReader {
  final values = ['0.004', '0.001'];
  @override
  Future<TokenReading> readToken(WatchedToken t, String account) async =>
      TokenReading(
        amount: values[coins.indexWhere((coin) => coin.id == t.id)],
        decimals: 18,
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TokenSession watch;
  late TokenLedger book;
  late TokenPriceFeed feed;
  late _Watch reader;
  setUp(() async {
    const local = MethodChannel('token.portfolio.test');
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      local,
      (c) async => coins.map((t) => t.toMap()).toList(),
    );
    addTearDown(() => bus.setMockMethodCallHandler(local, null));
    reader = _Watch();
    watch = TokenSession('fixture', const {
      Asset.eth: 'eth',
      Asset.bnb: 'bnb',
    }, local);
    book = TokenLedger();
    await watch.load();
    watch.online(reader);
    await watch.refresh();
    feed = TokenPriceFeed(
      () => PublicTokenPrices(
        request: (u, _) async => {
          'coins': {
            for (final chain in ['ethereum', 'bsc'])
              '$chain:${coins.first.address}': {
                'price': chain == 'ethereum' ? 1 : 2,
                'decimals': 18,
                'confidence': 1,
                'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
              },
          },
        },
      ),
      () {},
    );
    feed.track(coins);
    await Future<void>.delayed(Duration.zero);
  });
  tearDown(() {
    feed.close();
    book.dispose();
    watch.dispose();
  });
  Future<void> seed() async {
    book.sync(
      coins.map((t) => watch.spec(t)!),
      (token, page) async => TokenPage(
        rows: [
          Movement(
            asset: token.network,
            token: token,
            id: '0x${'6' * 64}',
            height: 9,
            time: (today - 4) * secondsPerDay,
            delta: token.parseAmount(
              reader.values[token.network == Asset.eth ? 0 : 1],
            ),
            fee: BigInt.from(900000),
          ),
        ],
        tip: 21,
      ),
    );
    await Future<void>.delayed(Duration.zero);
  }

  TokenPortfolio values(FiatCurrency currency) => TokenPortfolio.read(
    watch: watch,
    ledger: book,
    prices: feed,
    rates: rates,
    currency: currency,
    today: today,
    days: 7,
    closes: {
      for (final t in coins)
        t.id: {
          for (int i = 1; i <= 4; i++)
            today - i: one * BigInt.from(t.network == Asset.eth ? 3 : 4),
        },
    },
  );
  test(
    'Same name and address across networks are priced individually and rounded together',
    () async {
      await seed();
      final result = values(FiatCurrency.usd);
      expect(result.included, 2);
      expect(result.unavailable, 0);
      expect(result.now.cents, BigInt.one);
      expect(result.dailyUsd[today - 1]!.cents, BigInt.two);
      expect(result.dailyUsd[today - 5]!.n, BigInt.zero);
      // Forty satoshis here are USD 0.004. USD 0.004 in tokens plus that
      // amount yields a cent even though the components each round to zero.
      final holdings = {...empty, Asset.btc: BigInt.from(40)};
      expect(
        rates.portfolioCents(
          holdings,
          FiatCurrency.usd,
          tokens: FiatAmount(BigInt.from(4), BigInt.from(1000)),
        ),
        BigInt.one,
      );
    },
  );
  test(
    'Pending caps only affect Now and never reverse a native fee twice',
    () async {
      reader.values[0] = '4';
      reader.values[1] = '1';
      await watch.refresh();
      await seed();
      final spec = watch.spec(coins.first)!;
      watch.pending = () => [
        NativeReservation(
          asset: Asset.eth,
          token: spec,
          id: 'hold',
          cap: spec.parseAmount('1.25'),
          gasCap: BigInt.zero,
          nonce: 9,
          amount: spec.parseAmount('2.75'),
          fee: BigInt.one,
          time: today * secondsPerDay,
        ),
      ];
      final result = values(FiatCurrency.usd);
      expect(result.now.cents, BigInt.from(325));
      expect(result.dailyUsd[today - 1]!.cents, BigInt.from(1600));
      expect(watch.observedUnits(coins.first), spec.parseAmount('4'));
      expect(watch.reading(coins.first)!.amount, '1.25');
    },
  );
  test(
    'Live rates and historical USD conversions use their own dates across currencies',
    () async {
      reader.values[0] = '10';
      reader.values[1] = '2';
      await watch.refresh();
      await seed();
      for (final (currency, now, then) in [
        (FiatCurrency.usd, 1400, 3800),
        (FiatCurrency.aud, 2100, 7600),
        (FiatCurrency.eur, 1120, 3040),
      ]) {
        final result = values(currency);
        expect(
          rates.portfolioCents(empty, currency, tokens: result.now),
          BigInt.from(now),
        );
        final price = ClosingPrices(currency, today, {}, {
          today - 1: currency == FiatCurrency.aud
              ? one ~/ BigInt.two
              : one * BigInt.from(5) ~/ BigInt.from(4),
        });
        expect(
          price.cents(empty, today - 1, tokenUsd: result.dailyUsd[today - 1]),
          BigInt.from(then),
        );
        if (currency != FiatCurrency.usd)
          expect(
            price.cents(empty, today - 2, tokenUsd: result.dailyUsd[today - 2]),
            isNull,
          );
      }
    },
  );
  test(
    'Negative issued currency amounts debit the total, including amounts below one cent',
    () {
      final debt = FiatAmount(BigInt.from(-115), BigInt.from(1000));
      expect(
        rates.portfolioCents(empty, FiatCurrency.usd, tokens: debt),
        BigInt.from(-12),
      );
      expect(FiatRates.money(debt.cents, FiatCurrency.usd), r'−$0.12');
      expect(
        ClosingPrices(
          FiatCurrency.usd,
          today,
          {},
          {},
        ).cents(empty, today - 1, tokenUsd: debt),
        BigInt.from(-12),
      );
    },
  );
  test(
    'A missing quote is excluded once, and a zero balance does not require a price',
    () async {
      reader.values[0] = '0';
      await watch.refresh();
      feed.close();
      final result = values(FiatCurrency.usd);
      expect(result.unavailable, 1);
      expect(result.now.n, BigInt.zero);
      expect(result.included, 0);
    },
  );
}
