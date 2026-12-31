import 'dart:async';

import 'package:coinsnug_btc/choice_art.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final unlock = find.text('Unlock wallet');
  testWidgets(
    'Cold launch waits for artwork while checking storage independently',
    (t) async {
      final f = MotionFixture();
      final ready = Completer<void>();
      await f.start(t, launchReady: ready.future);
      await t.pump(const Duration(milliseconds: 350));
      expect(f.calls, ['checkStorage', 'statusBTC']);
      f.covered(t);
      ready.complete();
      await t.pump();
      await t.pump();
      f.entry(t, progress: 0);
      await t.pump(const Duration(milliseconds: 850));
      f.entry(t, progress: .5);
      expect(unlock.hitTestable(), findsNothing);
      await t.pump(const Duration(milliseconds: 850));
      f.entry(t, progress: 1);
      expect(unlock.hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Infinity flips once, resolves the title and enables both actions at 1170 ms',
    (t) async {
      final f = MotionFixture();
      await f.start(t, empty: true);
      await t.pump();
      int previous = 0;
      for (final ms in [
        0,
        250,
        370,
        500,
        750,
        1000,
        1040,
        1100,
        1169,
        1170,
        1250,
        1300,
        1550,
        1700,
        1751,
        1800,
      ]) {
        await t.pump(Duration(milliseconds: ms - previous));
        previous = ms;
        f.entry(t, empty: true, progress: ms / 1800);
        if (ms == 250) f.infinityCoin(t, const Offset(196.50, 338.90));
        if (ms == 370)
          f.infinityCoin(t, const Offset(196.50, 347.86), reverse: true);
        if (ms == 500) f.infinityCoin(t, const Offset(195.82, 358.87));
        if (ms == 750) f.infinityCoin(t, const Offset(190.58, 359.49));
        if (ms == 1040) f.infinityCoin(t, const Offset(185.16, 383.39));
        if (ms >= 1100) f.infinityCoin(t, const Offset(185, 381.5));
        expect(
          find.byKey(const ValueKey('infinity-symbols')),
          ms >= 1000 && ms < 1620 ? findsOneWidget : findsNothing,
        );
        if (ms == 1250 || ms == 1800) {
          expect(find.bySemanticsLabel('Set up your wallet.'), findsOneWidget);
        }
        for (final label in ['Create wallet', 'Restore wallet']) {
          expect(
            find.text(label).hitTestable(),
            ms < 1170 ? findsNothing : findsOneWidget,
          );
        }
        expect(unlock, findsNothing);
        expect(find.text('Wallet options'), findsNothing);
      }
      expect(f.calls, ['checkStorage', 'statusBTC']);
      expect(f.service.events, isEmpty);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  for (final hz in [60, 120]) {
    testWidgets(
      'Silk Wave uses a single continuous clock and illustration at $hz Hz',
      (t) async {
        final f = MotionFixture();
        await f.start(t);
        await t.pump();
        final wave = find.byKey(
          const ValueKey('silk-wave'),
          skipOffstage: false,
        );
        final initial = t.element(wave);
        final size = t.getSize(wave);
        final step = (1000000 / hz).round();
        Offset? last;
        for (var us = step; us <= 1700000; us += step) {
          await t.pump(Duration(microseconds: step));
          f.entry(t, progress: us / 1700000);
          expect(t.element(wave), same(initial));
          expect(t.getSize(wave), size);
          // The patterned card on the wave glides from the left edge to
          // the locked position without a discrete jump at either refresh rate.
          if (us >= 330000 && us <= 1140000) {
            final back = find.descendant(
              of: wave,
              matching: find.image(AssetImage(ChoiceArt.lockedAssets.first)),
            );
            final point = t.getCenter(back);
            if (last != null) {
              final distance = (point - last).distance;
              expect(distance, lessThan(8 * 60 / hz));
              if (us <= 940000) expect(point.dx, greaterThan(last.dx));
            }
            last = point;
          }
        }
        await t.pumpAndSettle();
        f.entry(t, progress: 1);
        final quiet = t.getCenter(find.byKey(const ValueKey('button-quiet')));
        expect(quiet.dx, closeTo(196.5, .1));
        expect(t.getCenter(unlock).dx, closeTo(quiet.dx, .1));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets('A quick switcher return waits for cold-launch assets once', (
    t,
  ) async {
    final ready = Completer<void>();
    final f = MotionFixture();
    await f.start(t, launchReady: ready.future);
    final change = t.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    change(AppLifecycleState.resumed);
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    f.covered(t);
    ready.complete();
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(unlock.hitTestable(), findsNothing);
    expect(find.byKey(const ValueKey('entry-quiet')), findsOneWidget);
    await t.pumpAndSettle();
    expect(unlock.hitTestable(), findsOneWidget);
    expect(f.calls.where((c) => c == 'statusBTC'), hasLength(2));
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

  for (final quiet in [true, false]) {
    testWidgets(
      'Late artwork respects background state and reduced motion ($quiet)',
      (t) async {
        final f = MotionFixture();
        final ready = Completer<void>();
        await f.start(t, savedQuiet: quiet, launchReady: ready.future);
        if (!quiet) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
          await t.pump();
        }
        ready.complete();
        await t.pump();
        await t.pump(const Duration(seconds: 2));
        if (!quiet) {
          f.covered(t);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pump();
          expect(unlock.hitTestable(), findsNothing);
          await t.pumpAndSettle();
        }
        expect(find.byKey(const ValueKey('entry-quiet')), findsOneWidget);
        expect(unlock.hitTestable(), findsOneWidget);
        expect(f.cues, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
  for (final w in [320.0, 430.0]) {
    testWidgets(
      'The fingerprint control remains centred and operable at $w points with double text',
      (t) async {
        final f = MotionFixture();
        await f.start(t);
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
        f.entry(t, progress: 1);
        expect(t.takeException(), isNull);
        for (final label in [unlock, find.text('Wallet options')]) {
          await t.ensureVisible(label);
          await t.pumpAndSettle();
          expect(label.hitTestable(), findsOneWidget);
          final rect = t.getRect(label);
          final control = t.getCenter(
            find.byKey(
              ValueKey(label == unlock ? 'button-quiet' : 'button-options'),
            ),
          );
          expect(control.dx, closeTo(w / 2, .1));
          if (label == unlock) expect(rect.center.dx, closeTo(control.dx, .1));
          expect(rect.left, greaterThan(0));
          expect(rect.right, lessThan(w));
        }
        expect(find.text('Delete wallet'), findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
}
