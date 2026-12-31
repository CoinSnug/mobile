import 'package:coinsnug_btc/finish.dart' show SnugLoader, SendMotion;
import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/token_prices.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline, expectSentDashboard;
import 'wallet_test.dart' as vector;

const sender = {
  Asset.eth: '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F',
  Asset.usdt: '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F',
  Asset.bnb: '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F',
  Asset.sol: '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w',
  Asset.xrp: 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu',
};
const recipient = {
  Asset.eth: '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d',
  Asset.usdt: '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d',
  Asset.bnb: '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d',
  Asset.sol: 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5',
  Asset.xrp: 'rEKpuPLqAFQpspBqvhRTEDaiBii27c2hpJ',
};

class _Quotes implements FiatSource {
  @override
  Future<FiatRates> read() async => FiatRates.decode(
    '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000","EUR":"40000","ETH":"20","SOL":"500","BNB":"100","XRP":"25000","USDT":"51000"}}}',
  );
  @override
  void close() {}
}

class _Fixture implements NativeService, TokenReader {
  List<Object?> tokens = [];
  int tokenReads = 0;
  TokenPriceSource Function()? markets;
  String? preciseBalance;
  bool failTokenRead = false;
  @override
  Future<TokenReading> readToken(WatchedToken token, String account) async {
    expectSync(account, sender[token.network]);
    if (failTokenRead) throw const NativeError('Offline');
    if (preciseBalance != null)
      return TokenReading(amount: preciseBalance!, decimals: 18);
    return TokenReading(amount: '7.${++tokenReads}', decimals: 6);
  }

  _Fixture(this.mode);
  final String mode;
  final events = <String>[];
  final holds = <String, String>{};
  final btc = Offline();
  var state = NativeStatus.unknown;
  var lookups = 0;
  bool statusError = false;
  Completer<NativeStatus>? slowStatus;
  Completer<NativeQuote>? slowQuote;
  NativePlan? reviewed;
  NativeFee? waitingFor;
  BigInt balanceChange = BigInt.zero;
  late NativeQuote latestQuote;
  NativeQuote _quote(Asset a, NativeFee level) {
    final fee = level.adjust(
      BigInt.from(switch (a) {
        Asset.sol => 5000,
        Asset.xrp => 12,
        Asset.usdt => 65000 * 1000000000,
        _ => 21000 * 1000000000,
      }),
    );
    final reserve = a == Asset.xrp ? a.scale : null;
    final available = a.scale * BigInt.two + balanceChange;
    return NativeQuote(
      fee: fee,
      maximum: a == Asset.usdt
          ? available
          : available - fee - (reserve ?? BigInt.zero),
      level: level,
      exact: true,
      reserve: reserve,
    );
  }

  @override
  Future<NativeQuote> quote(
    Asset asset,
    String from, {
    String? to,
    BigInt? amount,
    NativeFee level = NativeFee.standard,
  }) async {
    expectSync(from, sender[asset]);
    latestQuote = _quote(asset, level);
    if (level == waitingFor && slowQuote != null) return slowQuote!.future;
    return latestQuote;
  }

  int reads = 0;
  final balances = <Asset, BigInt>{};
  @override
  Future<BigInt> balance(Asset asset, String address) async {
    expectSync(sender[asset], address);
    reads++;
    return balances[asset] ?? asset.scale * BigInt.two;
  }

  @override
  Future<NativePlan> prepare(
    Asset asset,
    String from,
    String to,
    BigInt amount, {
    int? tag,
    NativeFee level = NativeFee.standard,
  }) async {
    events.add('prepare');
    expectSync(from, sender[asset]);
    expectSync(to, recipient[asset]);
    if (mode != 'max')
      expectSync(
        amount,
        mode == 'queue' ? asset.scale ~/ BigInt.from(4) : asset.scale,
      );
    expectSync(tag, asset == Asset.xrp ? 0 : null);
    final q = _quote(asset, level);
    return reviewed = NativePlan(
      asset: asset,
      level: level,
      balanceBefore: asset.scale * BigInt.two + balanceChange,
      feeBalanceBefore: asset == Asset.usdt
          ? Asset.eth.scale * BigInt.two
          : null,
      from: from,
      to: to,
      amount: amount,
      tag: tag,
      fee: q.fee,
      nonce: asset == Asset.sol
          ? null
          : 1 + events.where((e) => e == 'submit').length,
      gasLimit: asset == Asset.usdt ? (mode == 'badFee' ? 65001 : 65000) : null,
      gasPrice: asset.evm ? level.adjust(BigInt.from(1000000000)) : null,
      blockhash: asset == Asset.sol
          ? '1thX6LZfHDZZKUs92febYZhYRcXddmzfzF2NvTkPNE'
          : null,
      lastValidHeight: asset == Asset.sol ? 333 : null,
      lastLedger: asset == Asset.xrp ? 100000020 : null,
    );
  }

  @override
  Future<void> recheck(NativePlan plan) async {
    events.add('recheck');
    if (mode == 'changed') throw const NativeError('Review again.');
  }

  @override
  Future<void> broadcast(Asset asset, NativeWire wire) async {
    expectSync(wire.asset, asset);
    expectSync(holds[asset.symbol]!.split('|').last.split(':').first, wire.id);
    if (mode == 'before') throw const NativeNotSubmitted();
    events.add('submit');
    if (mode == 'lost') throw TimeoutException('lost');
  }

  @override
  Future<NativeStatus> status(Asset a, String id, {String? sender}) async {
    lookups++;
    expectSync(
      holds[a.symbol]!.split('|').map((e) => e.split(':').first),
      contains(id),
    );
    if (statusError) throw TimeoutException('status');
    if (slowStatus != null) return slowStatus!.future;
    if (a == Asset.usdt) expectSync(sender, thisSender);
    return state;
  }

  String get thisSender => sender[Asset.eth]!;
  @override
  void close() {}
  Future<void> tap(WidgetTester t, Finder target, {String? until}) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    if (until != null) {
      for (var i = 0; i < 300 && find.text(until).evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(find.text(until), findsOneWidget);
    }
    await t.pumpAndSettle();
  }

  Future<void> start(WidgetTester t) async {
    t.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/observations'),
      (c) async => switch (c.method) {
        'watchAccounts' => true,
        'history' => {'tip': 1000, 'rows': [], 'complete': true},
        _ => false,
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return 'stored';
        if (c.method.startsWith('send')) {
          events.add(c.method);
          if (mode == 'cancel') return 'cancelled';
        }
        return [c.method, c.arguments, vector.fixture()];
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async {
        switch (c.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'readBalance':
            return null;
          case 'writeBalance':
            return true;
          case 'preferences':
            return 0;
          case 'pending':
            return '';
          case 'readTokens':
            expectSync(c.arguments, vector.a);
            return tokens;
          case 'writeTokens':
            final update = c.arguments as Map;
            expectSync(update['owner'], vector.a);
            expectSync(update['before'], tokens);
            tokens = update['tokens'] as List;
            return true;
          case 'readNativeHolds':
            return Map.of(holds);
          case 'replaceNativeHold':
            final p = c.arguments as List;
            expectSync(p.first, vector.a);
            expectSync(holds[p[1]] ?? '', p[2]);
            if (mode == 'storage') return false;
            if (p[3] == '') {
              events.add('clear');
              holds.remove(p[1]);
            } else {
              events.add('reserve');
              holds[p[1] as String] = p[3] as String;
            }
            return true;
          default:
            throw StateError(c.method);
        }
      },
    );
    await t.pumpWidget(
      BitcoinApp(
        connect: () => btc,
        nativeConnect: () => this,
        prices: _Quotes.new,
        tokenPrices: markets,
      ),
    );
    await t.pumpAndSettle();
    expect(reads, 0);
    if (mode == 'offline') {
      final dynamic home = t.state(find.byType(Home));
      home.open(offline: true);
      for (var i = 0; i < 300 && find.text('Receive').evaluate().isEmpty; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }
      await t.pumpAndSettle();
      expect(reads, 0);
      return;
    }
    await tap(t, find.text('Unlock wallet'), until: 'Receive');
    expect(reads, 5);
  }

  Future<void> select(WidgetTester t, Asset a) async {
    await tap(t, find.byKey(ValueKey('asset-${a.symbol}')));
  }

  Future<void> review(WidgetTester t, Asset a) async {
    await select(t, a);
    await tap(t, find.text('Send'));
    final amount = find.byKey(const ValueKey('ripple-amount'));
    final to = find.byKey(const ValueKey('ripple-recipient'));
    await t.enterText(amount, mode == 'queue' ? '0.25' : '1');
    await t.enterText(to, recipient[a]!);
    if (a == Asset.xrp)
      await t.enterText(find.byKey(const ValueKey('xrp-tag')), '0');
    await t.pumpAndSettle();
    await tap(t, find.text('Review payment'));
    expect(find.text('Confirm and send'), findsOneWidget);
    expect(find.text(recipient[a]!), findsOneWidget);
    expect(find.text('${a.networkLabel} · Mainnet'), findsOneWidget);
    if (a == Asset.usdt) {
      expect(find.text('0.000065 ETH'), findsOneWidget);
      expect(find.text('1 USDT + 0.000065 ETH'), findsOneWidget);
      expect(find.text('Total including fee'), findsNothing);
    }
    if (a == Asset.xrp) expect(find.text('0'), findsOneWidget);
  }
}

void main() {
  testWidgets(
    'A custom estimate uses its full balance, updates in the details sheet and leaves on hide and lock',
    (t) async {
      final token = WatchedToken.parse(
        network: Asset.eth,
        address: recipient[Asset.eth]!,
        symbol: 'USERLABEL',
      );
      final key = ValueKey('token-fiat-${token.id}');
      final contract = token.address.toLowerCase();
      var reads = 0;
      final f = _Fixture('tokens')
        ..tokens = [token.toMap()]
        ..preciseBalance = '0.123456789999999999'
        ..markets = () => PublicTokenPrices(
          request: (url, body) async {
            expectSync(body, isNull);
            expectSync(
              url.toString(),
              'https://coins.llama.fi/prices/current/ethereum:$contract',
            );
            reads++;
            return {
              'coins': {
                'ethereum:$contract': {
                  'price': 1000000,
                  'decimals': 18,
                  'timestamp': DateTime.now().millisecondsSinceEpoch ~/ 1000,
                  'confidence': .99,
                },
              },
            };
          },
        );
      await f.start(t);
      expect(reads, 1);
      final row = find.byKey(ValueKey('watched-${token.id}'));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('asset-list')),
          matching: row,
        ),
        findsOneWidget,
      );
      final first = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(first.token?.id, token.id);
      expect(first.value, '0.12345678 USERLABEL');
      expect(first.fiatValue, r'$123,456.79');
      for (final asset in Asset.values) {
        expect(
          t.getTopLeft(row).dy,
          lessThan(
            t.getTopLeft(find.byKey(ValueKey('asset-${asset.symbol}'))).dy,
          ),
        );
      }
      expect(
        find.descendant(of: row, matching: find.text('0.12345678')),
        findsOneWidget,
      );
      expect(t.widget<Text>(find.byKey(key)).data, r'$123,456.79');
      await f.tap(t, find.byKey(ValueKey('token-details-${token.id}')));
      expect(find.text(f.preciseBalance!), findsOneWidget);
      expect(find.text(r'$123,456.79 USD'), findsOneWidget);
      expect(find.textContaining('DefiLlama'), findsOneWidget);
      f.preciseBalance = '0.000000009999999999';
      await f.tap(t, find.byKey(const ValueKey('refresh-token')));
      expect(find.text(r'< $0.01 USD'), findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.text('<0.00000001')),
        findsOneWidget,
      );
      final updated = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(updated.token?.id, token.id);
      expect(updated.fiatValue, r'< $0.01');
      expect(updated.value, '<0.00000001 USERLABEL');
      f.failTokenRead = true;
      await f.tap(t, find.byKey(const ValueKey('refresh-token')));
      expect(find.byKey(key), findsNothing);
      expect(find.text(r'< $0.01 USD'), findsNothing);
      expect(
        t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).fiatValue,
        isNot(r'< $0.01'),
      );
      final send = t
          .widgetList<WalletShortcut>(find.byType(WalletShortcut))
          .singleWhere((s) => s.label == 'Send');
      expect(send.onPressed, isNull);
      f.failTokenRead = false;
      await f.tap(t, find.byKey(const ValueKey('refresh-token')));
      await f.tap(t, find.byKey(const ValueKey('token-close')));
      expect(find.byKey(key), findsOneWidget);
      await f.tap(t, find.byTooltip('Hide balance'));
      expect(find.byKey(key), findsNothing);
      expect(find.byKey(const ValueKey('fiat-balance')), findsNothing);
      expect(find.text('<0.00000001'), findsNothing);
      expect(
        t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).concealed,
        isTrue,
      );
      final dynamic home = t.state(find.byType(Home));
      home.lock(manual: true);
      await t.pumpAndSettle();
      expect(find.byKey(key), findsNothing);
      expect(reads, 1);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('Custom markets stay closed during offline unlock', (t) async {
    var opened = 0;
    final f = _Fixture('offline')
      ..tokens = [
        WatchedToken.parse(
          network: Asset.eth,
          address: recipient[Asset.eth]!,
          symbol: 'AAA',
        ).toMap(),
      ]
      ..markets = () {
        opened++;
        return PublicTokenPrices(request: (_, __) async => null);
      };
    await f.start(t);
    final token = WatchedToken.fromMap(
      f.tokens.single as Map<Object?, Object?>,
    );
    final row = find.byKey(ValueKey('watched-${token.id}'));
    expect(
      find.descendant(of: row, matching: find.text('AAA')),
      findsOneWidget,
    );
    await f.tap(t, row);
    expect(
      t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).token?.id,
      token.id,
    );
    expect(
      t
          .widgetList<WalletShortcut>(find.byType(WalletShortcut))
          .singleWhere((s) => s.label == 'Send')
          .onPressed,
      isNull,
    );
    await f.tap(t, find.text('Receive'));
    expect(
      t.widget<RippleReceive>(find.byType(RippleReceive)).tokenSymbol,
      'AAA',
    );
    expect(find.textContaining(token.address), findsOneWidget);
    expect(f.tokenReads, 0);
    expect(opened, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Custom token survives lock and only changes the selected network on a row tap',
    (t) async {
      final f = _Fixture('tokens');
      await f.start(t);
      await f.select(t, Asset.sol);
      Future<void> tap(String id) => f.tap(t, find.byKey(ValueKey(id)));
      await tap('add-token');
      await tap('token-manual');
      await tap('token-network-eth');
      await t.enterText(
        find.byKey(const ValueKey('token-address')),
        recipient[Asset.eth]!,
      );
      await t.enterText(find.byKey(const ValueKey('token-symbol')), 'DEMO');
      await tap('check-token');
      expect(f.tokens, isEmpty);
      expect(find.text('7.1'), findsOneWidget);
      await tap('save-token');
      expect(f.tokens, hasLength(1));
      final added = WatchedToken.fromMap(
        f.tokens.single as Map<Object?, Object?>,
      );
      final row = find.byKey(ValueKey('watched-${added.id}'));
      final details = find.byKey(ValueKey('token-details-${added.id}'));
      expect(
        find.descendant(of: row, matching: find.text('7.1')),
        findsOneWidget,
      );
      expect(row.hitTestable(), findsOneWidget);
      await f.tap(t, details);
      await tap('refresh-token');
      expect(find.text('7.2'), findsWidgets);
      await tap('token-close');
      final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(panel.asset, Asset.sol);
      expect(panel.token, isNull);
      expect(panel.fiatValue, r'$200.00');
      await f.tap(t, find.text('Receive'));
      expect(
        t.widget<RippleReceive>(find.byType(RippleReceive)).address,
        sender[Asset.sol],
      );
      await f.tap(t, find.byType(BackButton));
      await f.tap(t, find.byTooltip('Hide balance'));
      expect(find.text('7.2'), findsNothing);
      await f.tap(t, row);
      expect(
        t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).token?.id,
        added.id,
      );
      expect(find.text('7.2'), findsNothing);
      await f.tap(t, details);
      expect(find.text('7.2'), findsNothing);
      expect(
        t.widget<Text>(find.byKey(const ValueKey('token-full-balance'))).data,
        '••••',
      );
      final dynamic home = t.state(find.byType(Home));
      home.lock(manual: true);
      await t.pumpAndSettle();
      expect(find.text('DEMO'), findsNothing);
      expect(find.byKey(const ValueKey('token-sheet')), findsNothing);
      await f.tap(t, find.text('Unlock wallet'), until: 'Receive');
      expect(
        find.descendant(of: row, matching: find.text('DEMO')),
        findsOneWidget,
      );
      expect(t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).token, isNull);
      expect(f.tokenReads, 3);
      expect(
        find.descendant(of: row, matching: find.text('7.3')),
        findsOneWidget,
      );
      expect(f.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Removing the selected token invalidates its actions and selects a remaining holding',
    (t) async {
      final token = WatchedToken.parse(
        network: Asset.eth,
        address: recipient[Asset.eth]!,
        symbol: 'DEMO',
      );
      final f = _Fixture('tokens')..tokens = [token.toMap()];
      await f.start(t);
      Future<void> tap(String id) => f.tap(t, find.byKey(ValueKey(id)));
      await tap('watched-${token.id}');
      expect(
        t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).token?.id,
        token.id,
      );
      final old = t
          .widgetList<WalletShortcut>(find.byType(WalletShortcut))
          .toList();
      await tap('token-details-${token.id}');
      await tap('remove-token');
      await tap('confirm-remove-token');
      expect(f.tokens, isEmpty);
      expect(find.byKey(ValueKey('watched-${token.id}')), findsNothing);
      for (final shortcut in old) {
        shortcut.onPressed!();
      }
      await t.pumpAndSettle();
      final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(panel.token, isNull);
      expect(panel.asset, isNotNull);
      final selection = find.byKey(ValueKey('asset-${panel.asset!.symbol}'));
      expect(t.widget<Semantics>(selection).properties.selected, isTrue);
      await f.tap(t, find.text('Receive'));
      final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
      expect(receive.asset, panel.asset);
      expect(receive.tokenSymbol, isNull);
      expect(find.textContaining(token.address), findsNothing);
      expect(f.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  test(
    'Exact smallest units, overprecision rejection and BTC cross rates',
    () async {
      final rates = await _Quotes().read();
      for (final a in Asset.values) {
        final smallest = '0.${'0' * (a.decimals - 1)}1';
        expect(a.parseAmount(smallest), BigInt.one);
        expect(a.format(BigInt.one, unit: false), smallest);
        for (final bad in [
          '0',
          '-2',
          '1.2.3',
          '1e3',
          'NaN',
          '${smallest}2',
          '1,000.5',
        ]) {
          expect(() => a.parseAmount(bad), throwsFormatException);
        }
      }
      expect(
        rates.nativeValue(Asset.eth, Asset.eth.scale, FiatCurrency.aud),
        r'A$3,750.00',
      );
      expect(
        rates.nativeValue(Asset.sol, Asset.sol.scale, FiatCurrency.eur),
        '€80.00',
      );
      expect(
        rates.nativeValue(Asset.xrp, BigInt.one, FiatCurrency.usd),
        r'< $0.01',
      );
    },
  );

  testWidgets(
    'Dashboard header and rows cap decimals while Send and fiat keep full balances',
    (t) async {
      final f = _Fixture('receive');
      f.balances.addAll({
        Asset.eth: BigInt.one,
        Asset.sol: Asset.sol.parseAmount('2.123400009'),
        Asset.bnb: Asset.bnb.parseAmount('1.999999999999999999'),
        Asset.xrp: BigInt.one,
        Asset.usdt: Asset.usdt.parseAmount('12.000001'),
      });
      await f.start(t);
      for (final (asset, display) in [
        (Asset.btc, '0.002'),
        (Asset.sol, '2.1234'),
        (Asset.bnb, '1.99999999'),
        (Asset.xrp, '0.000001'),
        (Asset.usdt, '12.000001'),
        (Asset.eth, '<0.00000001'),
      ]) {
        await f.select(t, asset);
        final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
        expect(panel.value, '$display ${asset.symbol}');
        final row = find.byKey(ValueKey('asset-${asset.symbol}'));
        expect(
          find.descendant(of: row, matching: find.text(display)),
          findsOneWidget,
        );
        if (asset == Asset.eth) expect(panel.fiatValue, r'< $0.01');
      }
      expect(find.textContaining('0.000000000000000001'), findsNothing);
      await f.tap(t, find.text('Send'));
      expect(find.text('0.000000000000000001 ETH'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('Asset choice controls balance, fiat, address and visibility', (
    t,
  ) async {
    final f = _Fixture('receive');
    await f.start(t);
    for (final a in Asset.values.skip(1)) {
      await f.select(t, a);
      final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(panel.asset, a);
      expect(panel.value, '2 ${a.symbol}');
      expect(
        panel.fiatValue,
        {
          Asset.eth: r'$5,000.00',
          Asset.sol: r'$200.00',
          Asset.bnb: r'$1,000.00',
          Asset.xrp: r'$4.00',
          Asset.usdt: r'$1.96',
        }[a],
      );
      await f.tap(t, find.text('Receive'));
      expect(
        t.widget<RippleReceive>(find.byType(RippleReceive)).address,
        sender[a],
      );
      if (a == Asset.usdt) {
        expect(
          find.text('Only send USDT on Ethereum (ERC-20).'),
          findsOneWidget,
        );
        expect(find.text('Your Ethereum address'), findsOneWidget);
        expect(find.text(sender[Asset.eth]!), findsOneWidget);
        expect(find.text(usdtContract), findsNothing);
      }
      await f.tap(t, find.byType(BackButton));
    }
    await f.tap(t, find.byTooltip('Hide balance'));
    expect(find.text('2 USDT', findRichText: true), findsNothing);
    expect(find.text('2 XRP', findRichText: true), findsNothing);
    expect(find.text('2 ETH', findRichText: true), findsNothing);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final a in Asset.values.skip(1)) {
    testWidgets(
      '${a.symbol} approval → local signing → durable ID → one fake submission',
      (t) async {
        final f = _Fixture('ok');
        await f.start(t);
        await f.review(t, a);
        await f.tap(t, find.text('Confirm and send'), until: 'Receive');
        expect(f.events, [
          'prepare',
          'send${a.symbol}',
          'recheck',
          'reserve',
          'submit',
        ]);
        expect(f.holds.keys, [a.symbol]);
        final p = f.reviewed!;
        final remaining = a.scale - (a == Asset.usdt ? BigInt.zero : p.fee);
        final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
        expect(panel.value, a.format(remaining));
        final dynamic home = t.state(find.byType(Home));
        if (a == Asset.usdt) {
          expect(
            home.networks.balance(Asset.eth),
            Asset.eth.scale * BigInt.two - p.fee,
          );
        }
        expect(home.networks.balance(a), remaining);
        expect(f.btc.events, isNot(contains('post')));
        expectSentDashboard(t);
        expect(panel.status, 'Send pending');
        expect(find.text('Payment submitted'), findsNothing);
        expect(find.text('Check status'), findsNothing);
        await t.pump(const Duration(seconds: 3));
        await t.pumpAndSettle();
        f.state = NativeStatus.success;
        await home.networks.refresh();
        await t.pumpAndSettle();
        expect(f.holds, isEmpty);
        expect(find.text('Payment sent'), findsNothing);
        expect(find.text('Payment confirmed'), findsNothing);
        expect(
          t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).status,
          isNot(contains('pending')),
        );
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'Two ETH approvals use distinct IDs, reanimate once and keep other assets clear',
    (t) async {
      final f = _Fixture('queue')..state = NativeStatus.pending;
      await f.start(t);
      for (var index = 0; index < 2; index++) {
        await f.review(t, Asset.eth);
        await f.tap(t, find.text('Confirm and send'), until: 'Receive');
        expectSentDashboard(t);
        expect(
          find.text(index == 0 ? 'Send pending' : '2 sends pending'),
          findsOneWidget,
        );
        expect(find.text('Check status'), findsNothing);
        expect(find.text('Payment submitted'), findsNothing);
        expect(f.holds['ETH']!.split('|'), hasLength(index + 1));
      }
      expect(f.events.where((e) => e == 'submit'), hasLength(2));
      expect(
        f.holds['ETH']!.split('|').map((e) => e.split(':').first).toSet(),
        hasLength(2),
      );
      for (final next in [
        Asset.btc,
        Asset.usdt,
        Asset.sol,
        Asset.xrp,
        Asset.bnb,
      ]) {
        await f.select(t, next);
        expect(find.text('Check ETH payment'), findsNothing);
        expect(find.text('2 sends pending'), findsNothing);
        expect(find.text('Payment sent'), findsNothing);
      }
      await f.select(t, Asset.eth);
      expect(find.text('2 sends pending'), findsOneWidget);
      expect(find.text('Payment sent'), findsNothing);
      await f.tap(t, find.text('Send'));
      expect(find.text('Send Ethereum'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final first in [Asset.usdt, Asset.eth]) {
    testWidgets(
      'A legacy ${first.symbol} approval stays isolated on the dashboard',
      (t) async {
        final f = _Fixture('prior');
        f.holds[first.symbol] = '0x${'ab' * 32}';
        await f.start(t);
        final other = first == Asset.usdt ? Asset.eth : Asset.usdt;
        await f.select(t, other);
        final dynamic home = t.state(find.byType(Home));
        expect(home.networks.legacy(other), isTrue);
        expect(home.networks.legacy(Asset.bnb), isFalse);
        expect(home.networks.held(other), isFalse);
        expect(find.text('Check ${first.symbol} payment'), findsNothing);
        expect(find.text('Send pending'), findsNothing);
        await f.tap(t, find.text('Send'));
        expect(find.byKey(const ValueKey('ripple-amount')), findsOneWidget);
        await f.tap(t, find.byType(BackButton));
        await f.tap(t, find.text('Receive'));
        expect(find.text(sender[Asset.eth]!), findsOneWidget);
        await f.tap(t, find.byType(BackButton));
        await f.select(t, first);
        expect(find.text('Send pending'), findsOneWidget);
        f.state = NativeStatus.success;
        await home.networks.refresh();
        await t.pumpAndSettle();
        expect(f.holds, isEmpty);
        await f.review(t, other);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'USDT rejects non-Ethereum addresses and inconsistent ETH fees before approval',
    (t) async {
      final f = _Fixture('badFee');
      await f.start(t);
      await f.select(t, Asset.usdt);
      await f.tap(t, find.text('Send'));
      final destination = find.byKey(const ValueKey('ripple-recipient'));
      final amount = find.byKey(const ValueKey('ripple-amount'));
      await t.enterText(amount, '1');
      for (final candidate in [
        'TXLAQ63Xg1NAzckPwKHvzw7CSEmLMEqcdj',
        recipient[Asset.sol]!,
        'ethereum:${recipient[Asset.eth]}@56',
        sender[Asset.eth]!,
        usdtContract,
      ]) {
        await t.enterText(destination, candidate);
        await t.pumpAndSettle();
        await f.tap(t, find.text('Review payment'));
        expect(find.textContaining('Enter a valid Ethereum'), findsOneWidget);
        expect(f.events, isEmpty);
      }
      await t.enterText(destination, recipient[Asset.usdt]!);
      await t.pumpAndSettle();
      await f.tap(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsNothing);
      expect(
        find.textContaining('Could not verify this payment'),
        findsOneWidget,
      );
      expect(f.events, ['prepare']);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final a in Asset.values.skip(1)) {
    testWidgets(
      '${a.symbol} Max follows the fee setting, reserve and payment review',
      (t) async {
        final f = _Fixture('max');
        await f.start(t);
        await f.select(t, a);
        await f.tap(t, find.text('Send'));
        final field = find.byKey(const ValueKey('ripple-amount'));
        final destination = find.byKey(const ValueKey('ripple-recipient'));
        String typed() => t.widget<TextField>(field).controller!.text;
        expect(
          find.text(a.feeAsset.format(f._quote(a, NativeFee.standard).fee)),
          findsOneWidget,
        );
        await f.tap(t, find.text('Max'));
        expect(typed(), a.format(f.latestQuote.maximum, unit: false));
        await t.enterText(destination, recipient[a]!);
        if (a == Asset.xrp)
          await t.enterText(find.byKey(const ValueKey('xrp-tag')), '0');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        for (final level in [NativeFee.boosted, NativeFee.priority]) {
          await f.tap(t, find.byKey(ValueKey('fee-${level.name}')));
          final q = f._quote(a, level);
          expect(typed(), a.format(q.maximum, unit: false));
          expect(find.text(a.feeAsset.format(q.fee)), findsOneWidget);
        }
        await f.tap(t, find.text('Review payment'));
        expect(find.text('Confirm and send'), findsOneWidget);
        expect(f.reviewed!.amount, f.latestQuote.maximum);
        expect(f.reviewed!.level, NativeFee.priority);
        expect(f.reviewed!.fee, f.latestQuote.fee);
        await f.tap(t, find.text('Edit payment'));
        await t.enterText(field, '0.25');
        await t.pumpAndSettle();
        await f.tap(t, find.byKey(const ValueKey('fee-standard')));
        expect(typed(), '0.25');
        await f.tap(t, find.text('Max'));
        await t.enterText(destination, '');
        await t.pumpAndSettle();
        expect(typed(), isEmpty);
        expect(f.events, ['prepare']);
        await t.enterText(destination, recipient[a]!);
        if (a == Asset.xrp)
          await t.enterText(find.byKey(const ValueKey('xrp-tag')), '0');
        await t.pumpAndSettle();
        await f.tap(t, find.text('Max'));
        await f.tap(t, find.byKey(const ValueKey('fee-priority')));
        await f.tap(t, find.text('Review payment'));
        await f.tap(t, find.text('Confirm and send'), until: 'Receive');
        final dynamic home = t.state(find.byType(Home));
        expect(
          home.networks.balance(a),
          a == Asset.xrp ? a.scale : BigInt.zero,
        );
        expect(f.holds.keys, [a.symbol]);
        expect(f.events.where((e) => e == 'submit').length, 1);
        if (a == Asset.usdt) {
          expect(
            home.networks.balance(Asset.eth),
            Asset.eth.scale * BigInt.two - f.reviewed!.fee,
          );
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'Hidden Max stays private, a new draft resets the fee and stale replies stay off-screen',
    (t) async {
      final f = _Fixture('max');
      await f.start(t);
      await f.select(t, Asset.eth);
      await f.tap(t, find.byTooltip('Hide balance'));
      await f.tap(t, find.text('Send'));
      expect(
        t.widget<TextButton>(find.widgetWithText(TextButton, 'Max')).onPressed,
        isNull,
      );
      expect(find.text('Max after fee'), findsNothing);
      await f.tap(t, find.text('Show balance'));
      await f.tap(t, find.text('Max'));
      expect(find.text('1.999979'), findsOneWidget);
      f.waitingFor = NativeFee.priority;
      f.slowQuote = Completer<NativeQuote>();
      // An intentionally held quote keeps animating until the next action.
      await t.ensureVisible(find.text('Priority'));
      await t.pumpAndSettle();
      await t.tap(find.text('Priority'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 420));
      expect(
        t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
        SendMotion.fee,
      );
      await t.ensureVisible(find.byType(BackButton));
      await t.pump();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      await f.select(t, Asset.sol);
      await f.tap(t, find.text('Send'));
      f.slowQuote!.complete(f._quote(Asset.eth, NativeFee.priority));
      await t.pumpAndSettle();
      expect(f.latestQuote.level, NativeFee.standard);
      expect(find.text('0.000005 SOL'), findsOneWidget);
      expect(find.text('Show balance'), findsOneWidget);
      expect(find.text('1.999979'), findsNothing);
      expect(f.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Fee responses cannot overwrite a newer choice and Max is rechecked before review',
    (t) async {
      final f = _Fixture('max');
      await f.start(t);
      await f.select(t, Asset.eth);
      await f.tap(t, find.text('Send'));
      await t.enterText(
        find.byKey(const ValueKey('ripple-recipient')),
        recipient[Asset.eth]!,
      );
      await f.tap(t, find.text('Max'));
      f.waitingFor = NativeFee.boosted;
      f.slowQuote = Completer<NativeQuote>();
      // An intentionally held quote keeps animating until the next action.
      await t.ensureVisible(find.byKey(const ValueKey('fee-boosted')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('fee-boosted')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 420));
      expect(
        t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
        SendMotion.fee,
      );
      await t.ensureVisible(find.byKey(const ValueKey('fee-priority')));
      await t.pump();
      await t.tap(find.byKey(const ValueKey('fee-priority')));
      await t.pumpAndSettle();
      f.slowQuote!.complete(f._quote(Asset.eth, NativeFee.boosted));
      await t.pumpAndSettle();
      final fee = f._quote(Asset.eth, NativeFee.priority).fee;
      expect(find.text(Asset.eth.format(fee)), findsOneWidget);
      f.balanceChange = BigInt.one;
      await f.tap(t, find.text('Review payment'));
      expect(find.textContaining('The balance or fee changed'), findsOneWidget);
      expect(f.events, isEmpty);
      expect(find.text('Confirm and send'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Check status visibly queries the held payment, reports errors and never resends',
    (t) async {
      final f = _Fixture('prior');
      f.holds['USDT'] = '0x${'cd' * 32}:500000:7000000000000000';
      f.state = NativeStatus.pending;
      await f.start(t);
      expect(find.text('Check USDT payment'), findsNothing);
      expect(find.text('Payment submitted'), findsNothing);
      await f.tap(t, find.text('Activity').last);
      await f.tap(t, find.byKey(const ValueKey('filter-USDT')));
      await f.tap(t, find.byKey(ValueKey('tx-USDT:0x${'cd' * 32}')));
      final before = f.lookups;
      f.slowStatus = Completer<NativeStatus>();
      await t.ensureVisible(find.text('Check status'));
      await t.pumpAndSettle();
      await t.tap(find.text('Check status'));
      await t.pump(const Duration(milliseconds: 60));
      expect(find.text('Checking status…'), findsOneWidget);
      expect(find.text('Check status'), findsNothing);
      f.slowStatus!.complete(NativeStatus.pending);
      f.slowStatus = null;
      await t.pumpAndSettle();
      expect(f.lookups, before + 1);
      expect(
        find.textContaining('Still waiting for confirmation'),
        findsOneWidget,
      );
      f.state = NativeStatus.unknown;
      await f.tap(t, find.text('Check status'));
      expect(find.textContaining('No verified receipt yet'), findsOneWidget);
      f.statusError = true;
      await f.tap(t, find.text('Check status'));
      expect(find.textContaining('Couldn’t check the network'), findsOneWidget);
      expect(f.holds, isNotEmpty);
      f.statusError = false;
      f.state = NativeStatus.success;
      await f.tap(t, find.text('Check status'));
      expect(find.textContaining('Payment confirmed'), findsOneWidget);
      expect(find.text('Check status'), findsNothing);
      expect(f.events, ['clear']);
      expect(f.holds, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final mode in ['cancel', 'storage', 'changed', 'before', 'lost']) {
    testWidgets('Native transfer stops safely on $mode', (t) async {
      final f = _Fixture(mode);
      await f.start(t);
      await f.review(t, Asset.eth);
      await f.tap(
        t,
        find.text('Confirm and send'),
        until: mode == 'lost' ? 'Receive' : 'Send Ethereum',
      );
      expect(f.btc.events, isNot(contains('post')));
      if (mode == 'lost') {
        expect(f.holds, isNotEmpty);
        expect(find.textContaining('Status uncertain'), findsOneWidget);
        expect(find.text('Check status'), findsNothing);
        expect(find.text('Payment sent'), findsNothing);
        expect(find.text('Send pending'), findsOneWidget);
        final dynamic home = t.state(find.byType(Home));
        await home.networks.checkStatus(Asset.eth);
        await t.pumpAndSettle();
        expect(f.events.where((e) => e == 'submit').length, 1);
        expect(f.holds, isNotEmpty);
      } else {
        expect(f.events, isNot(contains('submit')));
        expect(f.holds, isEmpty);
        expect(find.textContaining('Nothing sent.'), findsOneWidget);
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('Offline unlock derives public accounts and never opens RPCs', (
    t,
  ) async {
    final f = _Fixture('offline');
    await f.start(t);
    await f.select(t, Asset.sol);
    expect(find.text('Offline for this session'), findsOneWidget);
    await f.tap(t, find.text('Receive'));
    expect(find.text(sender[Asset.sol]!), findsOneWidget);
    await t.pump(const Duration(seconds: 32));
    expect(f.reads, 0);
    expect(f.events, isEmpty);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'A reopened wallet keeps a lost broadcast reserved until finality',
    (t) async {
      final f = _Fixture('prior');
      f.holds['ETH'] = '0x${'ab' * 32}';
      await f.start(t);
      expect(find.text('Check ETH payment'), findsNothing);
      await f.select(t, Asset.eth);
      expect(find.text('Send pending'), findsOneWidget);
      expect(f.holds.length, 1);
      f.state = NativeStatus.failed;
      final dynamic home = t.state(find.byType(Home));
      await home.networks.refresh();
      await t.pumpAndSettle();
      expect(find.text('Send pending'), findsNothing);
      expect(find.text('Payment failed'), findsNothing);
      expect(f.holds, isEmpty);
      expect(f.events, ['clear']);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Switching networks clears the draft, wrong chains and bad tags fail locally',
    (t) async {
      final f = _Fixture('entry');
      await f.start(t);
      await f.select(t, Asset.xrp);
      await f.tap(t, find.text('Send'));
      final destination = find.byKey(const ValueKey('ripple-recipient'));
      final amount = find.byKey(const ValueKey('ripple-amount'));
      await t.enterText(amount, '1');
      await t.enterText(destination, recipient[Asset.eth]!);
      await t.pumpAndSettle();
      await f.tap(t, find.text('Review payment'));
      expect(find.textContaining('Enter a valid XRP Ledger'), findsOneWidget);
      await t.enterText(destination, recipient[Asset.xrp]!);
      await t.enterText(find.byKey(const ValueKey('xrp-tag')), '4294967296');
      await t.pumpAndSettle();
      await f.tap(t, find.text('Review payment'));
      expect(find.textContaining('Enter a destination tag'), findsOneWidget);
      await f.tap(t, find.byType(BackButton));
      await f.select(t, Asset.bnb);
      await f.tap(t, find.text('Send'));
      expect(t.widget<TextField>(destination).controller!.text, isEmpty);
      expect(t.widget<TextField>(amount).controller!.text, isEmpty);
      expect(find.byKey(const ValueKey('xrp-tag')), findsNothing);
      expect(f.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
