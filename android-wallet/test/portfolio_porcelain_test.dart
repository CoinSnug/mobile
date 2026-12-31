import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/portfolio_graph.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _panel = ValueKey('test-porcelain-panel');

Future<void> _show(
  WidgetTester t, {
  bool gap = false,
  double width = 357,
  double scale = 1,
}) async {
  var days = 30;
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: Center(
            child: SingleChildScrollView(
              child: SizedBox(
                width: width,
                child: RepaintBoundary(
                  key: _panel,
                  child: StatefulBuilder(
                    builder: (context, update) => PortfolioGraph(
                      samples: List<BigInt?>.generate(
                        days + 1,
                        (i) => gap && i == days ~/ 2
                            ? null
                            : BigInt.from(13000 - (days - i) * 100),
                      ),
                      today: 20813,
                      currency: FiatCurrency.usd,
                      changeDays: (next) => update(() => days = next),
                      loading: false,
                      offline: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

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

  testWidgets('Porcelain centres the balance and both label groups', (t) async {
    await _show(t);
    final axis = t.getCenter(find.byKey(_panel)).dx;
    for (final (left, right) in [
      ('Total portfolio', 'USD'),
      ('Balance change', '+30.00%'),
    ]) {
      final first = t.getRect(find.text(left));
      final last = t.getRect(find.text(right));
      expect(first.center.dy, closeTo(last.center.dy, 2));
      // The pill on the right includes a few points of horizontal padding.
      expect((first.left + last.right) / 2, closeTo(axis, 6));
    }
    final total = find.text(r'$130.00');
    expect(t.getCenter(total).dx, closeTo(axis, 1));
    expect(
      t.widget<Text>(total).style!.color!.computeLuminance(),
      lessThan(.1),
    );
    expect(t.getCenter(find.text('30D')).dx, closeTo(axis, 1));
  });

  testWidgets('Blue ridges stop on both sides of a missing close', (t) async {
    await _show(t, gap: true);
    final panel = t.renderObject<RenderRepaintBoundary>(find.byKey(_panel));
    final chart = t
        .getRect(find.bySemanticsLabel('Portfolio value, last 30 days'))
        .shift(-t.getTopLeft(find.byKey(_panel)));
    final pixels = (await t.runAsync(() async {
      final frame = await panel.toImage(pixelRatio: 2);
      try {
        return (await frame.toByteData())!.buffer.asUint8List();
      } finally {
        frame.dispose();
      }
    }))!;
    final stride = (panel.size.width * 2).ceil();
    // Count distinct blue bands, ignoring pale dashed grid lines. The total
    // number can vary slightly with subpixel placement on the test renderer.
    int bands(double fraction) {
      final x = ((chart.left + chart.width * fraction) * 2).round();
      var previous = false, count = 0;
      for (var y = (chart.top * 2).ceil(); y < chart.bottom * 2; y++) {
        final offset = 4 * (y * stride + x);
        final blue = pixels[offset + 2] - pixels[offset] > 55;
        if (blue && !previous) count++;
        previous = blue;
      }
      return count;
    }

    expect(bands(.4), greaterThanOrEqualTo(2));
    expect(bands(.5), 0);
    expect(bands(.85), greaterThanOrEqualTo(4));
    expect(find.text('Balance change'), findsNothing);
  });

  testWidgets('Large text preserves chart adjustment and selected range', (
    t,
  ) async {
    await _show(t, width: 284, scale: 2.2);
    for (final days in [30, 7, 90]) {
      final control = find.text('${days}D');
      await t.ensureVisible(control);
      await t.pumpAndSettle();
      await t.tap(control);
      await t.pumpAndSettle();
      expect(
        t.getSemantics(control),
        isSemantics(isSelected: true, isButton: true),
      );
      final chart = find.semantics.byLabel('Portfolio value, last $days days');
      t.semantics.decrease(chart);
      await t.pumpAndSettle();
      expect(find.text('25 Dec · UTC close'), findsOneWidget);
      expect(find.text(r'$129.00'), findsOneWidget);
      t.semantics.increase(chart);
      await t.pumpAndSettle();
      expect(find.text('Total portfolio'), findsOneWidget);
      expect(find.text(r'$130.00'), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });
}
