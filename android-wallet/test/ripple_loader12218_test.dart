import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget stage(Widget child, {bool active = true, bool reduce = false}) =>
      TickerMode(
        enabled: active,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(child: child),
          ),
        ),
      );

  testWidgets('Loader geometry and a single live label survive paused motion', (
    t,
  ) async {
    for (final size in <double>[17, 18, 21, 24, 28, 32, 36, 40]) {
      final mark = SnugLoader(size: size, label: 'Opening');
      final status = find.bySemanticsLabel('Opening');
      await t.pumpWidget(stage(mark));
      final bounds = t.getRect(find.byType(SnugLoader));
      expect(bounds.size, Size.square(size));
      await t.pump(const Duration(milliseconds: 159));
      expect(status, findsNothing);
      await t.pump(const Duration(milliseconds: 2));
      await t.pump(const Duration(milliseconds: 340));
      expect(status, findsOneWidget);
      expect(t.binding.hasScheduledFrame, isTrue);
      await t.pumpWidget(stage(mark, active: false));
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
      await t.pumpWidget(stage(mark, reduce: true));
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
      expect(status, findsOneWidget);
      await t.pumpWidget(stage(mark));
      expect(t.widget<Opacity>(find.byType(Opacity)).opacity, 1);
      expect(t.binding.hasScheduledFrame, isTrue);
      expect(t.getRect(find.byType(SnugLoader)), bounds);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
      expect(t.binding.hasScheduledFrame, isFalse);
    }
  });

  testWidgets(
    'First lookup makes one quiet pass and stays still through retries',
    (t) async {
      const pending = Material(
        child: SizedBox(width: 220, child: FirstLookup()),
      );
      for (final reduce in [true, false]) {
        await t.pumpWidget(stage(pending, reduce: reduce));
        final frame = t.getRect(find.byType(FirstLookup));
        await t.pump(const Duration(milliseconds: 281));
        await t.pump(const Duration(milliseconds: 430));
        expect(t.binding.hasScheduledFrame, !reduce);
        await t.pump(const Duration(seconds: 1));
        await t.pump();
        expect(t.binding.hasScheduledFrame, isFalse);
        await t.pumpWidget(stage(pending));
        await t.pump(const Duration(milliseconds: 420));
        expect(t.getRect(find.byType(FirstLookup)), frame);
        expect(t.binding.hasScheduledFrame, isFalse);
        expect(find.byType(Text), findsNothing);
        expect(find.byType(SnugLoader), findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
      }
    },
  );
}
