import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/price_line.dart';
import 'package:coinsnug_btc/price_week.dart';
import 'package:coinsnug_btc/sea_glass.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _rise = PriceWeek(
  currency: 'USD',
  values: [1, 1.02, 1.01, 1.048],
  change: 4.8,
);
const _fall = PriceWeek(
  currency: 'EUR',
  values: [1, .9, .94, .979],
  change: -2.1,
);
const _level = PriceWeek(currency: 'AUD', values: [1, 1, 1], change: 0);
final _line = find.byKey(const ValueKey('price-sparkline'));

Widget _show({
  PriceWeek? week = _rise,
  Asset asset = Asset.btc,
  bool concealed = false,
  bool quiet = true,
  bool loading = false,
  double width = 393,
  double factor = 1,
  String? amount,
  bool sent = false,
  VoidCallback? toggle,
}) => MaterialApp(
  theme: Snug.theme(),
  home: Scaffold(
    backgroundColor: Colors.white,
    body: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 852),
        disableAnimations: quiet,
        textScaler: TextScaler.linear(factor),
      ),
      child: SingleChildScrollView(
        child: SizedBox(
          width: width,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: width < 360 ? 16 : 20),
            child: Column(
              children: [
                BitcoinPanel(
                  enableWeek: true,
                  week: week,
                  loadingWeek: loading,
                  asset: asset,
                  concealed: concealed,
                  value: amount ?? '0.08425 ${asset.symbol}',
                  fiatValue: r'$3,370.00',
                  fiatCode: week?.currency ?? 'USD',
                  status: concealed
                      ? 'Balance hidden'
                      : sent
                      ? 'Block 924,681 · Send pending'
                      : 'Block 924,681 · Confirmed',
                  pending: sent,
                  sentVisit: sent ? 1 : null,
                  onToggle: toggle ?? () {},
                ),
                const SizedBox(key: ValueKey('shortcut-position'), height: 55),
              ],
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['DMSans', 'Manrope']) {
      final loader = FontLoader(family)
        ..addFont(rootBundle.load('assets/${family}_700Bold.ttf'));
      if (family == 'DMSans')
        loader.addFont(rootBundle.load('assets/DMSans_400Regular.ttf'));
      await loader.load();
    }
  });
  testWidgets('Price line shows the selected asset and direction together', (
    t,
  ) async {
    for (final asset in Asset.values) {
      final rise = asset.index.isEven;
      await t.pumpWidget(_show(asset: asset, week: rise ? _rise : _fall));
      expect(_line, findsOneWidget);
      expect(find.text(asset.title), findsOneWidget);
      expect(find.text(rise ? '+4.8%' : '−2.1%'), findsOneWidget);
      expect(find.text(rise ? '−2.1%' : '+4.8%'), findsNothing);
      expect(
        find.bySemanticsLabel(
          rise
              ? 'Seven-day price in USD, up 4.8%'
              : 'Seven-day price in EUR, down 2.1%',
        ),
        findsOneWidget,
      );
      expect(
        t.getRect(find.byType(BalanceFigure)).right,
        lessThan(t.getRect(_line).left),
      );
    }
  });
  testWidgets('Price availability never moves shortcuts or fabricates a zero', (
    t,
  ) async {
    final actions = find.byKey(const ValueKey('shortcut-position'));
    await t.pumpWidget(_show(week: null, loading: true));
    final initial = t.getRect(actions);
    expect(find.text('Loading…'), findsOneWidget);
    expect(_line, findsNothing);
    await t.pumpWidget(_show());
    expect(t.getRect(actions), initial);
    expect(_line, findsOneWidget);
    for (final missing in <PriceWeek?>[
      null,
      const PriceWeek(currency: 'USD', values: [1], change: 0),
      const PriceWeek(currency: 'USD', values: [1, double.nan], change: 0),
    ]) {
      await t.pumpWidget(_show(week: missing));
      expect(t.getRect(actions), initial);
      expect(_line, findsNothing);
      expect(find.text('Unavailable'), findsOneWidget);
      expect(find.text('0.0%'), findsNothing);
      expect(find.text('+4.8%'), findsNothing);
    }
    await t.pumpWidget(_show(week: _level));
    expect(
      find.bySemanticsLabel('Seven-day price in AUD, unchanged'),
      findsOneWidget,
    );
    expect(find.text('0.0%'), findsOneWidget);
    expect(_line, findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Switching to an uncached BNB week keeps the chart slot transparent',
    (t) async {
      final chart = find.byType(PriceLine);
      final actions = find.byKey(const ValueKey('shortcut-position'));
      await t.pumpWidget(_show(quiet: false));
      final slot = t.getRect(chart);
      final shortcuts = t.getRect(actions);
      expect(_line, findsOneWidget);
      for (final loading in [true, false]) {
        await t.pumpWidget(
          _show(asset: Asset.bnb, week: null, loading: loading, quiet: false),
        );
        await t.pump(const Duration(milliseconds: 80));
        expect(find.text(Asset.bnb.title), findsOneWidget);
        expect(find.text(loading ? 'Loading…' : 'Unavailable'), findsOneWidget);
        expect(find.text('+4.8%'), findsNothing);
        expect(_line, findsNothing);
        expect(
          find.descendant(of: chart, matching: find.byType(DecoratedBox)),
          findsNothing,
        );
        expect(t.getRect(chart), slot);
        expect(t.getRect(actions), shortcuts);
      }
      await t.pumpWidget(_show(asset: Asset.bnb, week: _fall));
      expect(find.text('−2.1%'), findsOneWidget);
      expect(t.getRect(chart), slot);
      expect(t.getRect(actions), shortcuts);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'BNB price plot stays clipped to its slot while the layout changes',
    (t) async {
      for (final width in [430.0, 320.0, 393.0]) {
        await t.pumpWidget(
          _show(asset: Asset.bnb, quiet: false, width: width, factor: 2),
        );
        await t.pump(const Duration(milliseconds: 70));
        final chart = find.byType(PriceLine);
        final bounds = t.getRect(chart);
        final plot = t.getRect(_line);
        final clip = find.descendant(of: chart, matching: find.byType(ClipRect));
        expect(t.widget<CustomPaint>(_line).size.isFinite, isTrue);
        expect(plot.width, greaterThan(0));
        expect(plot.height, greaterThan(0));
        expect(t.getRect(clip), plot);
        expect(plot.intersect(bounds), plot);
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('Concealing removes price artwork, values and spoken summaries', (
    t,
  ) async {
    var taps = 0;
    await t.pumpWidget(_show(toggle: () => taps++));
    final eye = find.byTooltip('Hide balance');
    expect(t.getSize(eye).shortestSide, greaterThanOrEqualTo(48));
    await t.tap(eye);
    expect(taps, 1);
    await t.pumpWidget(_show(concealed: true));
    expect(find.byType(PriceLine), findsNothing);
    expect(find.bySemanticsLabel(RegExp('4.8%|3,370|0.08425')), findsNothing);
    expect(find.text('0.08425 BTC'), findsNothing);
    expect(find.text(r'$3,370.00'), findsNothing);
    expect(find.text('Balance hidden'), findsOneWidget);
    expect(find.byTooltip('Show balance'), findsOneWidget);
  });
  testWidgets('Large text and long BTC or sat values stay clear of the plot', (
    t,
  ) async {
    for (final width in [320.0, 393.0, 430.0]) {
      for (final factor in [1.0, 2.0]) {
        for (final label in [
          '20999999.99999999 BTC',
          '2,099,999,999,999,999 sat',
        ]) {
          await t.pumpWidget(
            _show(amount: label, factor: factor, width: width),
          );
          final bounds = t.getRect(find.byType(BitcoinPanel));
          final amount = t.getRect(find.text(label));
          final chart = t.getRect(_line);
          expect(amount.right, lessThan(chart.left));
          expect(chart.right, lessThanOrEqualTo(bounds.right + .1));
          expect(amount.left, greaterThanOrEqualTo(bounds.left - .1));
          expect(t.takeException(), isNull);
        }
      }
    }
  });
  testWidgets('The receipt stays below both the chart and pending status', (
    t,
  ) async {
    await t.pumpWidget(_show(sent: true));
    await t.pump(const Duration(milliseconds: 700));
    final receipt = t.getRect(find.byType(SeaGlassSent));
    expect(receipt.top, greaterThan(t.getRect(_line).bottom));
    expect(
      receipt.top,
      greaterThan(t.getRect(find.textContaining('Send pending')).bottom),
    );
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('Covering the app pauses the price pulse until resume', (t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(_show(quiet: false, asset: Asset.bnb));
    final painter = t.widget<CustomPaint>(_line).painter!;
    var pulses = 0;
    void tick() => pulses++;
    painter.addListener(tick);
    const interval = Duration(milliseconds: 180);
    await t.pump(interval);
    final paused = pulses;
    expect(paused, greaterThan(0));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    try {
      await t.pump(interval);
      expect(pulses, paused);
    } finally {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
    await t.pump(interval);
    expect(pulses, greaterThan(paused));
    painter.removeListener(tick);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'Reduce Motion stops the endpoint pulse without changing the quote',
    (t) async {
      await t.pumpWidget(_show(quiet: false));
      var pulses = 0;
      void tick() => pulses++;
      final painter = t.widget<CustomPaint>(_line).painter!;
      painter.addListener(tick);
      await t.pump(const Duration(milliseconds: 90));
      expect(pulses, greaterThan(0));
      await t.pumpWidget(_show());
      await t.pumpAndSettle();
      pulses = 0;
      await t.pump(const Duration(milliseconds: 240));
      expect(pulses, 0);
      painter.removeListener(tick);
      expect(t.binding.hasScheduledFrame, isFalse);
      expect(find.text('+4.8%'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
