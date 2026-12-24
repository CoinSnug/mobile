import 'dart:async';
import 'package:coinsnug_btc/coin_art.dart';
import 'package:coinsnug_btc/inlay.dart' show inlayMark;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final logo = find.byKey(const ValueKey('launch-wordmark'));
  final mark = find.byKey(const ValueKey('nest-emblem'));
  final name = find.byKey(const ValueKey('nest-name'));
  final ribbon = find.byKey(const ValueKey('nest-ribbon'));

  testWidgets(
    'Cold launch waits for artwork while checking storage independently',
    (t) async {
      final f = MotionFixture();
      final ready = Completer<void>();
      await f.start(t, launchReady: ready.future);
      await t.pump(const Duration(milliseconds: 350));
      expect(f.calls, ['checkStorage', 'statusBTC']);
      expect(t.getCenter(logo), const Offset(196.5, 426));
      ready.complete();
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(logo, findsOneWidget);
      expect(mark, findsNothing);
      await t.pump(const Duration(milliseconds: 1));
      expect(logo, findsNothing);
      expect(t.getCenter(mark).dx, closeTo(121.8, .05));
      expect(t.getCenter(mark).dy, closeTo(426, .01));
      expect(t.getCenter(name).dx, closeTo(219.15, .03));
      await t.pump(const Duration(milliseconds: 1429));
      expect(t.getCenter(name).dy, closeTo(401, .01));
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets('Nest positions, ribbon reveal and interaction match option B', (
    t,
  ) async {
    await MotionFixture().start(t, empty: true);
    var previous = 0;
    for (final ms in [
      250,
      500,
      750,
      1000,
      1040,
      1169,
      1171,
      1250,
      1300,
      1550,
    ]) {
      await t.pump(Duration(milliseconds: ms - previous));
      previous = ms;
      expect(logo, findsNothing);
      expect(mark, findsOneWidget);
      expect(name, findsOneWidget);
      final u = ((ms - 370) / 930).clamp(0.0, 1.0);
      final paper = t.widget<DecoratedBox>(ribbon).decoration as BoxDecoration;
      final opacity = paper.gradient?.colors.first.a ?? 0;
      expect(1 - opacity, closeTo(u * u * (3 - 2 * u), .0001));
      if (ms >= 1000) {
        expect(t.getCenter(mark).dx, closeTo(196.5, .001));
        expect(t.getCenter(mark).dy, closeTo(269, .001));
        expect(t.getSize(mark), const Size.square(227));
      }
      if (ms >= 1040) {
        expect(t.getCenter(name).dx, closeTo(196.5, .001));
        expect(t.getCenter(name).dy, closeTo(401, .001));
        expect(t.getSize(name).width, closeTo(151, .001));
      }
      expect(
        find.text('Create wallet').hitTestable(),
        ms < 1170 ? findsNothing : findsOneWidget,
      );
    }
    expect(find.bySemanticsLabel('CoinSnug'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final hz in [60, 120]) {
    testWidgets('Nest paint continuity at $hz Hz, including 40% of launch', (
      t,
    ) async {
      await MotionFixture().start(t);
      final texture = find.image(inlayMark, skipOffstage: false);
      final initial = t.element(texture);
      final step = (1000000 / hz).round();
      Rect? last;
      Offset? previousStep;
      double? previousGrowth;
      for (var us = step; us <= 1080000; us += step) {
        await t.pump(Duration(microseconds: step));
        // Never mount a replacement emblem or relayout the logo on a tick.
        expect(t.element(texture), same(initial));
        if (us <= 120000) continue;
        expect(t.getSize(mark), const Size.square(227));
        expect(t.getSize(name).width, closeTo(151, .001));
        final current = t.getRect(mark);
        expect(current.width, closeTo(current.height, .0001));
        if (last != null) {
          final delta = current.center - last.center;
          final growth = current.width - last.width;
          expect(growth, greaterThanOrEqualTo(-.0001));
          expect(delta.dy, lessThanOrEqualTo(.0001));
          if (previousStep != null) {
            // Bound the change in velocity on successive vsyncs. This also
            // catches a one-frame stall followed by a catch-up jump.
            final factor = (60 / hz) * (60 / hz);
            expect((delta - previousStep).distance, lessThan(.60 * factor));
            expect((growth - previousGrowth!).abs(), lessThan(.63 * factor));
          }
          if (us >= 520000 && us <= 720000) {
            expect(delta.distance, greaterThan(3.7 * 60 / hz));
            expect(growth, greaterThan(5 * 60 / hz));
          }
          previousStep = delta;
          previousGrowth = growth;
        }
        last = current;
      }
      await t.pumpAndSettle();
      expect(t.getCenter(mark), const Offset(196.5, 269));
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }

  testWidgets('A quick switcher return waits for cold-launch assets once', (
    t,
  ) async {
    final ready = Completer<void>();
    await MotionFixture().start(t, launchReady: ready.future);
    final change = t.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    change(AppLifecycleState.resumed);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(logo, findsOneWidget);
    ready.complete();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 620));
    expect(t.getCenter(mark).dy, inExclusiveRange(269.0, 426.0));
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final quiet in [true, false]) {
    testWidgets(
      'Late artwork respects background state and reduced motion ($quiet)',
      (t) async {
        final ready = Completer<void>();
        await MotionFixture().start(
          t,
          savedQuiet: quiet,
          launchReady: ready.future,
        );
        if (!quiet) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await t.pump();
        }
        ready.complete();
        await t.pump();
        await t.pump(const Duration(seconds: 2));
        if (!quiet) {
          expect(logo, findsOneWidget);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pump();
          expect(logo, findsOneWidget);
          await t.pumpAndSettle();
        }
        expect(logo, findsNothing);
        expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
        expect(t.getSize(name).width, closeTo(151, .001));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  for (final w in [320.0, 430.0]) {
    testWidgets(
      'Nest scales uniformly on a $w point screen at double text size',
      (t) async {
        await MotionFixture().start(t);
        final small = w == 320;
        final padding = FakeViewPadding(
          top: small ? 40 : 118,
          bottom: small ? 0 : 68,
        );
        t.view
          ..physicalSize = Size(w * 2, small ? 1136 : 1864)
          ..padding = padding
          ..viewPadding = padding;
        t.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpAndSettle();
        final art = t.getRect(find.byType(WelcomeArt));
        final emblem = t.getRect(mark);
        final type = t.getRect(name);
        expect(emblem.center.dx, closeTo(w / 2, .01));
        expect(emblem.width, closeTo(emblem.height, .01));
        expect(
          emblem.center.dy,
          closeTo(art.top + art.height * 146 / 480.1506024, .01),
        );
        expect(
          type.center.dy,
          closeTo(art.top + art.height * 278 / 480.1506024, .01),
        );
        expect(emblem.width / type.width, closeTo(227 / 151, .001));
        expect(emblem.top, greaterThan(art.top));
        expect(type.bottom, lessThan(art.bottom));
        expect(find.bySemanticsLabel('CoinSnug'), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
}
