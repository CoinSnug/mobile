import 'dart:async';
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
        child: app.BitcoinApp(connect: () => service, launchReady: launchReady),
      ),
    );
    await t.pump();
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
  final emblem = find.byKey(const ValueKey('nest-emblem'));
  final name = find.byKey(const ValueKey('nest-name'));
  for (final empty in [true, false]) {
    testWidgets('Launch settles into one Nest signature, wallet empty $empty', (
      t,
    ) async {
      final f = MotionFixture();
      await f.start(t, empty: empty);
      expect(f.calls, ['checkStorage', 'statusBTC']);
      expect(t.getCenter(mark), const Offset(196.5, 426));
      final button = find.text(empty ? 'Create wallet' : 'Unlock wallet');
      expect(button.hitTestable(), findsNothing);
      await t.pump(const Duration(milliseconds: 580));
      expect(mark, findsNothing);
      expect(t.getCenter(emblem).dy, inExclusiveRange(269.0, 426.0));
      expect(t.getCenter(name).dy, inExclusiveRange(401.0, 426.0));
      await t.pump(const Duration(milliseconds: 390));
      expect(t.getCenter(emblem).dy, closeTo(269, .1));
      expect(t.getCenter(emblem).dx, closeTo(196.5, .1));
      expect(button.hitTestable(), findsNothing);
      await t.pumpAndSettle();
      expect(mark, findsNothing);
      expect(button.hitTestable(), findsOneWidget);
      expect(f.cues, isEmpty);
      expect(f.service.events, isEmpty);
      expect(t.getCenter(name).dx, closeTo(196.5, .1));
      expect(t.getCenter(name).dy, closeTo(401, .1));
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.image(wordmark),
        ),
        findsNothing,
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(t.getCenter(mark), const Offset(196.5, 426));
      expect(button.hitTestable(), findsNothing);
      await t.pumpAndSettle();
      expect(button.hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }
  testWidgets(
    'A slow check never invents wallet buttons and switcher restarts launch',
    (t) async {
      final check = Completer<String>();
      final f = MotionFixture();
      await f.start(t, check: check.future);
      await t.pump(const Duration(milliseconds: 330));
      final position = t.getCenter(emblem);
      expect(mark, findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(t.getCenter(mark), const Offset(196.5, 426));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(t.getCenter(mark), const Offset(196.5, 426));
      await t.pump(const Duration(milliseconds: 330));
      expect(t.getCenter(emblem).dx, closeTo(position.dx, .01));
      expect(t.getCenter(emblem).dy, closeTo(position.dy, .01));
      await t.pump(const Duration(seconds: 2));
      expect(find.text('Unlock wallet'), findsNothing);
      expect(find.text('Create wallet'), findsNothing);
      check.complete('stored');
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(f.cues, isEmpty);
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
        expect(mark, findsNothing);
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
      final y = t.getTopLeft(find.text('Send')).dy;
      await t.pump(const Duration(milliseconds: 260));
      expect(t.getTopLeft(find.text('Send')).dy, lessThan(y));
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
