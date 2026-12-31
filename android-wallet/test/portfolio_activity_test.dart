import 'eth_activity_test.dart' show EtherFixture;
import 'package:coinsnug_btc/token_market_history.dart';
import 'package:coinsnug_btc/token_prices.dart';
import 'package:coinsnug_btc/token_mark.dart';
import 'package:coinsnug_btc/portfolio.dart' show Movement;
import 'dart:async';
import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/native_session.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/portfolio_activity.dart';
import 'package:coinsnug_btc/portfolio_graph.dart';
import 'package:coinsnug_btc/portfolio_prices.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final _quotes = FiatRates.decode(
  '{"data":{"currency":"BTC","rates":{"USD":"50600","AUD":"76731","EUR":"44783","ETH":"20","SOL":"436","BNB":"81","XRP":"28290","USDT":"50605"}}}',
);

class _Prices extends Fake implements MarketHistory {
  @override
  Future<ClosingPrices> load(FiatCurrency currency, int today) async {
    const samples = [
      100,
      98,
      96,
      96,
      97,
      96,
      93,
      94,
      89,
      87,
      89,
      88,
      86,
      86,
      90,
      92,
      91,
      89,
      90,
      87,
      86,
      86,
      85,
      82,
      84,
      83,
      84,
      80,
      79,
      82,
      81,
    ];
    return ClosingPrices(currency, today, {
      for (final asset in Asset.values)
        asset: {
          for (int i = 1; i <= 90; i++)
            today - i:
                ClosingPrices.scale *
                BigInt.from([50600, 2530, 116, 624, 2, 1][asset.index]) *
                BigInt.from(
                  asset == Asset.usdt ? 100 : samples[i % samples.length],
                ) ~/
                BigInt.from(100),
        },
    }, {});
  }

  @override
  void close() {}
}

class _DelayedPrices extends _Prices {
  _DelayedPrices(this.gate);
  final Future<void> gate;
  @override
  Future<ClosingPrices> load(FiatCurrency currency, int today) async {
    await gate;
    return super.load(currency, today);
  }
}

class _Public extends Fake implements NativeService {
  final unavailable = <Asset>{};
  final reads = <Asset>[];
  final balances = <Asset, BigInt>{};
  final checks = <(Asset, String)>[];
  final results = <String, NativeStatus?>{};
  Completer<NativeStatus>? delayed;
  @override
  Future<NativeStatus> status(Asset asset, String id, {String? sender}) async {
    checks.add((asset, id));
    final result = delayed;
    if (result != null) return result.future;
    if (results.containsKey(id) && results[id] == null)
      throw TimeoutException('unavailable');
    return results[id] ?? NativeStatus.unknown;
  }

  @override
  Future<BigInt> balance(Asset asset, String address) async {
    reads.add(asset);
    if (unavailable.contains(asset)) throw TimeoutException('balance');
    return balances[asset] ?? defaultBalance(asset);
  }

  BigInt defaultBalance(Asset asset) => asset.parseAmount(
    ['0.002', '1.24836', '42.1', '0.32457', '250', '1250.75'][asset.index],
  );
  @override
  void close() {}
}

class _SavedToken implements TokenReader, TokenMarketHistory {
  final token = WatchedToken.parse(
    network: Asset.eth,
    address: '0x1111111111111111111111111111111111111111',
    symbol: 'SAMPLE',
  );
  bool noHistory = false, gap = false, fail = false;
  int requests = 0, closed = 0;
  Completer<void>? pause;
  late final feed = TokenPriceFeed(
    () => PublicTokenPrices(
      request: (url, body) async => {
        'coins': {
          'ethereum:${token.address}': {
            'price': 2,
            'decimals': 6,
            'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
            'confidence': .99,
          },
        },
      },
    ),
    () {},
  );
  @override
  Future<TokenReading> readToken(WatchedToken watched, String address) async {
    if (fail) throw const NativeError('No balance');
    return const TokenReading(amount: '10', decimals: 6);
  }

  @override
  Future<Map<String, Map<int, BigInt>>> load(
    List<TokenSpec> specs,
    int today,
  ) async {
    requests++;
    expectSync(specs.single.id, token.id);
    await pause?.future;
    return {
      if (!noHistory)
        token.id: {
          for (final i in [1, 2, 3])
            if (i != 2 || !gap)
              today - i: ClosingPrices.scale * BigInt.from(6 - i),
        },
    };
  }

  @override
  void close() => closed++;

  Future<void> install(WidgetTester t, _Wallet w) async {
    w.feed = feed;
    feed.track([token]);
    w.tokens.add(token);
    final watch = w.session.watch;
    watch.online(this);
    await watch.load();
    await watch.refresh();
    final type = watch.spec(token)!;
    w.session.tokenLog.sync(
      [type],
      (spec, page) async => TokenPage(
        tip: 201,
        rows: [
          for (final (n, age) in [(3, 3), (7, 0)])
            Movement(
              asset: Asset.eth,
              token: type,
              id: '0x${'$n' * 64}',
              time: (w.now - age) * 86400 + 1,
              height: 200 - age,
              delta: type.parseAmount('$n'),
              fee: BigInt.from(111),
            ),
        ]..sort((a, b) => b.height.compareTo(a.height)),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    await t.pumpAndSettle();
  }
}

class _Wallet {
  TokenPriceFeed? feed;
  final bus = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final addresses = {
    for (final a in Asset.values.skip(1)) a: a.evm ? 'ethereum' : a.symbol,
  };
  final _Public rpc = _Public();
  NativeRpc? live;
  MarketHistory Function() openMarket = _Prices.new;
  final tokens = <WatchedToken>[];
  final methods = <String>[];
  final holds = <String, String>{};
  Map<String, PendingSend> approved = const {};
  PaymentLog? bitcoin;
  int pulls = 0;
  bool failRefresh = false, failedToken = false;
  int? incoming;
  final firstReply = <Asset, Future<Object?>>{};
  final ethCursors = <String?>[];
  final ethReplies = <Map<String, Object?>>[];
  final solCursors = <String?>[];
  final solReplies = <Map<String, Object?>>[];

  String? savedHistory;
  int saves = 0;
  final visits = <String>[];
  late final session = NativeSession(
    'fixture',
    addresses,
    const MethodChannel('test.activities'),
    () => live ?? rpc,
    () {},
  );
  final now = utcDay(DateTime.now());
  bool fail = false;
  Completer<Object?>? delayed;
  Future<Object?> handle(MethodCall call) async {
    methods.add(call.method);
    if (call.method == 'watchAccounts') {
      expectSync(
        (call.arguments as Map).keys,
        unorderedEquals(['ETH', 'SOL', 'BNB', 'XRP']),
      );
      return true;
    }
    if (call.method == 'pollAccounts') return true;
    if (call.method != 'history') return false;
    final [network, owner, cursor] = call.arguments as List;
    visits.add(network);
    final a = Asset.values.firstWhere((a) => a.symbol == network);
    expectSync(owner, addresses[a]);
    final scripted = firstReply.remove(a);
    if (scripted != null) return scripted;
    if (a == Asset.eth) {
      ethCursors.add(cursor);
      if (ethReplies.isNotEmpty) return ethReplies.removeAt(0);
    }
    if (a == Asset.sol) {
      solCursors.add(cursor);
      if (solReplies.isNotEmpty) return solReplies.removeAt(0);
    }
    if (a == Asset.sol && fail) throw PlatformException(code: 'offline');
    if (a == Asset.sol && delayed != null) return delayed!.future;
    Map<String, Object> tx(
      Asset coin,
      String digit,
      int ago,
      BigInt delta, {
      BigInt? fee,
    }) => {
      'asset': coin.symbol,
      'height': 1000 - ago,
      'time': (now - ago) * 86400 + 120,
      'id': coin == Asset.sol
          ? '${'x' * 85}$digit'
          : coin == Asset.xrp
          ? digit * 64
          : '0x${digit * 64}',
      'delta': delta.toString(),
      'fee': '${fee ?? BigInt.zero}',
      'failed': false,
    };
    if (a == Asset.bnb && incoming != null) {
      return {
        'complete': true,
        'tip': 999,
        'next': null,
        'rows': [if (incoming != 0) tx(a, 'a', 0, BigInt.from(10))],
      };
    }
    final amount = rpc.balances[a] ?? rpc.defaultBalance(a);
    final gas = BigInt.from(12500000000000);
    final sent = Asset.sol.parseAmount('2.350005');
    return {
      'complete': true,
      'tip': 1001,
      'next': null,
      'rows': [
        if (a == Asset.eth) ...[
          tx(Asset.usdt, '1', 0, Asset.usdt.parseAmount('350.75')),
          tx(a, '2', 2, Asset.eth.parseAmount('0.125')),
          {...tx(a, '3', 6, -gas, fee: gas), 'failed': failedToken},
          if (!failedToken)
            tx(Asset.usdt, '3', 6, -Asset.usdt.parseAmount('100')),
          tx(a, '4', 100, amount + gas - Asset.eth.parseAmount('0.125')),
          tx(Asset.usdt, '5', 100, Asset.usdt.parseAmount('1000')),
        ] else if (a == Asset.sol) ...[
          tx(a, '6', 1, -sent, fee: BigInt.from(5000)),
          tx(a, '7', 100, amount + sent),
        ] else if (a == Asset.bnb) ...[
          tx(
            a,
            '8',
            3,
            -Asset.bnb.parseAmount('0.05002'),
            fee: Asset.bnb.parseAmount('0.00002'),
          ),
          tx(a, '9', 100, amount + Asset.bnb.parseAmount('0.05002')),
        ] else ...[
          {...tx(a, '1', 4, Asset.xrp.parseAmount('75')), 'tag': 0},
          tx(a, '2', 100, amount - Asset.xrp.parseAmount('75')),
        ],
      ],
    };
  }

  Future<void> start(
    WidgetTester t, {
    bool offline = false,
    bool small = false,
    bool bitcoinSyncing = false,
    _SavedToken? token,
  }) async {
    bus.setMockMethodCallHandler(session.local, (call) async {
      if (call.method == 'readActivity') return savedHistory ?? '';
      if (call.method == 'writeActivity') {
        savedHistory = (call.arguments as Map)['data'] as String;
        saves++;
        return true;
      }
      if (call.method == 'readTokens')
        return tokens.map((t) => t.toMap()).toList();
      if (call.method == 'readNativeHolds') return Map.of(holds);
      if (call.method != 'replaceNativeHold') throw StateError(call.method);
      final [owner, symbol, before, next] = (call.arguments as List)
          .cast<String>();
      if (owner != 'fixture' || (holds[symbol] ?? '') != before) return false;
      if (next.isEmpty) {
        holds.remove(symbol);
      } else {
        holds[symbol] = next;
      }
      return true;
    });
    bus.setMockMethodCallHandler(NativeSession.observation, handle);
    addTearDown(() {
      bus.setMockMethodCallHandler(session.local, null);
      bus.setMockMethodCallHandler(NativeSession.observation, null);
      session.close();
    });
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = small ? const Size(320, 640) : const Size(393, 852);
    addTearDown(t.view.reset);
    await session.restore();
    if (tokens.isNotEmpty) await session.watch.load();
    if (!offline) {
      session.online();
      await t.pump();
    }
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: t.view.physicalSize,
            textScaler: TextScaler.linear(small ? 2 : 1),
          ),
          child: Scaffold(
            backgroundColor: Snug.paper,
            body: PortfolioActivity(
              bitcoinSyncing: bitcoinSyncing,
              bitcoin: BitcoinResults(
                approved: approved,
                history:
                    bitcoin ??
                    PaymentLog(900000, [
                      Payment(
                        'b' * 64,
                        200000,
                        0,
                        899998,
                        (now - 10) * 86400,
                        false,
                      ),
                    ], false),
                sats: false,
                offline: offline,
                refresh: () async {},
                refreshing: false,
              ),
              session: session,
              btc: 200000,
              adjusted: 200000,
              currency: FiatCurrency.usd,
              rates: _quotes,
              refresh: () async {
                pulls++;
                if (failRefresh) throw TimeoutException('offline');
                await session.refresh();
              },
              openMarket: openMarket,
              tokenPrices: token?.feed,
              openTokenMarket: () =>
                  token ?? (throw StateError('Unexpected market request')),
            ),
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  Future<void> close(WidgetTester t) async {
    feed?.close();
    session.close();
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  }
}

Future<void> _tap(WidgetTester t, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
  }
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  Finder key(String name) => find.byKey(ValueKey(name));
  void noWarning() {
    expect(find.textContaining('History may be incomplete'), findsNothing);
    expect(find.textContaining('Pull to retry'), findsNothing);
    expect(find.textContaining('Some checks failed'), findsNothing);
  }

  PortfolioGraph graph(WidgetTester t) =>
      t.widget<PortfolioGraph>(find.byType(PortfolioGraph));

  void noNetworkWarning() {
    expect(key('activity-retry'), findsNothing);
    expect(find.textContaining('failed to load'), findsNothing);
    expect(find.text('Retry'), findsNothing);
  }

  testWidgets('Staggered networks publish one history after the final reply', (
    t,
  ) async {
    final w = _Wallet();
    final sol = Completer<Object?>();
    final xrp = Completer<Object?>();
    w.firstReply[Asset.sol] = sol.future;
    w.firstReply[Asset.xrp] = xrp.future;
    await w.start(t);
    Future<Object?> reply(Asset asset) => w.handle(
      MethodCall('history', [asset.symbol, w.addresses[asset], null]),
    );
    expect(graph(t).liveTotal, isNotNull);
    expect(graph(t).samples, everyElement(isNull));
    expect(key('portfolio-loading'), findsOneWidget);
    expect(key('tx-BTC:${'b' * 64}'), findsOneWidget);
    sol.complete(await reply(Asset.sol));
    await t.pump(const Duration(milliseconds: 540));
    await t.pump();
    expect(graph(t).samples, everyElement(isNull));
    expect(key('portfolio-loading'), findsOneWidget);
    xrp.complete(await reply(Asset.xrp));
    await t.pumpAndSettle();
    expect(graph(t).samples, everyElement(isNotNull));
    expect(graph(t).samples.last, graph(t).liveTotal);
    expect(graph(t).excluded, isEmpty);
    expect(key('portfolio-loading'), findsNothing);
    final points = graph(t).samples;
    final slow = Completer<Object?>();
    w.firstReply[Asset.sol] = slow.future;
    await t.pump(const Duration(seconds: 60));
    await t.pump(const Duration(milliseconds: 200));
    expect(graph(t).samples, orderedEquals(points));
    expect(key('portfolio-loading'), findsNothing);
    slow.complete(await reply(Asset.sol));
    await t.pumpAndSettle();
    expect(graph(t).samples, orderedEquals(points));
    await w.close(t);
  });

  testWidgets(
    'Delayed token closes never flash a native-only curve for the new scope',
    (t) async {
      final w = _Wallet();
      final token = _SavedToken()..pause = Completer<void>();
      await w.start(t, token: token);
      final native = graph(t);
      await token.install(t, w);
      expect(graph(t).liveTotal, native.liveTotal! + BigInt.from(2000));
      expect(graph(t).samples, everyElement(isNull));
      expect(key('portfolio-loading'), findsOneWidget);
      token.pause!.complete();
      await t.pumpAndSettle();
      expect(graph(t).samples[29], native.samples[29]! + BigInt.from(1500));
      expect(graph(t).samples.last, graph(t).liveTotal);
      expect(key('portfolio-loading'), findsNothing);
      await w.close(t);
    },
  );

  testWidgets(
    'Token transfers, day-specific prices and filters preserve the complete portfolio',
    (t) async {
      final wallet = _Wallet();
      final market = _SavedToken();
      await wallet.start(t, token: market);
      final native = graph(t);
      expect(native.samples, everyElement(isNotNull));
      await market.install(t, wallet);
      final chart = graph(t);
      expect(chart.liveTotal, native.liveTotal! + BigInt.from(2000));
      expect(chart.samples.last, chart.liveTotal);
      expect(find.text(r'Includes 1 custom token · $20.00'), findsOneWidget);
      expect(find.text('Total portfolio'), findsOneWidget);
      expect(chart.samples.first, native.samples.first);
      expect(chart.samples[28], native.samples[28]! + BigInt.from(1200));
      expect(chart.samples[29], native.samples[29]! + BigInt.from(1500));
      expect(market.requests, 1);
      await _tap(t, key('filter-ETH'));
      expect(graph(t).samples, orderedEquals(chart.samples));
      for (final range in [7, 90, 30]) {
        await _tap(t, find.text('${range}D'));
        final viewed = graph(t);
        expect(viewed.samples, hasLength(range + 1));
        expect(viewed.samples[range - 1], chart.samples[29]);
        expect(viewed.samples.last, chart.liveTotal);
      }
      expect(market.requests, 1);
      await wallet.close(t);
    },
  );

  testWidgets(
    'Missing daily price breaks only its point, current quote still counts',
    (t) async {
      final w = _Wallet();
      final token = _SavedToken()..gap = true;
      await w.start(t, token: token);
      final base = graph(t);
      await token.install(t, w);
      final points = graph(t).samples;
      expect(points.where((e) => e == null), hasLength(1));
      expect(points[28], isNull);
      expect(points[29], base.samples[29]! + BigInt.from(1500));
      expect(points.last, base.samples.last! + BigInt.from(2000));
      expect(find.text('Balance change'), findsNothing);
      await w.close(t);
    },
  );

  testWidgets(
    'A live-only holding is priced without adding a fictitious jump to the line',
    (t) async {
      final w = _Wallet();
      final token = _SavedToken()..noHistory = true;
      await w.start(t, token: token, small: true);
      final base = graph(t);
      await token.install(t, w);
      final point = graph(t);
      expect(point.liveTotal, base.liveTotal! + BigInt.from(2000));
      expect(point.samples, orderedEquals(base.samples));
      expect(
        t.widget<Text>(key('portfolio-total')).data,
        FiatRates.money(point.liveTotal!, FiatCurrency.usd),
      );
      expect(
        find.textContaining('Chart excludes 1 custom token'),
        findsOneWidget,
      );
      expect(find.text('Balance change'), findsNothing);
      expect(t.takeException(), isNull);
      await w.close(t);
    },
  );

  testWidgets(
    'A provider failure changes the total into a labelled subtotal and never uses the last balance',
    (t) async {
      final w = _Wallet();
      final token = _SavedToken();
      await w.start(t, token: token);
      final base = graph(t);
      await token.install(t, w);
      token.fail = true;
      await w.session.watch.refresh();
      await t.pumpAndSettle();
      expect(graph(t).liveTotal, base.liveTotal);
      expect(find.text('Priced assets'), findsOneWidget);
      expect(find.textContaining('Missing price or balance'), findsOneWidget);
      token.fail = false;
      await w.session.watch.refresh();
      await t.pumpAndSettle();
      expect(graph(t).liveTotal, base.liveTotal! + BigInt.from(2000));
      expect(find.text('Priced assets'), findsNothing);
      await w.close(t);
    },
  );

  testWidgets('Activity ignores delayed token prices after the wallet closes', (
    t,
  ) async {
    final w = _Wallet();
    final token = _SavedToken()..pause = Completer<void>();
    await w.start(t, token: token);
    await token.install(t, w);
    expect(token.requests, 1);
    expect(token.closed, 0);
    await w.close(t);
    expect(token.closed, 1);
    token.pause!.complete();
    await t.pump();
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Custom transfers appear in All with exact token receipts, without a filter or fiat estimates',
    (t) async {
      final w = _Wallet();
      final watched = WatchedToken.parse(
        network: Asset.eth,
        address: '0x1111111111111111111111111111111111111111',
        symbol: 'TEST',
      );
      w.tokens.add(watched);
      final type = TokenSpec(
        network: Asset.eth,
        address: watched.address,
        symbol: 'TEST',
        decimals: 18,
      );
      await w.start(t);
      final items = [
        for (final n in [1234567891234567890, -51])
          Movement(
            asset: Asset.eth,
            id: '0x${(n > 0 ? '7' : 'a') * 64}',
            time: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 10,
            height: 200,
            delta: BigInt.from(n),
            fee: BigInt.from(n > 0 ? 0 : 31000),
            token: type,
          ),
      ];
      w.session.tokenLog.sync([
        type,
      ], (token, cursor) async => TokenPage(rows: items, tip: 201));
      await t.pumpAndSettle();
      expect(key('filter-TEST'), findsNothing);
      expect(find.byType(TokenMark), findsNWidgets(2));
      expect(find.text('+1.23456789 TEST'), findsOneWidget);
      expect(find.text('−0.000000000000000051 TEST'), findsOneWidget);
      expect(find.text('+1.23456789123456789 TEST'), findsNothing);
      expect(t.takeException(), isNull);
      await _tap(t, key('tx-${items.first.key}'));
      expect(
        t.widget<Text>(key('receipt-amount')).data,
        '+1.23456789123456789 TEST',
      );
      expect(find.text(watched.address), findsOneWidget);
      expect(
        t
            .widgetList<TokenMark>(find.byType(TokenMark))
            .any(
              (mark) =>
                  mark.size == 46 &&
                  mark.address == watched.address &&
                  !mark.badge,
            ),
        isTrue,
      );
      expect(find.text('Custom token'), findsOneWidget);
      expect(find.text('Ethereum'), findsOneWidget);
      expect(find.text('Confirmations'), findsOneWidget);
      t
          .state<PortfolioActivityState>(find.byType(PortfolioActivity))
          .dismissPanel();
      await t.pumpAndSettle();
      await _tap(t, key('filter-ETH'));
      expect(key('tx-${items.first.key}'), findsNothing);
      expect(key('tx-${items.last.key}'), findsNothing);
      await _tap(t, key('filter-all'));
      expect(key('tx-${items.last.key}'), findsOneWidget);
      await _tap(t, key('activity-search'));
      await t.enterText(key('activity-query'), '1.23456789123456789 TEST');
      await t.pumpAndSettle();
      expect(key('tx-${items.first.key}'), findsOneWidget);
      expect(key('tx-${items.last.key}'), findsNothing);
      await w.close(t);
    },
  );
  final solId = "${'x' * 85}6";
  const explorer = MethodChannel('com.coinsnug.bitcoin/explorer');
  for (final (a, id, expected) in [
    (Asset.btc, 'b' * 64, '+0.002 BTC'),
    (Asset.eth, '0x${'2' * 64}', '+0.125 ETH'),
    (Asset.sol, solId, '−2.35 SOL'),
    (Asset.bnb, '0x${'8' * 64}', '−0.05 BNB'),
    (Asset.xrp, '1' * 64, '+75 XRP'),
    (Asset.usdt, '0x${'3' * 64}', '−100 USDT'),
  ]) {
    testWidgets(
      '${a.symbol} opens one modal, copies the exact ID and launches only the selected explorer',
      (t) async {
        final w = _Wallet();
        final links = <Object?>[], copied = <String>[];
        w.bus.setMockMethodCallHandler(explorer, (call) async {
          expectSync(call.method, 'openReceipt');
          links.add(call.arguments);
          return true;
        });
        w.bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData')
            copied.add((call.arguments as Map)['text'] as String);
          return null;
        });
        addTearDown(() {
          w.bus.setMockMethodCallHandler(explorer, null);
          w.bus.setMockMethodCallHandler(SystemChannels.platform, null);
        });
        await w.start(t);
        await _tap(t, key('filter-${a.symbol}'));
        final tx = key('tx-${a.symbol}:$id');
        await _tap(t, tx);
        expect(find.text('Transaction details'), findsOneWidget);
        expect(key('receipt-${a.symbol}:$id'), findsOneWidget);
        expect(t.widget<Text>(key('receipt-amount')).data, expected);
        expect(key('filter-all').hitTestable(), findsNothing);
        expect(find.text(id), findsOneWidget);
        expect(find.text(a.networkLabel), findsOneWidget);
        expect(find.text('Local time'), findsOneWidget);
        if (a == Asset.sol) {
          expect(find.text('Finalized'), findsOneWidget);
          expect(find.text('Slot'), findsOneWidget);
          expect(find.text('0.000005 SOL'), findsOneWidget);
          expect(find.text('−2.350005 SOL'), findsOneWidget);
        }
        if (a == Asset.xrp) {
          expect(find.text('Ledger'), findsOneWidget);
          expect(find.text('Destination tag'), findsOneWidget);
          expect(find.text('0'), findsOneWidget);
        }
        if (a == Asset.usdt) expect(find.text(usdtContract), findsOneWidget);
        expect(links, isEmpty);
        await _tap(t, key('copy-id'));
        expect(copied, [id]);
        expect(find.text('ID copied'), findsOneWidget);
        await _tap(t, key('receipt-explorer'));
        expect(links, [
          [a.symbol, id],
        ]);
        await _tap(t, key('activity-close'));
        expect(key('activity-barrier'), findsNothing);
        expect(tx, findsOneWidget);
        expect(w.rpc.checks, isEmpty);
        await w.close(t);
      },
    );
  }
  testWidgets('Offline BTC receipt omits web links and current value', (
    t,
  ) async {
    final w = _Wallet();
    await w.start(t, offline: true);
    await _tap(t, key('tx-BTC:${'b' * 64}'));
    expect(find.text('Transaction details'), findsOneWidget);
    expect(key('receipt-explorer'), findsNothing);
    expect(find.textContaining('USD now'), findsNothing);
    expect(find.text('Check status'), findsNothing);
    await t.tapAt(const Offset(10, 12));
    await t.pumpAndSettle();
    expect(key('activity-barrier'), findsNothing);
    expect(w.methods, isEmpty);
    await w.close(t);
  });
  testWidgets(
    'Local search and combined filters preserve the portfolio and reset without new RPC calls',
    (t) async {
      final w = _Wallet();
      await w.start(t);
      final calls = w.visits.length;
      final chart = t
          .widget<PortfolioGraph>(find.byType(PortfolioGraph))
          .samples;
      await _tap(t, key('activity-search'));
      await t.enterText(key('activity-query'), 'sOl 2.35');
      await t.pumpAndSettle();
      expect(key('tx-SOL:$solId'), findsOneWidget);
      expect(key('tx-USDT:0x${'1' * 64}'), findsNothing);
      await _tap(t, key('activity-filters'));
      await _tap(t, key('criterion-Confirmed'));
      await _tap(t, key('criterion-Received'));
      await _tap(t, key('activity-apply'));
      expect(find.text('No matching transactions yet.'), findsOneWidget);
      await _tap(t, find.text('Clear filters'));
      expect(key('tx-USDT:0x${'1' * 64}'), findsOneWidget);
      expect(
        t.widget<PortfolioGraph>(find.byType(PortfolioGraph)).samples,
        chart,
      );
      expect(w.visits.length, calls);
      await w.close(t);
    },
  );
  testWidgets(
    'SOL retry repairs a missing middle signature and supports browsing beyond it',
    (t) async {
      String id(int i) => '${'j' * 80}$i';
      Map<String, Object?> page(
        List<int> nums, {
        int? next,
        int? older,
        bool ok = true,
      }) => {
        'tip': 1001,
        'complete': ok,
        'next': next == null ? null : id(next),
        if (older != null) 'older': id(older),
        'rows': [
          for (final n in nums)
            {
              'asset': 'SOL',
              'height': 900 + n,
              'id': id(n),
              'time': 1700000000 + n,
              'fee': '0',
              'delta': '1',
              'failed': false,
            },
        ],
      };
      final w = _Wallet();
      w.solReplies.addAll([
        page([7, 5], next: 7, older: 5, ok: false),
        page([4, 3]),
        page([6, 5, 4, 3]),
      ]);
      await w.start(t);
      noNetworkWarning();
      await t.pump(const Duration(milliseconds: 9600));
      noWarning();
      expect(key('activity-retry'), findsOneWidget);
      await _tap(t, key('filter-SOL'));
      noWarning();
      await _tap(t, key('history-beyond-gap'));
      expect(w.solCursors, [null, id(5)]);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -440));
      await t.pumpAndSettle();
      await _tap(t, key('retry-SOL'));
      expect(w.solCursors, [null, id(5), id(7)]);
      noWarning();
      expect(key('activity-retry'), findsNothing);
      for (final n in [7, 6, 5, 4, 3]) {
        expect(key('tx-SOL:${id(n)}'), findsOneWidget);
      }
      await _tap(t, key('tx-SOL:${id(6)}'));
      expect(t.widget<Text>(key('receipt-amount')).data, '+0.000000001 SOL');
      await w.close(t);
      expect(key('activity-barrier'), findsNothing);
    },
  );
  testWidgets(
    'Compact receipt closes by swipe, filters retain the selected asset',
    (t) async {
      final w = _Wallet();
      await w.start(t, small: true);
      await _tap(t, key('filter-SOL'));
      await _tap(t, key('tx-SOL:$solId'));
      await _tap(t, key('copy-id'));
      expect(t.takeException(), isNull);
      await t.fling(
        find.text('Transaction details'),
        const Offset(0, 140),
        650,
      );
      await t.pumpAndSettle();
      expect(key('activity-barrier'), findsNothing);
      expect(key('tx-USDT:0x${'1' * 64}'), findsNothing);
      await w.close(t);
    },
  );

  testWidgets(
    'Two restored ETH sends check independently and retain their receipts after settlement',
    (t) async {
      final w = _Wallet();
      final first = '0x${'a' * 64}', second = '0x${'b' * 64}';
      w.holds['ETH'] =
          '$first:100:-:7:4000000000000000:21000000000000:1700000001|'
          '$second:80:-:8:5000000000000000:21000000000000:1700000000';
      w.rpc.results[first] = NativeStatus.pending;
      await w.start(t);
      w.rpc.checks.clear();
      await _tap(t, find.byKey(const ValueKey('filter-ETH')));
      expect(find.byKey(ValueKey('tx-ETH:$second')), findsOneWidget);
      await _tap(t, find.byKey(ValueKey('tx-ETH:$first')));
      final button = find.byKey(ValueKey('status-ETH:$first'));
      expect(
        t.widget<Text>(find.byKey(const ValueKey('receipt-amount'))).data,
        '−0.004 ETH',
      );
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      expect(t.getSize(button).height, greaterThanOrEqualTo(44));
      w.rpc.delayed = Completer<NativeStatus>();
      await t.tap(button);
      await t.pump();
      expect(find.text('Checking status…'), findsOneWidget);
      expect(w.rpc.checks, [(Asset.eth, first)]);
      w.rpc.delayed!.complete(NativeStatus.pending);
      w.rpc.delayed = null;
      await t.pumpAndSettle();
      expect(
        find.textContaining('Still waiting for confirmation'),
        findsOneWidget,
      );
      w.rpc.results[first] = null;
      await _tap(t, button);
      expect(find.textContaining('Couldn’t check the network'), findsOneWidget);
      w.rpc.results[first] = NativeStatus.unknown;
      await _tap(t, button);
      expect(find.textContaining('No verified receipt yet'), findsOneWidget);
      w.rpc.results[first] = NativeStatus.success;
      await _tap(t, button);
      expect(find.text('Confirmed · Indexing'), findsOneWidget);
      expect(find.textContaining('Payment confirmed'), findsOneWidget);
      expect(button, findsNothing);
      expect(w.session.pending.single.id, second);
      expect(w.rpc.checks.every((item) => item == (Asset.eth, first)), isTrue);
      await w.close(t);
    },
  );

  testWidgets(
    'Large-text legacy status remains reachable and respects a lock during the check',
    (t) async {
      final w = _Wallet();
      final id = '0x${'f' * 64}';
      w.holds['ETH'] = id;
      await w.start(t, small: true);
      await _tap(t, find.byKey(const ValueKey('filter-ETH')));
      final receipt = find.byKey(ValueKey('tx-ETH:$id'));
      await t.dragUntilVisible(
        receipt,
        find.byType(CustomScrollView),
        const Offset(0, -150),
      );
      await _tap(t, receipt);
      final action = find.byKey(ValueKey('status-ETH:$id'));
      await t.ensureVisible(action);
      await t.pumpAndSettle();
      final pending = w.rpc.delayed = Completer<NativeStatus>();
      await t.tap(action);
      await t.pump();
      expect(find.text('Checking status…'), findsOneWidget);
      await w.close(t);
      pending.complete(NativeStatus.success);
      await t.pump();
      expect(w.holds['ETH'], id);
      expect(find.textContaining('Payment confirmed'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'A reverted USDT receipt shows the attempted amount and actual ETH gas only',
    (t) async {
      final w = _Wallet()..failedToken = true;
      final id = '0x${'3' * 64}';
      w.holds['USDT'] = '$id:500:600:11:100000000:65000000000000:1900000000';
      w.rpc.results[id] = NativeStatus.failed;
      await w.start(t);
      await _tap(t, find.byKey(ValueKey('tx-USDT:$id')));
      expect(find.byKey(ValueKey('tx-ETH:$id')), findsNothing);
      expect(find.text('−100 USDT'), findsNothing);
      expect(find.text('No USDT was transferred.'), findsOneWidget);
      expect(find.text('Attempted amount'), findsOneWidget);
      expect(find.text('100 USDT'), findsOneWidget);
      expect(find.text('Network fee'), findsOneWidget);
      expect(find.text('0.0000125 ETH'), findsOneWidget);
      expect(find.byKey(const ValueKey('activity-barrier')), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('activity-close')));
      expect(find.text('Check status'), findsNothing);
      await _tap(t, find.byKey(const ValueKey('filter-ETH')));
      expect(find.byKey(ValueKey('tx-ETH:$id')), findsOneWidget);
      await w.close(t);
    },
  );

  testWidgets(
    'Bitcoin recovery is available with no ledger entries and refresh never asserts settlement',
    (t) async {
      final id = 'a' * 64;
      final w = _Wallet()
        ..bitcoin = PaymentLog.empty
        ..approved = Outbox.decode(id).items;
      await w.start(t);
      final tools = find.text('Bitcoin receipts, notes and retries');
      expect(tools, findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('filter-BTC')));
      expect(tools, findsOneWidget);
      await _tap(t, find.byKey(ValueKey('tx-BTC:$id')));
      final button = find.byKey(ValueKey('status-BTC:$id'));
      await _tap(t, button);
      expect(w.pulls, 1);
      expect(find.textContaining('No verified receipt yet'), findsOneWidget);
      w.failRefresh = true;
      await _tap(t, button);
      expect(find.textContaining('Couldn’t check the network'), findsOneWidget);
      expect(find.textContaining('Payment confirmed'), findsNothing);
      await _tap(t, find.text('Bitcoin receipts and notes'));
      expect(find.byType(BitcoinResults), findsOneWidget);
      await w.close(t);
    },
  );

  testWidgets(
    'A missing incoming index entry stays unverified and retryable without a send',
    (t) async {
      final id = '0x${'a' * 64}';
      final w = _Wallet()..incoming = 1;
      await w.start(t);
      await _tap(t, find.byKey(const ValueKey('filter-BNB')));
      await _tap(t, find.byKey(ValueKey('tx-BNB:$id')));
      final button = find.byKey(ValueKey('status-BNB:$id'));
      await _tap(t, button);
      expect(
        find.textContaining('Still waiting for confirmation'),
        findsOneWidget,
      );
      w.incoming = 0;
      await _tap(t, button);
      expect(find.textContaining('No verified receipt yet'), findsOneWidget);
      expect(find.textContaining('Unverified'), findsOneWidget);
      expect(find.text('Check status'), findsOneWidget);
      expect(w.rpc.checks, isEmpty);
      await w.close(t);
    },
  );

  testWidgets(
    'A pull confirms a successful refresh and quietly exposes retry on failure',
    (t) async {
      final w = _Wallet();
      await w.start(t);
      await t.pump(const Duration(milliseconds: 9600));
      Future<void> pull() async {
        await t.drag(find.byType(CustomScrollView), const Offset(0, 480));
        await t.pumpAndSettle();
      }

      await pull();
      expect(w.pulls, 1);
      expect(find.textContaining('Activity updated'), findsOneWidget);
      w.fail = true;
      await pull();
      noWarning();
      expect(find.textContaining('Activity updated'), findsNothing);
      expect(key('activity-retry'), findsOneWidget);
      await w.close(t);
    },
  );

  testWidgets(
    'All assets by default, filter without changing total and inspect USDT gas',
    (t) async {
      final w = _Wallet();
      await w.start(t);
      expect(w.visits, unorderedEquals(['ETH', 'SOL', 'BNB', 'XRP']));
      final values = t
          .widget<PortfolioGraph>(find.byType(PortfolioGraph))
          .samples;
      expect(values, hasLength(31));
      expect(values.contains(null), isFalse);
      for (final a in Asset.values) {
        await t.tap(find.byKey(ValueKey('filter-${a.symbol}')));
        await t.pumpAndSettle();
        expect(
          t.widget<PortfolioGraph>(find.byType(PortfolioGraph)).samples,
          values,
        );
        final txIcons = find.descendant(
          of: find.byWidgetPredicate(
            (w) =>
                w.key is ValueKey<String> &&
                (w.key as ValueKey<String>).value.startsWith('tx-'),
          ),
          matching: find.byType(CoinMark),
        );
        expect(txIcons, findsWidgets);
        for (final icon in t.widgetList<CoinMark>(txIcons)) {
          expect(icon.asset, a);
        }
      }
      await t.tap(find.text('All types'));
      await t.pumpAndSettle();
      await _tap(t, find.byKey(const ValueKey('criterion-Sent')));
      await _tap(t, find.byKey(const ValueKey('activity-apply')));
      expect(find.byKey(ValueKey('tx-USDT:0x${'1' * 64}')), findsNothing);
      await t.tap(find.byKey(ValueKey('tx-USDT:0x${'3' * 64}')));
      await t.pumpAndSettle();
      expect(find.text('Ethereum (ERC-20)'), findsOneWidget);
      expect(find.textContaining('0.0000125 ETH'), findsOneWidget);
      await _tap(t, find.byKey(const ValueKey('activity-close')));
      await t.tap(find.text('7D'));
      await t.pumpAndSettle();
      expect(
        t.widget<PortfolioGraph>(find.byType(PortfolioGraph)).samples,
        hasLength(8),
      );
      await t.tap(find.text('90D'));
      await t.pumpAndSettle();
      expect(
        t.widget<PortfolioGraph>(find.byType(PortfolioGraph)).samples,
        hasLength(91),
      );
      await w.close(t);
    },
  );
  testWidgets(
    'An unavailable Solana feed leaves other assets and the live total visible',
    (t) async {
      final w = _Wallet()..fail = true;
      await w.start(t);
      // Wait out the paced retry before rendering the labelled subtotal.
      expect(graph(t).samples, everyElement(isNull));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      noWarning();
      noNetworkWarning();
      final partialPlot = t.widget<PortfolioGraph>(find.byType(PortfolioGraph));
      expect(partialPlot.samples.last, isNotNull);
      expect(partialPlot.samples.whereType<BigInt>(), hasLength(31));
      expect(partialPlot.excluded, ['SOL']);
      expect(partialPlot.samples.last, lessThan(partialPlot.liveTotal!));
      expect(find.text('Chart excludes SOL'), findsOneWidget);
      expect(key('portfolio-fallback'), findsNothing);
      expect(find.text('Not enough data'), findsNothing);
      expect(t.widget<Text>(key('portfolio-total')).data, isNot('—'));
      for (final days in [7, 90, 30]) {
        await _tap(t, find.text('${days}D'));
        expect(
          t.widget<PortfolioGraph>(find.byType(PortfolioGraph)).samples,
          hasLength(days + 1),
        );
        expect(key('portfolio-fallback'), findsNothing);
        expect(find.text('Chart excludes SOL'), findsOneWidget);
        expect(find.text('Balance change'), findsNothing);
      }
      expect(find.byType(CoinMark), findsWidgets);
      await t.pump(const Duration(seconds: 10));
      expect(key('activity-retry'), findsOneWidget);
      await w.close(t);
    },
  );
  testWidgets(
    'SOL filter retries an empty partial result at its interrupted cursor',
    (t) async {
      final w = _Wallet();
      final cursor = 'j' * 87;
      final partial = <String, Object?>{
        'tip': 1001,
        'complete': false,
        'next': cursor,
        'rows': [],
      };
      w.solReplies.addAll([partial, partial]);
      await w.start(t);
      // Quiet updates have no looping animation while another coin has rows.
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      noWarning();
      expect(w.solCursors, [null, cursor]);
      await _tap(t, key('filter-SOL'));
      expect(w.solCursors, [null, cursor, cursor]);
      expect(key('tx-SOL:$solId'), findsOneWidget);
      expect(key('activity-retry'), findsNothing);
      noWarning();
      await w.close(t);
    },
  );

  testWidgets('An early Solana failure stays quiet until exactly ten seconds', (
    t,
  ) async {
    final w = _Wallet()..fail = true;
    await w.start(t);
    noNetworkWarning();
    // start() pumps 400 ms. Let the paced retry fail before the chart limit.
    await t.pump(const Duration(seconds: 1));
    await t.pump();
    expect(w.session.solLog.busy, isFalse);
    expect(w.session.solLog.unavailable, isTrue);
    noNetworkWarning();
    await t.pump(const Duration(milliseconds: 3600));
    final partial = graph(t);
    expect(partial.loading, isFalse);
    expect(partial.excluded, ['SOL']);
    expect(partial.samples.whereType<BigInt>(), hasLength(31));
    noNetworkWarning();
    await t.tap(key('filter-SOL'));
    await t.pump();
    expect(find.text('No SOL payments yet.'), findsNothing);
    await t.pump(const Duration(milliseconds: 4999));
    noNetworkWarning();
    expect(find.text('No SOL payments yet.'), findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    expect(find.text('Solana failed to load'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(graph(t).samples, orderedEquals(partial.samples));
    expect(graph(t).liveTotal, partial.liveTotal);
    await w.close(t);
  });

  testWidgets('A failed SOL page is distinct from an empty verified history', (
    t,
  ) async {
    final w = _Wallet()..fail = true;
    await w.start(t);
    await t.pump(const Duration(milliseconds: 9600));
    await _tap(t, key('filter-SOL'));
    expect(find.text('Solana failed to load'), findsOneWidget);
    expect(find.text('No SOL payments yet.'), findsNothing);
    noWarning();
    w.fail = false;
    w.solReplies.add({'tip': 1001, 'complete': true, 'rows': []});
    await _tap(t, key('retry-SOL'));
    expect(find.text('No SOL payments yet.'), findsOneWidget);
    expect(key('activity-retry'), findsNothing);
    final calls = w.solCursors.length;
    await _tap(t, key('filter-all'));
    await _tap(t, key('filter-SOL'));
    expect(w.solCursors, hasLength(calls));
    noWarning();
    await w.close(t);
  });

  testWidgets('SOL search with no matches keeps filters and makes no request', (
    t,
  ) async {
    final w = _Wallet();
    await w.start(t);
    await _tap(t, key('activity-search'));
    await t.enterText(key('activity-query'), 'unrelated');
    await _tap(t, key('filter-SOL'));
    expect(find.text('No matching SOL payments.'), findsOneWidget);
    expect(find.text('No SOL payments yet.'), findsNothing);
    expect(w.solCursors, [null]);
    await _tap(t, find.byTooltip('Clear search'));
    expect(key('tx-SOL:$solId'), findsOneWidget);
    expect(key('tx-USDT:0x${'1' * 64}'), findsNothing);
    await w.close(t);
  });

  testWidgets(
    'Retry works while XRP is busy and leaves a healthy BNB cursor alone',
    (t) async {
      final w = _Wallet()..fail = true;
      final blocked = Completer<Object?>();
      w.firstReply[Asset.xrp] = blocked.future;
      w.firstReply[Asset.bnb] = Future.value({
        'tip': 1000,
        'complete': true,
        'next': 'bnb-more',
        'rows': [
          {
            'asset': 'BNB',
            'height': 900,
            'time': (w.now - 99) * 86400,
            'id': '0x${'f' * 64}',
            'delta': '1',
            'fee': '0',
            'failed': false,
          },
        ],
      });
      await w.start(t);
      await t.pump(const Duration(seconds: 2));
      noWarning();
      noNetworkWarning();
      await t.pump(const Duration(milliseconds: 7600));
      expect(key('retry-XRP'), findsOneWidget);
      final calls = w.solCursors.length;
      w.fail = false;
      await t.tap(key('retry-SOL'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(w.solCursors.length, calls + 1);
      expect(w.visits.where((n) => n == 'BNB'), hasLength(1));
      expect(key('tx-SOL:$solId'), findsOneWidget);
      expect(key('retry-SOL'), findsNothing);
      expect(key('retry-XRP'), findsOneWidget);
      blocked.complete({'tip': 1001, 'complete': true, 'rows': []});
      await t.pumpAndSettle();
      expect(key('activity-retry'), findsNothing);
      await _tap(t, key('filter-BNB'));
      await _tap(t, key('history-more'));
      expect(w.visits.where((n) => n == 'BNB'), hasLength(2));
      expect(w.solCursors.length, calls + 1);
      await w.close(t);
    },
  );

  Map<String, Object?> ethPage(
    List<int> heights, {
    bool complete = true,
    String? next,
  }) => {
    'tip': 1001,
    'complete': complete,
    'next': next,
    'rows': [
      for (final height in heights)
        {
          'asset': 'ETH',
          'height': height,
          'time': 1700000000 + height,
          'id': '0x${height.toRadixString(16).padLeft(64, '0')}',
          'delta': '1000000000000000',
          'fee': '0',
          'failed': false,
        },
    ],
  };
  testWidgets(
    'The chart opens at five seconds and ETH recovery before ten stays quiet',
    (t) async {
      final w = _Wallet();
      final eth = Completer<Object?>();
      w.firstReply[Asset.eth] = eth.future;
      await w.start(t);
      final amount = graph(t).liveTotal;
      expect(amount, isNotNull);
      await t.pump(const Duration(milliseconds: 4599));
      expect(key('portfolio-loading'), findsOneWidget);
      expect(find.text('Ethereum failed to load'), findsNothing);
      await t.pump(const Duration(milliseconds: 1));
      expect(key('portfolio-loading'), findsNothing);
      expect(graph(t).loading, isFalse);
      expect(graph(t).animateEntrance, isFalse);
      expect(graph(t).excluded, ['ETH', 'USDT']);
      expect(graph(t).samples.whereType<BigInt>(), hasLength(31));
      expect(graph(t).liveTotal, amount);
      expect(graph(t).samples.last, lessThan(amount!));
      noNetworkWarning();
      await t.pump(const Duration(seconds: 4));
      noNetworkWarning();
      eth.complete(
        await w.handle(
          MethodCall('history', ['ETH', w.addresses[Asset.eth], null]),
        ),
      );
      await t.pump();
      await t.pump();
      expect(graph(t).excluded, isEmpty);
      expect(graph(t).samples.last, amount);
      noNetworkWarning();
      await t.pump(const Duration(seconds: 1));
      noNetworkWarning();
      expect(graph(t).samples.last, amount);
      await w.close(t);
    },
  );

  testWidgets(
    'Rapid tab switches preserve both clocks and join the same pending reads',
    (t) async {
      final w = _Wallet();
      final held = Completer<Object?>();
      final pending = Completer<void>();
      var opened = 0;
      w.openMarket = () {
        opened++;
        return _DelayedPrices(pending.future);
      };
      w.firstReply[Asset.xrp] = held.future;
      await w.start(t);
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      await t.pump(const Duration(seconds: 2));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(seconds: 2));
      await t.pumpWidget(screen);
      await t.pump();
      expect(opened, 1);
      expect(w.visits.where((v) => v == 'XRP'), hasLength(1));
      await t.pump(const Duration(milliseconds: 600));
      expect(graph(t).loading, isFalse);
      expect(graph(t).samples.whereType<BigInt>().single, graph(t).liveTotal);
      noNetworkWarning();
      pending.complete();
      await t.pump();
      await t.pump();
      expect(graph(t).samples.whereType<BigInt>(), hasLength(31));
      expect(graph(t).excluded, ['XRP']);
      noNetworkWarning();
      for (var i = 0; i < 2; i++) {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(seconds: 2));
        await t.pumpWidget(screen);
        await t.pump();
        expect(graph(t).loading, isFalse);
        noNetworkWarning();
      }
      expect(opened, 1);
      expect(w.visits.where((v) => v == 'XRP'), hasLength(1));
      await t.pump(const Duration(milliseconds: 999));
      noNetworkWarning();
      await t.pump(const Duration(milliseconds: 1));
      expect(find.text('XRP Ledger failed to load'), findsOneWidget);
      await w.close(t);
      held.complete({'tip': 1001, 'complete': true, 'rows': []});
      await t.pump();
      expect(w.session.activity.prices, isNull);
      expect(w.session.activity.displayed, isNull);
      expect(w.session.activity.ether, isEmpty);
      expect(w.session.logFor(Asset.xrp).rows, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Bitcoin Retry waits for an automatic sync to finish', (t) async {
    final w = _Wallet()..bitcoin = PaymentLog(900000, [], true);
    await w.start(t, bitcoinSyncing: true);
    await t.pump(const Duration(milliseconds: 9599));
    noNetworkWarning();
    await t.pump(const Duration(milliseconds: 1));
    expect(find.text('Bitcoin failed to load'), findsOneWidget);
    expect(t.widget<TextButton>(key('retry-BTC')).onPressed, isNull);
    await w.close(t);
  });

  testWidgets('A blank ETH index for a funded address is not an empty wallet', (
    t,
  ) async {
    final w = _Wallet()..ethReplies.add(ethPage([]));
    await w.start(t);
    noNetworkWarning();
    await t.pump(const Duration(milliseconds: 9600));
    await _tap(t, key('filter-USDT'));
    expect(find.text('Ethereum failed to load'), findsOneWidget);
    expect(find.text('No USDT payments yet.'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.textContaining('Retry missing'), findsNothing);
    w.visits.clear();
    w.rpc.reads.clear();
    w.rpc.balances[Asset.eth] = Asset.eth.parseAmount('2.5');
    await _tap(t, key('retry-ETH'));
    expect(w.visits, ['ETH']);
    expect(w.rpc.reads, unorderedEquals([Asset.eth, Asset.usdt]));
    expect(w.session.observed(Asset.eth), Asset.eth.parseAmount('2.5'));
    expect(key('retry-ETH'), findsNothing);
    expect(key('activity-retry'), findsNothing);
    expect(graph(t).excluded, isEmpty);
    expect(key('tx-USDT:0x${'1' * 64}'), findsOneWidget);
    await w.close(t);
  });

  testWidgets(
    'Stalled networks retry independently and late cancelled replies cannot erase rows',
    (t) async {
      final w = _Wallet();
      final held = {
        for (final chain in NativeSession.historyNetworks)
          chain: Completer<Object?>(),
      };
      w.firstReply.addAll(held.map((k, v) => MapEntry(k, v.future)));
      await w.start(t, small: true);
      await t.pump(const Duration(milliseconds: 4600));
      expect(graph(t).loading, isFalse);
      expect(graph(t).excluded, ['ETH', 'SOL', 'BNB', 'XRP', 'USDT']);
      expect(graph(t).samples.whereType<BigInt>(), hasLength(31));
      noNetworkWarning();
      await t.pump(const Duration(milliseconds: 4999));
      noNetworkWarning();
      await t.pump(const Duration(milliseconds: 1));
      expect(graph(t).loading, isFalse);
      expect(find.text('Retry'), findsNWidgets(4));
      for (final chain in NativeSession.historyNetworks) {
        expect(find.text('${chain.network} failed to load'), findsOneWidget);
      }
      w.visits.clear();
      await _tap(t, key('retry-ETH'));
      expect(w.visits, ['ETH']);
      expect(w.session.ethLog.rows, isNotEmpty);
      held[Asset.eth]!.complete(ethPage([]));
      await t.pump();
      expect(w.session.ethLog.rows, isNotEmpty);
      expect(key('retry-ETH'), findsNothing);
      expect(key('retry-SOL'), findsOneWidget);
      expect(t.takeException(), isNull);
      await w.close(t);
      for (final c in held.values) {
        if (!c.isCompleted) c.complete(null);
      }
      await t.pump();
    },
  );

  testWidgets(
    'Missing native balance uses a labelled subtotal without guessing the holding',
    (t) async {
      final w = _Wallet();
      w.rpc.unavailable.add(Asset.eth);
      await w.start(t);
      await t.pumpAndSettle();
      expect(graph(t).liveTotal, isNotNull);
      expect(graph(t).unavailableAssets, ['ETH']);
      expect(find.text('Priced assets'), findsOneWidget);
      expect(find.text('Balance or price unavailable for ETH'), findsOneWidget);
      expect(find.text('Total portfolio'), findsNothing);
      expect(graph(t).loading, isFalse);
      await w.close(t);
    },
  );

  testWidgets(
    'Returning to Activity shows the current point immediately while all heads refresh',
    (t) async {
      final w = _Wallet();
      await w.start(t);
      await t.pumpAndSettle();
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      final initial = graph(t).samples;
      final blockers = {
        for (final a in NativeSession.historyNetworks) a: Completer<Object?>(),
      };
      final replies = {
        for (final a in NativeSession.historyNetworks)
          a: await w.handle(
            MethodCall('history', [a.symbol, w.addresses[a], null]),
          ),
      };
      w.firstReply.addAll(blockers.map((k, v) => MapEntry(k, v.future)));
      w.visits.clear();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(screen);
      expect(graph(t).samples, orderedEquals(initial));
      expect(graph(t).animateEntrance, isFalse);
      expect(graph(t).previous, isFalse);
      expect(graph(t).loading, isFalse);
      expect(key('portfolio-loading'), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      for (final e in blockers.entries) {
        e.value.complete(replies[e.key]);
      }
      await t.pumpAndSettle();
      expect(w.visits, hasLength(4));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(screen);
      await t.pumpAndSettle();
      expect(graph(t).samples, orderedEquals(initial));
      expect(w.visits, hasLength(4));
      await w.close(t);
    },
  );

  testWidgets(
    'ETH continues beyond a missing receipt automatically and preserves the exact retry',
    (t) async {
      final wallet = _Wallet();
      wallet.rpc.balances[Asset.eth] = Asset.eth.parseAmount('0.006');
      wallet.rpc.balances[Asset.usdt] = BigInt.zero;
      wallet.ethReplies.addAll([
        ethPage([8], next: 'ETH.7'),
        ethPage([7, 5], next: 'ETH.4', complete: false),
        ethPage([7, 5], next: 'ETH.4', complete: false),
        ethPage([4, 3]),
        ethPage([7, 6, 5], next: 'ETH.4'),
      ]);
      await wallet.start(t);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      noNetworkWarning();
      await t.pump(const Duration(seconds: 10));
      await _tap(t, key('filter-ETH'));
      expect(wallet.ethCursors, [null, 'ETH.7', 'ETH.7', 'ETH.4']);
      expect(find.text('Ethereum failed to load'), findsOneWidget);
      expect(key('history-beyond-gap'), findsNothing);
      expect(wallet.session.ethLog.rows.length, 5);
      await t.drag(find.byType(CustomScrollView), const Offset(0, -440));
      await t.pumpAndSettle();
      await _tap(t, key('retry-ETH'));
      expect(wallet.ethCursors, [null, 'ETH.7', 'ETH.7', 'ETH.4', 'ETH.7']);
      expect(wallet.session.ethLog.reliable, isTrue);
      expect(wallet.session.ethLog.rows.length, 6);
      expect(key('activity-retry'), findsNothing);
      expect(key('history-more'), findsNothing);
      for (final n in [3, 4, 5, 6, 7, 8]) {
        expect(
          key('tx-ETH:0x${n.toRadixString(16).padLeft(64, '0')}'),
          findsOneWidget,
        );
      }
      await wallet.close(t);
    },
  );
  testWidgets(
    'Ethereum lookup survives a tab change and its cache clears on lock',
    (t) async {
      final wallet = _Wallet();
      final delayed = Completer<Object?>();
      wallet.firstReply[Asset.eth] = delayed.future;
      await wallet.start(t);
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(screen);
      await t.pump();
      expect(wallet.visits.where((network) => network == 'ETH'), hasLength(1));
      delayed.complete(ethPage([7]));
      await t.pumpAndSettle();
      await _tap(t, key('filter-ETH'));
      expect(key('tx-ETH:0x${'7'.padLeft(64, '0')}'), findsOneWidget);
      final old = wallet.session.ethLog;
      expect(old.rows, hasLength(1));
      await wallet.close(t);
      expect(wallet.session.ethLog.rows, isEmpty);
      expect(wallet.session.ethLog, isNot(same(old)));
      expect(old.rows, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Scrolling the ETH filter continues an older block range without refreshing other chains',
    (t) async {
      final wallet = _Wallet();
      wallet.ethReplies.addAll([
        for (int i = 100; i > 76; i -= 6)
          ethPage(List.generate(6, (j) => i - j), next: 'ETH.${i - 6}'),
        ethPage([76, 75]),
      ]);
      await wallet.start(t);
      await t.pumpAndSettle();
      await _tap(t, key('filter-ETH'));
      expect(wallet.ethCursors, [null, 'ETH.94', 'ETH.88', 'ETH.82']);
      for (int n = 0; n < 6 && wallet.ethCursors.length == 4; n++) {
        await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
        await t.pumpAndSettle();
      }
      expect(wallet.ethCursors, [null, 'ETH.94', 'ETH.88', 'ETH.82', 'ETH.76']);
      expect(wallet.session.ethLog.rows.length, 26);
      expect(wallet.session.ethLog.canLoadMore, isFalse);
      expect(wallet.visits.where((v) => v != 'ETH').length, 3);
      expect(t.takeException(), isNull);
      await wallet.close(t);
    },
  );
  Map<String, Object?> solPage() => {
    'tip': 1001,
    'complete': true,
    'rows': [
      {
        'asset': 'SOL',
        'height': 1000,
        'time': utcDay(DateTime.now()) * 86400 + 300,
        'id': solId,
        'delta': '50000',
        'fee': '0',
        'failed': false,
      },
    ],
  };
  testWidgets(
    'An Activity tab remount joins a pending SOL read and displays its result',
    (t) async {
      final w = _Wallet()..delayed = Completer<Object?>();
      await w.start(t);
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(screen);
      await t.pump();
      expect(w.solCursors, [null]);
      w.delayed!.complete(solPage());
      await t.pumpAndSettle();
      expect(key('tx-SOL:$solId'), findsOneWidget);
      expect(w.solCursors, [null]);
      expect(t.takeException(), isNull);
      await w.close(t);
    },
  );

  testWidgets(
    'SOL completion away from Activity survives a tab switch until lock',
    (t) async {
      final w = _Wallet()..delayed = Completer<Object?>();
      await w.start(t);
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      await t.pumpWidget(const SizedBox.shrink());
      w.delayed!.complete(solPage());
      await t.pump();
      expect(w.session.solLog.rows.keys, contains('SOL:$solId'));
      w.delayed = Completer<Object?>();
      await t.pumpWidget(screen);
      await t.pump();
      expect(key('tx-SOL:$solId'), findsOneWidget);
      await w.close(t);
      w.delayed!.complete(solPage());
      await t.pump();
      expect(w.session.solLog.rows, isEmpty);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Pulling during a SOL read waits for it before reporting success',
    (t) async {
      final w = _Wallet()..delayed = Completer<Object?>();
      await w.start(t);
      await t.drag(find.byType(CustomScrollView), const Offset(0, 480));
      await t.pump();
      await t.pump(const Duration(milliseconds: 750));
      await t.pump();
      expect(w.pulls, 1);
      expect(find.textContaining('Activity updated'), findsNothing);
      expect(w.solCursors, [null]);
      w.delayed!.complete(solPage());
      await t.pumpAndSettle();
      expect(find.textContaining('Activity updated'), findsOneWidget);
      expect(key('tx-SOL:$solId'), findsOneWidget);
      noWarning();
      await w.close(t);
    },
  );

  testWidgets('Offline Activity never binds accounts or requests history', (
    t,
  ) async {
    final w = _Wallet();
    w.session.solLog.accept(solPage());
    await w.start(t, offline: true);
    expect(key('tx-SOL:$solId'), findsNothing);
    expect(w.methods, isEmpty);
    expect(find.textContaining('Offline ·'), findsOneWidget);
    expect(find.byKey(ValueKey('tx-BTC:${'b' * 64}')), findsOneWidget);
    await w.close(t);
  });
  testWidgets(
    'Large text on compact phones keeps filters and history reachable',
    (t) async {
      final w = _Wallet();
      await w.start(t, small: true);
      final chip = find.byKey(const ValueKey('filter-USDT'));
      await t.ensureVisible(chip);
      await t.pumpAndSettle();
      await t.tap(chip);
      await t.pumpAndSettle();
      await t.drag(find.byType(CustomScrollView), const Offset(0, -350));
      await t.pumpAndSettle();
      await w.close(t);
    },
  );
  testWidgets(
    'An in-flight network response cannot re-open Activity after lock',
    (t) async {
      final w = _Wallet()..delayed = Completer<Object?>();
      await w.start(t);
      expect(w.visits, contains('SOL'));
      await w.close(t);
      w.delayed!.complete({
        'rows': [],
        'complete': true,
        'tip': 1000,
        'next': null,
      });
      await t.pump();
      expect(find.byType(PortfolioActivity), findsNothing);
    },
  );
  testWidgets(
    'Returning preserves every ledger and scroll position during a quiet head refresh',
    (t) async {
      final w = _Wallet();
      await w.start(t);
      await t.pumpAndSettle();
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      final prior = {
        for (final a in NativeSession.historyNetworks)
          a: w.session.logFor(a).rows.values.toList(),
      };
      expect(prior.values.every((list) => list.isNotEmpty), isTrue);
      final saves = w.saves;
      expect(saves, greaterThan(0));
      await t.drag(find.byType(CustomScrollView), const Offset(0, -270));
      await t.pumpAndSettle();
      double offset() => t
          .widget<CustomScrollView>(find.byType(CustomScrollView))
          .controller!
          .offset;
      final position = offset();
      expect(position, greaterThan(0));
      final futures = {
        for (final a in NativeSession.historyNetworks) a: Completer<Object?>(),
      };
      final replies = {
        for (final a in NativeSession.historyNetworks)
          a: await w.handle(
            MethodCall('history', [a.symbol, w.addresses[a], null]),
          ),
      };
      await t.pumpWidget(const SizedBox.shrink());
      w.visits.clear();
      for (final e in futures.entries) {
        w.firstReply[e.key] = e.value.future;
      }
      await t.pumpWidget(screen);
      await t.pump();
      expect(offset(), closeTo(position, .5));
      expect(w.visits, unorderedEquals(['BNB', 'ETH', 'XRP', 'SOL']));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Checking activity…'), findsNothing);
      expect(find.byType(PortfolioGraph), findsOneWidget);
      for (final a in NativeSession.historyNetworks) {
        expect(w.session.logFor(a).rows.values, orderedEquals(prior[a]!));
        futures[a]!.complete(replies[a]);
      }
      await t.pumpAndSettle();
      expect(offset(), closeTo(position, .5));
      expect(w.saves, saves);
      for (final a in NativeSession.historyNetworks) {
        expect(w.session.logFor(a).rows.values, orderedEquals(prior[a]!));
      }
      expect(t.takeException(), isNull);
      await w.close(t);
    },
  );

  testWidgets(
    'A restored ETH snapshot appears before the network and is replaced once by verified activity',
    (t) async {
      final first = _Wallet()..ethReplies.add(ethPage([9]));
      await first.start(t);
      await t.pumpAndSettle();
      final disk = first.savedHistory;
      expect(disk, isNotNull);
      await first.close(t);
      final fresh = _Wallet()..savedHistory = disk;
      final delayed = Completer<Object?>();
      fresh.firstReply[Asset.eth] = delayed.future;
      await fresh.start(t);
      await _tap(t, key('filter-ETH'));
      String id(int n) => 'tx-ETH:0x${n.toRadixString(16).padLeft(64, '0')}';
      expect(key(id(9)), findsOneWidget);
      expect(find.textContaining('Last seen'), findsWidgets);
      expect(fresh.session.ethLog.rows, isEmpty);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      delayed.complete(ethPage([10, 9]));
      await t.pumpAndSettle();
      expect(key(id(9)), findsOneWidget);
      expect(key(id(10)), findsOneWidget);
      expect(find.textContaining('Last seen'), findsNothing);
      expect(fresh.session.ethLog.rows, hasLength(2));
      expect(fresh.rpc.checks, isEmpty);
      await fresh.close(t);
    },
  );

  testWidgets(
    'A new ETH head preserves known payments across a tab switch without duplicate rows',
    (t) async {
      final w = _Wallet()
        ..ethReplies.addAll([
          ethPage([9, 8]),
          ethPage([10, 9, 8]),
        ]);
      await w.start(t);
      await _tap(t, key('filter-ETH'));
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      final log = w.session.ethLog;
      final confirmed = log.rows.values.first;
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(screen);
      await t.pumpAndSettle();
      expect(w.ethCursors, [null, null]);
      expect(w.session.ethLog, same(log));
      expect(log.rows.length, 3);
      expect(log.rows[confirmed.key], same(confirmed));
      expect(key('tx-${confirmed.key}'), findsOneWidget);
      expect(key('tx-ETH:0x${'a'.padLeft(64, '0')}'), findsOneWidget);
      expect(key('tx-SOL:$solId'), findsNothing);
      await w.close(t);
    },
  );

  testWidgets(
    'A verified empty USDT filter stays quiet when the same Ethereum head is rechecked',
    (t) async {
      final w = _Wallet()..ethReplies.add(ethPage([30]));
      w.rpc.balances[Asset.eth] = Asset.eth.parseAmount('0.001');
      w.rpc.balances[Asset.usdt] = BigInt.zero;
      await w.start(t);
      await _tap(t, key('filter-USDT'));
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      final pending = Completer<Object?>();
      await t.pumpWidget(const SizedBox.shrink());
      w.firstReply[Asset.eth] = pending.future;
      await t.pumpWidget(screen);
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('No USDT payments yet.'), findsOneWidget);
      pending.complete(ethPage([30]));
      await t.pumpAndSettle();
      expect(find.text('No USDT payments yet.'), findsOneWidget);
      await w.close(t);
    },
  );

  testWidgets(
    'A late network failure preserves the last chart, then a verified refresh replaces it',
    (t) async {
      final wallet = _Wallet();
      await wallet.start(t);
      await t.pumpAndSettle();
      final before = graph(t);
      expect(before.samples, everyElement(isNotNull));
      wallet.fail = true;
      await t.drag(find.byType(CustomScrollView), const Offset(0, 480));
      await t.pumpAndSettle();
      final saved = graph(t);
      expect(saved.previous, isTrue);
      expect(saved.samples.take(30), orderedEquals(before.samples.take(30)));
      expect(saved.samples.last, isNull);
      expect(saved.liveTotal, before.liveTotal);
      expect(find.text('Last verified history'), findsOneWidget);
      expect(find.text('Not enough data'), findsNothing);
      expect(find.text('Balance change'), findsNothing);
      final screen = t.widget<MaterialApp>(find.byType(MaterialApp));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpWidget(screen);
      await t.pumpAndSettle();
      expect(graph(t).previous, isTrue);
      expect(find.text('Not enough data'), findsNothing);
      wallet.fail = false;
      await t.drag(find.byType(CustomScrollView), const Offset(0, 480));
      await t.pumpAndSettle();
      expect(graph(t).previous, isFalse);
      expect(graph(t).samples, orderedEquals(before.samples));
      expect(find.text('Last verified history'), findsNothing);
      await wallet.close(t);
    },
  );
  group('SOL amounts in Activity', () {
    setUpAll(() async {
      for (final family in ['DMSans', 'SnugFigures']) {
        await (FontLoader(family)
              ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'))
              ..addFont(rootBundle.load('assets/${family}_700Bold.ttf')))
            .load();
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });

    for (final width in [320.0, 375.0, 393.0, 440.0]) {
      testWidgets(
        'SOL rows align with BTC at ${width}pt and receipts keep every lamport',
        (t) async {
          final w = _Wallet();
          final stamp = (w.now - 1) * 86400 + 43200;
          final btcID = 'b' * 64;
          w.bitcoin = PaymentLog(900000, [
            Payment(btcID, 200000, 0, 899998, stamp, false),
          ], false);
          String signature(int i) => '${'k' * 85}${i + 1}';
          // Each send's wallet change includes 5,000 lamports of network fees.
          // The earlier deposit reconciles all four changes to the 42.1 SOL balance.
          const moves = [
            (-42123461789, '−42.12345678', '−42.123456789', '−42.123461789'),
            (42123456789, '+42.12345678', '+42.123456789', '+42.123456789'),
            (-5001, '−0.000000001', '−0.000000001', '−0.000005001'),
            (1, '+0.000000001', '+0.000000001', '+0.000000001'),
          ];
          final deltas = [for (final m in moves) m.$1, 42100010000];
          w.solReplies.add({
            'tip': 1001,
            'complete': true,
            'next': null,
            'rows': [
              for (int i = 0; i < deltas.length; i++)
                {
                  'asset': 'SOL',
                  'id': signature(i),
                  'height': 1000 - i,
                  'time': stamp - i - 1,
                  'delta': deltas[i].toString(),
                  'fee': deltas[i] < 0 ? '5000' : '0',
                  'failed': false,
                },
            ],
          });
          await w.start(t);
          // start() sets a fixed test viewport and an explicit MediaQuery.
          // Update both while preserving the same unlocked Activity state.
          final home =
              t.widget<MaterialApp>(find.byType(MaterialApp)).home!
                  as MediaQuery;
          t.view.physicalSize = Size(width, 852);
          await t.pumpWidget(
            MaterialApp(
              home: MediaQuery(
                data: home.data.copyWith(size: t.view.physicalSize),
                child: home.child,
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.getSize(find.byType(CustomScrollView)).width, width);
          expect(t.takeException(), isNull);

          // The fourth SOL row may start just below the 320pt viewport.
          // Bring the comparison group into view before measuring it.
          await t.drag(find.byType(CustomScrollView), const Offset(0, -165));
          await t.pumpAndSettle();
          // getRect() uses the unscaled render size under FittedBox.
          // Project both corners to compare the actual displayed bounds.
          Rect painted(Finder finder) {
            final box = t.renderObject<RenderBox>(finder);
            return Rect.fromPoints(
              box.localToGlobal(Offset.zero),
              box.localToGlobal(box.size.bottomRight(Offset.zero)),
            );
          }

          Finder within(Finder row, Finder child) =>
              find.descendant(of: row, matching: child);
          final btc = key('tx-BTC:$btcID');
          final reference = painted(btc);
          final edge = painted(within(btc, find.text('+0.002 BTC'))).right;
          expect(edge, greaterThan(reference.center.dx));
          for (final (i, (delta, amount, _, _)) in moves.indexed) {
            final row = key('tx-SOL:${signature(i)}');
            final title = painted(
              within(row, find.text(delta < 0 ? 'Sent' : 'Received')),
            );
            final status = painted(
              within(row, find.textContaining('Confirmed')),
            );
            final value = painted(within(row, find.text('$amount SOL')));
            final quote = painted(within(row, find.textContaining('≈ ')));
            final bounds = painted(row);
            expect(bounds.height, closeTo(reference.height, 2), reason: amount);
            expect(value.right, closeTo(edge, 1), reason: amount);
            expect(quote.right, closeTo(edge, 1), reason: amount);
            expect(
              value.center.dy,
              closeTo(title.center.dy, 4),
              reason: amount,
            );
            expect(
              quote.center.dy,
              closeTo(status.center.dy, 4),
              reason: amount,
            );
            expect(value.left, greaterThanOrEqualTo(title.right - .5));
            expect(quote.left, greaterThanOrEqualTo(status.right - .5));
            expect(value.height, lessThan(24));
            expect(value.bottom, lessThanOrEqualTo(quote.top + .5));
            expect(value.right, lessThan(bounds.right));
            expect(quote.bottom, lessThan(bounds.bottom));
          }

          for (final (i, (delta, _, amount, change)) in moves.indexed) {
            final id = signature(i);
            await _tap(t, key('tx-SOL:$id'));
            final receipt = key('receipt-SOL:$id');
            expect(receipt, findsOneWidget);
            expect(t.widget<Text>(key('receipt-amount')).data, '$amount SOL');
            expect(within(receipt, find.text('$change SOL')), findsWidgets);
            expect(
              within(receipt, find.text(delta < 0 ? '0.000005 SOL' : '0 SOL')),
              findsOneWidget,
            );
            expect(t.takeException(), isNull);
            await _tap(t, key('activity-close'));
          }
          await w.close(t);
        },
      );
    }
  });

  _Wallet etherWallet(EtherFixture f) {
    final w = _Wallet()..live = f.rpc;
    w.addresses[Asset.eth] = f.owner;
    w.addresses[Asset.usdt] = f.owner;
    w.ethReplies.addAll(
      List.generate(
        3,
        (_) => {'tip': 89, 'complete': true, 'next': null, 'rows': []},
      ),
    );
    return w;
  }

  testWidgets(
    'Live ETH incoming moves from pending to confirmed in the open receipt without crediting pending funds',
    (t) async {
      final f = EtherFixture();
      final w = etherWallet(f);
      await w.start(t);
      await _tap(t, key('filter-ETH'));
      final row = key('tx-ETH:${f.hash}');
      expect(row, findsOneWidget);
      expect(find.textContaining('Receiving'), findsWidgets);
      expect(w.session.ethLog.rows, isEmpty);
      expect(
        w.session.savedActivity.where((m) => m.asset == Asset.eth),
        isEmpty,
      );
      expect(
        w.session.observed(Asset.eth),
        BigInt.from(2) * BigInt.from(10).pow(18),
      );
      await _tap(t, row);
      expect(find.textContaining('Incoming ETH spotted'), findsOneWidget);
      expect(find.text('Expected change'), findsOneWidget);
      f.mined = true;
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Confirmations'), findsOneWidget);
      expect(find.text('3'), findsWidgets);
      expect(find.text('Expected change'), findsNothing);
      expect(find.text('Wallet change'), findsOneWidget);
      expect(find.textContaining('Incoming ETH spotted'), findsNothing);
      expect(row, findsOneWidget);
      f.finalized = true;
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(
        w.session.savedActivity.where((m) => m.id == f.hash),
        hasLength(1),
      );
      expect(find.textContaining('Awaiting finality'), findsNothing);
      await w.close(t);
    },
  );
  testWidgets(
    'Live ETH replaces same nonce and drops absent pending rows without saved copies',
    (t) async {
      final f = EtherFixture();
      final w = etherWallet(f);
      await w.start(t);
      await _tap(t, key('filter-ETH'));
      expect(key('tx-ETH:${f.hash}'), findsOneWidget);
      f.current = f.other;
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(key('tx-ETH:${f.hash}'), findsNothing);
      expect(key('tx-ETH:${f.other}'), findsOneWidget);
      f.dropped = true;
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(key('tx-ETH:${f.other}'), findsNothing);
      expect(
        w.session.savedActivity.where((m) => m.asset == Asset.eth),
        isEmpty,
      );
      await w.close(t);
    },
  );
  testWidgets(
    'Live ETH confirmation hides cancellation and follows reorgs without releasing a hold',
    (t) async {
      final f = EtherFixture()
        ..mined = true
        ..outgoing = true;
      final w = etherWallet(f);
      w.holds['ETH'] =
          '${f.hash}:1:-:7:1000000000000000000:21000000000000:1700000001';
      await w.start(t);
      await _tap(t, key('filter-ETH'));
      final row = key('tx-ETH:${f.hash}');
      await _tap(t, row);
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.textContaining('spending hold'), findsOneWidget);
      expect(key('recovery-ETH:${f.hash}'), findsNothing);
      expect(w.session.pending.single.id, f.hash);
      expect(w.session.statusFor(Asset.eth, f.hash), NativeStatus.pending);
      f.mined = false;
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(find.text('Confirmed'), findsNothing);
      expect(key('status-ETH:${f.hash}'), findsOneWidget);
      expect(w.session.pending.single.id, f.hash);
      f.mined = true;
      await _tap(t, key('status-ETH:${f.hash}'));
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.textContaining('Payment confirmed'), findsOneWidget);
      expect(find.textContaining('Still waiting'), findsNothing);
      expect(w.session.pending.single.id, f.hash);
      await w.close(t);
    },
  );
  testWidgets(
    'Live ETH does not poll from a USDT or Bitcoin filter or after lock',
    (t) async {
      final f = EtherFixture();
      final w = etherWallet(f);
      await w.start(t);
      await _tap(t, key('filter-USDT'));
      final n = f.polls;
      await t.pump(const Duration(seconds: 10));
      expect(f.polls, n);
      await _tap(t, key('filter-BTC'));
      await t.pump(const Duration(seconds: 10));
      expect(f.polls, n);
      await _tap(t, key('filter-ETH'));
      expect(f.polls, greaterThan(n));
      await w.close(t);
      final count = f.calls.length;
      await t.pump(const Duration(seconds: 20));
      expect(f.calls.length, count);
    },
  );
  testWidgets(
    'Live ETH prioritizes an indexed finalized row over a cached pending response',
    (t) async {
      final w = _Wallet();
      final id = '0x${'2' * 64}';
      w.holds['ETH'] =
          '$id:5:-:7:1000000000000000000:21000000000000:1700000001';
      w.rpc.results[id] = NativeStatus.pending;
      w.ethReplies.add({
        'tip': 99,
        'complete': true,
        'next': null,
        'rows': [
          {
            'asset': 'ETH',
            'height': 99,
            'time': 1700000000,
            'id': id,
            'delta': '-1000021000000000000',
            'fee': '21000000000000',
            'failed': false,
            'nonce': 7,
          },
        ],
      });
      await w.start(t);
      await _tap(t, key('filter-ETH'));
      await _tap(t, key('tx-ETH:$id'));
      expect(find.text('Confirmed'), findsOneWidget);
      expect(w.session.pending.single.id, id);
      expect(find.text('Confirmations'), findsOneWidget);
      await w.close(t);
    },
  );

  testWidgets(
    'Live ETH rechecks a saved-only receipt after unlocking even if the head is empty',
    (t) async {
      final f = EtherFixture()
        ..mined = true
        ..finalized = true;
      final first = etherWallet(f);
      await first.start(t);
      await t.pumpAndSettle();
      expect(first.session.savedActivity.any((m) => m.id == f.hash), isTrue);
      final saved = first.savedHistory;
      await first.close(t);
      final next = EtherFixture()
        ..mined = true
        ..finalized = true
        ..candidates = [];
      final second = etherWallet(next)..savedHistory = saved;
      await second.start(t);
      await _tap(t, key('filter-ETH'));
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(second.session.ethLog.rows, isEmpty);
      await _tap(t, key('tx-ETH:${f.hash}'));
      expect(find.text('Confirmed'), findsOneWidget);
      expect(find.text('Confirmations'), findsOneWidget);
      expect(
        next.calls,
        contains('ethereum-rpc.publicnode.com/eth_getTransactionByHash'),
      );
      await second.close(t);
    },
  );
  testWidgets('Live ETH receipt remains available during an index timeout', (
    t,
  ) async {
    final f = EtherFixture()
      ..mined = true
      ..outgoing = true;
    final w = etherWallet(f);
    w.holds['ETH'] =
        '${f.hash}:1:-:7:1000000000000000000:21000000000000:1700000001';
    final reply = Completer<Object?>();
    w.firstReply[Asset.eth] = reply.future;
    w.session.activityFilter = Asset.eth;
    await w.start(t);
    await t.pump();
    expect(w.session.ethLog.busy, isTrue);
    final row = key('tx-ETH:${f.hash}');
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.textContaining('Confirmed')),
      findsWidgets,
    );
    expect(w.session.pending.single.id, f.hash);
    reply.complete(w.ethReplies.first);
    await t.pumpAndSettle();
    await w.close(t);
  });
}
