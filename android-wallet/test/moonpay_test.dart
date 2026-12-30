import 'dart:async';
import 'dart:convert';

import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/buy_sandbox.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/moonpay_sandbox.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'native_flow_test.dart' show sender, recipient;
import 'wallet_test.dart' as samples;

const _host = 'coinsnug-moonpay-sandbox.fixture.workers.dev';
const _address = '0x1111111111111111111111111111111111111111';
const _key = 'pk_test_fixture';
final _token = 'a' * 64;
final _config = SandboxConfig(_host, _token, _key);
const _testnet = 'tb1qslk39wvggqa0vl8nd6jckaz54dw3vk45jj4f5g';
final _addresses = {
  ...sender,
  Asset.btc: samples.a,
  Asset.eth: _address,
  Asset.bnb: _address,
  Asset.usdt: _address,
};
String? _receive(Asset asset) => _addresses[asset];

final _order = TestPurchase(FiatCurrency.aud, 100, Asset.eth, _address);
// Captured offline from the included Worker with synthetic test credentials.
const _url =
    'https://buy-sandbox.moonpay.com/?apiKey=$_key'
    '&currencyCode=eth&baseCurrencyCode=aud&baseCurrencyAmount=100'
    '&walletAddress=$_address&lockAmount=true&showWalletAddressForm=true'
    '&allowedIpAddress=wcG0AYRdvoDfAELjlsjJTQ1u3OHm5HUhK0%2Bv6pXJxec%3D'
    '&signature=E6SyJllzth8f%2BsjmfhruFyMd5aP6Y7l%2F%2FFB7YGBu6EE%3D';

// Generated with the same fixture bindings and a 10,000 AUD request.
const _maxUrl =
    'https://buy-sandbox.moonpay.com/?apiKey=$_key'
    '&currencyCode=eth&baseCurrencyCode=aud&baseCurrencyAmount=10000'
    '&walletAddress=$_address&lockAmount=true&showWalletAddressForm=true'
    '&allowedIpAddress=wcG0AYRdvoDfAELjlsjJTQ1u3OHm5HUhK0%2Bv6pXJxec%3D'
    '&signature=lW%2Fsse1MK3WMNXHNjpq8dtKqU9cZrYzIR%2Fy436Bwb%2BE%3D';

// Fixed wire examples from the local v2 Worker. No requests leave the test.
final _sampleUrls = {
  Asset.eth: _url,
  for (final entry in {
    Asset.btc: 'O5JAx6zkpYxuknElVzNtt4qnvm38cCMHTb3dYgfe4R8%3D',
    Asset.sol: 'wonTov9oKv42%2Fe3MRTjHW1mu5UVMa7pE7laRaT2xGeA%3D',
    Asset.xrp: 'lVhRDQXcruL%2BA08BrN32MOUEVJ8L8YaHUj%2BTXf8TVBc%3D',
  }.entries)
    entry.key:
        _url
            .split('&signature=')
            .first
            .replaceFirst('currencyCode=eth', 'currencyCode=${entry.key.name}')
            .replaceFirst(
              _address,
              entry.key == Asset.btc ? _testnet : sender[entry.key]!,
            ) +
        '&signature=${entry.value}',
};

String get fixtureBitcoinUrl => _sampleUrls[Asset.btc]!;
SandboxConfig get fixtureSandboxConfig => _config;

class _Checkout extends SandboxCheckout {
  _Checkout() : super(_config);
  final reply = Completer<String>();
  int requests = 0, presented = 0;
  TestPurchase? requestedOrder, presentedOrder;
  String? presentedUrl;
  bool disposed = false;
  SandboxFailure? failure;
  @override
  Future<String> session(TestPurchase order) {
    requests++;
    requestedOrder = order;
    return reply.future;
  }

  @override
  Future<void> present(String url, TestPurchase order) async {
    presented++;
    presentedOrder = order;
    presentedUrl = url;
    if (failure != null) throw failure!;
  }

  @override
  void close() {
    disposed = true;
    super.close();
  }
}

// Exercise the actual native bridge while keeping session creation offline.
class _BrowserCheckout extends SandboxCheckout {
  _BrowserCheckout() : super(_config);
  @override
  Future<String> session(TestPurchase order) async => _url;
}

Future<void> _show(
  WidgetTester t, {
  SandboxCheckout? checkout,
  ValueChanged<String?>? onCheckoutReturn,
  bool online = true,
  bool Function()? active,
  String? Function(Asset) addressFor = _receive,
  double width = 393,
  double scale = 1,
}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(width, 820);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: BuySandbox(
            initialCurrency: FiatCurrency.aud,
            online: online,
            active: active ?? () => true,
            checkoutFactory: checkout == null ? null : () => checkout,
            onCheckoutReturn: onCheckoutReturn ?? (_) {},
            addressFor: addressFor,
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, String text, {bool settle = true}) async {
  final finder = find.text(text);
  await t.ensureVisible(finder);
  await t.pumpAndSettle();
  await t.tap(finder);
  if (settle) {
    await t.pumpAndSettle();
  } else {
    await t.pump();
  }
}

Future<void> _choose(WidgetTester t, String key) async {
  final button = find.byKey(ValueKey(key));
  await t.ensureVisible(button);
  await t.pumpAndSettle();
  await t.tap(button);
  await t.pumpAndSettle();
}

Future<void> _enterAmount(WidgetTester t, String value) async {
  await _choose(t, 'buy-key-clear');
  for (final digit in value.split('')) {
    await _choose(t, 'buy-key-$digit');
  }
}

Future<void> _pickCurrency(WidgetTester t, String from, String to) async {
  expect(find.text(from), findsOneWidget);
  await _choose(t, 'buy-currency');
  await _choose(t, 'buy-fiat-${to.toLowerCase()}');
  expect(find.text(to), findsOneWidget);
}

Future<void> _pickAsset(WidgetTester t, Asset asset) async {
  await _choose(t, 'buy-asset');
  expect(find.textContaining('Choose crypto'), findsOneWidget);
  for (final choice in Asset.values) {
    expect(find.byKey(ValueKey('buy-${choice.name}')), findsOneWidget);
  }
  await _choose(t, 'buy-${asset.name}');
  expect(find.textContaining('Choose crypto'), findsNothing);
}

void _selectedCoin(WidgetTester t, Asset asset, {bool review = false}) {
  final mark = find.descendant(
    of: find.byKey(const ValueKey('buy-asset')),
    matching: find.byType(CoinMark),
  );
  expect(t.widget<CoinMark>(mark).asset, asset);
  expect(
    find.byKey(const ValueKey('buy-key-0')),
    review ? findsNothing : findsOneWidget,
  );
  expect(
    find.byKey(const ValueKey('buy-edit')),
    review ? findsOneWidget : findsNothing,
  );
}

class _Balances implements NativeService {
  @override
  Future<BigInt> balance(Asset asset, String address) async {
    expectSync(address, sender[asset]);
    return BigInt.zero;
  }

  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Future<void> openFixtureWallet(
  WidgetTester t, {
  SandboxCheckout Function()? checkoutFactory,
}) async {
  final bus = t.binding.defaultBinaryMessenger;
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/local'),
    (c) async => switch (c.method) {
      'checkStorage' => 'btc-mainnet-v1',
      'preferences' => 65, // AUD with balances hidden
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
    (c) async {
      if (c.method == 'statusBTC') return 'stored';
      expectSync(c.method, 'openBTC');
      return [c.method, c.arguments, samples.fixture()];
    },
  );
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/observations'),
    (call) async {
      if (call.method == 'watchAccounts') {
        expectSync(call.arguments, {
          for (final a in [Asset.eth, Asset.sol, Asset.bnb, Asset.xrp])
            a.symbol: sender[a]!,
        });
        return true;
      }
      if (call.method == 'pollAccounts') {
        expectSync(call.arguments, isNull);
        return true;
      }
      // Keep alerts off. A tip can be shared during foreground refresh.
      return false;
    },
  );
  await t.pumpWidget(
    BitcoinApp(
      connect: Offline.new,
      nativeConnect: _Balances.new,
      checkoutFactory: checkoutFactory,
    ),
  );
  await t.pumpAndSettle();
  expect(find.text('Buy'), findsNothing);
  await unlockFixtureWallet(t);
}

Future<void> unlockFixtureWallet(WidgetTester t) async {
  await t.tap(find.text('Unlock wallet'));
  for (var i = 0; i < 200 && find.text('Receive').evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await t.pump();
  }
  await t.pumpAndSettle();
  expect(find.text('Receive'), findsOneWidget);
}

void main() {
  test('Only the configured HTTPS Workers host and test key can be used', () {
    expect(_config.ready, isTrue);
    for (final c in [
      SandboxConfig('attacker.test', _token, _key),
      SandboxConfig('$_host.example.org', _token, _key),
      SandboxConfig('$_host:443', _token, _key),
      SandboxConfig('name@$_host', _token, _key),
      SandboxConfig(_host, '', _key),
      SandboxConfig(_host, _token, ''),
      SandboxConfig(_host, _token, 'pk_live_fixture'),
      SandboxConfig(_host, _token, 'sk_test_fixture'),
    ]) {
      expect(c.ready, isFalse);
      expect(c.accepts(_url, _order), isFalse);
    }
  });
  test('Amount range is enforced before encoding a minimal ETH order', () {
    for (final c in FiatCurrency.values) {
      for (final n in [-1, 0, 29, 10001, 100000]) {
        expect(
          () => TestPurchase(c, n, Asset.eth, _address),
          throwsArgumentError,
        );
      }
      for (final n in [30, 100, 1000, 1001, 9999, 10000]) {
        expect(jsonDecode(TestPurchase(c, n, Asset.eth, _address).request), {
          'fiat': c.name,
          'asset': 'eth',
          'amount': n,
          'walletAddress': _address,
        });
      }
    }
  });
  test('Each supported asset sends only its exact sandbox destination', () {
    for (final asset in _sampleUrls.keys) {
      final address = _addresses[asset]!;
      final order = TestPurchase(FiatCurrency.aud, 100, asset, address);
      final destination = asset == Asset.btc ? _testnet : address;
      expect(order.asset, asset);
      expect(order.address, address);
      expect(order.destination, destination);
      expect(jsonDecode(order.request), {
        'asset': asset.name,
        'fiat': 'aud',
        'amount': 100,
        'walletAddress': destination,
      });
      expect(_config.accepts(_sampleUrls[asset]!, order), isTrue);
    }
  });

  test(
    'Unsupported assets and noncanonical Receive addresses cannot form orders',
    () {
      for (final pair in [
        (Asset.bnb, sender[Asset.bnb]!),
        (Asset.usdt, sender[Asset.usdt]!),
        (Asset.eth, ''),
        (Asset.eth, '0x${'0' * 36}ffff'),
        (Asset.eth, sender[Asset.eth]!.toLowerCase()),
        (Asset.eth, '$_address '),
        (Asset.sol, sender[Asset.xrp]!),
        (Asset.sol, 'bad'),
        (Asset.xrp, sender[Asset.sol]!),
        (Asset.xrp, '${sender[Asset.xrp]}?dt=1'),
        (Asset.btc, _testnet),
        (Asset.btc, 'bitcoin:${samples.a}'),
        (Asset.btc, '${samples.a.substring(0, 41)}x'),
      ]) {
        expect(
          () => TestPurchase(FiatCurrency.aud, 100, pair.$1, pair.$2),
          throwsArgumentError,
          reason: pair.$1.name,
        );
      }
    },
  );

  test('Checkout binds asset, address and network to one reviewed order', () {
    for (final asset in _sampleUrls.keys) {
      final order = TestPurchase(
        FiatCurrency.aud,
        100,
        asset,
        _addresses[asset]!,
      );
      final url = _sampleUrls[asset]!;
      final other = asset == Asset.btc ? samples.a : recipient[asset]!;
      for (final changed in [
        url.replaceFirst(order.destination, other),
        url.replaceFirst('currencyCode=${asset.name}', 'currencyCode=bnb'),
        url.replaceFirst(
          'walletAddress=',
          'walletAddress=$other&walletAddress=',
        ),
        url.replaceFirst('walletAddress=', 'walletAddressTag=0&walletAddress='),
        for (final entry in _sampleUrls.entries)
          if (entry.key != asset) entry.value,
      ]) {
        expect(_config.accepts(changed, order), isFalse);
      }
    }
  });

  test('The original signed Worker test vector is preserved', () {
    final checkout = SandboxCheckout(_config);
    expect(
      checkout.decodeSession(utf8.encode(jsonEncode({'url': _url})), _order),
      _url,
    );
    expect(
      _config.accepts(
        _url,
        TestPurchase(FiatCurrency.usd, 100, Asset.eth, _address),
      ),
      isFalse,
    );
    expect(
      _config.accepts(
        _url,
        TestPurchase(FiatCurrency.aud, 500, Asset.eth, _address),
      ),
      isFalse,
    );
  });
  test(
    'Untrusted origins, changed amounts, bad encodings and extra fields fail',
    () {
      for (final bad in [
        _url.replaceFirst('https:', 'http:'),
        _url.replaceFirst('buy-sandbox.', 'buy.'),
        _url.replaceFirst('.com/', '.com.example.org/'),
        _url.replaceFirst('pk_test_', 'pk_live_'),
        _url.replaceFirst('pk_test_', 'pk_test_other_'),
        _url.replaceFirst('=eth&', '=btc&'),
        _url.replaceFirst(_address, '0x${'2' * 40}'),
        _url.replaceFirst('Amount=true', 'Amount=false'),
        _url.replaceFirst('Form=true', 'Form=false'),
        _url.replaceFirst('Amount=100', 'Amount=00100'),
        _url.replaceFirst('%2B', '+'),
        _url.replaceFirst('%3D', '%zz'),
        _url.split('&signature').first,
        '$_url&redirectURL=https://example.org',
        '$_url&signature=aaa',
        '$_url#fragment',
        '$_url\n',
        '$_url${'A' * 1300}',
      ]) {
        expect(_config.accepts(bad, _order), isFalse);
      }
    },
  );
  test('Malformed or unexpected responses cannot open checkout', () {
    final checkout = SandboxCheckout(_config);
    for (final text in [
      '{}',
      '[]',
      'null',
      'oops',
      '{"url":false}',
      jsonEncode({'url': _url, 'next': 'other'}),
    ]) {
      expect(
        () => checkout.decodeSession(utf8.encode(text), _order),
        throwsA(SandboxFailure.response),
      );
    }
  });
  testWidgets('Checkout requires the sandbox flag and returns dismissal only', (
    t,
  ) async {
    final checkout = SandboxCheckout(_config);
    final seen = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/moonpay-sandbox'),
      (call) async {
        seen.add(call);
        return 'closed';
      },
    );
    if (sandboxBuyEnabled) {
      await checkout.present(_url, _order);
      expect(seen.single.method, 'openSandbox');
      expect(seen.single.arguments, _url);
    } else {
      await expectLater(
        checkout.present(_url, _order),
        throwsA(SandboxFailure.response),
      );
      expect(seen, isEmpty);
    }
    checkout.close();
    await expectLater(
      checkout.present(_url, _order),
      throwsA(SandboxFailure.response),
    );
  });
  testWidgets('Provider sign-in URLs cannot launch the browser directly', (t) async {
    const channel = MethodChannel('com.coinsnug.bitcoin/moonpay-sandbox');
    final launches = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      launches.add(call);
      return 'closed';
    });
    final checkout = SandboxCheckout(_config);
    addTearDown(checkout.close);
    for (final url in [
      'https://accounts.google.com/o/oauth2/v2/auth?client_id=fixture',
      'https://appleid.apple.com/auth/authorize?client_id=fixture',
      'https://buy-sandbox.moonpay.com/oauth/callback?code=fixture',
      'coinsnug://oauth/callback?state=fixture',
      _url.replaceFirst('buy-sandbox.moonpay.com', 'accounts.google.com'),
      '$_url&redirectURL=https%3A%2F%2Fprovider.invalid',
    ]) {
      expect(
        () => checkout.decodeSession(
          utf8.encode(jsonEncode({'url': url})),
          _order,
        ),
        throwsA(SandboxFailure.response),
      );
      await expectLater(
        checkout.present(url, _order),
        throwsA(SandboxFailure.response),
      );
    }
    expect(launches, isEmpty);
  });

  testWidgets(
    'Browser replies never treat OAuth data as dismissal or expose it',
    (t) async {
      const channel = MethodChannel('com.coinsnug.bitcoin/moonpay-sandbox');
      const callback =
          'coinsnug://oauth/callback?code=fixture-code&state=fixture-state';
      final replies = <Object>[
        'redirect',
        callback,
        'https://buy-sandbox.moonpay.com/callback#access_token=fixture-token',
        'closed?code=fixture-code',
        {'status': 'closed', 'url': callback},
        ['closed', callback],
        PlatformException(code: 'oauth', message: callback, details: _url),
      ];
      final sensitive = RegExp(
        r'fixture-|https:|coinsnug:|access_token=|signature=|pk_test_',
      );
      final calls = <MethodCall>[];
      Object result = 'closed';
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls.add(call);
        final reply = result;
        if (reply is PlatformException) throw reply;
        return reply;
      });
      final returns = <String?>[];
      await _show(
        t,
        checkout: _BrowserCheckout(),
        onCheckoutReturn: returns.add,
      );
      await _pickAsset(t, Asset.eth);
      await _tap(t, 'Review purchase');
      for (final reply in replies) {
        result = reply;
        await _tap(t, 'Continue to MoonPay');
        expect(
          find.textContaining(sandboxBuyEnabled ? 'MP07' : 'didn’t match'),
          findsOneWidget,
        );
        expect(returns, isEmpty);
        expect(find.textContaining('Checkout closed.'), findsNothing);
        expect(find.text('Payment sent'), findsNothing);
        expect(
          find.textContaining(sensitive, findRichText: true),
          findsNothing,
        );
        expect(find.bySemanticsLabel(sensitive), findsNothing);
      }
      if (sandboxBuyEnabled) {
        result = 'closed';
        await _tap(t, 'Continue to MoonPay');
        expect(returns, [null]);
        expect(find.textContaining('Checkout closed.'), findsNothing);
        expect(
          find.text('Continue to MoonPay', skipOffstage: false),
          findsNothing,
        );
        expect(
          find.text(_address, findRichText: true, skipOffstage: false),
          findsNothing,
        );
        expect(find.textContaining('MP07'), findsNothing);
        expect(find.text('Payment sent'), findsNothing);
        expect(calls, hasLength(replies.length + 1));
        for (final call in calls) {
          expect(call.method, 'openSandbox');
          expect(call.arguments, _url);
        }
      } else {
        expect(calls, isEmpty);
      }
    },
  );

  testWidgets('Native rejection codes stay distinct and never expose links', (
    t,
  ) async {
    final checkout = SandboxCheckout(_config);
    const channel = MethodChannel('com.coinsnug.bitcoin/moonpay-sandbox');
    final bus = t.binding.defaultBinaryMessenger;
    final failures = <Object?, SandboxFailure>{
      'locked': SandboxFailure.sessionExpired,
      'busy': SandboxFailure.screenBusy,
      'link': SandboxFailure.response,
      'interrupted': SandboxFailure.interrupted,
      'redirect': SandboxFailure.presentation,
      'load': SandboxFailure.pageLoad,
      'presentation': SandboxFailure.presentation,
      'completed': SandboxFailure.presentation,
      true: SandboxFailure.presentation,
      null: SandboxFailure.presentation,
    };
    for (final entry in failures.entries) {
      bus.setMockMethodCallHandler(channel, (call) async => entry.key);
      await expectLater(
        checkout.present(_url, _order),
        throwsA(sandboxBuyEnabled ? entry.value : SandboxFailure.response),
      );
    }
    bus.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'test', message: _url),
    );
    await expectLater(
      checkout.present(_url, _order),
      throwsA(
        sandboxBuyEnabled
            ? SandboxFailure.presentation
            : SandboxFailure.response,
      ),
    );
    bus.setMockMethodCallHandler(
      channel,
      (call) async => throw MissingPluginException(),
    );
    await expectLater(
      checkout.present(_url, _order),
      throwsA(
        sandboxBuyEnabled ? SandboxFailure.bridge : SandboxFailure.response,
      ),
    );
    checkout.close();
  });

  testWidgets(
    'Browser presentation errors do not recommend another wallet unlock',
    (t) async {
      final gateway = _Checkout()..reply.complete(_url);
      final returns = <String?>[];
      await _show(t, checkout: gateway, onCheckoutReturn: returns.add);
      await _pickAsset(t, Asset.eth);
      await _tap(t, 'Review purchase');
      for (final entry in {
        SandboxFailure.pageLoad: 'MP05',
        SandboxFailure.screenBusy: 'MP02',
        SandboxFailure.interrupted: 'MP03',
        SandboxFailure.bridge: 'MP06',
        SandboxFailure.presentation: 'MP07',
      }.entries) {
        gateway.failure = entry.key;
        returns.clear();
        await _tap(t, 'Continue to MoonPay');
        await t.pumpAndSettle();
        if (entry.key == SandboxFailure.pageLoad ||
            entry.key == SandboxFailure.interrupted) {
          expect(returns.single, contains(entry.value));
          expect(returns.single, isNot(contains('unlock online')));
          expect(returns.single, isNot(contains('https:')));
          expect(find.text('Continue to MoonPay'), findsNothing);
          await _tap(t, 'Review purchase');
        } else {
          expect(returns, isEmpty);
          expect(find.textContaining(entry.value), findsOneWidget);
        }
        expect(find.textContaining('unlock online'), findsNothing);
        expect(find.textContaining('https:'), findsNothing);
        expect(find.textContaining('Checkout closed.'), findsNothing);
      }
      gateway.failure = SandboxFailure.sessionExpired;
      await _tap(t, 'Continue to MoonPay');
      await t.pumpAndSettle();
      expect(find.textContaining('MP01'), findsOneWidget);
      expect(find.textContaining('unlock online'), findsOneWidget);
      expect(returns, isEmpty);
      expect(gateway.requests, 6);
    },
  );

  testWidgets(
    'Bitcoin is preselected and checkout uses the reviewed testnet address',
    (t) async {
      final checkout = _Checkout()..reply.complete(_sampleUrls[Asset.btc]!);
      await _show(t, checkout: checkout);
      expect(find.text('BTC'), findsOneWidget);
      expect(find.text('ETH'), findsNothing);
      _selectedCoin(t, Asset.btc);
      expect(find.text(samples.a), findsNothing);
      await _tap(t, 'Review purchase');
      _selectedCoin(t, Asset.btc, review: true);
      expect(find.text('Bitcoin Testnet3'), findsOneWidget);
      expect(find.text(samples.a, findRichText: true), findsOneWidget);
      expect(find.text(_testnet, findRichText: true), findsOneWidget);
      expect(checkout.requests, 0);
      await _tap(t, 'Continue to MoonPay');
      expect(checkout.requests, 1);
      expect(jsonDecode(checkout.requestedOrder!.request), {
        'asset': 'btc',
        'fiat': 'aud',
        'amount': 100,
        'walletAddress': _testnet,
      });
      expect(checkout.presented, 1);
      expect(checkout.presentedUrl, _sampleUrls[Asset.btc]);
    },
  );

  testWidgets(
    'Changing crypto updates the keypad coin and preserves manual choices on edit and cancel',
    (t) async {
      final checkout = _Checkout();
      await _show(t, checkout: checkout, width: 320, scale: 2);
      await _choose(t, 'buy-preset-10000');
      await _tap(t, 'Review purchase');
      await _pickAsset(t, Asset.eth);
      _selectedCoin(t, Asset.eth);
      expect(find.text(_testnet), findsNothing);
      await _tap(t, 'Review purchase');
      await _choose(t, 'buy-asset');
      expect(find.textContaining('Choose crypto'), findsOneWidget);
      await t.tap(find.byTooltip('Close asset list'));
      await t.pumpAndSettle();
      _selectedCoin(t, Asset.eth, review: true);
      expect(find.text(r'A$10,000 AUD'), findsOneWidget);
      expect(find.text(_address, findRichText: true), findsOneWidget);
      await _tap(t, 'Edit');
      _selectedCoin(t, Asset.eth);
      expect(checkout.requests, 0);
      await t.pumpWidget(const SizedBox.shrink());
      expect(checkout.disposed, isTrue);
      await _show(t);
      _selectedCoin(t, Asset.btc);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Preview, amount validation, fiat selection and edit run locally',
    (t) async {
      await _show(t);
      expect(find.text('Sandbox'), findsOneWidget);
      await _enterAmount(t, '25');
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await _pickCurrency(t, 'AUD', 'EUR');
      await _enterAmount(t, '250');
      await _tap(t, 'Review purchase');
      expect(find.text('€250 EUR'), findsOneWidget);
      expect(
        t.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await _tap(t, 'Edit');
      expect(find.text('Buy crypto'), findsOneWidget);
      expect(find.text('EUR'), findsOneWidget);
      await _tap(t, 'Review purchase');
      expect(find.text('€250 EUR'), findsOneWidget);
    },
  );

  testWidgets('Whole amounts through 10,000 work in every currency', (t) async {
    final gateway = _Checkout();
    await _show(t, checkout: gateway);
    var current = 'AUD';
    for (final currency in [
      FiatCurrency.aud,
      FiatCurrency.usd,
      FiatCurrency.eur,
    ]) {
      if (currency.code != current) {
        await _pickCurrency(t, current, currency.code);
        current = currency.code;
      }
      for (final amount in [29, 30, 1000, 1001, 9999, 10000, 10001]) {
        await _enterAmount(t, '$amount');
        final enabled =
            t.widget<FilledButton>(find.byType(FilledButton)).onPressed != null;
        expect(
          enabled,
          amount >= 30 && amount <= 10000,
          reason: '$current $amount',
        );
      }
      await _enterAmount(t, '10000');
      await _tap(t, 'Review purchase');
      expect(find.text('${currency.symbol}10,000 $current'), findsOneWidget);
      await _tap(t, 'Edit');
    }
    expect(gateway.requests, 0);
  });

  testWidgets(
    'Quick amounts and Max preserve the selected currency after edits',
    (t) async {
      final gateway = _Checkout();
      await _show(t, checkout: gateway);
      await _pickCurrency(t, 'AUD', 'EUR');
      for (final (preset, amount) in [
        (500, '500'),
        (1000, '1,000'),
        (10000, '10,000'),
        (100, '100'),
      ]) {
        await _choose(t, 'buy-preset-$preset');
        await _tap(t, 'Review purchase');
        expect(find.text('€$amount EUR'), findsOneWidget);
        await _tap(t, 'Edit');
        expect(find.text('EUR'), findsOneWidget);
      }
      expect(gateway.requests, 0);
    },
  );

  testWidgets('A 10,000 AUD keypad order reaches checkout intact on review', (
    t,
  ) async {
    final gateway = _Checkout()..reply.complete(_maxUrl);
    final returns = <String?>[];
    await _show(t, checkout: gateway, onCheckoutReturn: returns.add);
    await _pickAsset(t, Asset.eth);
    await _enterAmount(t, '10000');
    await _tap(t, 'Review purchase');
    expect(find.text(r'A$10,000 AUD'), findsOneWidget);
    expect(find.text(_address, findRichText: true), findsOneWidget);
    expect(gateway.requests, 0);
    await _tap(t, 'Continue to MoonPay');
    expect(gateway.requests, 1);
    expect(jsonDecode(gateway.requestedOrder!.request), {
      'asset': 'eth',
      'fiat': 'aud',
      'amount': 10000,
      'walletAddress': _address,
    });
    expect(gateway.presented, 1);
    expect(gateway.presentedOrder!.request, gateway.requestedOrder!.request);
    expect(gateway.presentedUrl, _maxUrl);
    expect(returns, [null]);
    expect(find.textContaining('Checkout closed.'), findsNothing);
    expect(find.text('Continue to MoonPay', skipOffstage: false), findsNothing);
    expect(
      find.text(_address, findRichText: true, skipOffstage: false),
      findsNothing,
    );
    expect(find.textContaining('https:'), findsNothing);
  });

  testWidgets('An old 100 AUD checkout cannot replace a 10,000 AUD order', (
    t,
  ) async {
    final gateway = _Checkout()..reply.complete(_url);
    await _show(t, checkout: gateway);
    await _pickAsset(t, Asset.eth);
    await _choose(t, 'buy-preset-10000');
    await _tap(t, 'Review purchase');
    await _tap(t, 'Continue to MoonPay');
    expect(gateway.requestedOrder!.amount, 10000);
    expect(gateway.presented, 0);
    expect(find.textContaining('didn’t match'), findsOneWidget);
    expect(find.textContaining('https:'), findsNothing);
  });

  testWidgets(
    'All six assets show the selected Receive address and sandbox availability',
    (t) async {
      final gateway = _Checkout();
      await _show(t, checkout: gateway, width: 320, scale: 2);
      await _pickCurrency(t, 'AUD', 'EUR');
      await _choose(t, 'buy-preset-10000');
      for (final asset in Asset.values) {
        await _pickAsset(t, asset);
        await _tap(t, 'Review purchase');
        expect(find.text('€10,000 EUR'), findsOneWidget);
        expect(
          find.text(_addresses[asset]!, findRichText: true),
          findsOneWidget,
        );
        expect(
          find.text(_testnet, findRichText: true),
          asset == Asset.btc ? findsOneWidget : findsNothing,
        );
        final button = t.widget<FilledButton>(find.byType(FilledButton));
        expect(
          button.onPressed != null,
          _sampleUrls.containsKey(asset),
          reason: asset.symbol,
        );
        expect(find.text(usdtContract), findsNothing);
        await _tap(t, 'Edit');
        expect(t.takeException(), isNull);
      }
      expect(gateway.requests, 0);
    },
  );

  testWidgets('Missing public account never substitutes another address', (
    t,
  ) async {
    final gateway = _Checkout();
    await _show(
      t,
      checkout: gateway,
      addressFor: (a) => a == Asset.sol ? null : _receive(a),
    );
    await _pickAsset(t, Asset.sol);
    await _tap(t, 'Review purchase');
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    for (final value in _addresses.values) {
      expect(find.text(value, findRichText: true), findsNothing);
    }
    expect(gateway.requests, 0);
  });

  testWidgets('A changed address before Continue invalidates the review', (
    t,
  ) async {
    final gateway = _Checkout()..reply.complete(_url);
    String? current = _address;
    await _show(t, checkout: gateway, addressFor: (_) => current);
    await _pickAsset(t, Asset.eth);
    await _tap(t, 'Review purchase');
    expect(find.text(_address, findRichText: true), findsOneWidget);
    current = recipient[Asset.eth];
    await _tap(t, 'Continue to MoonPay');
    expect(gateway.requests, 0);
    expect(gateway.presented, 0);
  });

  testWidgets('A valid reply for a former owner cannot open checkout', (
    t,
  ) async {
    final gateway = _Checkout();
    String? current = _address;
    await _show(t, checkout: gateway, addressFor: (_) => current);
    await _pickAsset(t, Asset.eth);
    await _tap(t, 'Review purchase');
    await _tap(t, 'Continue to MoonPay', settle: false);
    expect(gateway.requestedOrder!.address, _address);
    current = recipient[Asset.eth];
    gateway.reply.complete(_url);
    await t.pumpAndSettle();
    expect(gateway.presented, 0);
    expect(find.textContaining('https:'), findsNothing);
  });

  testWidgets('A switched asset reaches checkout with its own exact order', (
    t,
  ) async {
    for (final asset in [Asset.btc, Asset.sol, Asset.xrp]) {
      final gateway = _Checkout()..reply.complete(_sampleUrls[asset]!);
      await _show(t, checkout: gateway);
      if (asset == Asset.btc) await _pickAsset(t, Asset.eth);
      await _pickAsset(t, asset);
      await _tap(t, 'Review purchase');
      expect(gateway.requests, 0);
      expect(
        find.text('Use a test card only. No real charges.'),
        findsOneWidget,
      );
      await _tap(t, 'Continue to MoonPay');
      expect(gateway.requests, 1);
      expect(gateway.presented, 1);
      expect(gateway.requestedOrder!.asset, asset);
      expect(gateway.requestedOrder!.address, _addresses[asset]);
      expect(gateway.presentedOrder!.request, gateway.requestedOrder!.request);
      expect(gateway.presentedUrl, _sampleUrls[asset]);
      await t.pumpWidget(const SizedBox.shrink());
      expect(gateway.disposed, isTrue);
    }
  });

  testWidgets('Online unlock is required even with a configured checkout', (
    t,
  ) async {
    final gateway = _Checkout();
    await _show(t, checkout: gateway, online: false);
    await _tap(t, 'Review purchase');
    expect(find.text('Unlock online to open MoonPay.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    expect(gateway.requests, 0);
  });
  testWidgets('Tap twice creates one session and closure is never a receipt', (
    t,
  ) async {
    final gateway = _Checkout();
    final returns = <String?>[];
    await _show(t, checkout: gateway, onCheckoutReturn: returns.add);
    await _pickAsset(t, Asset.eth);
    await _tap(t, 'Review purchase');
    expect(gateway.requests, 0);
    final open = t.widget<FilledButton>(find.byType(FilledButton)).onPressed!;
    open();
    open();
    await t.pump();
    expect(gateway.requests, 1);
    gateway.reply.complete(_url);
    await t.pumpAndSettle();
    expect(gateway.presented, 1);
    expect(returns, [null]);
    expect(find.textContaining('Checkout closed.'), findsNothing);
    expect(find.text('Continue to MoonPay', skipOffstage: false), findsNothing);
    expect(
      find.text(_address, findRichText: true, skipOffstage: false),
      findsNothing,
    );
    expect(find.text('Payment sent'), findsNothing);
  });
  testWidgets('A stale tab cannot present a late signed checkout', (t) async {
    final gateway = _Checkout();
    var current = true;
    await _show(t, checkout: gateway, active: () => current);
    await _pickAsset(t, Asset.eth);
    await _tap(t, 'Review purchase');
    await _tap(t, 'Continue to MoonPay', settle: false);
    current = false;
    gateway.reply.complete(_url);
    await t.pumpAndSettle();
    expect(gateway.presented, 0);
  });
  testWidgets('Locking during signing discards replies and closes the client', (
    t,
  ) async {
    final gateway = _Checkout();
    await _show(t, checkout: gateway);
    await _pickAsset(t, Asset.eth);
    await _tap(t, 'Review purchase');
    await _tap(t, 'Continue to MoonPay', settle: false);
    await t.pumpWidget(const SizedBox());
    expect(gateway.disposed, isTrue);
    gateway.reply.complete(_url);
    await t.pumpAndSettle();
    expect(gateway.presented, 0);
    expect(t.takeException(), isNull);
  });
  testWidgets('Test address mismatch blocks checkout without logging the URL', (
    t,
  ) async {
    final gateway = _Checkout();
    await _show(t, checkout: gateway);
    await _pickAsset(t, Asset.eth);
    await _tap(t, 'Review purchase');
    await _tap(t, 'Continue to MoonPay', settle: false);
    gateway.reply.complete(_url.replaceFirst(_address, '0x${'2' * 40}'));
    await t.pumpAndSettle();
    expect(gateway.presented, 0);
    expect(find.textContaining('didn’t match'), findsOneWidget);
    expect(find.textContaining('https:'), findsNothing);
  });
  testWidgets(
    '320 point width and large text keep review controls accessible',
    (t) async {
      await _show(t, checkout: _Checkout(), width: 320, scale: 2);
      await _choose(t, 'buy-preset-500');
      await _tap(t, 'Review purchase');
      expect(find.text(r'A$500 AUD'), findsOneWidget);
      await _tap(t, 'Edit');
      await _choose(t, 'buy-preset-10000');
      await _tap(t, 'Review purchase');
      expect(find.text(r'A$10,000 AUD'), findsOneWidget);
      final checkout = find.text('Continue to MoonPay');
      await t.ensureVisible(checkout);
      await t.pumpAndSettle();
      expect(checkout.hitTestable(), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Authenticated navigation includes Buy only in an opt-in developer build',
    (t) async {
      t.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(393, 852);
      addTearDown(t.view.reset);
      await openFixtureWallet(t);
      expect(
        find.text('Buy'),
        sandboxBuyEnabled ? findsOneWidget : findsNothing,
      );
      if (sandboxBuyEnabled) {
        await _tap(t, 'Buy');
        await t.pumpAndSettle();
        await _tap(t, 'Review purchase');
        expect(find.text(r'A$100 AUD'), findsOneWidget);
        expect(find.text(samples.a, findRichText: true), findsOneWidget);
        expect(find.text(_testnet, findRichText: true), findsOneWidget);
        for (final asset in Asset.values.where((a) => a != Asset.btc)) {
          await _tap(t, 'Edit');
          await _pickAsset(t, asset);
          await _tap(t, 'Review purchase');
          final expected = sender[asset]!;
          expect(find.text(expected, findRichText: true), findsOneWidget);
          expect(find.text(_address, findRichText: true), findsNothing);
        }
        await _tap(t, 'Settings');
        await t.pumpAndSettle();
        await _tap(t, 'Buy');
        await t.pumpAndSettle();
        expect(find.text('Buy crypto'), findsOneWidget);
        expect(find.text('BTC'), findsOneWidget);
        expect(find.text(_testnet), findsNothing);
        await t.tap(find.byTooltip('Lock'));
        await t.pumpAndSettle();
        expect(find.byType(BuySandbox), findsNothing);
        for (final value in [samples.a, ...sender.values, _testnet]) {
          expect(find.text(value, findRichText: true), findsNothing);
        }
      }
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
