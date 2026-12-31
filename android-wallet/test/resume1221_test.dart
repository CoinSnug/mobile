import 'dart:async';

import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

const mark = ValueKey('launch-wordmark');
const centre = Offset(196.5, 426);

Future<void> nativeLock(WidgetTester t, String method) async {
  const codec = StandardMethodCodec();
  final reply = Completer<Object?>();
  unawaited(
    t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'com.coinsnug.bitcoin/lifecycle',
      codec.encodeMethodCall(MethodCall(method)),
      (data) => reply.complete(codec.decodeEnvelope(data!)),
    ),
  );
  await t.pump();
  expect(await reply.future, true);
}

void background(WidgetTester t) {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]) {
    t.binding.handleAppLifecycleStateChanged(s);
  }
}

void foreground(WidgetTester t) {
  for (final s in [
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    t.binding.handleAppLifecycleStateChanged(s);
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final logo = find.byKey(mark);
  for (final empty in [true, false]) {
    testWidgets(
      'Each genuine Android return uses one full startup, empty $empty',
      (t) async {
        final f = MotionFixture();
        await f.start(t, empty: empty);
        await t.pumpAndSettle();
        final button = find.text(empty ? 'Create wallet' : 'Unlock wallet');
        final settled = t.getCenter(button);
        final other = find.text(empty ? 'Restore wallet' : 'Wallet options');
        for (final early in [true, false]) {
          background(t);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          if (early) {
            await nativeLock(t, 'showLock');
            expect(t.getCenter(logo), centre);
            await t.pump(const Duration(seconds: 3));
            expect(t.getCenter(logo), centre);
          }
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pump();
          expect(t.getCenter(logo), centre);
          expect(button.hitTestable(), findsNothing);
          await t.pump();
          final half = empty ? 900 : 850;
          await t.pump(Duration(milliseconds: half));
          f.entry(t, empty: empty, progress: .5);
          if (empty) f.infinityCoin(t, const Offset(187.10, 383.51));
          final midway = t.getCenter(button);
          await nativeLock(t, 'showLock');
          f.entry(t, empty: empty, progress: .5);
          expect(t.getCenter(button), midway);
          // Match the complete cold-open timeline, including the gate for
          // touch, focus and semantics. The earlier short return is gone.
          var previous = half;
          for (final ms in [1169, 1170, 1699, 1700, if (empty) 1800]) {
            await t.pump(Duration(milliseconds: ms - previous));
            previous = ms;
            f.entry(t, empty: empty, progress: ms / (empty ? 1800 : 1700));
            final expected = ms < 1170 ? findsNothing : findsOneWidget;
            expect(button.hitTestable(), expected);
            expect(other.hitTestable(), expected);
            expect(
              find.byTooltip('Privacy and support').hitTestable(),
              expected,
            );
          }
          expect(t.getCenter(button), settled);
          if (!empty) {
            final quiet = find.byKey(const ValueKey('button-quiet'));
            expect(t.getCenter(quiet).dx, closeTo(centre.dx, .1));
            expect(t.getCenter(button).dx, closeTo(t.getCenter(quiet).dx, .1));
          }
        }
        expect(f.calls.where((c) => c == 'statusBTC'), hasLength(3));
        expect(f.service.events, isEmpty);
        expect(f.cues, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets(
    'Background from Send discards the session before the public animation',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await f.unlock(t);
      await t.pumpAndSettle();
      await t.tap(find.text('Send'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'discard-this-draft');
      final events = f.cues.length;
      background(t);
      foreground(t);
      await t.pump();
      expect(t.getCenter(logo), centre);
      expect(find.byType(EditableText, skipOffstage: false), findsNothing);
      expect(
        find.text('discard-this-draft', skipOffstage: false),
        findsNothing,
      );
      expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
      await t.pump();
      await t.pump(const Duration(milliseconds: 590));
      f.entry(t, progress: 590 / 1700);
      expect(find.text('Unlock wallet').hitTestable(), findsNothing);
      background(t);
      foreground(t);
      await t.pump();
      expect(t.getCenter(logo), centre);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(f.calls.where((c) => c == 'openBTC'), hasLength(1));
      expect(f.service.events, ['read']);
      expect(f.cues, hasLength(events));
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Quick switcher return clears the wallet and replays exactly once',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await f.unlock(t);
      await t.pumpAndSettle();
      expect(find.text('0.002 BTC'), findsOneWidget);
      final change = t.binding.handleAppLifecycleStateChanged;
      for (final wait in [Duration.zero, const Duration(seconds: 5)]) {
        change(AppLifecycleState.inactive);
        await t.pump();
        expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
        expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
        await t.pump(wait);
        expect(t.getCenter(logo), centre);
        change(AppLifecycleState.resumed);
        await t.pump();
        expect(t.getCenter(logo), centre);
        expect(find.text('Unlock wallet').hitTestable(), findsNothing);
        await t.pump();
        await t.pump(const Duration(milliseconds: 850));
        f.entry(t, progress: .5);
        change(AppLifecycleState.resumed);
        await nativeLock(t, 'showLock');
        f.entry(t, progress: .5);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      }
      expect(f.calls.where((c) => c == 'openBTC'), hasLength(1));
      expect(f.calls.where((c) => c == 'statusBTC'), hasLength(3));
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  for (final system in [true, false]) {
    testWidgets('Skip the return flight with Reduce Motion, system $system', (
      t,
    ) async {
      final f = MotionFixture();
      await f.start(t, systemQuiet: system, savedQuiet: !system);
      await t.pumpAndSettle();
      background(t);
      foreground(t);
      await t.pump();
      expect(logo, findsNothing);
      await t.pump();
      f.entry(t, progress: 1);
      final unlock = find.text('Unlock wallet');
      final stationary = t.getRect(unlock);
      expect(unlock.hitTestable(), findsOneWidget);
      await t.pump(const Duration(milliseconds: 450));
      expect(logo, findsNothing);
      await t.pump();
      f.entry(t, progress: 1);
      expect(t.getRect(unlock), stationary);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(logo, findsNothing);
      await t.pump();
      f.entry(t, progress: 1);
      expect(t.getRect(unlock), stationary);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }

  testWidgets(
    'An inactive-only return restarts Silk Wave, a recording lock alone does not',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(t.getCenter(logo), centre);
      await t.pump();
      await t.pump(const Duration(milliseconds: 850));
      f.entry(t, progress: .5);
      await t.pumpAndSettle();
      await nativeLock(t, 'lockForCapture');
      await nativeLock(t, 'showLock');
      expect(logo, findsNothing);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
