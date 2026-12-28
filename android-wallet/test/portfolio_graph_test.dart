import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/portfolio_graph.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/finish.dart';

final samples = [
  81,
  82,
  79,
  80,
  84,
  83,
  84,
  82,
  85,
  86,
  86,
  87,
  90,
  89,
  91,
  92,
  90,
  86,
  86,
  88,
  89,
  87,
  89,
  94,
  93,
  96,
  97,
  96,
  98,
  96,
  100,
].map<BigInt?>((n) => BigInt.from(n * 10046 + 1)).toList();
const today = 20813;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final family in ['DMSans', 'SnugFigures']) {
      await (FontLoader(family)
            ..addFont(rootBundle.load('assets/${family}_400Regular.ttf'))
            ..addFont(rootBundle.load('assets/${family}_700Bold.ttf')))
          .load();
    }
  });
  // Reuse one theme so the animation assertions only measure the chart.
  late final theme = Snug.theme();
  Future<void> render(
    WidgetTester t,
    List<BigInt?> data, {
    double width = 393,
    double height = 300,
    double scale = 1,
    FiatCurrency currency = FiatCurrency.usd,
    bool loading = false,
    bool quiet = false,
    bool settle = true,
    bool offline = false,
    BigInt? liveTotal,
    Key? hostKey,
    ValueChanged<int>? change,
  }) async {
    t.view
      ..physicalSize = Size(width, height)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: hostKey ?? GlobalKey(),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: theme,
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(
                size: Size(width, height),
                disableAnimations: quiet,
                textScaler: TextScaler.linear(scale),
              ),
              child: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: PortfolioGraph(
                    samples: data,
                    today: today,
                    currency: currency,
                    changeDays: change ?? (_) {},
                    loading: loading,
                    offline: offline,
                    liveTotal: liveTotal,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) await t.pumpAndSettle();
  }

  final chart = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter.runtimeType.toString() == '_ValueLine',
  );
  final fallback = find.byKey(const ValueKey('portfolio-fallback'));
  final single = find.byKey(const ValueKey('portfolio-single'));
  final message = find.text('Not enough data');
  final total = find.byKey(const ValueKey('portfolio-total'));

  void expectFallback(WidgetTester t, String displayedTotal) {
    expect(fallback, findsOneWidget);
    expect(message, findsOneWidget);
    expect(chart, findsNothing);
    expect(single, findsNothing);
    expect(t.widget<Text>(total).data, displayedTotal);
    expect(find.textContaining('UTC close'), findsNothing);
    expect(find.text('Balance change'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(t.takeException(), isNull);
  }

  void expectHistory() {
    expect(chart, findsOneWidget);
    expect(fallback, findsNothing);
    expect(message, findsNothing);
  }

  void expectSingle(WidgetTester t, String displayedTotal) {
    expectHistory();
    expect(single, findsOneWidget);
    expect(t.widget<Text>(total).data, displayedTotal);
    expect(find.text('Balance change'), findsNothing);
    expect(find.textContaining('%'), findsNothing);
    expect(t.takeException(), isNull);
  }

  void expectNoAdjustments() {
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.onIncrease != null ||
                w.properties.onDecrease != null),
      ),
      findsNothing,
    );
  }

  testWidgets('Missing closes keep real history visible', (t) async {
    await render(
      t,
      List<BigInt?>.of(samples)
        ..[3] = null
        ..[4] = null
        ..[5] = null
        ..[6] = null
        ..[7] = null
        ..[13] = null
        ..[18] = null,
    );
    expectHistory();
    expect(find.text('Balance change'), findsNothing);
  });
  testWidgets(
    'Loading has no illustration or fictitious data and reserves plot height',
    (t) async {
      final host = GlobalKey();
      await render(
        t,
        List<BigInt?>.filled(31, null),
        loading: true,
        hostKey: host,
      );
      expect(find.text('Loading portfolio history…'), findsOneWidget);
      expect(message, findsNothing);
      expect(chart, findsNothing);
      expectNoAdjustments();
      final area = t.getRect(fallback);
      expect(
        t.widget<CustomPaint>(fallback).painter.runtimeType.toString(),
        '_EmptyGrid',
      );
      await render(t, samples, hostKey: host);
      expectHistory();
      expect(t.getRect(chart).height, area.height);
      expect(t.getRect(chart).top, closeTo(area.top, 1));
    },
  );

  testWidgets(
    'Identical refreshes leave the line alone, retargeting draws only one path',
    (t) async {
      final host = GlobalKey();
      await render(t, samples, hostKey: host);
      final original = t.widget<CustomPaint>(chart).painter!;
      await render(t, List.of(samples), hostKey: host, settle: false);
      final identical = t.widget<CustomPaint>(chart).painter!;
      expect(identical.shouldRepaint(original), isFalse);
      final updated = List<BigInt?>.of(samples)..last = BigInt.from(1050000);
      await render(t, updated, hostKey: host, settle: false);
      await t.pump(const Duration(milliseconds: 120));
      expect(t.hasRunningAnimations, isTrue);
      expectHistory();
      expect(t.widget<Text>(total).data, r'$10,500.00');
      await render(t, updated.sublist(23), hostKey: host, settle: false);
      await t.pump(const Duration(milliseconds: 75));
      expectHistory();
      await render(t, samples, hostKey: host, settle: false);
      await t.pumpAndSettle();
      expectHistory();
      expect(t.hasRunningAnimations, isFalse);
      expect(t.widget<Text>(total).data, r'$10,046.01');
    },
  );

  testWidgets(
    'Reduce Motion skips line animation and offline drops a moving plot immediately',
    (t) async {
      final host = GlobalKey();
      await render(t, samples, hostKey: host, quiet: true, settle: false);
      expect(t.hasRunningAnimations, isFalse);
      final amount = List<BigInt?>.of(samples)..last = BigInt.zero;
      await render(t, amount, hostKey: host, quiet: true, settle: false);
      expect(t.hasRunningAnimations, isFalse);
      await render(t, samples, hostKey: host);
      await render(t, amount, hostKey: host, settle: false);
      await t.pump(const Duration(milliseconds: 80));
      expect(t.hasRunningAnimations, isTrue);
      await render(t, samples, hostKey: host, offline: true, settle: false);
      expectFallback(t, '—');
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('Zero observations keep the preview even with a live total', (
    t,
  ) async {
    for (final data in [<BigInt?>[], List<BigInt?>.filled(8, null)]) {
      await render(t, data);
      expectFallback(t, '—');
      await render(t, data, liveTotal: BigInt.from(123456));
      expectFallback(t, r'$1,234.56');
    }
  });

  testWidgets('A single current observation shows a point even at zero', (
    t,
  ) async {
    await render(t, [BigInt.zero]);
    expectSingle(t, r'$0.00');
    await render(t, List<BigInt?>.filled(91, null)..last = BigInt.from(4567));
    expectSingle(t, r'$45.67');
    await render(t, [BigInt.from(4567)], offline: true);
    expectFallback(t, '—');
    expect(find.text(r'$45.67'), findsNothing);
  });

  testWidgets('A lone UTC close stays dated and separate from the live total', (
    t,
  ) async {
    final data = List<BigInt?>.filled(31, null)..[15] = BigInt.from(90000);
    await render(t, data);
    expectSingle(t, '—');
    expect(find.textContaining('11 Dec'), findsWidgets);
    expect(find.text('Total portfolio'), findsOneWidget);
    for (final index in [0, 15, 30]) {
      await render(
        t,
        List<BigInt?>.filled(31, null)..[index] = BigInt.from(10000),
        liveTotal: BigInt.from(123456),
        currency: FiatCurrency.aud,
      );
      expectSingle(t, r'A$1,234.56');
      if (index == 0) expect(find.textContaining('26 Nov'), findsWidgets);
    }
  });

  testWidgets('The fallback cannot be scrubbed or adjusted as real history', (
    t,
  ) async {
    final ranges = <int>[];
    await render(
      t,
      List<BigInt?>.filled(31, null),
      liveTotal: BigInt.from(5123),
      change: ranges.add,
    );
    expectFallback(t, r'$51.23');
    final center = t.getCenter(fallback);
    await t.tapAt(center);
    await t.pumpAndSettle(const Duration(milliseconds: 350));
    expectFallback(t, r'$51.23');
    await t.dragFrom(center, const Offset(-180, 0));
    await t.pumpAndSettle();
    expectFallback(t, r'$51.23');
    expectNoAdjustments();
    expect(ranges, isEmpty);
  });

  testWidgets('A single point does not scrub or expose adjustment actions', (
    t,
  ) async {
    for (final index in [15, 30]) {
      await render(
        t,
        List<BigInt?>.filled(31, null)..[index] = BigInt.from(5123),
      );
      final expected = index == 30 ? r'$51.23' : '—';
      expectSingle(t, expected);
      final center = t.getCenter(chart);
      await t.tapAt(center);
      await t.pumpAndSettle(const Duration(milliseconds: 350));
      expectSingle(t, expected);
      await t.dragFrom(center, const Offset(-150, 0));
      await t.pumpAndSettle();
      expectSingle(t, expected);
      expectNoAdjustments();
    }
  });

  testWidgets(
    'Two nonadjacent closes remain selectable with an unavailable latest price',
    (t) async {
      final sparse = List<BigInt?>.filled(31, null)
        ..first = samples.first
        ..[15] = samples[15];
      await render(t, sparse, loading: true);
      expectHistory();
      expect(t.widget<Text>(total).data, '—');
      await t.tap(chart);
      await t.pumpAndSettle(const Duration(milliseconds: 350));
      expect(find.text('11 Dec · UTC close'), findsOneWidget);
      expect(t.widget<Text>(total).data, r'$9,242.33');
      await t.drag(chart, const Offset(-210, 0));
      await t.pumpAndSettle();
      expect(t.widget<Text>(total).data, r'$8,137.27');
      expect(find.text('Balance change'), findsNothing);
    },
  );

  testWidgets(
    'A selected day clears on a single point and stays cleared when history returns',
    (t) async {
      final host = GlobalKey();
      await render(t, samples, hostKey: host);
      final state = t.state(find.byType(PortfolioGraph));
      await t.tap(chart);
      await t.pumpAndSettle(const Duration(milliseconds: 350));
      expect(find.text('11 Dec · UTC close'), findsOneWidget);
      expect(t.widget<Text>(total).data, r'$9,242.33');

      // Keep the same range, wallet view and State object across both updates.
      await render(
        t,
        List<BigInt?>.filled(31, null)..last = BigInt.from(875),
        hostKey: host,
      );
      expect(t.state(find.byType(PortfolioGraph)), same(state));
      expectSingle(t, r'$8.75');
      expect(find.text(r'$9,242.33'), findsNothing);
      await render(t, samples, hostKey: host);
      expect(t.state(find.byType(PortfolioGraph)), same(state));
      expectHistory();
      expect(single, findsNothing);
      expect(find.text('Total portfolio'), findsOneWidget);
      expect(t.widget<Text>(total).data, r'$10,046.01');
      await t.tap(chart);
      await t.pumpAndSettle(const Duration(milliseconds: 350));
      expect(find.text('11 Dec · UTC close'), findsOneWidget);
    },
  );

  testWidgets(
    'Fallback and range buttons fit narrow screens through 310% text',
    (t) async {
      for (final scale in [1.0, 2.0, 3.1]) {
        final pressed = <int>[];
        await render(
          t,
          List<BigInt?>.filled(91, null),
          width: 320,
          height: 1000,
          scale: scale,
          change: pressed.add,
        );
        expectFallback(t, '—');
        final graph = t.getRect(find.byType(PortfolioGraph));
        final note = t.getRect(message);
        expect(graph.contains(note.topLeft), isTrue);
        expect(graph.contains(note.bottomRight), isTrue);
        for (final days in [7, 30, 90]) {
          final button = find.ancestor(
            of: find.text('${days}D'),
            matching: find.byType(TextButton),
          );
          expect(t.getSize(button).height, greaterThanOrEqualTo(44));
          expect(t.getRect(button).top, greaterThanOrEqualTo(note.bottom));
          await t.ensureVisible(button);
          await t.pumpAndSettle();
          await t.tap(button);
          await t.pumpAndSettle();
        }
        expect(pressed, [7, 30, 90]);
        expectFallback(t, '—');
      }
    },
  );
  testWidgets(
    'show the correct signed value, rounds integer percentages, zero base is never divided',
    (t) async {
      final known = List<BigInt?>.filled(8, BigInt.from(400));
      await render(t, known..last = BigInt.from(600));
      expect(find.text(r'+$2.00'), findsOneWidget);
      expect(find.text('+50.00%'), findsOneWidget);
      await render(t, known..last = BigInt.from(201));
      expect(find.text(r'−$1.99'), findsOneWidget);
      expect(find.text('−49.75%'), findsOneWidget);
      await render(
        t,
        known
          ..first = BigInt.zero
          ..last = BigInt.from(120000),
      );
      expect(find.text(r'+$1,200.00'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);
      await render(t, known..first = BigInt.from(120001));
      expect(find.text(r'−$0.01'), findsOneWidget);
      expect(find.text('↓ <0.01%'), findsOneWidget);
      await render(t, known..last = BigInt.from(120002));
      expect(find.text(r'+$0.01'), findsOneWidget);
      expect(find.text('↑ <0.01%'), findsOneWidget);
      await render(t, List<BigInt?>.filled(8, BigInt.from(200)));
      expect(find.text(r'$0.00'), findsOneWidget);
      expect(find.text('0.00%'), findsOneWidget);
    },
  );
  testWidgets('scrub UTC close, tap Now and hide gaps', (t) async {
    await render(t, samples);
    await t.tap(chart);
    await t.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('11 Dec · UTC close'), findsOneWidget);
    expect(find.text(r'$9,242.33'), findsOneWidget);
    expect(find.text(r'+$1,105.06'), findsOneWidget);
    await t.tap(find.text('Now'));
    await t.pumpAndSettle();
    expect(find.text('Total portfolio'), findsOneWidget);
    expect(find.text(r'$10,046.01'), findsOneWidget);
    await render(t, List<BigInt?>.of(samples)..[15] = null);
    await t.tap(chart);
    await t.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.text('11 Dec · UTC close'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('Balance change'), findsNothing);
  });
  testWidgets('horizontal drag to chart boundary', (t) async {
    await render(t, samples);
    await t.drag(chart, const Offset(-210, 0));
    await t.pumpAndSettle();
    expect(find.text('26 Nov · UTC close'), findsOneWidget);
    expect(find.text(r'$8,137.27'), findsOneWidget);
    expect(find.text('0.00%'), findsOneWidget);
    await t.drag(chart, const Offset(210, 0));
    await t.pumpAndSettle();
    expect(find.text('Total portfolio'), findsOneWidget);
    expect(find.text(r'$10,046.01'), findsOneWidget);
  });
  testWidgets('narrow period picking and readable targets', (t) async {
    final pressed = <int>[];
    await render(t, samples, width: 320, change: pressed.add);
    expect(
      t.getSize(find.byType(PortfolioGraph)).height,
      inInclusiveRange(230, 250),
    );
    for (final period in [7, 30, 90]) {
      final button = find.ancestor(
        of: find.text('${period}D'),
        matching: find.byType(TextButton),
      );
      expect(t.getSize(button).height, greaterThanOrEqualTo(44));
      await t.tap(button);
      await t.pumpAndSettle();
    }
    expect(pressed, [7, 30, 90]);
  });
  testWidgets('offline cannot show stale prices', (t) async {
    await render(t, samples, offline: true, liveTotal: BigInt.from(50000));
    expect(find.text('Unlock online to see your portfolio.'), findsOneWidget);
    expectFallback(t, '—');
    expect(find.text(r'$500.00'), findsNothing);
    expect(find.text(r'$10,046.01'), findsNothing);
  });
  testWidgets('large text and long values', (t) async {
    final entries = List<BigInt?>.filled(91, BigInt.one)
      ..last = BigInt.from(10).pow(23);
    await render(
      t,
      entries,
      width: 320,
      height: 1000,
      scale: 3.1,
      currency: FiatCurrency.aud,
    );
    expect(find.text('90D'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('One dated point fits narrow screens at 310% text', (t) async {
    await render(
      t,
      List<BigInt?>.filled(91, null)..[75] = BigInt.from(4200),
      width: 320,
      height: 1000,
      scale: 3.1,
    );
    expectSingle(t, '—');
    expect(find.textContaining('11 Dec'), findsWidgets);
    expect(find.text('90D'), findsOneWidget);
    expect(t.getSize(chart).width, greaterThan(0));
  });
}
