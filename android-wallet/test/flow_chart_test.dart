import 'package:coinsnug_btc/flow_chart.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _payments = <int, int>{
  21: 750000,
  16: 1900000,
  12: -120000,
  8: -130000,
  4: 250000,
};

Widget _scene(
  GlobalKey key, {
  Map<int, int> daily = _payments,
  int day = 22,
  double scale = 1,
  double width = 393,
  bool reduced = false,
  DateTime? month,
  VoidCallback? tap,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduced,
          textScaler: TextScaler.linear(scale),
        ),
        child: RepaintBoundary(
          key: key,
          child: SizedBox(
            width: width,
            child: FlowChart(
              month: month ?? DateTime(2026, 12),
              lastDay: day,
              daily: daily,
              onTap: tap ?? () {},
            ),
          ),
        ),
      ),
    ),
  ),
);

// Sample the real vector layer, with no pixel files or live wallet data.
Future<Uint8List> _frame(WidgetTester t, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      return (await image.toByteData())!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }))!;
}

void _gold(Uint8List pixels, int width, int x, int y) {
  final offset = 4 * ((2 * y) * (2 * width) + 2 * x);
  expect(pixels.sublist(offset, offset + 4), [255, 182, 64, 255]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(
    () => (FontLoader(
      'DMSans',
    )..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))).load(),
  );

  testWidgets(
    'Flow plots cumulative signed changes in local day order without replay',
    (t) async {
      final key = GlobalKey();
      await t.pumpWidget(_scene(key));
      expect(t.getSize(find.byType(FlowChart)), const Size(393, 96));
      final start = await _frame(t, key);
      _gold(start, 393, 375, 21);
      await t.pump(const Duration(milliseconds: 345));
      final middle = await _frame(t, key);
      expect(middle, isNot(orderedEquals(start)));
      await t.pumpAndSettle();
      final settled = await _frame(t, key);
      expect(settled, orderedEquals(start));
      // Equivalent history in a different order, plus observations outside
      // the requested interval, draws the very same curve.
      await t.pumpWidget(
        _scene(
          key,
          daily: {
            ...Map.fromEntries(_payments.entries.toList().reversed),
            23: 10000000,
            0: -600000,
          },
        ),
      );
      await t.pump(const Duration(milliseconds: 345));
      expect(await _frame(t, key), orderedEquals(settled));
      expect(t.hasRunningAnimations, isFalse);
      // From 100 sat down by 25 sat ends at 75% of the range above zero.
      await t.pumpWidget(_scene(key, daily: {2: 100, 9: -25}));
      _gold(await _frame(t, key), 393, 375, 34);
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'Flow stays static under Reduce Motion and the entire chart opens the values',
    (t) async {
      final key = GlobalKey();
      var taps = 0;
      await t.pumpWidget(_scene(key, reduced: true, tap: () => taps++));
      final region = find.bySemanticsLabel(
        'Cumulative wallet changes, December 2026',
      );
      expect(region, findsOneWidget);
      final chart = find.byType(FlowChart);
      final start = await _frame(t, key);
      await t.pump(const Duration(milliseconds: 345));
      expect(await _frame(t, key), orderedEquals(start));
      expect(t.hasRunningAnimations, isFalse);
      await t.tapAt(t.getTopLeft(chart) + const Offset(4, 5));
      await t.tapAt(t.getBottomRight(chart) - const Offset(5, 5));
      expect(taps, 2);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    },
  );

  testWidgets(
    'Single days, flat months, leap days and losses fit a small display at 200%',
    (t) async {
      final key = GlobalKey();
      for (final (end, changes, y) in <(int, Map<int, int>, int)>[
        (1, {}, 47),
        (1, {1: -1}, 73),
        (1, {1: 1}, 21),
        (8, {2: 0, 8: 0}, 47),
        (23, {1: 125, 4: -250}, 73),
        (31, {29: -1, 30: 25}, 73),
      ]) {
        await t.pumpWidget(
          _scene(
            key,
            day: end,
            month: DateTime(2028, 2),
            daily: changes,
            width: 320,
            scale: 2,
            reduced: true,
          ),
        );
        expect(t.getSize(find.byType(FlowChart)).height, greaterThan(96));
        _gold(await _frame(t, key), 320, 302, y);
        expect(t.takeException(), isNull);
      }
    },
  );
}
