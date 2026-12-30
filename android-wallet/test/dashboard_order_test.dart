import 'dart:async';

import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/price_week.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'native_flow_test.dart' show sender;
import 'wallet_test.dart' as vector;

// Deliver old responses even after cancellation to exercise the dashboard's
// request generation check, including a second visit to the same market.
class _DelayedWeek implements WeekSource {
  final closePrice = Completer<double>();
  late Asset requested;
  bool closed = false;

  @override
  Future<WeekHistory?> load(
    Asset asset,
    FiatCurrency currency,
    int hour, {
    TokenSpec? token,
  }) async {
    requested = asset;
    final value = await closePrice.future;
    return WeekHistory(hour, currency, List.filled(169, value));
  }

  @override
  void close() => closed = true;
}

class _Bitcoin extends Offline {
  int count = 2;
  Completer<void>? delay;

  @override
  Future<AddressHistory> sync(String owner) async {
    if (delay != null) await delay!.future;
    return history112(
      address: BitcoinAddress.parse(owner)!,
      count: count,
      pending: 0,
    );
  }
}

class _Wallet extends Fake implements NativeService, FiatSource {
  final bitcoin = _Bitcoin();
  final delayed = <Asset, Completer<BigInt>>{};
  Completer<String>? gate;
  Completer<void>? quoteDelay;
  int? cached;
  int preferences = 0;
  int quoteReads = 0;

  // USD values are XRP 600, USDT 350, ETH 250 and 100 for Offline's 0.002 BTC.
  final holdings = {
    Asset.eth: Asset.eth.parseAmount('0.1'),
    Asset.xrp: Asset.xrp.parseAmount('300'),
    Asset.usdt: Asset.usdt.parseAmount('350'),
  };

  @override
  Future<BigInt> balance(Asset asset, String address) async {
    final request = delayed[asset];
    if (request != null) return request.future;
    return holdings[asset] ?? BigInt.zero;
  }

  @override
  Future<FiatRates> read() async {
    quoteReads++;
    if (quoteDelay != null) await quoteDelay!.future;
    return FiatRates.decode(
      '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000",'
      '"EUR":"40000","ETH":"20","SOL":"500","BNB":"100","XRP":"25000","USDT":"50000"}}}',
    );
  }

  @override
  void close() {}

  Future<void> open(
    WidgetTester t, {
    WeekSource Function()? weeks,
    bool settle = true,
  }) async {
    t.view
      ..physicalSize = const Size(430, 932)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async => switch (c.method) {
        'checkStorage' => 'btc-mainnet-v1',
        'preferences' => preferences,
        'readFolio' => null,
        'checkForUpdate' => await gate!.future,
        'readNativeHolds' => <String, String>{},
        'readTokens' => <Object?>[],
        'pending' => '',
        'readBalance' => cached == null ? null : [cached, 1765000000000],
        'writeBalance' => true,
        _ => throw StateError(c.method),
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async => switch (c.method) {
        'statusBTC' => 'stored',
        'openBTC' => [c.method, c.arguments, vector.fixture()],
        _ => throw StateError(c.method),
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/observations'),
      (c) async => c.method == 'watchAccounts',
    );
    await t.pumpWidget(
      BitcoinApp(
        connect: () => bitcoin,
        checkUpdates: gate != null,
        nativeConnect: () => this,
        prices: () => this,
        weeks: weeks,
      ),
    );
    await t.pumpAndSettle();
    await unlock(t, settle: settle);
  }

  Future<void> unlock(WidgetTester t, {bool settle = true}) async {
    await t.tap(find.text('Unlock wallet'));
    for (var i = 0; i < 300 && find.text('Receive').evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    if (settle) await t.pumpAndSettle();
    expect(find.text('Receive'), findsOneWidget);
  }
}

Finder _row(Asset asset) => find.byKey(ValueKey('asset-${asset.symbol}'));

String _order(WidgetTester t) {
  final rows = Asset.values.toList()
    ..sort(
      (a, b) => t.getCenter(_row(a)).dy.compareTo(t.getCenter(_row(b)).dy),
    );
  return rows.map((a) => a.symbol).join(' ');
}

BitcoinPanel _panel(WidgetTester t) =>
    t.widget<BitcoinPanel>(find.byType(BitcoinPanel));

void _unselected(WidgetTester t) {
  expect(_panel(t).asset, isNull);
  expect(_panel(t).value, isNull);
  expect(_panel(t).fiatValue, isNull);
  expect(find.byKey(const ValueKey('opening-balance')), findsOneWidget);
  expect(find.byType(BalanceFigure), findsNothing);
  expect(find.byKey(const ValueKey('price-sparkline')), findsNothing);
  expect(_order(t), 'BTC ETH SOL BNB XRP USDT');
  for (final a in Asset.values) {
    expect(t.widget<Semantics>(_row(a)).properties.selected, isFalse);
  }
  final shortcuts = t.widgetList<WalletShortcut>(find.byType(WalletShortcut));
  expect(shortcuts.map((button) => button.onPressed), [null, null]);
  expect(t.takeException(), isNull);
}

void _selectedFirst(WidgetTester t, Asset expected) {
  expect(_panel(t).asset, expected);
  expect(_order(t).split(' ').first, expected.symbol);
  expect(find.byKey(const ValueKey('opening-balance')), findsNothing);
  for (final a in Asset.values) {
    expect(t.widget<Semantics>(_row(a)).properties.selected, a == expected);
  }
  expect(t.takeException(), isNull);
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  const funded = 'XRP USDT ETH BTC SOL BNB';

  for (final expired in [false, true]) {
    testWidgets(
      'Returning from Settings waits for a ${expired ? 'fresh' : 'cancelled'} opening quote',
      (t) async {
        final wallet = _Wallet();
        final first = Completer<void>();
        if (!expired) wallet.quoteDelay = first;
        final slow = wallet.delayed[Asset.sol] = Completer<BigInt>();
        await wallet.open(t, settle: false);
        await t.pump(const Duration(seconds: 1));
        _unselected(t);
        expect(wallet.quoteReads, 1);
        await t.tap(find.text('Settings'));
        await t.pumpAndSettle();
        slow.complete(BigInt.zero);
        first.complete();
        await t.pump();
        if (expired) await t.pump(const Duration(seconds: 91));
        wallet.quoteDelay = Completer<void>();
        await t.tap(find.text('Wallet'));
        await t.pump();
        _unselected(t);
        if (!expired) await t.pump(const Duration(seconds: 9));
        expect(wallet.quoteReads, 2);
        _unselected(t);
        wallet.quoteDelay!.complete();
        await t.pumpAndSettle();
        _selectedFirst(t, Asset.xrp);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Unlock, cached BTC, staggered networks and late prices show only the winner',
    (t) async {
      final wallet = _Wallet()
        ..cached = 100000000
        ..gate = Completer<String>()
        ..quoteDelay = Completer<void>();
      wallet.bitcoin.delay = Completer<void>();
      wallet.delayed[Asset.eth] = Completer<BigInt>();
      wallet.delayed[Asset.xrp] = Completer<BigInt>();
      final charts = <_DelayedWeek>[];
      await wallet.open(
        t,
        settle: false,
        weeks: () {
          final chart = _DelayedWeek();
          charts.add(chart);
          return chart;
        },
      );
      _unselected(t);
      for (var frame = 0; frame < 75; frame++) {
        if (frame == 5) wallet.gate!.complete('ok');
        if (frame == 15) wallet.bitcoin.delay!.complete();
        if (frame == 22) {
          wallet.delayed[Asset.eth]!.complete(wallet.holdings[Asset.eth]!);
        }
        if (frame == 44) {
          wallet.delayed[Asset.xrp]!.complete(wallet.holdings[Asset.xrp]!);
        }
        await t.pump(const Duration(milliseconds: 16));
        _unselected(t);
        expect(charts, isEmpty);
      }
      wallet.quoteDelay!.complete();
      await t.pump();
      _selectedFirst(t, Asset.xrp);
      expect(_order(t), funded);
      expect(_panel(t).value, '300 XRP');
      expect(_panel(t).fiatValue, r'$600.00');
      expect(charts.single.requested, Asset.xrp);
      charts.single.closePrice.complete(2);
      await t.pumpAndSettle();
      _selectedFirst(t, Asset.xrp);
      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();
      final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
      expect(receive.asset, Asset.xrp);
      expect(receive.address, sender[Asset.xrp]);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets('A late Bitcoin result can win without first selecting XRP', (
    t,
  ) async {
    final wallet = _Wallet();
    wallet.bitcoin
      ..delay = Completer<void>()
      ..count = 20;
    await wallet.open(t, settle: false);
    await t.pump(const Duration(seconds: 2));
    _unselected(t);
    wallet.bitcoin.delay!.complete();
    await t.pumpAndSettle();
    _selectedFirst(t, Asset.btc);
    expect(_panel(t).value, '0.02 BTC');
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('An empty wallet falls back to BTC without waiting for a quote', (
    t,
  ) async {
    final wallet = _Wallet()..quoteDelay = Completer<void>();
    wallet.bitcoin.count = 0;
    wallet.holdings.clear();
    await wallet.open(t);
    _selectedFirst(t, Asset.btc);
    expect(_panel(t).value, '0 BTC');
    wallet.quoteDelay!.complete();
    await t.pumpAndSettle();
    _selectedFirst(t, Asset.btc);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('One funded asset wins even while prices are pending', (t) async {
    final wallet = _Wallet()..quoteDelay = Completer<void>();
    wallet.bitcoin.count = 0;
    wallet.holdings.removeWhere((a, _) => a != Asset.usdt);
    await wallet.open(t);
    _selectedFirst(t, Asset.usdt);
    wallet.quoteDelay!.complete();
    await t.pumpAndSettle();
    _selectedFirst(t, Asset.usdt);
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    expect(find.text('Send USDT'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets(
    'A deliberate Bitcoin tap during loading survives the final response',
    (t) async {
      final wallet = _Wallet();
      wallet.delayed[Asset.xrp] = Completer<BigInt>();
      await wallet.open(t, settle: false);
      await t.pump(const Duration(seconds: 1));
      _unselected(t);
      await t.tap(_row(Asset.btc));
      await t.pumpAndSettle();
      expect(_panel(t).asset, Asset.btc);
      wallet.delayed[Asset.xrp]!.complete(wallet.holdings[Asset.xrp]!);
      await t.pumpAndSettle();
      expect(_order(t), funded);
      expect(_panel(t).asset, Asset.btc);
      expect(t.widget<Semantics>(_row(Asset.btc)).properties.selected, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets('Failed reads settle without a false zero or a stuck dashboard', (
    t,
  ) async {
    final wallet = _Wallet();
    wallet.bitcoin.delay = Completer<void>();
    wallet.delayed[Asset.bnb] = Completer<BigInt>();
    await wallet.open(t, settle: false);
    await t.pump(const Duration(seconds: 1));
    wallet.bitcoin.delay!.completeError(TimeoutException('BTC'));
    await t.pump();
    _unselected(t);
    wallet.delayed[Asset.bnb]!.completeError(TimeoutException('BNB'));
    await t.pumpAndSettle();
    _selectedFirst(t, Asset.xrp);
    final rows = t.widget<AssetRows>(find.byType(AssetRows));
    expect(rows.balances[Asset.bnb], '—');
    expect(rows.balances[Asset.btc], '—');
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('An unavailable quote uses the same funded order as the list', (
    t,
  ) async {
    final wallet = _Wallet()..quoteDelay = Completer<void>();
    wallet.bitcoin.count = 0;
    await wallet.open(t, settle: false);
    await t.pump(const Duration(seconds: 1));
    _unselected(t);
    wallet.quoteDelay!.completeError(TimeoutException('rates'));
    await t.pumpAndSettle();
    _selectedFirst(t, Asset.eth);
    expect(_panel(t).fiatValue, '—');
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets(
    'Hidden startup keeps ranking private until balances are revealed',
    (t) async {
      final wallet = _Wallet()
        ..preferences = 1
        ..quoteDelay = Completer<void>();
      await wallet.open(t);
      expect(wallet.quoteReads, 0);
      expect(_panel(t).concealed, isTrue);
      expect(_order(t), 'BTC ETH SOL BNB XRP USDT');
      await t.tap(find.byTooltip('Show balance'));
      await t.pump();
      _unselected(t);
      wallet.quoteDelay!.complete();
      await t.pumpAndSettle();
      _selectedFirst(t, Asset.xrp);
      expect(wallet.quoteReads, 1);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets('Reopening recomputes the leader and ignores the prior session', (
    t,
  ) async {
    final wallet = _Wallet();
    final lateBalance = wallet.delayed[Asset.sol] = Completer<BigInt>();
    await wallet.open(t, settle: false);
    await t.pump(const Duration(seconds: 1));
    _unselected(t);
    await t.tap(_row(Asset.eth));
    await t.pumpAndSettle();
    expect(_panel(t).asset, Asset.eth);
    await t.tap(find.byTooltip('Lock'));
    await t.pumpAndSettle();
    wallet.delayed.clear();
    wallet.holdings[Asset.sol] = Asset.sol.parseAmount('10');
    await wallet.unlock(t);
    _selectedFirst(t, Asset.sol);
    lateBalance.complete(BigInt.zero);
    await t.pumpAndSettle();
    _selectedFirst(t, Asset.sol);
    expect(_panel(t).value, '10 SOL');
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets(
    'An old shortcut cannot open a different network before the next frame',
    (t) async {
      await _Wallet().open(t);
      final buttons = t
          .widgetList<WalletShortcut>(find.byType(WalletShortcut))
          .toList();
      expect(buttons.map((b) => b.label), ['Send', 'Receive']);
      final rows = t.widget<AssetRows>(find.byType(AssetRows));
      rows.onSelect!(Asset.bnb);
      for (final button in buttons) {
        button.onPressed!();
      }
      await t.pumpAndSettle();
      expect(_panel(t).asset, Asset.bnb);
      expect(find.byType(RippleReceive), findsNothing);
      expect(find.text('Receive').hitTestable(), findsOneWidget);
      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();
      final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
      expect(receive.asset, Asset.bnb);
      expect(receive.address, sender[Asset.bnb]);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Rapid BNB, ETH, BNB taps ignore both pending and late market replies',
    (t) async {
      final wallet = _Wallet();
      wallet.holdings[Asset.bnb] = Asset.bnb.parseAmount('2');
      wallet.holdings[Asset.xrp] = Asset.xrp.parseAmount('1000');
      final reads = <_DelayedWeek>[];
      await wallet.open(
        t,
        weeks: () {
          final request = _DelayedWeek();
          reads.add(request);
          return request;
        },
      );
      final plot = find.byKey(const ValueKey('price-sparkline'));
      for (final asset in [Asset.bnb, Asset.eth, Asset.bnb]) {
        await t.tap(_row(asset));
        await t.pump(const Duration(milliseconds: 16));
        expect(_panel(t).asset, asset);
        expect(_panel(t).loadingWeek, isTrue);
        expect(plot, findsNothing);
        expect(find.text('Receive').hitTestable(), findsOneWidget);
        expect(t.widget<Semantics>(_row(asset)).properties.selected, isTrue);
        expect(t.takeException(), isNull);
      }
      final press = find.descendant(
        of: _row(Asset.bnb),
        matching: find.byType(InkWell),
      );
      expect(t.widget<InkWell>(press).splashFactory, NoSplash.splashFactory);
      expect(reads.map((r) => r.requested), [
        Asset.xrp,
        Asset.bnb,
        Asset.eth,
        Asset.bnb,
      ]);
      expect(reads.take(3).every((r) => r.closed), isTrue);
      reads[2].closePrice.complete(1250);
      await t.pump();
      expect(_panel(t).week, isNull);
      reads.last.closePrice.complete(400);
      await t.pump();
      await t.pump();
      expect(plot, findsOneWidget);
      expect(_panel(t).week!.values.first, 400);
      expect(_panel(t).week!.values.last, 500);
      reads[1].closePrice.complete(1000);
      reads[0].closePrice.complete(2);
      await t.pump(const Duration(milliseconds: 90));
      expect(_panel(t).asset, Asset.bnb);
      expect(_panel(t).week!.change, 25);
      expect(_panel(t).fiatValue, r'$1,000.00');
      expect(plot, findsOneWidget);
      expect(find.text('Receive').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'BNB stays selected when a refresh reorders rows and Receive returns',
    (t) async {
      final wallet = _Wallet();
      wallet.holdings[Asset.bnb] = Asset.bnb.parseAmount('2');
      await wallet.open(t);
      expect(_order(t), 'BNB XRP USDT ETH BTC SOL');
      _selectedFirst(t, Asset.bnb);
      wallet.holdings[Asset.bnb] = Asset.bnb.parseAmount('0.25');
      await t.timedDrag(
        _row(Asset.bnb),
        const Offset(0, 500),
        const Duration(milliseconds: 500),
      );
      await t.pumpAndSettle();
      expect(_order(t), 'XRP USDT ETH BNB BTC SOL');
      expect(_panel(t).value, '0.25 BNB');
      expect(_panel(t).fiatValue, r'$125.00');
      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();
      final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
      expect(receive.asset, Asset.bnb);
      expect(receive.address, sender[Asset.bnb]);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(_panel(t).asset, Asset.bnb);
      expect(t.widget<Semantics>(_row(Asset.bnb)).properties.selected, isTrue);
      expect(_row(Asset.bnb).hitTestable(), findsOneWidget);
      expect(find.text('Send').hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Pull to refresh moves a spent asset without changing the receive network',
    (t) async {
      final wallet = _Wallet();
      await wallet.open(t);
      expect(_order(t), funded);
      _selectedFirst(t, Asset.xrp);
      expect(_panel(t).fiatValue, r'$600.00');

      wallet.holdings.remove(Asset.xrp);
      await t.timedDrag(
        _row(Asset.xrp),
        const Offset(0, 500),
        const Duration(milliseconds: 500),
      );
      await t.pumpAndSettle();
      expect(_order(t), 'USDT ETH BTC SOL BNB XRP');
      expect(_panel(t).value, '0 XRP');
      expect(t.widget<Semantics>(_row(Asset.xrp)).properties.selected, isTrue);
      await t.tap(find.text('Receive'));
      await t.pumpAndSettle();
      final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
      expect(receive.asset, Asset.xrp);
      expect(receive.address, sender[Asset.xrp]);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Concealment hides amounts and ranking, then reveals the selected asset',
    (t) async {
      await _Wallet().open(t);
      expect(_order(t), funded);
      await t.tap(find.byTooltip('Hide balance'));
      await t.pumpAndSettle();
      expect(_order(t), 'BTC ETH SOL BNB XRP USDT');
      for (final asset in Asset.values) {
        expect(
          t.widget<Semantics>(_row(asset)).properties.label,
          endsWith(', Balance hidden'),
        );
      }
      await t.tap(_row(Asset.usdt));
      await t.pumpAndSettle();
      expect(_panel(t).asset, Asset.usdt);
      expect(_panel(t).concealed, isTrue);
      await t.tap(find.byTooltip('Show balance'));
      await t.pumpAndSettle();
      expect(_order(t), funded);
      expect(_panel(t).value, '350 USDT');
      expect(t.widget<Semantics>(_row(Asset.usdt)).properties.selected, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
