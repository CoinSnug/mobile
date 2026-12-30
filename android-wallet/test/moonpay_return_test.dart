import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/buy_sandbox.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/moonpay_sandbox.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'moonpay_test.dart'
    show
        fixtureBitcoinUrl,
        fixtureSandboxConfig,
        openFixtureWallet,
        unlockFixtureWallet;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as samples;

// Only replace the Worker request. The real client validates the reviewed
// order and interprets each native reply through the production channel.
class _Visit extends SandboxCheckout {
  _Visit() : super(fixtureSandboxConfig);
  final orders = <TestPurchase>[];
  bool disposed = false;

  @override
  Future<String> session(TestPurchase order) async {
    orders.add(order);
    return fixtureBitcoinUrl;
  }

  @override
  void close() {
    disposed = true;
    super.close();
  }
}

const _channel = MethodChannel('com.coinsnug.bitcoin/moonpay-sandbox');
const _edit = ValueKey('buy-edit');
const _amount = ValueKey('buy-amount');
const _continue = 'Continue to MoonPay';

class _Browser {
  final visits = <_Visit>[];
  final calls = <MethodCall>[];
  var dismissal = Completer<String>();

  Future<bool> start(WidgetTester t) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) {
      calls.add(call);
      return dismissal.future;
    });
    await openFixtureWallet(
      t,
      checkoutFactory: () {
        final visit = _Visit();
        visits.add(visit);
        return visit;
      },
    );
    if (!sandboxBuyEnabled) {
      // An injected factory must not turn on Buy in ordinary wallet builds.
      expect(find.text('Buy', skipOffstage: false), findsNothing);
      expect(visits, isEmpty);
      expect(calls, isEmpty);
      _dashboard(t);
      await t.pumpWidget(const SizedBox.shrink());
      return false;
    }
    await _tap(t, 'Buy');
    _freshBuy(t);
    await _tap(t, 'Review purchase');
    expect(find.byKey(_edit), findsOneWidget);
    expect(find.text(samples.a, findRichText: true), findsOneWidget);
    expect(calls, isEmpty);
    await _tap(t, _continue, settle: false);
    await t.pump(const Duration(milliseconds: 300));
    expect(calls, hasLength(1));
    expect(calls.single.method, 'openSandbox');
    expect(calls.single.arguments, fixtureBitcoinUrl);
    expect(find.text('Opening MoonPay…'), findsOneWidget);
    final order = visits.single.orders.single;
    expect(order.asset, Asset.btc);
    expect(order.fiat, FiatCurrency.aud);
    expect(order.amount, 100);
    expect(order.address, samples.a);
    // While Android is dismissing a browser tab the Flutter page may be
    // visible. The order and the retry button must already be gone.
    _noReview();
    expect(find.text('Review purchase', skipOffstage: false), findsNothing);
    return true;
  }

  Future<void> reply(WidgetTester t, String result) async {
    dismissal.complete(result);
    await t.pump();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    expect(find.text('Payment sent', skipOffstage: false), findsNothing);
    expect(
      find.textContaining('signature=', skipOffstage: false),
      findsNothing,
    );
  }
}

Future<void> _tap(WidgetTester t, String label, {bool settle = true}) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
  }
}

int _tab(WidgetTester t) =>
    t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

void _noReview() {
  expect(find.byKey(_edit, skipOffstage: false), findsNothing);
  expect(find.text(_continue, skipOffstage: false), findsNothing);
  expect(find.text('Bitcoin Testnet3', skipOffstage: false), findsNothing);
  expect(
    find.text(samples.a, findRichText: true, skipOffstage: false),
    findsNothing,
  );
  expect(
    find.textContaining('tb1q', findRichText: true, skipOffstage: false),
    findsNothing,
  );
}

void _dashboard(WidgetTester t) {
  expect(_tab(t), 0);
  expect(find.text('Send'), findsOneWidget);
  expect(find.text('Receive'), findsOneWidget);
  expect(find.byType(BuySandbox, skipOffstage: false), findsNothing);
  expect(find.text('Review purchase', skipOffstage: false), findsNothing);
  _noReview();
}

String? _amountText(WidgetTester t) {
  final value = t.widget<Text>(find.byKey(_amount));
  return value.data ?? value.textSpan?.toPlainText();
}

void _freshBuy(WidgetTester t) {
  expect(_tab(t), 1);
  expect(find.text('Buy crypto'), findsOneWidget);
  expect(find.text('BTC'), findsOneWidget);
  expect(_amountText(t), '100');
  _noReview();
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final result in const {
    'closed': null,
    'interrupted': 'MP03',
    'load': 'MP05',
  }.entries) {
    testWidgets(
      'MoonPay ${result.key} returns to Wallet and discards the order',
      (t) async {
        final browser = _Browser();
        if (!await browser.start(t)) return;
        await browser.reply(t, result.key);
        _dashboard(t);
        expect(browser.visits.single.disposed, isTrue);
        expect(find.textContaining('Checkout closed.'), findsNothing);
        if (result.value == null) {
          expect(find.textContaining('MoonPay'), findsNothing);
          expect(find.textContaining(RegExp(r'MP0\d')), findsNothing);
        } else {
          expect(find.textContaining(result.value!), findsOneWidget);
        }
        await _tap(t, 'Buy');
        _freshBuy(t);
        expect(browser.visits, hasLength(2));
        expect(browser.visits.last.orders, isEmpty);
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        _dashboard(t);
        expect(browser.calls, hasLength(1));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Rejection before the browser opens keeps the review available for retry',
    (t) async {
      final browser = _Browser();
      if (!await browser.start(t)) return;
      const failures = {
        'busy': 'MP02',
        'presentation': 'MP07',
        'locked': 'MP01',
        'link': 'didn’t match',
      };
      for (final result in failures.entries) {
        await browser.reply(t, result.key);
        expect(_tab(t), 1);
        expect(find.byKey(_edit), findsOneWidget);
        expect(find.textContaining(result.value), findsOneWidget);
        expect(find.text(samples.a, findRichText: true), findsOneWidget);
        browser.dismissal = Completer<String>();
        await _tap(t, _continue, settle: false);
        await t.pump();
        _noReview();
      }
      await browser.reply(t, 'closed');
      _dashboard(t);
      expect(browser.calls, hasLength(failures.length + 1));
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'A browser return stays locked and the next unlock starts on Wallet',
    (t) async {
      final browser = _Browser();
      if (!await browser.start(t)) return;
      background(t);
      foreground(t);
      await t.pumpAndSettle();
      expect(browser.visits.single.disposed, isTrue);
      await browser.reply(t, 'closed');
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
      _noReview();
      // Android opens a browser activity. Only a new, successful unlock
      // may show Wallet. Opening Buy again must create a clean form.
      await unlockFixtureWallet(t);
      _dashboard(t);
      await _tap(t, 'Buy');
      _freshBuy(t);
      expect(browser.visits, hasLength(2));
      expect(browser.visits.last.orders, isEmpty);
      expect(browser.calls, hasLength(1));
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets('A late MoonPay close cannot replace a different tab', (t) async {
    final browser = _Browser();
    if (!await browser.start(t)) return;
    await _tap(t, 'Settings');
    expect(browser.visits.single.disposed, isTrue);
    await browser.reply(t, 'closed');
    expect(_tab(t), 3);
    expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
    _noReview();
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  testWidgets('An old browser interruption cannot close a fresh Buy visit', (
    t,
  ) async {
    final browser = _Browser();
    if (!await browser.start(t)) return;
    await _tap(t, 'Wallet');
    await _tap(t, 'Buy');
    _freshBuy(t);
    await _tap(t, '500');
    await browser.reply(t, 'interrupted');
    expect(_tab(t), 1);
    expect(_amountText(t), '500');
    expect(find.textContaining('MP03'), findsNothing);
    expect(browser.visits.last.orders, isEmpty);
    expect(browser.calls, hasLength(1));
    _noReview();
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);
}
