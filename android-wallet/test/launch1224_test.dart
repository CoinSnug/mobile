import 'dart:async';

import 'package:coinsnug_btc/coin_art.dart';
import 'package:coinsnug_btc/motion.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show nativeLock, foreground, background;

class _PaintCounter extends CustomPainter {
  int count = 0;
  @override
  void paint(Canvas canvas, Size size) {
    ++count;
    canvas.drawColor(Colors.blue, BlendMode.src);
  }

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => true;
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final logo = find.byKey(const ValueKey('launch-wordmark'));
  final art = find.byType(WelcomeArt);
  final emblem = find.byKey(const ValueKey('nest-emblem'));
  final name = find.byKey(const ValueKey('nest-name'));
  void singleNest() {
    expect(logo, findsNothing);
    expect(art, findsOneWidget);
    expect(emblem, findsOneWidget);
    expect(name, findsOneWidget);
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.image(wordmark)),
      findsNothing,
    );
    expect(find.byTooltip('Privacy and support').hitTestable(), findsNothing);
  }

  void logoOnly() {
    expect(logo, findsOneWidget);
    expect(art, findsNothing);
    expect(emblem, findsNothing);
    expect(name, findsNothing);
    expect(find.byType(WelcomeArt, skipOffstage: false), findsOneWidget);
    expect(find.byTooltip('Privacy and support').hitTestable(), findsNothing);
  }

  testWidgets(
    'The Silk controls cannot paint a frame before their 870 ms entrance',
    (t) async {
      final clock = AnimationController(vsync: t, duration: Pace.launch);
      addTearDown(clock.dispose);
      final panel = _PaintCounter();
      await t.pumpWidget(
        MaterialApp(
          home: LaunchFrame(
            clock: clock,
            child: LaunchCard(
              clock: clock,
              child: CustomPaint(
                painter: panel,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      clock.forward();
      await t.pump();
      // The combined native mark hands off to the two pieces after 120 ms.
      // The independently moving emblem must not reveal the buttons early.
      for (var i = 1; i <= 104; i++) {
        await t.pump(const Duration(microseconds: 8333));
        expect(panel.count, 0, reason: 'painted at 120 Hz frame $i');
        expect(logo, i * 8333 < 120000 ? findsOneWidget : findsNothing);
      }
      await t.pump(const Duration(microseconds: 870000 - 104 * 8333));
      expect(panel.count, 0);
      await t.pump(const Duration(milliseconds: 100));
      expect(panel.count, greaterThan(0));
      expect(logo, findsNothing);
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  for (final empty in [false, true]) {
    testWidgets(
      'Late storage cannot restart Nest or enable actions early, empty $empty',
      (t) async {
        final result = Completer<String>();
        final f = MotionFixture();
        await f.start(t, check: result.future);
        logoOnly();
        await t.pump(const Duration(milliseconds: 110));
        logoOnly();
        await t.pump(const Duration(milliseconds: 670));
        singleNest();
        final before = t.getRect(emblem);
        final beforeName = t.getRect(name);
        expect(find.text('Create wallet'), findsNothing);
        expect(find.text('Unlock wallet'), findsNothing);
        result.complete(empty ? 'empty' : 'stored');
        await t.pump();
        singleNest();
        expect(t.getRect(emblem), before);
        expect(t.getRect(name), beforeName);
        await t.pump(const Duration(milliseconds: 60));
        singleNest();
        await t.pump(const Duration(milliseconds: 130));
        singleNest();
        expect(t.getCenter(emblem).dx, closeTo(196.5, .01));
        expect(t.getCenter(emblem).dy, closeTo(269, .01));
        await t.pump(const Duration(milliseconds: 120));
        singleNest();
        expect(t.getCenter(name).dx, closeTo(196.5, .01));
        expect(t.getCenter(name).dy, closeTo(401, .01));
        final action = find.text(empty ? 'Create wallet' : 'Unlock wallet');
        expect(action.hitTestable(), findsNothing);
        await t.pumpAndSettle();
        expect(action.hitTestable(), findsOneWidget);
        expect(f.service.events, isEmpty);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }

  testWidgets('An inactive frame during flight never jumps to the lock image', (
    t,
  ) async {
    final f = MotionFixture();
    await f.start(t);
    await t.pump(const Duration(milliseconds: 590));
    singleNest();
    final position = t.getCenter(emblem);
    final namePosition = t.getCenter(name);
    final change = t.binding.handleAppLifecycleStateChanged;
    change(AppLifecycleState.inactive);
    await t.pump();
    logoOnly();
    await t.pump(const Duration(seconds: 4));
    logoOnly();
    change(AppLifecycleState.resumed);
    await t.pump();
    logoOnly();
    await t.pump(const Duration(milliseconds: 590));
    singleNest();
    expect(t.getCenter(emblem).dx, closeTo(position.dx, .01));
    expect(t.getCenter(emblem).dy, closeTo(position.dy, .01));
    expect(t.getCenter(name).dy, closeTo(namePosition.dy, .01));
    await t.pump(const Duration(milliseconds: 228));
    singleNest();
    expect(t.getCenter(emblem).dy, lessThan(position.dy));
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  }, variant: android);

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
      logoOnly();
      expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
      change(AppLifecycleState.hidden);
      change(AppLifecycleState.paused);
      foreground(t);
      await t.pump();
      await t.pump(const Duration(milliseconds: 820));
      final inFlight = t.getCenter(emblem);
      await nativeLock(t, 'showLock');
      singleNest();
      expect(t.getCenter(emblem), inFlight);
      background(t);
      foreground(t);
      await t.pump();
      expect(t.getCenter(logo), const Offset(196.5, 426));
      await t.pump(const Duration(milliseconds: 960));
      singleNest();
      expect(find.text('Unlock wallet').hitTestable(), findsNothing);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      expect(f.service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
