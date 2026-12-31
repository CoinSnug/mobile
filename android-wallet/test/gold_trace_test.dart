import 'package:coinsnug_btc/coin_art.dart' show WalletArt;
import 'package:coinsnug_btc/tidal.dart'
    show TidalBand, TidalEntrance, skyRibbon;
import 'package:coinsnug_btc/transfer_art.dart' show TransferArt;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:coinsnug_btc/dashboard.dart' show DashboardBevel;
import 'package:coinsnug_btc/finish.dart' show Snug;
import 'package:coinsnug_btc/gold_trace.dart' show TraceLeadIn;
import 'package:coinsnug_btc/main.dart' as wallet;
import 'package:coinsnug_btc/motion.dart';
import 'package:coinsnug_btc/qr.dart';
import 'package:coinsnug_btc/ripple.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background;
import 'wallet_test.dart' as vector;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final trace = find.byKey(const ValueKey('gold-trace'), skipOffstage: false);
  final thread = find.byKey(const ValueKey('gold-thread'), skipOffstage: false);
  final recipient = find.byKey(const ValueKey('ripple-recipient'));
  final amount = find.byKey(const ValueKey('ripple-amount'));
  final qr = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is AddressPainter,
    skipOffstage: false,
  );
  Finder qrLabel() => find.bySemanticsLabel(RegExp('Bitcoin address QR code'));
  ScreenEntrance arrival(WidgetTester t) =>
      t.widget<ScreenEntrance>(find.byType(ScreenEntrance));

  Future<MotionFixture> open(
    WidgetTester t, {
    bool systemQuiet = false,
    bool savedQuiet = false,
  }) async {
    final fixture = MotionFixture();
    await fixture.start(t, systemQuiet: systemQuiet, savedQuiet: savedQuiet);
    await t.pumpAndSettle();
    await t.runAsync(() => precacheImage(skyRibbon, t.binding.rootElement!));
    await fixture.unlock(t);
    await t.pump();
    expect(trace, findsNothing);
    await t.pumpAndSettle();
    return fixture;
  }

  Future<void> enter(WidgetTester t, String action) async {
    await t.tap(find.text(action));
    await t.pump();
    expect(trace, findsOneWidget);
    expect(thread, findsNothing);
    expect(arrival(t).kind, Arrival.instant);
  }

  void expectDashboardFade(WidgetTester t) {
    expect(trace, findsNothing);
    expect(thread, findsNothing);
    expect(arrival(t).kind, Arrival.tab);
    expect(arrival(t).direction, -1);
    expect(find.text('Receive').hitTestable(), findsOneWidget);
    final fade = find
        .descendant(
          of: find.byType(ScreenEntrance),
          matching: find.byType(Opacity),
        )
        .first;
    expect(t.widget<Opacity>(fade).opacity, closeTo(.44, .001));
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }

  Future<Uint8List> ribbon(WidgetTester t) async {
    final band = find.byType(TidalBand);
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.descendant(of: band, matching: find.byType(RepaintBoundary)).first,
    );
    final bytes = await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        return Uint8List.sublistView((await image.toByteData())!);
      } finally {
        image.dispose();
      }
    });
    return bytes!;
  }

  for (final action in ['Send', 'Receive']) {
    testWidgets('Held $action retains its white face and the exact Sky frame', (
      t,
    ) async {
      await open(t);
      await t.pump(const Duration(milliseconds: 1300));
      final label = find.text(action);
      final button = find
          .ancestor(of: label, matching: find.byType(TextButton))
          .first;
      final style = t.widget<TextButton>(button).style!;
      expect(
        style.overlayColor!.resolve({WidgetState.pressed}),
        Colors.transparent,
      );
      expect(style.splashFactory, NoSplash.splashFactory);
      final gesture = await t.startGesture(t.getCenter(label));
      await t.pump();
      await t.pump(const Duration(milliseconds: 125));
      final box = t.getRect(button);
      final before = await ribbon(t);
      expect(before.where((v) => v < 180).length, greaterThan(1000));
      await gesture.up();
      await t.pump();
      final caption = find.descendant(
        of: trace,
        matching: find.text(action, findRichText: true),
      );
      final echo = find.ancestor(
        of: caption,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is DashboardBevel,
        ),
      );
      final start = t.getRect(echo);
      expect(start.center.dx, closeTo(box.center.dx, .1));
      expect(start.center.dy, closeTo(box.center.dy, .1));
      expect(start.width, closeTo(box.width, .1));
      for (final step in [0, 50, 40, 55]) {
        await t.pump(Duration(milliseconds: step));
        expect(find.byType(WalletArt), findsNothing);
        expect(listEquals(before, await ribbon(t)), isTrue);
      }
      await t.pump(const Duration(milliseconds: 40));
      expect(find.byType(TidalBand), findsNothing);
      expect(find.byType(TransferArt), findsOneWidget);
      await t.pumpAndSettle();
      await close(t);
    }, variant: android);

    testWidgets(
      '$action gets a single 650 ms trace, then Back keeps the wallet fade',
      (t) async {
        final fixture = await open(t);
        final before = fixture.cues.length;
        final bevels = find.descendant(
          of: trace,
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is DashboardBevel,
          ),
        );
        await enter(t, action);
        final destination = find.byType(
          action == 'Receive' ? RippleReceive : RippleAmount,
        );
        final live = t.element(destination);
        final code = action == 'Receive' ? t.getRect(qr) : null;
        var previous = 0;
        for (final ms in [0, 90, 230, 390, 520, 649, 650, 900]) {
          await t.pump(Duration(milliseconds: ms - previous));
          previous = ms;
          expect(
            trace,
            ms < 650 ? findsOneWidget : findsNothing,
            reason: '$ms ms',
          );
          expect(thread, findsNothing);
          expect(t.element(destination), same(live));
          // Both controls remain visible during either route's first beat.
          if (ms == 0 || ms == 90) {
            expect(bevels, findsNWidgets(2), reason: '$action at $ms ms');
            for (final label in ['Send', 'Receive']) {
              final caption = find.descendant(
                of: bevels,
                matching: find.text(label, findRichText: true),
              );
              final text = t.widget<RichText>(caption).text;
              expect(text.style?.color, Snug.blue);
              expect(text.style?.fontFamily, 'SnugOpen');
              expect(caption.hitTestable(), findsNothing);
            }
          } else {
            expect(bevels, findsNothing);
          }
          if (code != null) {
            expect(qr, findsOneWidget);
            expect(t.getRect(qr), code);
            expect(code.width, code.height);
            final module =
                code.width * t.view.devicePixelRatio / AddressQR.size;
            expect(module, closeTo(module.round(), .00001));
            expect(
              (t.widget<CustomPaint>(qr).painter! as AddressPainter).text,
              vector.a,
            );
          }
        }
        expect(fixture.cues.skip(before), ['HapticFeedbackType.lightImpact']);
        expect(find.text('$action Bitcoin'), findsOneWidget);
        if (code != null) {
          expect(qrLabel(), findsOneWidget);
          expect(find.text(vector.a), findsOneWidget);
        }
        await t.tap(find.byType(BackButton));
        await t.pump();
        expectDashboardFade(t);
        await t.pumpAndSettle();
        expect(trace, findsNothing);
        expect(destination, findsNothing);
        await close(t);
      },
      variant: android,
    );

    testWidgets(
      'Back during $action cancels the trace and a new tap gets a fresh clock',
      (t) async {
        await open(t);
        await enter(t, action);
        await t.pump(const Duration(milliseconds: 240));
        expect(trace, findsOneWidget);
        if (action == 'Send') {
          await t.binding.handlePopRoute();
        } else {
          await t.tap(find.byType(BackButton));
        }
        await t.pump();
        expectDashboardFade(t);
        await t.pumpAndSettle();
        await enter(t, action);
        await t.pump(const Duration(milliseconds: 649));
        expect(trace, findsOneWidget);
        await t.pump(const Duration(milliseconds: 1));
        expect(trace, findsNothing);
        await close(t);
      },
      variant: android,
    );

    testWidgets(
      'Backgrounding during $action removes the trace and private content',
      (t) async {
        await open(t);
        await enter(t, action);
        await t.pump(const Duration(milliseconds: 385));
        if (action == 'Send') {
          await t.enterText(recipient, vector.b);
          await t.pump();
          expect(find.text(vector.b), findsOneWidget);
        } else {
          expect(qr, findsOneWidget);
          expect(find.text(vector.a), findsOneWidget);
        }
        expect(trace, findsOneWidget);
        background(t);
        await t.pump();
        expect(trace, findsNothing);
        expect(thread, findsNothing);
        expect(qr, findsNothing);
        expect(qrLabel(), findsNothing);
        expect(find.text(vector.a, skipOffstage: false), findsNothing);
        expect(find.text(vector.b, skipOffstage: false), findsNothing);
        expect(find.byType(EditableText, skipOffstage: false), findsNothing);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(trace, findsNothing);
        await close(t);
      },
      variant: android,
    );
  }

  testWidgets(
    'The first wave meets the dashboard through the Android safe area',
    (t) async {
      await open(t);
      for (final action in ['Send', 'Receive']) {
        final band = find.byType(TidalBand);
        final source = t.getRect(band);
        final state = t.state(band);
        await enter(t, action);
        expect(t.getRect(band), source);
        expect(t.state(band), same(state));
        expect(t.widget<TidalBand>(band).entrance, TidalEntrance.confluence);
        expect(t.widget<TidalBand>(band).drift, isFalse);
        expect(find.byType(WalletArt), findsNothing);
        expect(find.byType(TraceLeadIn), findsOneWidget);
        expect(find.text('Activity').hitTestable(), findsNothing);
        await t.pump(const Duration(milliseconds: 183));
        expect(find.byType(TraceLeadIn, skipOffstage: false), findsNothing);
        await t.pumpAndSettle();
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
      }
      await close(t);
    },
    variant: android,
  );

  testWidgets(
    'Concealed amounts and payments remain hidden throughout the lead-in',
    (t) async {
      await open(t);
      await t.tap(find.byTooltip('Hide balance'));
      await t.pumpAndSettle();
      expect(find.text('••••'), findsNWidgets(6));
      expect(find.text('0.002 BTC'), findsNothing);
      await enter(t, 'Receive');
      await t.pump(const Duration(milliseconds: 80));
      expect(find.text('••••'), findsNWidgets(6));
      expect(find.text('0.002 BTC'), findsNothing);
      expect(find.textContaining('0.002', findRichText: true), findsNothing);
      expect(find.text('Received'), findsNothing);
      expect(find.bySemanticsLabel('Bitcoin balance'), findsNothing);
      await t.pumpAndSettle();
      expect(trace, findsNothing);
      await close(t);
    },
    variant: android,
  );

  testWidgets('Lock removes the opening beat and live form on the same frame', (
    t,
  ) async {
    await open(t);
    await enter(t, 'Receive');
    await t.pump(const Duration(milliseconds: 75));
    expect(find.byType(TraceLeadIn), findsOneWidget);
    await t.tap(find.byTooltip('Lock'));
    await t.pump();
    expect(trace, findsNothing);
    expect(find.byType(TraceLeadIn, skipOffstage: false), findsNothing);
    expect(find.text('Bitcoin balance', skipOffstage: false), findsNothing);
    expect(find.text(vector.a, skipOffstage: false), findsNothing);
    expect(qr, findsNothing);
    await t.pumpAndSettle();
    await close(t);
  }, variant: android);

  testWidgets('Refresh and typing do not replay Send or replace the draft', (
    t,
  ) async {
    final fixture = await open(t);
    await enter(t, 'Send');
    await t.pump(const Duration(milliseconds: 320));
    final editor = t.element(recipient);
    await t.enterText(recipient, vector.b);
    final dynamic home = t.state(find.byType(wallet.Home));
    home.sync();
    await t.pump();
    await t.pump(const Duration(milliseconds: 329));
    expect(trace, findsOneWidget);
    await t.pump(const Duration(milliseconds: 1));
    expect(trace, findsNothing);
    await t.enterText(amount, '0.00005');
    await t.pump();
    expect(trace, findsNothing);
    expect(t.element(recipient), same(editor));
    expect(find.text(vector.b), findsOneWidget);
    expect(fixture.service.events, ['read', 'read']);
    await close(t);
  }, variant: android);

  testWidgets(
    'Edit payment returns to the draft with the original Send motion',
    (t) async {
      await open(t);
      await enter(t, 'Send');
      await t.pumpAndSettle();
      await t.enterText(recipient, vector.b);
      await t.enterText(amount, '0.00005');
      await t.pumpAndSettle();
      final review = find.text('Review payment');
      await t.ensureVisible(review);
      await t.pumpAndSettle();
      await t.tap(review);
      await t.pumpAndSettle();
      expect(trace, findsNothing);
      final edit = find.text('Edit payment');
      await t.ensureVisible(edit);
      await t.pumpAndSettle();
      await t.tap(edit);
      await t.pump();
      expect(trace, findsNothing);
      expect(arrival(t).kind, Arrival.ripple);
      expect(arrival(t).direction, -1);
      expect(find.text(vector.b), findsOneWidget);
      expect(find.text('0.00005'), findsOneWidget);
      await close(t);
    },
    variant: android,
  );

  testWidgets('A camera permission return does not start a second trace', (
    t,
  ) async {
    await open(t);
    await enter(t, 'Send');
    await t.pumpAndSettle();
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/scan'),
      (call) async {
        calls.add(call.method);
        return call.method == 'permit' ? false : null;
      },
    );
    await t.tap(find.byTooltip('Scan QR code'));
    await t.pump();
    await t.pump();
    expect(calls, ['permit', 'stop']);
    expect(trace, findsNothing);
    expect(arrival(t).kind, Arrival.ripple);
    expect(arrival(t).direction, -1);
    expect(recipient, findsOneWidget);
    await close(t);
  }, variant: android);

  testWidgets('Tab changes never start a trace or suppress the next shortcut', (
    t,
  ) async {
    await open(t);
    for (final tab in ['Activity', 'Settings', 'Wallet']) {
      await t.tap(find.text(tab));
      await t.pump();
      expect(trace, findsNothing);
      expect(arrival(t).kind, Arrival.tab);
      await t.pumpAndSettle();
    }
    await enter(t, 'Receive');
    await t.pumpAndSettle();
    expect(qrLabel(), findsOneWidget);
    await close(t);
  }, variant: android);

  for (final system in [true, false]) {
    testWidgets(
      '${system ? 'Android' : 'Wallet'} Reduce Motion bypasses both traces',
      (t) async {
        await open(t, systemQuiet: system, savedQuiet: !system);
        for (final action in ['Send', 'Receive']) {
          await t.tap(find.text(action));
          await t.pump();
          expect(trace, findsNothing);
          expect(arrival(t).kind, Arrival.instant);
          expect(find.text('$action Bitcoin'), findsOneWidget);
          if (action == 'Receive') expect(qrLabel(), findsOneWidget);
          await t.pump(const Duration(milliseconds: 260));
          expect(trace, findsNothing);
          await t.tap(find.byType(BackButton));
          await t.pump();
          expect(arrival(t).kind, Arrival.instant);
          expect(trace, findsNothing);
          await t.pumpAndSettle();
        }
        await close(t);
      },
      variant: android,
    );
  }

  testWidgets('Enabling Reduce Motion finishes the trace without resuming it', (
    t,
  ) async {
    await open(t);
    await enter(t, 'Receive');
    await t.pump(const Duration(milliseconds: 160));
    final rect = t.getRect(qr);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await t.pump();
    expect(trace, findsNothing);
    expect(qrLabel(), findsOneWidget);
    expect(t.getRect(qr), rect);
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await t.pump();
    expect(trace, findsNothing);
    await t.pump(const Duration(milliseconds: 230));
    expect(trace, findsNothing);
    expect(t.getRect(qr), rect);
    await close(t);
  }, variant: android);
}
