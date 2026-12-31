import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/price_line.dart';
import 'package:coinsnug_btc/price_week.dart';
import 'package:coinsnug_btc/token_dashboard.dart';
import 'package:coinsnug_btc/token_prices.dart';
import 'package:coinsnug_btc/token_session.dart';
import 'package:coinsnug_btc/week_feed.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'native_flow_test.dart' show sender;

class _Reader implements TokenReader {
  @override
  Future<TokenReading> readToken(WatchedToken token, String account) async =>
      const TokenReading(amount: '18', decimals: 18);
}

class _Rates implements FiatSource {
  @override
  Future<FiatRates> read() async => FiatRates.decode(
    '{"data":{"currency":"BTC","rates":{"USD":"50000","AUD":"75000","EUR":"45000"}}}',
  );
  @override
  void close() {}
}

class _History implements WeekSource {
  final Completer<WeekHistory?> gate = Completer();
  bool closed = false;
  bool failClose = false;
  late int stamp;
  late Asset coin;
  late FiatCurrency code;
  TokenSpec? watched;
  @override
  Future<WeekHistory?> load(
    Asset asset,
    FiatCurrency currency,
    int hour, {
    TokenSpec? token,
  }) {
    stamp = hour;
    coin = asset;
    code = currency;
    watched = token;
    return gate.future;
  }

  void reply(double v) =>
      gate.complete(WeekHistory(stamp, code, List.filled(169, v)));
  @override
  void close() {
    closed = true;
    if (failClose) throw StateError('Price transport already closed');
  }
}

class _Rig {
  final reads = <_History>[];
  DateTime when = DateTime.utc(2026, 12, 27, 12);
  PriceWeek? current;
  bool pending = false;
  _History open() {
    final client = _History();
    reads.add(client);
    return client;
  }

  Widget panel({
    Asset asset = Asset.btc,
    FiatCurrency currency = FiatCurrency.usd,
    bool visible = true,
    double? value = 200,
    int refresh = 0,
  }) {
    return WeekView(
      open: visible ? open : null,
      asset: asset,
      currency: currency,
      spot: value,
      refresh: refresh,
      clock: () => when,
      builder: (value, loading) {
        pending = loading;
        current = value;
        return const SizedBox();
      },
    );
  }
}

void main() {
  testWidgets(
    'A failing chart close cannot break BNB selection or overwrite its week',
    (t) async {
      final r = _Rig();
      await t.pumpWidget(r.panel());
      final old = r.reads.single..failClose = true;
      await t.pumpWidget(r.panel(asset: Asset.bnb));
      expect(old.closed, isTrue);
      expect(r.pending, isTrue);
      final bnb = r.reads.last..failClose = true;
      expect(bnb.coin, Asset.bnb);
      bnb.reply(100);
      await t.pumpAndSettle();
      expect(bnb.closed, isTrue);
      expect(r.current!.change, 100);
      old.reply(800);
      await t.pumpAndSettle();
      expect(r.current!.change, 100);
      expect(r.pending, isFalse);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'A late response cannot replace the selected market or its currency',
    (t) async {
      final r = _Rig();
      await t.pumpWidget(r.panel());
      expect(r.pending, isTrue);
      await t.pumpWidget(r.panel(asset: Asset.eth));
      expect(r.reads.first.closed, isTrue);
      expect(r.current, isNull);
      r.reads.last.reply(100);
      await t.pumpAndSettle();
      expect(r.current!.change, 100);
      r.reads.first.reply(800);
      await t.pumpAndSettle();
      expect(r.current!.change, 100);
      await t.pumpWidget(r.panel(asset: Asset.eth, currency: FiatCurrency.eur));
      expect(r.current, isNull);
      r.reads.last.reply(400);
      await t.pumpAndSettle();
      expect(r.current!.currency, 'EUR');
      expect(r.current!.change, -50);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Quote refresh, expiry and switching use only matching cached closes',
    (t) async {
      final r = _Rig();
      await t.pumpWidget(r.panel());
      r.reads.single.reply(50);
      await t.pumpAndSettle();
      expect(r.current!.change, 300);
      await t.pumpWidget(r.panel(value: null));
      expect(r.current, isNull);
      await t.pumpWidget(r.panel(value: 25));
      expect(r.current!.change, -50);
      expect(r.reads, hasLength(1));
      for (final asset in Asset.values.skip(1)) {
        await t.pumpWidget(r.panel(asset: asset));
        expect(r.reads.last.coin, asset);
        r.reads.last.reply(100);
        await t.pumpAndSettle();
      }
      await t.pumpWidget(r.panel());
      expect(r.current!.change, 300);
      expect(r.reads, hasLength(6));
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Concealing cancels pending work and forgets the previous results',
    (t) async {
      final r = _Rig();
      await t.pumpWidget(r.panel());
      r.reads.single.reply(100);
      await t.pumpAndSettle();
      await t.pumpWidget(r.panel(asset: Asset.usdt));
      await t.pumpWidget(r.panel(visible: false));
      expect(r.reads.last.closed, isTrue);
      r.reads.last.reply(900);
      await t.pump(const Duration(minutes: 70));
      expect(r.current, isNull);
      expect(r.reads, hasLength(2));
      await t.pumpWidget(r.panel());
      expect(r.current, isNull);
      expect(r.reads, hasLength(3));
      r.reads.last.reply(100);
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'A failed feed retries on refresh and reloads across the UTC hour',
    (t) async {
      final r = _Rig();
      await t.pumpWidget(r.panel());
      r.reads.first.gate.completeError(const FormatException());
      await t.pumpAndSettle();
      expect(r.pending, isFalse);
      expect(r.current, isNull);
      await t.pumpWidget(r.panel(refresh: 1));
      r.reads.last.reply(500);
      await t.pumpAndSettle();
      expect(r.current!.change, -60);
      r.when = r.when.add(const Duration(hours: 1));
      await t.pump(const Duration(hours: 1));
      expect(r.current, isNull);
      expect(r.reads.last.stamp, r.reads.first.stamp + 1);
      r.reads.last.reply(250);
      await t.pumpAndSettle();
      expect(r.current!.change, -20);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Timeout is bounded, retries automatically and stops on disposal',
    (t) async {
      final r = _Rig();
      await t.pumpWidget(r.panel());
      await t.pump(const Duration(seconds: 23));
      expect(r.reads.single.closed, isTrue);
      expect(r.current, isNull);
      await t.pump(const Duration(seconds: 61));
      expect(r.reads, hasLength(2));
      await t.pumpWidget(const SizedBox());
      expect(r.reads.last.closed, isTrue);
      for (final c in r.reads) {
        c.reply(50);
      }
      await t.pump(const Duration(minutes: 5));
      expect(r.reads, hasLength(2));
    },
  );
  for (final action in ['Send', 'Receive']) {
    testWidgets(
      '$action keeps the current chart through the Sky fade without fetching again',
      (t) async {
        final rig = _Rig();
        final f = MotionFixture();
        await f.start(t, prices: _Rates.new, weeks: rig.open);
        await t.pumpAndSettle();
        await f.unlock(t);
        await t.pumpAndSettle();
        rig.reads.single.reply(40000);
        await t.pumpAndSettle();
        final line = find.byType(PriceLine);
        final prices = t.widget<PriceLine>(line).week!.values;
        final plot = find.byKey(const ValueKey('price-sparkline'));
        final painted = t.renderObject(plot);
        await t.tap(find.text(action));
        await t.pump();
        await t.pump(const Duration(milliseconds: 90));
        expect(t.widget<PriceLine>(line).week!.values, prices);
        expect(t.renderObject(plot), same(painted));
        expect(find.bySemanticsLabel('Bitcoin balance'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('Seven-day price')), findsNothing);
        expect(find.text('Unavailable'), findsNothing);
        expect(rig.reads, hasLength(1));
        await t.pump(const Duration(milliseconds: 100));
        expect(line, findsNothing);
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
  testWidgets(
    'Real wallet unlock, privacy eye and lock control the chart',
    (t) async {
      final rig = _Rig();
      final f = MotionFixture();
      await f.start(t, prices: _Rates.new, weeks: rig.open, systemQuiet: true);
      await t.pumpAndSettle();
      expect(rig.reads, isEmpty);
      await f.unlock(t);
      await t.pumpAndSettle();
      expect(rig.reads.single.coin, Asset.btc);
      rig.reads.single.reply(40000);
      await t.pumpAndSettle();
      expect(
        t.widget<BitcoinPanel>(find.byType(BitcoinPanel)).week!.change,
        25,
      );
      expect(find.text('+25.0%'), findsOneWidget);
      await t.tap(find.byTooltip('Hide balance'));
      await t.pumpAndSettle();
      expect(find.byType(PriceLine), findsNothing);
      await t.tap(find.byTooltip('Show balance'));
      await t.pumpAndSettle();
      expect(rig.reads, hasLength(2));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(rig.reads.last.closed, isTrue);
      rig.reads.last.reply(100);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byType(PriceLine, skipOffstage: false), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
  testWidgets(
    'Saved token sheet loads only its own market and quote when opened',
    (t) async {
      const chan = MethodChannel('test/price-week');
      final r = _Rig();
      final token = WatchedToken.parse(
        network: Asset.eth,
        address: '0x514910771af9ca656af840dff83e8264ecf986ca',
        symbol: 'LINK',
      );
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        chan,
        (m) async => [token.toMap()],
      );
      final watch = TokenSession('example', sender, chan);
      await watch.load();
      watch.online(_Reader());
      await watch.refresh();
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final prices = TokenPriceFeed(
        () => PublicTokenPrices(
          request: (url, body) async => {
            'coins': {
              'ethereum:${token.address.toLowerCase()}': {
                'timestamp': now,
                'decimals': 18,
                'confidence': 1,
                'price': 15.0,
              },
            },
          },
        ),
        () {},
      );
      prices.track(watch.tokens);
      final controls = GlobalKey<TokenDashboardState>();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TokenDashboard(
                key: controls,
                session: watch,
                enabled: true,
                concealed: false,
                onInteraction: () {},
                prices: prices,
                weeks: r.open,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(r.reads, isEmpty);
      controls.currentState!.showDetails(watch.tokens.single);
      await t.pumpAndSettle();
      expect(r.reads.single.watched!.id, token.id);
      r.reads.single.reply(12);
      await t.pump();
      await t.pump();
      expect(t.widget<PriceLine>(find.byType(PriceLine)).week!.change, 25);
      await t.pumpWidget(const SizedBox());
      prices.close();
      watch.dispose();
    },
  );
}
