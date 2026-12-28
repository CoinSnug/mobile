import 'dart:async';

import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/price_week.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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

class _Wallet extends Fake implements NativeService, FiatSource {
  // USD values are XRP 600, USDT 350, ETH 250 and 100 for Offline's 0.002 BTC.
  final holdings = {
    Asset.eth: Asset.eth.parseAmount('0.1'),
    Asset.xrp: Asset.xrp.parseAmount('300'),
    Asset.usdt: Asset.usdt.parseAmount('350'),
  };

  @override
  Future<BigInt> balance(Asset asset, String address) async =>
      holdings[asset] ?? BigInt.zero;

  @override
  Future<FiatRates> read() async => FiatRates.decode(
    '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000",'
    '"EUR":"40000","ETH":"20","SOL":"500","BNB":"100","XRP":"25000","USDT":"50000"}}}',
  );

  @override
  void close() {}

  Future<void> open(WidgetTester t, {WeekSource Function()? weeks}) async {
    t.view
      ..physicalSize = const Size(430, 932)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async => switch (c.method) {
        'checkStorage' => 'btc-mainnet-v1',
        'preferences' => 0,
        'readNativeHolds' => <String, String>{},
        'readTokens' => <Object?>[],
        'pending' => '',
        'readBalance' => null,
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
        connect: Offline.new,
        nativeConnect: () => this,
        prices: () => this,
        weeks: weeks,
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Unlock wallet'));
    for (var i = 0; i < 300 && find.text('Receive').evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    await t.pumpAndSettle();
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

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  const funded = 'XRP USDT ETH BTC SOL BNB';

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
        Asset.btc,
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
      reads[0].closePrice.complete(50000);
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
      await t.tap(_row(Asset.bnb));
      await t.pumpAndSettle();
      expect(_panel(t).asset, Asset.bnb);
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
      expect(_panel(t).asset, Asset.btc);
      await t.tap(_row(Asset.xrp));
      await t.pumpAndSettle();
      expect(_panel(t).asset, Asset.xrp);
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
