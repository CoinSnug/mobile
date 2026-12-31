import 'dart:async';
import 'dart:convert';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline, expectSentDashboard;
import 'native_flow_test.dart' show sender, recipient;
import 'wallet_test.dart' as vector;

Finder _key(String id) => find.byKey(ValueKey(id));

Future<void> _tap(WidgetTester t, Finder target, {Finder? until}) async {
  await t.pumpAndSettle();
  await Scrollable.ensureVisible(t.element(target), alignment: 0.5);
  await t.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await t.tap(target);
  // Derivation and signing use real worker isolates with disposable entropy.
  if (until != null) {
    for (var i = 0; i < 350 && until.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(until, findsWidgets);
  }
  await t.pumpAndSettle();
}

// Real wallet, dashboard, pricing, review, signer and pending session.
// The vault, storage and network calls are confined to this test.
class _Wallet extends Fake
    implements NativeService, TokenReader, TokenPayments, FiatSource {
  _Wallet(
    this.network, {
    this.noLine = false,
    this.cancel = false,
    this.uncertain = false,
  });
  final Asset network;
  final bool noLine, cancel, uncertain;
  final bitcoin = Offline();
  final calls = <String>[];
  final holds = <String, String>{};
  final wires = <NativeWire>[];
  final checked = <NativeReservation>[];
  final extraTokens = <WatchedToken>[];
  NativePlan? reviewed;
  late final token = WatchedToken.parse(
    network: network,
    symbol: 'DEMO',
    address: switch (network) {
      Asset.sol => 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v',
      Asset.xrp => 'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh',
      _ => '0x1111111111111111111111111111111111111111',
    },
    currency: network == Asset.xrp ? 'UsD' : '',
  );

  Finder get row => _key('watched-${token.id}');
  Finder rowText(String value) =>
      find.descendant(of: row, matching: find.text(value));
  @override
  Future<FiatRates> read() async => FiatRates.decode(
    '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000","EUR":"40000","ETH":"20","SOL":"500","BNB":"100","XRP":"25000","USDT":"51000"}}}',
  );
  @override
  void close() {}
  @override
  Future<BigInt> balance(Asset asset, String address) async {
    expectSync(address, sender[asset]);
    return asset.scale * BigInt.two;
  }

  @override
  Future<TokenReading> readToken(WatchedToken t, String account) async {
    expectSync([token, ...extraTokens].map((item) => item.id), contains(t.id));
    expectSync(account, sender[network]);
    return TokenReading(
      amount: noLine ? '0' : '7.5',
      decimals: network == Asset.xrp ? null : 6,
      trustLimit: network == Asset.xrp && !noLine ? '20' : null,
    );
  }

  @override
  Future<NativePlan> prepareToken(
    TokenSpec type,
    String from,
    String to,
    BigInt amount, {
    int? tag,
    NativeFee level = NativeFee.standard,
  }) async => _plan(type, from, to, amount, level, tag, false);

  @override
  Future<NativePlan> prepareTrust(
    TokenSpec type,
    String from,
    BigInt limit, {
    NativeFee level = NativeFee.standard,
  }) async => _plan(type, from, type.address, limit, level, null, true);

  NativePlan _plan(
    TokenSpec type,
    String from,
    String to,
    BigInt amount,
    NativeFee level,
    int? tag,
    bool trust,
  ) {
    expectSync(type.id, token.id);
    expectSync(type.symbol, token.symbol);
    expectSync(from, sender[network]);
    final sol = network == Asset.sol;
    final rate = level.adjust(BigInt.from(2000000000));
    final last = holds[network.symbol]?.split('|').last.split(':');
    return NativePlan(
      asset: network,
      token: type,
      from: from,
      to: to,
      amount: amount,
      tag: tag,
      level: level,
      trustSet: trust,
      balanceBefore: noLine
          ? BigInt.zero
          : last == null
          ? type.parseAmount('7.5')
          : BigInt.parse(last[1]),
      feeBalanceBefore: last == null
          ? network.scale * BigInt.two
          : BigInt.parse(last[2]),
      fee: network.evm
          ? rate * BigInt.from(110000)
          : level.adjust(BigInt.from(sol ? 5000 : 12)),
      nonce: sol ? null : (network.evm ? 7 : 90000000) + wires.length,
      gasLimit: network.evm ? 110000 : null,
      gasPrice: network.evm ? rate : null,
      blockhash: sol ? '1thX6LZfHDZZKUs92febYZhYRcXddmzfzF2NvTkPNE' : null,
      lastValidHeight: sol ? 333 : null,
      tokenProgram: sol ? 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA' : null,
      sources: sol
          ? {'GSpMV7g3LwYkMTXbaDKfX7H26kwFGS5qcA9pEGD9TbFa': amount}
          : null,
      rent: sol
          ? BigInt.from(2039280)
          : trust && noLine
          ? BigInt.from(200000)
          : null,
      lastLedger: network == Asset.xrp ? 100000020 : null,
    );
  }

  @override
  Future<void> recheck(NativePlan p) async {
    calls.add('recheck');
    reviewed = p;
  }

  @override
  Future<void> broadcast(Asset asset, NativeWire wire) async {
    expectSync(asset, network);
    expectSync(wire.asset, network);
    expectSync(holds[asset.symbol]!.split('|').last.split(':').first, wire.id);
    calls.add('submit');
    wires.add(wire);
    if (uncertain) throw TimeoutException('missing response');
  }

  @override
  Future<NativeStatus> tokenStatus(NativeReservation hold, String from) async {
    expectSync(from, sender[network]);
    checked.add(hold);
    return uncertain ? NativeStatus.unknown : NativeStatus.pending;
  }

  Future<void> start(WidgetTester t) async {
    t.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/observations'),
      (call) async => switch (call.method) {
        'watchAccounts' => true,
        'history' => {'tip': 1000, 'rows': [], 'complete': true},
        _ => false,
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return 'stored';
        if (c.method == 'transferCustom' ||
            c.method == 'setTrustLimit' ||
            c.method.startsWith('send')) {
          calls.add(c.method);
          if (cancel) return 'cancelled';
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
            return [
              token.toMap(),
              for (final item in extraTokens) item.toMap(),
            ];
          case 'readNativeHolds':
            return Map.of(holds);
          case 'replaceNativeHold':
            final p = c.arguments as List;
            expectSync(p.first, vector.a);
            expectSync(p[1], network.symbol);
            expectSync(p[2], holds[network.symbol] ?? '');
            calls.add('reserve');
            holds[network.symbol] = p[3] as String;
            return true;
          default:
            throw StateError(c.method);
        }
      },
    );
    await t.pumpWidget(
      BitcoinApp(
        connect: () => bitcoin,
        nativeConnect: () => this,
        prices: () => this,
      ),
    );
    await t.pumpAndSettle();
    await _tap(t, find.text('Unlock wallet'), until: row);
    expect(rowText(noLine ? '0' : '7.5'), findsOneWidget);
    expect(
      find.descendant(of: _key('asset-list'), matching: row),
      findsOneWidget,
    );
    expect(find.text('Custom tokens'), findsNothing);
    // The fixture has prices for its six funded built-ins only.
    for (final asset in Asset.values) {
      expect(
        t.getTopLeft(_key('asset-${asset.symbol}')).dy,
        lessThan(t.getTopLeft(row).dy),
      );
    }
  }

  void expectSelected(WidgetTester t, WatchedToken choice) {
    expect(_key('token-sheet'), findsNothing);
    final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
    expect(panel.asset, choice.network);
    expect(panel.token?.id, choice.id);
    expect(
      t
          .widget<Semantics>(_key('asset-${choice.network.symbol}'))
          .properties
          .selected,
      isFalse,
    );
    for (final item in [token, ...extraTokens]) {
      expect(
        t.widget<Semantics>(_key('watched-${item.id}')).properties.selected,
        item.id == choice.id,
      );
    }
  }

  Future<void> open(WidgetTester t, {required bool send}) async {
    await _tap(t, row);
    expectSelected(t, token);
    await _tap(t, find.text(send ? 'Send' : 'Receive'));
    expect(_key('token-sheet'), findsNothing);
    expect(find.textContaining(token.address), findsOneWidget);
    if (send) {
      expect(
        t.widget<RippleAmount>(find.byType(RippleAmount)).unit,
        token.symbol,
      );
    }
  }

  Future<void> review(WidgetTester t) async {
    await open(t, send: true);
    await t.enterText(_key('ripple-amount'), '1.250001');
    await t.enterText(_key('ripple-recipient'), recipient[network]!);
    if (network == Asset.xrp) await t.enterText(_key('xrp-tag'), '4294967295');
    await t.pumpAndSettle();
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    await _tap(t, find.text('Review payment'));
    expect(find.text('Confirm and send'), findsOneWidget);
    expect(find.text(token.address), findsOneWidget);
    expect(find.text(recipient[network]!), findsOneWidget);
    expect(find.text('${network.network} · Mainnet'), findsOneWidget);
    expect(find.text('1.250001 DEMO'), findsOneWidget);
    if (network == Asset.sol)
      expect(find.text('0.00203928 SOL'), findsOneWidget);
    if (network == Asset.xrp) {
      expect(find.text('UsD'), findsOneWidget);
      expect(find.text('4294967295'), findsOneWidget);
    }
    if (network.evm)
      expect(find.text('0.00022 ${network.symbol}'), findsOneWidget);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Use the app fonts so status wrapping and row heights match the dashboard.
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

  testWidgets(
    'Switching dashboard assets preserves the scroll position above saved tokens',
    (t) async {
      final f = _Wallet(Asset.eth);
      for (var n = 2; n <= 32; n++) {
        f.extraTokens.add(
          WatchedToken.parse(
            network: Asset.eth,
            symbol: 'UNIT$n',
            address: '0x${(n + 100).toRadixString(16) * 20}',
          ),
        );
      }
      await f.start(t);
      final last = _key('watched-${f.extraTokens.last.id}');
      expect(
        find.descendant(of: _key('asset-list'), matching: last),
        findsOneWidget,
      );
      expect(
        find.descendant(of: last, matching: find.text('UNIT32')),
        findsOneWidget,
      );
      final eth = _key('asset-ETH');
      BitcoinPanel panel() => t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      // Find the live scrollable after each rebuild. Retaining the old
      // position object would miss a replacement scroll view at offset 0.
      double offset() => Scrollable.of(t.element(eth)).position.pixels;
      expect(panel().asset, Asset.eth);
      await _tap(t, _key('asset-BTC'));
      expect(panel().asset, Asset.btc);
      await Scrollable.ensureVisible(t.element(eth), alignment: 0.12);
      await t.pumpAndSettle();
      final before = offset();
      expect(before, greaterThan(200));
      final listTop = t.getTopLeft(eth);
      for (final asset in [
        Asset.eth,
        Asset.sol,
        Asset.bnb,
        Asset.xrp,
        Asset.usdt,
        Asset.btc,
      ]) {
        final row = _key('asset-${asset.symbol}');
        expect(row.hitTestable(), findsOneWidget);
        // Tap in place. The shared helper would scroll to the target.
        await t.tap(row);
        await t.pumpAndSettle();
        expect(panel().asset, asset);
        if (asset != Asset.btc) expect(panel().value, '2 ${asset.symbol}');
        expect(t.getTopLeft(eth), listTop);
        expect(offset(), before);
        final usdt = find.descendant(
          of: _key('asset-list'),
          matching: _key('asset-USDT'),
        );
        expect(usdt, findsOneWidget);
        expect(
          find.descendant(
            of: usdt,
            matching: find.textContaining('ERC-20', findRichText: true),
          ),
          findsNothing,
        );
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Large text and wrapped balance status keep the tapped asset in place',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final f = _Wallet(Asset.eth);
      await f.start(t);
      t.view.physicalSize = const Size(320, 568);
      await t.pumpAndSettle();
      for (final asset in [
        Asset.eth,
        Asset.bnb,
        Asset.sol,
        Asset.usdt,
        Asset.btc,
      ]) {
        final row = _key('asset-${asset.symbol}');
        await Scrollable.ensureVisible(t.element(row), alignment: 0.25);
        await t.pumpAndSettle();
        final y = t.getTopLeft(row).dy;
        expect(row.hitTestable(), findsOneWidget);
        await t.tap(row);
        await t.pump();
        expect(t.getTopLeft(row).dy, closeTo(y, 0.01));
        await t.pumpAndSettle();
        expect(t.getTopLeft(row).dy, closeTo(y, 0.01));
        expect(t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).asset, asset);
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'Switching same-symbol contracts invalidates old shortcuts and survives tab changes',
    (t) async {
      final f = _Wallet(Asset.eth);
      final second = WatchedToken.parse(
        network: Asset.eth,
        address: '0x2222222222222222222222222222222222222222',
        symbol: f.token.symbol,
      );
      f.extraTokens.add(second);
      await f.start(t);
      await _tap(t, f.row);
      f.expectSelected(t, f.token);
      final shortcuts = t
          .widgetList<WalletShortcut>(find.byType(WalletShortcut))
          .toList();
      expect(shortcuts.map((s) => s.label), ['Send', 'Receive']);
      await _tap(t, _key('watched-${second.id}'));
      for (final shortcut in shortcuts) {
        shortcut.onPressed!();
      }
      await t.pumpAndSettle();
      f.expectSelected(t, second);
      for (final tab in ['Activity', 'Settings']) {
        await t.tap(find.text(tab).last);
        await t.pumpAndSettle();
        expect(find.byType(BitcoinPanel), findsNothing);
        await t.tap(find.text('Wallet').last);
        await t.pumpAndSettle();
        f.expectSelected(t, second);
      }
      for (final action in ['Receive', 'Send']) {
        await _tap(t, find.text(action));
        expect(find.textContaining(second.address), findsOneWidget);
        expect(find.textContaining(f.token.address), findsNothing);
        await _tap(t, find.byType(BackButton));
        f.expectSelected(t, second);
      }
      await _tap(t, _key('asset-ETH'));
      final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(panel.asset, Asset.eth);
      expect(panel.token, isNull);
      expect(panel.value, '2 ETH');
      expect(
        t.widget<Semantics>(_key('asset-ETH')).properties.selected,
        isTrue,
      );
      await _tap(t, find.text('Receive'));
      final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
      expect(receive.address, sender[Asset.eth]);
      expect(receive.tokenSymbol, isNull);
      expect(find.textContaining(second.address), findsNothing);
      expect(f.calls, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  for (final network in [Asset.eth, Asset.bnb, Asset.sol, Asset.xrp]) {
    testWidgets(
      'Custom ${network.symbol} receive, verify, approve and reserve the signed transfer',
      (t) async {
        final f = _Wallet(network);
        await f.start(t);
        await f.open(t, send: false);
        final receive = t.widget<RippleReceive>(find.byType(RippleReceive));
        expect(receive.address, sender[network]);
        expect(receive.tokenSymbol, f.token.symbol);
        expect(find.textContaining(f.token.address), findsOneWidget);
        if (network == Asset.xrp)
          expect(find.text('Raise trust limit'), findsOneWidget);
        await _tap(t, find.byType(BackButton));
        f.expectSelected(t, f.token);
        expect(
          t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).value,
          '7.5 DEMO',
        );
        await f.review(t);
        expect(f.calls, isEmpty);
        await _tap(t, find.text('Confirm and send'), until: f.row);
        expect(f.calls, ['transferCustom', 'recheck', 'reserve', 'submit']);
        expect(f.bitcoin.events, isNot(contains('post')));
        final p = f.reviewed!;
        final saved = f.holds[network.symbol]!.split('~');
        final hold = saved.first.split(':');
        if (network == Asset.sol) {
          expect(saved.last, 'S:${p.lastValidHeight}:${p.blockhash}');
        } else if (network == Asset.xrp) {
          expect(saved.last, 'X:${p.lastLedger}');
        } else {
          expect(saved, hasLength(1));
        }
        expect(hold.first, f.wires.single.id);
        expect(hold[1], p.token!.parseAmount('6.249999').toString());
        expect(
          hold[2],
          (network.scale * BigInt.two - p.fee - (p.rent ?? BigInt.zero))
              .toString(),
        );
        expect(hold.sublist(7), [
          'T',
          f.token.address,
          base64Encode(ascii.encode(f.token.currency)),
          'DEMO',
          network == Asset.xrp ? '96' : '6',
          recipient[network]!,
          network == Asset.xrp ? '4294967295' : '-',
          network == Asset.sol ? '2039280' : '0',
        ]);
        expect(f.checked.last.token!.id, f.token.id);
        expectSentDashboard(t);
        expect(f.rowText('Send pending'), findsOneWidget);
        expect(f.rowText('6.249999'), findsOneWidget);
        f.expectSelected(t, f.token);
        expect(
          t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).value,
          '6.249999 DEMO',
        );
        await _tap(t, _key('asset-${network.symbol}'));
        final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
        expect(panel.token, isNull);
        expect(panel.value, network.format(BigInt.parse(hold[2])));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
  testWidgets(
    'XRP receive without a line reviews a trust limit and reserves XRP only',
    (t) async {
      final f = _Wallet(Asset.xrp, noLine: true);
      await f.start(t);
      await f.open(t, send: false);
      expect(find.byType(RippleReceive), findsNothing);
      expect(_key('copy-action'), findsNothing);
      await _tap(t, find.text('Set trust limit'));
      await t.enterText(_key('trust-limit'), '100');
      await t.pumpAndSettle();
      await _tap(t, find.text('Review trust line'));
      expect(find.text('100 DEMO'), findsOneWidget);
      expect(find.text('UsD'), findsOneWidget);
      expect(find.text(f.token.address), findsOneWidget);
      expect(find.text('0.2 XRP'), findsOneWidget);
      expect(find.text('Recipient address'), findsNothing);
      expect(find.text('Confirm and send'), findsNothing);
      await _tap(t, find.text('Confirm trust limit'), until: f.row);
      expect(f.calls, ['setTrustLimit', 'recheck', 'reserve', 'submit']);
      final pieces = f.holds['XRP']!.split('~');
      expect(pieces.last, 'X:100000020');
      final hold = pieces.first.split(':');
      expect(hold[1], '-');
      expect(hold[2], '1799988');
      expect(hold[7], 'L');
      expect(hold[12], f.token.address);
      expect(hold[14], '200000');
      expect(f.checked.last.trustSet, isTrue);
      expect(f.rowText('Limit pending'), findsOneWidget);
      expect(find.text('Payment sent'), findsNothing);
      await f.open(t, send: false);
      expect(find.text('Set trust limit'), findsNothing);
      expect(find.textContaining('Trust limit pending'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Custom Max spends the balance left by a pending transfer with separate ETH fees',
    (t) async {
      final f = _Wallet(Asset.eth);
      await f.start(t);
      await f.review(t);
      await _tap(t, find.text('Confirm and send'), until: f.row);
      final first = f.holds['ETH']!;
      await f.open(t, send: true);
      await _tap(t, find.text('Max'));
      String typed() =>
          t.widget<TextField>(_key('ripple-amount')).controller!.text;
      expect(typed(), '6.249999');
      await t.enterText(_key('ripple-recipient'), recipient[Asset.eth]!);
      await t.pump(const Duration(milliseconds: 500));
      await _tap(t, _key('fee-priority'));
      expect(typed(), '6.249999');
      expect(find.text('6.249999 DEMO + 0.00033 ETH'), findsOneWidget);
      await _tap(t, find.text('Review payment'));
      expect(find.text('6.249999 DEMO + 0.00033 ETH'), findsOneWidget);
      await _tap(t, find.text('Confirm and send'), until: f.row);
      expect(f.wires.map((e) => e.id).toSet(), hasLength(2));
      final queue = f.holds['ETH']!.split('|');
      expect(queue, hasLength(2));
      expect(queue.first, first);
      expect(queue.last.split(':')[1], '0');
      expect(queue.last.split(':')[3], '8');
      expect(f.rowText('0'), findsOneWidget);
      expect(f.rowText('2 sends pending'), findsOneWidget);
      f.expectSelected(t, f.token);
      expect(t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).value, '0 DEMO');
      await _tap(t, _key('asset-ETH'));
      expect(
        t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).value,
        '1.99945 ETH',
      );
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  for (final cancel in [true, false]) {
    testWidgets(
      cancel
          ? 'Custom payment approval cancelled before signing'
          : 'Lost custom submission reply stays reserved across lock',
      (t) async {
        final f = _Wallet(Asset.eth, cancel: cancel, uncertain: !cancel);
        await f.start(t);
        await f.review(t);
        await _tap(
          t,
          find.text('Confirm and send'),
          until: cancel ? find.textContaining('Nothing sent.') : f.row,
        );
        expect(find.text('Payment sent'), findsNothing);
        if (cancel) {
          expect(f.calls, ['transferCustom']);
          expect(f.holds, isEmpty);
        } else {
          expect(find.textContaining('Status uncertain'), findsOneWidget);
          expect(f.rowText('Send pending'), findsOneWidget);
          final dynamic home = t.state(find.byType(Home));
          home.lock(manual: true);
          await t.pumpAndSettle();
          await _tap(t, find.text('Unlock wallet'), until: f.row);
          expect(
            t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).token,
            isNull,
          );
          expect(f.rowText('6.249999'), findsOneWidget);
          expect(f.rowText('Send pending'), findsOneWidget);
          expect(f.checked.last.id, f.wires.single.id);
          expect(f.calls, ['transferCustom', 'recheck', 'reserve', 'submit']);
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
