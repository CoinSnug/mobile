import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/tidal.dart';
import 'package:coinsnug_btc/gold_thread.dart';
import 'package:coinsnug_btc/main.dart' as wallet;
import 'package:coinsnug_btc/motion.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final strand = find.byKey(const ValueKey('gold-thread'));
  final mark = find.byKey(const ValueKey('gold-thread-wordmark'));
  final actions = find.text('Receive');

  Future<MotionFixture> open(WidgetTester t, {bool savedQuiet = false}) async {
    final fixture = MotionFixture();
    await fixture.start(t, savedQuiet: savedQuiet);
    await t.pumpAndSettle();
    await fixture.unlock(t);
    await t.pump();
    return fixture;
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }

  testWidgets(
    'Late dashboard controls cannot leave lock or alter a new wallet visit',
    (t) async {
      final fixture = await open(t);
      await t.pumpAndSettle();
      final nav = t.widget<NavigationBar>(find.byType(NavigationBar));
      final rows = t.widget<AssetRows>(find.byType(AssetRows));
      final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      final pull = t.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      void staleActions() {
        rows.onSelect!(Asset.bnb);
        panel.onToggle();
        pull.onStatusChange!(RefreshIndicatorStatus.armed);
        nav.onDestinationSelected!(nav.destinations.length - 1);
      }

      // Deliver a pending tap before Flutter has replaced the old tree.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      try {
        staleActions();
        await t.pump();
        expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
        expect(find.byType(AssetRows, skipOffstage: false), findsNothing);
      } finally {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
      await fixture.unlock(t);
      await t.pumpAndSettle();
      staleActions();
      await t.pump();
      final current = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(current.asset, Asset.btc);
      expect(current.concealed, isFalse);
      expect(actions.hitTestable(), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      await close(t);
    },
    variant: android,
  );

  testWidgets(
    'Confluence starts only after unlock and reveals Send before Receive',
    (t) async {
      await open(t);
      final water = find.byType(TidalBand);
      final band = t.widget<TidalBand>(water);
      expect(band.entrance, TidalEntrance.confluence);
      expect(
        band.clock,
        same(t.widget<GoldThread>(find.byType(GoldThread)).clock),
      );
      expect(
        t.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        Colors.white,
      );
      final before = t.getRect(water);
      await t.pump(const Duration(milliseconds: 350));
      expect(find.text('Send').hitTestable(), findsOneWidget);
      expect(actions.hitTestable(), findsNothing);
      await t.pump(const Duration(milliseconds: 160));
      expect(actions.hitTestable(), findsOneWidget);
      await t.pump(const Duration(milliseconds: 340));
      expect(strand, findsNothing);
      expect(find.byKey(const ValueKey('tidal-surface')), findsOneWidget);
      expect(t.getRect(water), before);
      await close(t);
    },
    variant: android,
  );

  testWidgets(
    'Unlock hands off one centred mark to the safe-area toolbar over 850 ms',
    (t) async {
      await open(t);
      expect(strand, findsOneWidget);
      expect(t.getCenter(mark), const Offset(196.5, 426));
      expect(t.getSize(mark), const Size(192, 42));
      expect(actions.hitTestable(), findsNothing);
      expect(find.byKey(const ValueKey('unlock-cover')), findsNothing);
      await t.pump(const Duration(milliseconds: 300));
      final mid = t.getCenter(mark);
      expect(mid.dy, inExclusiveRange(91, 426));
      expect(strand, findsOneWidget);
      await t.pump(const Duration(milliseconds: 330));
      expect(t.getCenter(mark).dy, closeTo(91, .01));
      final destination = find.descendant(
        of: find.byType(AppBar),
        matching: find.image(wordmark),
      );
      expect(t.getCenter(mark).dx, closeTo(t.getCenter(destination).dx, .1));
      await t.pump(const Duration(milliseconds: 219));
      expect(mark, findsNothing);
      expect(strand, findsOneWidget);
      await t.pump(const Duration(milliseconds: 1));
      expect(strand, findsNothing);
      expect(actions.hitTestable(), findsOneWidget);
      expect(t.getCenter(destination), const Offset(88, 91));
      await close(t);
    },
    variant: android,
  );

  for (final tab in ['Activity', 'Settings']) {
    testWidgets(
      'Returning from $tab keeps ordinary tab motion without Gold Thread',
      (t) async {
        await open(t);
        await t.pumpAndSettle();
        await t.tap(find.text(tab));
        await t.pumpAndSettle();
        await t.tap(find.text('Wallet'));
        await t.pump();
        expect(
          t.widget<ScreenEntrance>(find.byType(ScreenEntrance)).kind,
          Arrival.tab,
        );
        expect(strand, findsNothing);
        expect(mark, findsNothing);
        await t.pump(const Duration(milliseconds: 250));
        expect(strand, findsNothing);
        await t.pumpAndSettle();
        expect(actions.hitTestable(), findsOneWidget);
        await close(t);
      },
      variant: android,
    );
  }

  for (final screen in ['Send', 'Receive']) {
    for (final method in ['Back button', 'edge swipe', 'system back']) {
      testWidgets('$method from $screen uses the original dashboard fade', (
        t,
      ) async {
        await open(t);
        await t.pumpAndSettle();
        if (method == 'Back button') {
          // Returning via a tab first must not change the following Back.
          await t.tap(find.text('Activity'));
          await t.pumpAndSettle();
          await t.tap(find.text('Wallet'));
          await t.pumpAndSettle();
        }
        await t.tap(find.text(screen));
        await t.pumpAndSettle();
        expect(strand, findsNothing);
        switch (method) {
          case 'Back button':
            await t.tap(find.byType(BackButton));
          case 'edge swipe':
            await t.dragFrom(const Offset(4, 400), const Offset(180, 0));
          case 'system back':
            await t.binding.handlePopRoute();
        }
        await t.pump();
        final entrance = find.byType(ScreenEntrance);
        final route = t.widget<ScreenEntrance>(entrance);
        expect(route.kind, Arrival.tab);
        expect(route.direction, -1);
        final fade = find
            .descendant(of: entrance, matching: find.byType(Opacity))
            .first;
        final rail = find
            .ancestor(of: find.text('Wallet'), matching: find.byType(Settle))
            .first;
        expect(t.widget<Settle>(rail).enabled, isTrue);
        expect(t.widget<Settle>(rail).duration, Pace.back);
        expect(t.widget<Opacity>(fade).opacity, closeTo(.44, .001));
        expect(actions.hitTestable(), findsOneWidget);
        expect(mark, findsNothing);
        expect(strand, findsNothing);
        final start = t.getCenter(actions);
        await t.pump(const Duration(milliseconds: 85));
        expect(t.widget<Opacity>(fade).opacity, inExclusiveRange(.44, 1));
        expect(t.getCenter(actions).dx, greaterThan(start.dx));
        expect(mark, findsNothing);
        expect(strand, findsNothing);
        await t.pump(const Duration(milliseconds: 325));
        expect(t.widget<Opacity>(fade).opacity, 1);
        expect(t.getCenter(actions).dx - start.dx, closeTo(393 * .056, .01));
        expect(mark, findsNothing);
        expect(strand, findsNothing);
        await t.pumpAndSettle();
        expect(actions.hitTestable(), findsOneWidget);
        await close(t);
      }, variant: android);
    }
  }

  testWidgets('Reduce Motion keeps both form returns immediate', (t) async {
    await open(t, savedQuiet: true);
    await t.pumpAndSettle();
    for (final screen in ['Send', 'Receive']) {
      await t.tap(find.text(screen));
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pump();
      expect(
        t.widget<ScreenEntrance>(find.byType(ScreenEntrance)).kind,
        Arrival.instant,
      );
      expect(mark, findsNothing);
      expect(strand, findsNothing);
      expect(actions.hitTestable(), findsOneWidget);
      await t.pumpAndSettle();
    }
    await close(t);
  }, variant: android);

  testWidgets('Offline unlock has the same motion without a network read', (
    t,
  ) async {
    final fixture = MotionFixture();
    await fixture.start(t);
    await t.pumpAndSettle();
    await t.tap(find.text('Wallet options'));
    await t.pumpAndSettle();
    await t.tap(find.text('Unlock offline'));
    for (int i = 0; i < 200 && actions.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await t.pump();
    }
    expect(mark, findsOneWidget);
    expect(strand, findsOneWidget);
    await t.pumpAndSettle();
    expect(find.text('Offline for this session'), findsOneWidget);
    expect(fixture.service.events, isEmpty);
    expect(
      t.widget<TidalBand>(find.byType(TidalBand)).entrance,
      TidalEntrance.confluence,
    );
    await close(t);
  }, variant: android);

  testWidgets(
    'Sync, a balance toggle and a Wallet reselect do not restart entry',
    (t) async {
      final fixture = await open(t);
      await t.pump(const Duration(milliseconds: 340));
      final clock = t.widget<GoldThread>(find.byType(GoldThread)).clock;
      final dynamic home = t.state(find.byType(wallet.Home));
      home.sync();
      await t.pump(const Duration(milliseconds: 150));
      expect(clock.value, closeTo(490 / 850, .001));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Hide balance'));
      await t.pump();
      expect(find.text('••••'), findsNWidgets(6));
      expect(find.text('0.002 BTC'), findsNothing);
      expect(strand, findsNothing);
      await t.tap(find.text('Wallet'));
      await t.pump();
      expect(mark, findsNothing);
      expect(fixture.service.events, ['read', 'read']);
      await close(t);
    },
    variant: android,
  );

  testWidgets(
    'Backgrounding mid-flight clears both art and live wallet immediately',
    (t) async {
      await open(t);
      await t.pump(const Duration(milliseconds: 435));
      expect(strand, findsOneWidget);
      background(t);
      await t.pump();
      expect(
        find.byKey(const ValueKey('gold-thread'), skipOffstage: false),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('gold-thread-wordmark'), skipOffstage: false),
        findsNothing,
      );
      expect(find.text('Send', skipOffstage: false), findsNothing);
      expect(find.text('0.002 BTC', skipOffstage: false), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      await close(t);
    },
    variant: android,
  );

  testWidgets(
    'Saved Reduce Motion skips every part of the dashboard entrance',
    (t) async {
      await open(t, savedQuiet: true);
      expect(strand, findsNothing);
      expect(mark, findsNothing);
      expect(actions.hitTestable(), findsOneWidget);
      await close(t);
    },
    variant: android,
  );

  testWidgets('Android Reduce Motion mid-flight finishes once and never resumes', (
    t,
  ) async {
    await open(t);
    await t.pump(const Duration(milliseconds: 140));
    expect(strand, findsOneWidget);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await t.pump();
    expect(strand, findsNothing);
    expect(mark, findsNothing);
    expect(actions.hitTestable(), findsOneWidget);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await t.pump();
    expect(strand, findsNothing);
    await close(t);
  }, variant: android);
}
