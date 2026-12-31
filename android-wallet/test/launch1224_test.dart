import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show nativeLock, foreground, background;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final unlock = find.text('Unlock wallet');

  testWidgets(
    'Silk Wave keeps all interactions disabled up to the gate at 120 Hz',
    (t) async {
      final fixture = MotionFixture();
      await fixture.start(t);
      await t.pump();
      const interval = 8333;
      for (var i = 1; i <= 140; i++) {
        await t.pump(const Duration(microseconds: interval));
        expect(unlock.hitTestable(), findsNothing, reason: 'unlock frame $i');
        expect(
          find.text('Wallet options').hitTestable(),
          findsNothing,
          reason: 'options frame $i',
        );
        expect(
          find.byTooltip('Privacy and support').hitTestable(),
          findsNothing,
        );
        fixture.entry(t, progress: i * interval / 1700000);
      }
      await t.pump(const Duration(microseconds: 1170000 - 140 * interval));
      expect(unlock.hitTestable(), findsOneWidget);
      expect(find.text('Wallet options').hitTestable(), findsOneWidget);
      expect(fixture.calls, ['checkStorage', 'statusBTC']);
      await t.pumpAndSettle();
      fixture.entry(t, progress: 1);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  for (final empty in [false, true]) {
    testWidgets(
      'Slow status resolution starts the correct launch from frame zero, empty $empty',
      (t) async {
        final result = Completer<String>();
        final f = MotionFixture();
        await f.start(t, check: result.future);
        f.covered(t);
        await t.pump(const Duration(milliseconds: 110));
        f.covered(t);
        await t.pump(const Duration(seconds: 2));
        f.covered(t);
        result.complete(empty ? 'empty' : 'stored');
        await t.pump();
        await t.pump();
        f.entry(t, empty: empty, progress: 0);
        await t.pump(const Duration(milliseconds: 850));
        f.entry(t, empty: empty, progress: 850 / (empty ? 1800 : 1700));
        final action = find.text(empty ? 'Create wallet' : 'Unlock wallet');
        expect(action.hitTestable(), findsNothing);
        expect(
          find.text(empty ? 'Unlock wallet' : 'Create wallet'),
          findsNothing,
        );
        await t.pump(const Duration(milliseconds: 319));
        expect(action.hitTestable(), findsNothing);
        await t.pump(const Duration(milliseconds: 2));
        expect(action.hitTestable(), findsOneWidget);
        await t.pumpAndSettle();
        f.entry(t, empty: empty, progress: 1);
        expect(f.service.events, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'An inactive frame interrupts Silk Wave and a genuine return starts it again',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pump();
      await t.pump(const Duration(milliseconds: 590));
      f.entry(t, progress: 590 / 1700);
      final change = t.binding.handleAppLifecycleStateChanged;
      change(AppLifecycleState.inactive);
      await t.pump();
      f.covered(t);
      await t.pump(const Duration(seconds: 4));
      f.covered(t);
      change(AppLifecycleState.resumed);
      await t.pump();
      await t.pump();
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
    'The first inactive frame and a second rapid background use the cover',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await f.unlock(t);
      await t.pumpAndSettle();
      final change = t.binding.handleAppLifecycleStateChanged;
      change(AppLifecycleState.inactive);
      await t.pump();
      f.covered(t);
      expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
      change(AppLifecycleState.hidden);
      change(AppLifecycleState.paused);
      foreground(t);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 850));
      f.entry(t, progress: .5);
      await nativeLock(t, 'showLock');
      f.entry(t, progress: .5);
      background(t);
      await t.pump();
      f.covered(t);
      foreground(t);
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 599));
      f.entry(t, progress: 599 / 1700);
      expect(unlock.hitTestable(), findsNothing);
      await t.pumpAndSettle();
      expect(unlock.hitTestable(), findsOneWidget);
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
