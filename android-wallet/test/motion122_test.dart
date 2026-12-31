import 'dart:async';

import 'package:coinsnug_btc/choice_art.dart';
import 'package:coinsnug_btc/fiat.dart' show FiatSource;
import 'package:coinsnug_btc/price_week.dart' show WeekSource;
import 'package:coinsnug_btc/entry_screen.dart' show EntryScreen;
import 'package:coinsnug_btc/halo.dart' show HaloExit;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/motion.dart';

import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

class MotionFixture {
  final service = Offline();
  final cues = <String>[];
  final calls = <String>[];
  final key = GlobalKey();

  Future<void> start(
    WidgetTester t, {
    FiatSource Function()? prices,
    WeekSource Function()? weeks,
    bool checkUpdates = false,
    bool systemQuiet = false,
    bool savedQuiet = false,
    bool empty = false,
    Future<String>? check,
    Future<void>? launchReady,
  }) async {
    final bus = t.binding.defaultBinaryMessenger;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    const insets = FakeViewPadding(top: 118, bottom: 68);
    t.view
      ..devicePixelRatio = 2
      ..physicalSize = const Size(786, 1704)
      ..padding = insets
      ..viewPadding = insets;
    addTearDown(t.view.reset);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        FakeAccessibilityFeatures(disableAnimations: systemQuiet);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/motion'),
      (c) async {
        expectSync(c.method, 'reduceMotion');
        expectSync(c.arguments, isNull);
        return savedQuiet;
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async {
        calls.add(c.method);
        return switch (c.method) {
          'checkStorage' => 'btc-mainnet-v1',
          'preferences' => savedQuiet ? 4 : 0,
          'setPreferences' || 'writeBalance' => true,
          'readFolio' => [0, 0, 0],
          'readBalance' => null,
          'pending' => '',
          _ => throw StateError(c.method),
        };
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        calls.add(c.method);
        if (c.method == 'statusBTC')
          return check ?? (empty ? 'empty' : 'stored');
        expectSync(c.method, 'openBTC');
        return [c.method, c.arguments, vector.fixture()];
      },
    );
    bus.setMockMethodCallHandler(SystemChannels.platform, (c) async {
      if (c.method == 'HapticFeedback.vibrate') cues.add(c.arguments as String);
      return null;
    });
    await t.pumpWidget(
      RepaintBoundary(
        key: key,
        child: app.BitcoinApp(
          connect: () => service,
          prices: prices,
          weeks: weeks,
          checkUpdates: checkUpdates,
          launchReady: launchReady,
        ),
      ),
    );
    await t.pump();
  }

  // Test the real entry illustration and its linear clock. A hidden widget
  // from a different wallet state must never satisfy these assertions.
  void entry(
    WidgetTester t, {
    bool empty = false,
    bool tucking = false,
    required double progress,
  }) {
    if (progress == 0 && !tucking) {
      covered(t);
      return;
    }
    final expected = empty ? 'choice' : 'quiet';
    for (final state in ['choice', 'quiet', 'welcome']) {
      expect(
        find.byKey(ValueKey('entry-$state'), skipOffstage: false),
        state == expected ? findsOneWidget : findsNothing,
      );
    }
    expect(find.text('Welcome', skipOffstage: false), findsNothing);
    final screen = t.widget<EntryScreen>(find.byType(EntryScreen));
    expect(screen.departing, tucking ? HaloExit.seal : null);
    final wave = !empty && !tucking;
    final illustration = empty
        ? 'setup-infinity'
        : tucking
        ? 'tuck'
        : 'silk-wave';
    final target = find.byKey(ValueKey(illustration));
    expect(target, findsOneWidget);
    // The native-matched wordmark fades over the very start of Silk Wave.
    expect(
      find.byKey(const ValueKey('launch-wordmark')),
      wave && progress * 1700 < 145 ? findsOneWidget : findsNothing,
    );
    expect(find.byType(ChoiceArt, skipOffstage: false), findsOneWidget);
    final art = t.widget<ChoiceArt>(target);
    expect(art.locked, !empty);
    expect(art.silkWave, wave);
    expect(art.progress, closeTo(progress, .0001));
    expect(
      find.byKey(const ValueKey('infinity-mist')),
      empty && progress * 1800 < 1750 ? findsOneWidget : findsNothing,
    );
    if (!empty || progress == 1) {
      expect(find.byKey(const ValueKey('infinity-symbols')), findsNothing);
    }
    expect(
      find.byKey(const ValueKey('setup-infinity-coin'), skipOffstage: false),
      empty ? findsOneWidget : findsNothing,
    );
    expect(
      find.byKey(const ValueKey('button-quiet')),
      empty ? findsNothing : findsOneWidget,
    );
    expect(find.text('locked'), empty ? findsNothing : findsOneWidget);
  }

  // Coordinates are in the original 393 × 852 illustration, independent of
  // safe areas or any translation applied to the whole page on Back.
  void infinityCoin(WidgetTester t, Offset expected, {bool reverse = false}) {
    final coin = t.widget<Positioned>(
      find.byKey(const ValueKey('setup-infinity-coin')),
    );
    expect(coin.left! + coin.width! / 2, closeTo(expected.dx, .1));
    expect(coin.top! + coin.height! / 2, closeTo(expected.dy, .1));
    final artwork = find.descendant(
      of: find.byType(ChoiceArt),
      matching: find.byType(Image),
    );
    const back = AssetImage('assets/entry/choice-setup-back.png');
    const front = AssetImage('assets/entry/choice-setup-front.png');
    const seal = AssetImage('assets/entry/choice-coin.png');
    expect(
      t.widgetList<Image>(artwork).map((w) => w.image),
      orderedEquals([
        back,
        front,
        if (reverse) ...[
          const AssetImage('assets/entry/choice-mark.png'),
          const AssetImage('assets/entry/period.png'),
        ] else
          seal,
      ]),
    );
  }

  void covered(WidgetTester t) {
    expect(
      t.getCenter(find.byKey(const ValueKey('launch-wordmark'))),
      const Offset(196.5, 426),
    );
    expect(find.byType(ChoiceArt), findsNothing);
    expect(find.text('Welcome', skipOffstage: false), findsNothing);
    for (final action in [
      'Create wallet',
      'Restore wallet',
      'Unlock wallet',
      'Wallet options',
      'Delete wallet',
    ]) {
      expect(find.text(action), findsNothing);
    }
    expect(find.byTooltip('Privacy and support').hitTestable(), findsNothing);
  }

  Future<void> unlock(WidgetTester t) async {
    await t.tap(find.text('Unlock wallet'));
    for (int i = 0; i < 200 && find.text('Send').evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    expect(find.text('Send'), findsOneWidget);
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final mark = find.byKey(const ValueKey('launch-wordmark'));
  for (final empty in [true, false]) {
    testWidgets(
      'Cold launch uses the selected animation duration, empty $empty',
      (t) async {
        final f = MotionFixture();
        await f.start(t, empty: empty);
        await t.pump();
        expect(f.calls, ['checkStorage', 'statusBTC']);
        final button = find.text(empty ? 'Create wallet' : 'Unlock wallet');
        final other = find.text(empty ? 'Unlock wallet' : 'Create wallet');
        int previous = 0;
        for (final ms in [
          0,
          75,
          146,
          580,
          970,
          1169,
          1171,
          1699,
          1700,
          if (empty) ...[1799, 1800],
        ]) {
          await t.pump(Duration(milliseconds: ms - previous));
          previous = ms;
          f.entry(t, empty: empty, progress: ms / (empty ? 1800 : 1700));
          expect(other, findsNothing);
          expect(
            button.hitTestable(),
            ms < 1170 ? findsNothing : findsOneWidget,
          );
        }
        await t.pumpAndSettle();
        expect(f.cues, isEmpty);
        expect(f.service.events, isEmpty);
        expect(
          find.descendant(
            of: find.byType(AppBar),
            matching: find.image(wordmark),
          ),
          findsNothing,
        );
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        f.covered(t);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pump();
        await t.pump();
        expect(button.hitTestable(), findsNothing);
        await t.pumpAndSettle();
        f.entry(t, empty: empty, progress: 1);
        expect(button.hitTestable(), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
  testWidgets(
    'A slow storage check and a switcher return never expose the wrong state',
    (t) async {
      final check = Completer<String>();
      final f = MotionFixture();
      await f.start(t, check: check.future);
      await t.pump(const Duration(milliseconds: 330));
      f.covered(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      f.covered(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      f.covered(t);
      await t.pump(const Duration(seconds: 2));
      f.covered(t);
      check.complete('stored');
      await t.pumpAndSettle();
      f.entry(t, progress: 1);
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      expect(find.text('Create wallet'), findsNothing);
      expect(f.cues, isEmpty);
      expect(f.calls, isNot(contains('openBTC')));
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  for (final system in [true, false]) {
    testWidgets(
      'Reduce Motion skips the launch and custom feedback, system setting $system',
      (t) async {
        final f = MotionFixture();
        await f.start(t, systemQuiet: system, savedQuiet: !system);
        await t.pump();
        f.entry(t, progress: 1);
        expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
        await t.pumpAndSettle();
        await f.unlock(t);
        await t.pumpAndSettle();
        await t.tap(find.text('Settings'));
        await t.pump();
        expect(
          t.widget<ScreenEntrance>(find.byType(ScreenEntrance)).kind,
          Arrival.instant,
        );
        expect(f.cues, isEmpty);
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
  testWidgets(
    'Unlock and tab haptics are explicit, lock erases the arriving page in one frame',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await f.unlock(t);
      await t.pump();
      expect(f.cues, ['HapticFeedbackType.successNotification']);
      // Gold trail draws first. Send starts at 295 ms and travels up
      // and to the right before Receive joins it at 378 ms.
      final send = find.text('Send');
      final origin = t.getTopLeft(send);
      await t.pump(const Duration(milliseconds: 260));
      expect(t.getTopLeft(send), origin);
      expect(send.hitTestable(), findsNothing);
      await t.pump(const Duration(milliseconds: 90));
      final moving = t.getTopLeft(send);
      expect(moving.dy, lessThan(origin.dy));
      expect(moving.dx, greaterThan(origin.dx));
      expect(send.hitTestable(), findsOneWidget);
      expect(find.text('Receive').hitTestable(), findsNothing);
      await t.pumpAndSettle();
      await t.tap(find.text('Wallet'));
      await t.pumpAndSettle();
      expect(f.cues, hasLength(1));
      await t.tap(find.text('Activity'));
      await t.pump();
      expect(f.cues.last, 'HapticFeedbackType.selectionClick');
      expect(find.text('Send', skipOffstage: false), findsNothing);
      await t.pump(const Duration(milliseconds: 80));
      await t.tap(find.byTooltip('Lock'));
      await t.pump();
      expect(find.text('Received', skipOffstage: false), findsNothing);
      expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
      expect(mark, findsNothing);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(f.cues, hasLength(3));
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
  testWidgets(
    'Android back respects the left edge, cancellation and the payment draft',
    (t) async {
      final f = MotionFixture();
      await f.start(t);
      await t.pumpAndSettle();
      await f.unlock(t);
      await t.pumpAndSettle();
      await t.tap(find.text('Send'));
      await t.pump();
      expect(f.cues.last, 'HapticFeedbackType.lightImpact');
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, vector.b);
      await t.pumpAndSettle();
      final gestures = f.cues.length;
      await t.dragFrom(const Offset(120, 400), const Offset(210, 0));
      await t.pumpAndSettle();
      expect(find.text(vector.b), findsOneWidget);
      final g = await t.startGesture(const Offset(4, 400));
      await g.moveBy(const Offset(68, 0));
      await t.pump();
      await g.cancel();
      await t.pumpAndSettle();
      expect(find.text(vector.b), findsOneWidget);
      expect(f.cues, hasLength(gestures));
      await t.dragFrom(const Offset(4, 400), const Offset(180, 0));
      await t.pumpAndSettle();
      expect(find.text('Send'), findsOneWidget);
      expect(find.text(vector.b, skipOffstage: false), findsNothing);
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
