import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/dashboard_holdings.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/token_catalogue.dart';
import 'package:coinsnug_btc/token_dashboard.dart';
import 'package:coinsnug_btc/token_mark.dart';
import 'package:coinsnug_btc/token_session.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_flow_test.dart' show recipient, sender;

const _channel = MethodChannel('test/token-dashboard');
Finder k(String id) => find.byKey(ValueKey(id));
TokenListing _first(Asset network) =>
    tokenDirectory.firstWhere((entry) => entry.network == network);
String _result(TokenListing entry) => 'token-result-${entry.key}';

void _expectMethodChoice() {
  expect(k('token-manual'), findsOneWidget);
  expect(k('token-automatic'), findsOneWidget);
  expect(k('token-network-eth'), findsNothing);
  expect(k('token-search'), findsNothing);
  expect(k('save-token'), findsNothing);
}

void _expectMark(String id, TokenListing entry) {
  final mark = find.descendant(of: k(id), matching: find.byType(TokenMark));
  expect(mark, findsOneWidget);
  expect(
    find.descendant(
      of: mark,
      matching: find.image(AssetImage(entry.assetPath)),
    ),
    findsOneWidget,
  );
}

class _Demo implements TokenReader {
  late final session = TokenSession('owner', sender, _channel);
  List<Object?> disk = [];
  bool error = false;
  String amount = '120.00000001';
  Completer<TokenReading>? delayed;
  final lookups = <WatchedToken>[];
  Iterable<Asset> get calls => lookups.map((token) => token.network);
  @override
  Future<TokenReading> readToken(WatchedToken token, String account) async {
    expectSync(account, sender[token.network]);
    lookups.add(token);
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
    final controls = GlobalKey<TokenDashboardState>();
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListenableBuilder(
                    listenable: session,
                    builder: (context, _) => AssetRows(
                      selected: null,
                      balances: const {},
                      onSelect: null,
                      concealed: hidden,
                      holdings: dashboardHoldings(
                        {},
                        null,
                        FiatCurrency.usd,
                        watch: session,
                        concealed: hidden,
                      ).where((row) => row.token != null).toList(),
                      onTokenDetails: (t) =>
                          controls.currentState!.showDetails(t),
                    ),
                  ),
                  TokenDashboard(
                    key: controls,
                    session: session,
                    enabled: true,
                    concealed: hidden,
                    onInteraction: () {},
                  ),
                ],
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
    _expectMethodChoice();
    await hit(t, 'token-manual');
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

  Future<void> browse(WidgetTester t) async {
    await hit(t, 'add-token');
    _expectMethodChoice();
    await hit(t, 'token-automatic');
    expect(k('token-search'), findsOneWidget);
    expect(k('token-address'), findsNothing);
  }

  Future<void> search(WidgetTester t, String query) async {
    await t.enterText(k('token-search'), query);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }
}

void main() {
  for (final a in [Asset.eth, Asset.sol, Asset.bnb, Asset.xrp]) {
    testWidgets('Automatic ${a.symbol} lookup and review before saving', (
      t,
    ) async {
      final d = _Demo();
      final entry = _first(a);
      final token = entry.parse();
      await d.open(t);
      await d.browse(t);
      await d.hit(t, 'token-filter-${a.name}');
      expect(d.calls, isEmpty);
      _expectMark(_result(entry), entry);
      await d.hit(t, _result(entry));
      expect(d.lookups.single.toMap(), token.toMap());
      expect(d.session.tokens, isEmpty);
      expect(d.disk, isEmpty);
      expect(find.text(token.address), findsOneWidget);
      if (a == Asset.xrp) {
        expect(find.textContaining(entry.currency), findsOneWidget);
      }
      expect(find.text(d.amount), findsOneWidget);
      expect(k('token-address'), findsNothing);
      _expectMark('token-sheet', entry);
      await d.hit(t, 'save-token');
      expect(k('token-sheet'), findsNothing);
      expect(d.calls, [a]);
      expect(d.disk, [token.toMap()]);
      expect(d.session.tokens.single.toMap(), token.toMap());
      _expectMark('watched-${token.id}', entry);
      await d.hit(t, 'token-details-${token.id}');
      _expectMark('token-sheet', entry);
      expect(find.text(token.address), findsOneWidget);
    });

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
      await d.hit(t, 'token-details-${token.id}');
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

  testWidgets('Manual emblems follow the address even under another label', (
    t,
  ) async {
    final d = _Demo();
    final entry = _first(Asset.eth);
    await d.open(t);
    await d.fill(t, Asset.eth, label: entry.symbol);
    await d.hit(t, 'check-token');
    expect(find.image(AssetImage(entry.assetPath)), findsNothing);
    await d.hit(t, 'token-close');
    await d.fill(t, Asset.eth, address: entry.address, label: 'Alias');
    await d.hit(t, 'check-token');
    _expectMark('token-sheet', entry);
    await d.hit(t, 'save-token');
    expect(d.session.tokens.single.symbol, 'Alias');
    _expectMark('watched-${entry.parse().id}', entry);
  });

  testWidgets('Automatic search combines address, symbol and network filters', (
    t,
  ) async {
    final d = _Demo();
    final eth = _first(Asset.eth);
    final sol = _first(Asset.sol);
    await d.open(t);
    await d.browse(t);
    expect(k(_result(eth)), findsOneWidget);
    expect(k(_result(sol)), findsOneWidget);
    await d.search(t, eth.symbol.toLowerCase());
    expect(k(_result(eth)), findsOneWidget);
    expect(k(_result(sol)), findsNothing);
    await d.hit(t, 'token-clear');
    expect(k(_result(sol)), findsOneWidget);
    await d.hit(t, 'token-filter-eth');
    expect(k(_result(sol)), findsNothing);
    await d.search(t, sol.address);
    expect(k('token-no-results-manual'), findsOneWidget);
    await d.hit(t, 'token-filter-all');
    expect(k(_result(sol)), findsOneWidget);
    expect(k(_result(eth)), findsNothing);
    expect(d.calls, isEmpty);
    await d.hit(t, _result(sol));
    await d.hit(t, 'token-back');
    expect(k('token-search'), findsOneWidget);
    expect(k('save-token'), findsNothing);
    await d.hit(t, 'token-back');
    _expectMethodChoice();
    expect(d.calls, [Asset.sol]);
    expect(d.disk, isEmpty);
  });

  testWidgets('A missing search result offers the manual network picker', (
    t,
  ) async {
    final d = _Demo();
    await d.open(t);
    await d.browse(t);
    await d.search(t, 'missing-token-999999999');
    await d.hit(t, 'token-no-results-manual');
    expect(k('token-network-sol'), findsOneWidget);
    expect(k('token-search'), findsNothing);
    await d.hit(t, 'token-network-sol');
    expect(t.widget<TextField>(k('token-address')).controller!.text, isEmpty);
    expect(t.widget<TextField>(k('token-symbol')).controller!.text, isEmpty);
    expect(d.calls, isEmpty);
    expect(d.disk, isEmpty);
  });

  testWidgets('An existing alias disables the matching automatic result', (
    t,
  ) async {
    final entry = _first(Asset.eth);
    final saved = entry.parse().toMap()..['symbol'] = 'Alias';
    final d = _Demo()..disk = [saved];
    await d.open(t);
    expect(d.calls, [Asset.eth]); // Initial refresh of the saved token.
    await d.browse(t);
    await d.search(t, entry.address);
    final row = k(_result(entry));
    expect(
      find.descendant(of: row, matching: find.text('Added')),
      findsOneWidget,
    );
    await t.tap(row, warnIfMissed: false);
    await t.pumpAndSettle();
    expect(k('save-token'), findsNothing);
    expect(d.calls, [Asset.eth]);
    expect(d.disk, [saved]);
  });

  testWidgets('A failed automatic lookup stays unsaved and can be retried', (
    t,
  ) async {
    final d = _Demo()..error = true;
    final entry = _first(Asset.bnb);
    await d.open(t);
    await d.browse(t);
    await d.search(t, entry.address);
    await d.hit(t, _result(entry));
    expect(find.text('Balance unavailable.'), findsOneWidget);
    expect(k('save-token'), findsNothing);
    expect(d.disk, isEmpty);
    d.error = false;
    await d.hit(t, _result(entry));
    expect(find.text('Balance unavailable.'), findsNothing);
    expect(find.text(entry.parse().address), findsOneWidget);
    await d.hit(t, 'save-token');
    expect(d.calls, [Asset.bnb, Asset.bnb]);
    expect(d.disk, [entry.parse().toMap()]);
  });

  testWidgets('A late automatic lookup cannot overwrite a manual draft', (
    t,
  ) async {
    final d = _Demo()..delayed = Completer<TokenReading>();
    final entry = _first(Asset.eth);
    await d.open(t);
    await d.browse(t);
    await t.tap(k(_result(entry)));
    await t.pump();
    expect(d.calls, [Asset.eth]);
    await t.tap(k('token-close'));
    await t.pumpAndSettle();
    await d.fill(t, Asset.sol);
    d.delayed!.complete(const TokenReading(amount: '9999', decimals: 4));
    await t.pumpAndSettle();
    expect(find.text('9999'), findsNothing);
    expect(k('save-token'), findsNothing);
    expect(t.widget<TextField>(k('token-symbol')).controller!.text, 'UNIT');
    expect(d.disk, isEmpty);
  });

  testWidgets('Automatic search fits large text, keyboard and hidden balance', (
    t,
  ) async {
    final d = _Demo();
    final entry = _first(Asset.xrp);
    await d.open(t, large: true, hidden: true);
    await d.browse(t);
    await d.search(t, entry.symbol);
    t.view.viewInsets = const FakeViewPadding(bottom: 265);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    await d.hit(t, _result(entry));
    expect(find.text(d.amount), findsNothing);
    expect(find.text('Balance hidden'), findsOneWidget);
    await d.hit(t, 'save-token');
    expect(find.text(d.amount), findsNothing);
    expect(d.disk, [entry.parse().toMap()]);
  });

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
    await d.hit(t, 'token-details-${token.id}');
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
    _expectMethodChoice();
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
      await d.hit(t, 'token-details-${d.session.tokens.single.id}');
      expect(t.widget<Text>(k('token-full-balance')).data, d.amount);
      expect(t.takeException(), isNull);
    },
  );
}
