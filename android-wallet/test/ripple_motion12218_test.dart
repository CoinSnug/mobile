import 'package:coinsnug_btc/motion.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const point = ValueKey('content');
  final body = find.byKey(point);
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  Widget screen(Arrival arrival, {VoidCallback? back, bool reduce = false}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(
            size: const Size(393, 852),
            disableAnimations: reduce,
          ),
          child: EdgeBack(
            key: ValueKey(arrival),
            onBack: back,
            stationary: arrival == Arrival.stationary,
            child: ScreenEntrance(
              kind: arrival,
              direction: 1,
              child: const ColoredBox(key: point, color: Colors.white),
            ),
          ),
        ),
      );

  testWidgets('Send settles on axis and a refresh cannot replay its arrival', (
    t,
  ) async {
    await t.pumpWidget(screen(Arrival.ripple));
    final start = t.getTopLeft(body);
    expect(start.dx, 0);
    expect(start.dy, greaterThan(0));
    await t.pump(const Duration(milliseconds: 90));
    expect(t.getTopLeft(body).dy, inExclusiveRange(0, start.dy));
    await t.pumpAndSettle();
    expect(t.getTopLeft(body), Offset.zero);
    await t.pumpWidget(screen(Arrival.ripple));
    expect(t.getTopLeft(body), Offset.zero);
    expect(t.binding.hasScheduledFrame, isFalse);
  }, variant: android);

  for (final route in [Arrival.ripple, Arrival.stationary]) {
    testWidgets('Interrupted long edge drags retain the draft on $route', (
      t,
    ) async {
      var returns = 0;
      await t.pumpWidget(screen(route, back: () => returns++));
      if (route == Arrival.stationary) expect(t.getTopLeft(body), Offset.zero);
      await t.pumpAndSettle();
      final finger = await t.startGesture(const Offset(9, 260));
      await finger.moveBy(const Offset(205, 0));
      await t.pump();
      if (route == Arrival.stationary) {
        expect(t.getTopLeft(body), Offset.zero);
      } else {
        expect(t.getTopLeft(body).dx, greaterThan(0));
      }
      await finger.cancel();
      await t.pumpAndSettle();
      expect(returns, 0);
      expect(t.getTopLeft(body), Offset.zero);
      await t.dragFrom(const Offset(9, 260), const Offset(205, 0));
      await t.pumpAndSettle();
      expect(returns, 1);
    }, variant: android);
  }

  testWidgets('Reduce Motion preserves android back without moving the page', (
    t,
  ) async {
    var returns = 0;
    await t.pumpWidget(
      screen(Arrival.ripple, reduce: true, back: () => returns++),
    );
    expect(t.getTopLeft(body), Offset.zero);
    final finger = await t.startGesture(const Offset(4, 240));
    await finger.moveBy(const Offset(205, 0));
    await t.pump();
    expect(t.getTopLeft(body), Offset.zero);
    await finger.up();
    await t.pumpAndSettle();
    expect(returns, 1);
  }, variant: android);
}
