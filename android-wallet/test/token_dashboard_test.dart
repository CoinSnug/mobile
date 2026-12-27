import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/token_dashboard.dart';
import 'package:coinsnug_btc/token_session.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_flow_test.dart' show recipient, sender;

const _channel = MethodChannel('test/token-dashboard');
Finder k(String id) => find.byKey(ValueKey(id));

class _Demo implements TokenReader {
  late final session = TokenSession('owner', sender, _channel);
  List<Object?> disk = [];
  bool error = false;
  String amount = '120.00000001';
  Completer<TokenReading>? delayed;
  final calls = <Asset>[];
  @override
  Future<TokenReading> readToken(WatchedToken token, String account) async {
    expectSync(account, sender[token.network]);
    calls.add(token.network);
    if (error) throw const NativeError('Balance unavailable.');
    if (delayed != null) return delayed!.future;
    return TokenReading(
      amount: amount,
      decimals: token.network == Asset.xrp ? null : 8,
    );
  }

  Future<void> open(
    WidgetTester t, {
    bool hidden = false,
    bool online = true,
    bool large = false,
  }) async {
    t.view
      ..physicalSize = Size(large ? 320 : 393, large ? 568 : 852)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      if (call.method == 'readTokens') return disk;
      expectSync(call.method, 'writeTokens');
      final a = call.arguments as Map;
      expectSync(a['before'], disk);
      disk = a['tokens'] as List;
      return true;
    });
    await session.load();
    if (online) session.online(this);
    addTearDown(session.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: Snug.theme(),
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData.fromView(t.view).copyWith(
              textScaler: TextScaler.linear(large ? 2 : 1),
              disableAnimations: large,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TokenDashboard(
                session: session,
                enabled: true,
                concealed: hidden,
                onInteraction: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> hit(WidgetTester t, String id) async {
    final target = k(id);
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await t.tap(target);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  Future<void> fill(
    WidgetTester t,
    Asset a, {
    String? address,
    String label = 'UNIT',
  }) async {
    await hit(t, 'add-token');
    for (final name in ['eth', 'bnb', 'sol', 'xrp']) {
      expect(k('token-network-$name'), findsOneWidget);
    }
    await hit(t, 'token-network-${a.name}');
    await t.enterText(k('token-address'), address ?? recipient[a]!);
    if (a == Asset.xrp) {
      await t.enterText(k('token-currency'), 'UsD');
    } else {
      expect(k('token-currency'), findsNothing);
    }
    await t.enterText(k('token-symbol'), label);
    await t.pumpAndSettle();
  }
}

void main() {
  for (final a in [Asset.eth, Asset.sol, Asset.bnb, Asset.xrp]) {
    testWidgets('${a.symbol} check, add, refresh, failed refresh and remove', (
      t,
    ) async {
      final d = _Demo();
      await d.open(t);
      await d.fill(t, a);
      await d.hit(t, 'check-token');
      expect(d.calls, [a]);
      expect(find.text(d.amount), findsOneWidget);
      expect(d.disk, isEmpty);
      await d.hit(t, 'save-token');
      final token = d.session.tokens.single;
      expect(token.currency, a == Asset.xrp ? 'UsD' : '');
      expect(d.disk, [token.toMap()]);
      expect(find.text(d.amount), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
      await d.hit(t, 'watched-${token.id}');
      expect(find.text(token.address), findsOneWidget);
      expect(find.text('Send'), findsNothing);
      d.amount = a == Asset.xrp ? '-0.123' : '0.00000001';
      await d.hit(t, 'refresh-token');
      expect(t.widget<Text>(k('token-full-balance')).data, d.amount);
      d.error = true;
      await d.hit(t, 'refresh-token');
      expect(find.text('Last known balance'), findsOneWidget);
      expect(t.widget<Text>(k('token-full-balance')).data, d.amount);
      await d.hit(t, 'remove-token');
      expect(d.disk, hasLength(1));
      await d.hit(t, 'confirm-remove-token');
      expect(d.disk, isEmpty);
      expect(find.text('UNIT'), findsNothing);
      expect(find.text('Custom tokens'), findsNothing);
    });
  }

  testWidgets('Changing networks clears the identifier, draft and check', (
    t,
  ) async {
    final d = _Demo();
    await d.open(t);
    await d.fill(t, Asset.xrp);
    await d.hit(t, 'token-back');
    await d.hit(t, 'token-network-sol');
    expect(t.widget<TextField>(k('token-address')).controller!.text, isEmpty);
    expect(t.widget<TextField>(k('token-symbol')).controller!.text, isEmpty);
    expect(k('token-currency'), findsNothing);
    await d.hit(t, 'check-token');
    expect(d.calls, isEmpty);
    expect(k('save-token'), findsNothing);
  });

  testWidgets(
    'Ethereum USDT and duplicate contracts cannot be added under aliases',
    (t) async {
      final d = _Demo();
      await d.open(t);
      await d.fill(t, Asset.eth, address: usdtContract.toLowerCase());
      await d.hit(t, 'check-token');
      expect(d.calls, isEmpty);
      expect(find.textContaining('already'), findsOneWidget);
      await t.enterText(k('token-address'), recipient[Asset.eth]!);
      await d.hit(t, 'check-token');
      await d.hit(t, 'save-token');
      await d.fill(
        t,
        Asset.eth,
        address: recipient[Asset.eth]!.toLowerCase(),
        label: 'Alias',
      );
      await d.hit(t, 'check-token');
      expect(find.textContaining('already'), findsOneWidget);
      expect(d.calls, [Asset.eth]);
      expect(d.disk, hasLength(1));
      expect(k('save-token'), findsNothing);
      await d.hit(t, 'token-close');
      await d.fill(t, Asset.bnb, label: 'UNIT');
      await d.hit(t, 'check-token');
      await d.hit(t, 'save-token');
      expect(d.disk, hasLength(2));
    },
  );

  testWidgets('Offline unlock can forget a token without calling any network', (
    t,
  ) async {
    final d = _Demo();
    final token = WatchedToken.parse(
      network: Asset.sol,
      address: recipient[Asset.sol]!,
      symbol: 'UNIT',
    );
    d.disk = [token.toMap()];
    await d.open(t, online: false);
    expect(find.text('Offline'), findsOneWidget);
    await d.hit(t, 'add-token');
    expect(find.textContaining('Unlock online'), findsOneWidget);
    await d.hit(t, 'token-close');
    await d.hit(t, 'watched-${token.id}');
    expect(k('refresh-token'), findsNothing);
    await d.hit(t, 'remove-token');
    await d.hit(t, 'confirm-remove-token');
    expect(d.disk, isEmpty);
    expect(d.calls, isEmpty);
  });

  testWidgets('A dismissed lookup cannot show a balance over another sheet', (
    t,
  ) async {
    final d = _Demo();
    await d.open(t);
    d.delayed = Completer<TokenReading>();
    await d.fill(t, Asset.sol);
    await d.hit(t, 'check-token');
    await d.hit(t, 'token-close');
    await d.hit(t, 'add-token');
    d.delayed!.complete(const TokenReading(amount: '9999', decimals: 4));
    await t.pumpAndSettle();
    expect(find.text('9999'), findsNothing);
    expect(find.text('Solana'), findsOneWidget);
    expect(d.disk, isEmpty);
  });

  testWidgets('Hidden balance never enters the dashboard or review', (t) async {
    final d = _Demo();
    await d.open(t, hidden: true);
    await d.fill(t, Asset.sol);
    await d.hit(t, 'check-token');
    expect(find.text(d.amount), findsNothing);
    expect(find.text('Balance hidden'), findsOneWidget);
    await d.hit(t, 'save-token');
    expect(find.text(d.amount), findsNothing);
    expect(find.text('••••'), findsOneWidget);
  });

  testWidgets(
    'Small screen and large type with keyboard, long amount, and reduced motion',
    (t) async {
      final d = _Demo()..amount = '0.${'0' * 72}1';
      await d.open(t, large: true);
      await d.fill(t, Asset.xrp, label: 'WIDE_SYMBOL1');
      t.view.viewInsets = const FakeViewPadding(bottom: 265);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await d.hit(t, 'check-token');
      expect(t.widget<Text>(k('token-full-balance')).data, d.amount);
      await d.hit(t, 'save-token');
      expect(find.text(d.amount), findsNothing);
      expect(find.text('<0.00000001'), findsOneWidget);
      await d.hit(t, 'watched-${d.session.tokens.single.id}');
      expect(t.widget<Text>(k('token-full-balance')).data, d.amount);
      expect(t.takeException(), isNull);
    },
  );
}
