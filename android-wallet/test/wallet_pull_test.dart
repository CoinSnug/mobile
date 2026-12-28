import 'dart:async';

import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/send_motion.dart' show SendPainter;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

class _SlowReads extends Offline {
  _SlowReads(this.initialCount);
  final int initialCount;
  final requests = <Completer<AddressHistory>>[];

  AddressHistory history(int count) => history112(
    address: BitcoinAddress.parse(vector.a)!,
    count: count,
    pending: 0,
  );

  @override
  Future<AddressHistory> sync(String owner) async {
    expectSync(owner, vector.a);
    events.add('read');
    if (events.length == 1 && initialCount >= 0) return history(initialCount);
    final next = Completer<AddressHistory>();
    requests.add(next);
    return next.future;
  }
}

Future<void> _unlock(
  WidgetTester t,
  _SlowReads network, {
  List<Object>? saved,
  Completer<String>? check,
  int preferences = 0,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(430, 932);
  addTearDown(t.view.reset);
  final bus = t.binding.defaultBinaryMessenger;
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/local'),
    (call) async => switch (call.method) {
      'checkStorage' => 'btc-mainnet-v1',
      'preferences' => preferences,
      'checkForUpdate' => await check!.future,
      'pending' => '',
      'readBalance' => saved,
      'writeBalance' => true,
      _ => throw StateError(call.method),
    },
  );
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/vault'),
    (call) async {
      if (call.method == 'statusBTC') return 'stored';
      expectSync(call.method, 'openBTC');
      return [call.method, call.arguments, vector.fixture()];
    },
  );
  await t.pumpWidget(
    BitcoinApp(connect: () => network, checkUpdates: check != null),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Unlock wallet'));
  for (int i = 0; i < 200 && find.text('Receive').evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await t.pump();
  }
  if (network.initialCount < 0 || check != null) {
    await t.pump(const Duration(milliseconds: 900));
    await t.pump(const Duration(milliseconds: 250));
  } else {
    await t.pumpAndSettle();
  }
  expect(network.events, check == null ? ['read'] : isEmpty);
}

// Keep the read pending past the gesture and the indicator settling into place.
Future<void> _pull(
  WidgetTester t,
  String balance, {
  double distance = 480,
}) async {
  await t.drag(find.text(balance), Offset(0, distance));
  await t.pump();
  await t.pump(const Duration(milliseconds: 300));
}

Future<void> _history(WidgetTester t, int count) async {
  await t.tap(find.text('Activity'));
  await t.pumpAndSettle();
  expect(find.text('Received', skipOffstage: false), findsNWidgets(count));
  expect(find.text('Confirmed', skipOffstage: false), findsNWidgets(count));
  expect(find.text('Status unknown'), findsNothing);
  await t.tap(find.text('Wallet'));
  await t.pump();
  if (find.byType(SnugLoader).evaluate().isEmpty) {
    await t.pumpAndSettle();
  } else {
    await t.pump(const Duration(milliseconds: 900));
  }
}

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'One centred Stack spans the gate and first read, reduced motion = $reduced',
      (t) async {
        final network = _SlowReads(-1);
        final gate = Completer<String>();
        final saved = network.history(2);
        final log = PaymentLog.empty.update(saved, {});
        await _unlock(
          t,
          network,
          check: gate,
          preferences: reduced ? 5 : 0,
          saved: [
            saved.balance,
            DateTime(2020, 12, 24, 14, 5).millisecondsSinceEpoch,
            log.encode(),
          ],
        );
        final mark = find.byType(SnugLoader);
        final list = find.byKey(const ValueKey('asset-list'));
        final receive = find.widgetWithText(TextButton, 'Receive');
        final send = find.widgetWithText(TextButton, 'Send');
        final rows = t.getRect(list);
        final buttons = t.getRect(receive);
        expect(rows.top - buttons.bottom, closeTo(56, .01));
        expect(t.getRect(mark).top - buttons.bottom, closeTo(16, .01));
        expect(rows.top - t.getRect(mark).bottom, closeTo(16, .01));
        final painter = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is SendPainter,
        );
        SendPainter tiles() =>
            t.widget<CustomPaint>(painter).painter! as SendPainter;
        final first = tiles().clock;
        final initial = first.value;
        void connecting() {
          expect(find.textContaining('Last check'), findsNothing);
          expect(find.text('Connecting…'), findsNothing);
          expect(find.bySemanticsLabel('Connecting wallet'), findsOneWidget);
          expect(find.bySemanticsLabel('Processing payment'), findsNothing);
          expect(find.text('Payment sent'), findsNothing);
          expect(
            find.text('0.002 BTC'),
            reduced ? findsNothing : findsOneWidget,
          );
          expect(tiles().stage, SendMotion.process);
          expect(tiles().moving, !reduced);
          expect(tiles().clock, same(first));
          expect(t.getCenter(mark).dx, closeTo(rows.center.dx, .01));
          expect(
            t.getCenter(mark).dy,
            closeTo((buttons.bottom + rows.top) / 2, .01),
          );
          expect(t.getRect(list), rows);
          expect(t.getRect(receive), buttons);
        }

        connecting();
        expect(t.widget<TextButton>(send).onPressed, isNull);
        gate.complete('ok');
        await t.pump();
        await t.pump(const Duration(milliseconds: 420));
        expect(network.events, ['read']);
        connecting();
        expect(first.value, reduced ? equals(initial) : isNot(initial));
        network.requests.single.complete(network.history(2));
        await t.pumpAndSettle();
        expect(mark, findsNothing);
        expect(find.textContaining('Last check'), findsNothing);
        expect(t.getRect(list), rows.translate(0, -40));
        expect(t.getRect(receive), buttons);
        expect(t.widget<TextButton>(send).onPressed, isNotNull);
        await t.pump(const Duration(seconds: 31));
        expect(network.requests, hasLength(2));
        expect(mark, findsNothing);
        network.requests.last.complete(network.history(2));
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'Cold unlock shows the saved confirmations before the first read',
    (t) async {
      final network = _SlowReads(-1);
      final saved = network.history(3);
      final log = PaymentLog.empty.update(saved, {});
      final when = DateTime(2020, 12, 24, 14, 5);
      await _unlock(
        t,
        network,
        saved: [saved.balance, when.millisecondsSinceEpoch, log.encode()],
      );
      expect(network.requests.single.isCompleted, isFalse);
      expect(find.text('Last known balance'), findsOneWidget);
      expect(find.text('0.003 BTC'), findsOneWidget);
      await _history(t, 3);
      expect(find.text('Status unknown'), findsNothing);
      expect(find.textContaining('Last check'), findsNothing);
      expect(
        t.widget<SnugLoader>(find.byType(SnugLoader)).stage,
        SendMotion.process,
      );
      expect(find.text('Block 950,000 · Confirmed'), findsNothing);
      network.requests.single.complete(network.history(3));
      await t.pumpAndSettle();
      expect(find.text('Block 950,000 · Confirmed'), findsOneWidget);
      await _history(t, 3);
      expect(find.textContaining('Last checked 24 Dec 2020'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'A stalled lookup retains past confirmations but marks the balance stale',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      expect(find.text('Block 950,000 · Confirmed'), findsOneWidget);
      await t.pump(const Duration(seconds: 31));
      expect(network.requests, hasLength(1));
      await t.pump(const Duration(seconds: 60));
      expect(find.text('Block 950,000 · Confirmed'), findsNothing);
      expect(find.text('Balance unverified'), findsOneWidget);
      expect(find.textContaining('Last checked'), findsWidgets);
      await _history(t, 1);
      expect(find.text('Status unknown'), findsNothing);
      network.requests.single.complete(network.history(2));
      await t.pumpAndSettle();
      expect(find.text('Block 950,000 · Confirmed'), findsOneWidget);
      expect(find.text('Balance unverified'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Wallet refreshes even when the page is short and repeated pulls share one read',
    (t) async {
      final network = _SlowReads(0);
      await _unlock(t, network);
      const empty = '0 BTC';
      expect(find.byKey(const ValueKey('asset-list')), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Buy'), findsNothing);
      expect(find.text('Coming soon'), findsNothing);
      final receive = t.getRect(find.widgetWithText(TextButton, 'Receive'));
      final art = t.getRect(find.byKey(const ValueKey('asset-list')));
      expect(art.top - receive.bottom, closeTo(16, .1));
      final scroll = Scrollable.of(t.element(find.text(empty))).position;
      expect(scroll.maxScrollExtent, 0);
      await _pull(t, empty, distance: 40);
      await t.pumpAndSettle();
      expect(network.requests, isEmpty);
      await _pull(t, empty);
      expect(network.requests, hasLength(1));
      await _pull(t, empty);
      expect(network.requests, hasLength(1));
      expect(find.text(empty), findsOneWidget);
      network.requests.single.complete(network.history(1));
      await t.pumpAndSettle();
      expect(network.events, ['read', 'read']);
      expect(find.text('0.001 BTC'), findsOneWidget);
      expect(find.text('Received'), findsNothing);
      expect(find.text('0.001'), findsOneWidget);
      expect(t.getRect(find.byKey(const ValueKey('asset-list'))), art);
      await _history(t, 1);
      expect(find.text('Buy'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Offline pull keeps the last balance and payments visible until a successful retry',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      const known = '0.001 BTC';
      void retained({bool stale = false}) {
        expect(find.text(known), findsOneWidget);
        expect(find.byType(AssetRows), findsOneWidget);
        expect(find.text('0.001'), findsOneWidget);
        expect(find.text('0 BTC'), findsNothing);
        expect(
          find.text(stale ? 'Balance unverified' : 'Block 950,000 · Confirmed'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Last checked'),
          stale ? findsWidgets : findsNothing,
        );
        if (stale) {
          expect(find.text('Block 950,000 · Confirmed'), findsNothing);
          expect(find.text('Status unknown'), findsNothing);
        }
        expect(find.textContaining('reconnect'), findsNothing);
        expect(find.text('Retry'), findsNothing);
      }

      await _pull(t, known);
      retained();
      network.requests.single.completeError(StateError('offline'));
      await t.pumpAndSettle();
      retained(stale: true);
      await _pull(t, known);
      retained(stale: true);
      expect(network.requests, hasLength(2));
      network.requests.last.complete(network.history(2));
      await t.pumpAndSettle();
      expect(network.events, ['read', 'read', 'read']);
      expect(find.text('0.002 BTC'), findsOneWidget);
      await _history(t, 2);
      expect(find.textContaining('Last updated'), findsNothing);
      // A successful manual refresh cancels the previously queued retry.
      await t.pump(const Duration(seconds: 6));
      expect(network.requests, hasLength(2));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Silent retries back off, cap at 30s and restart at 5s after recovery',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      const known = '0.001 BTC';
      await _pull(t, known);

      Future<void> nextRead(int seconds) async {
        final before = network.requests.length;
        await t.pump(Duration(milliseconds: seconds * 1000 - 1));
        expect(network.requests, hasLength(before));
        await t.pump(const Duration(milliseconds: 1));
        expect(network.requests, hasLength(before + 1));
      }

      for (final delay in [5, 10, 20, 30, 30]) {
        network.requests.last.completeError(StateError('offline'));
        await t.pump();
        await nextRead(delay);
        expect(find.text(known), findsOneWidget);
        expect(find.byType(AssetRows), findsOneWidget);
        expect(find.text('0.001'), findsOneWidget);
        expect(find.textContaining('Last checked'), findsWidgets);
        expect(find.text('Balance unverified'), findsOneWidget);
        expect(find.textContaining('reconnect'), findsNothing);
        expect(find.textContaining('Last updated'), findsNothing);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(SnugLoader), findsNothing);
      }
      // Keep this session active into the next regular polling interval.
      await t.tap(find.text(known));
      network.requests.last.complete(network.history(2));
      await t.pump();
      await t.pump();
      expect(find.text('0.002 BTC'), findsOneWidget);
      await nextRead(30);
      network.requests.last.completeError(StateError('offline'));
      await t.pump();
      await nextRead(5);
      expect(find.text('0.002 BTC'), findsOneWidget);
      expect(network.events, everyElement('read'));
      network.requests.last.complete(network.history(3));
      await t.pumpAndSettle();
      expect(find.text('0.003 BTC'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'Stack follows drag, release, refresh and cancellation in the toolbar, reduced = $reduced',
      (t) async {
        final network = _SlowReads(1);
        await _unlock(t, network, preferences: reduced ? 4 : 0);
        final lock = find.byTooltip('Lock');
        final lockBefore = t.getRect(lock);
        final list = find.byKey(const ValueKey('asset-list'));
        final rows = t.getRect(list);
        final origin = t.getCenter(find.text('0.001 BTC'));
        final feedback = find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(SnugLoader),
        );
        SendPainter tiles() =>
            t
                    .widget<CustomPaint>(
                      find.descendant(
                        of: feedback,
                        matching: find.byType(CustomPaint),
                      ),
                    )
                    .painter!
                as SendPainter;
        void stage(String label) {
          expect(find.byType(SnugLoader), findsOneWidget);
          expect(find.byIcon(Icons.arrow_downward_rounded), findsNothing);
          expect(feedback, findsOneWidget);
          expect(tiles().stage, SendMotion.process);
          expect(tiles().moving, !reduced);
          expect(find.bySemanticsLabel(label), findsOneWidget);
          expect(find.bySemanticsLabel('Processing payment'), findsNothing);
          expect(t.getRect(lock), lockBefore);
          final rect = t.getRect(feedback);
          expect(rect.size, const Size.square(24));
          expect(rect.center.dy, closeTo(lockBefore.center.dy, .01));
          expect(rect.right, lessThanOrEqualTo(lockBefore.left));
          expect(rect.right, greaterThan(lockBefore.left - 20));
        }

        final short = await t.startGesture(origin);
        await short.moveBy(const Offset(0, 45));
        await t.pump();
        stage('Pull to refresh');
        await short.up();
        await t.pumpAndSettle();
        expect(feedback, findsNothing);
        expect(network.requests, isEmpty);

        final gesture = await t.startGesture(origin);
        await gesture.moveBy(const Offset(0, 45));
        await t.pump();
        stage('Pull to refresh');
        final clock = tiles().clock;
        await gesture.moveBy(const Offset(0, 380));
        await t.pump(const Duration(milliseconds: 90));
        stage('Release to refresh');
        expect(tiles().clock, same(clock));
        expect(network.requests, isEmpty);
        await gesture.up();
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        await t.pump(const Duration(milliseconds: 230));
        stage('Refreshing balance and payments');
        expect(tiles().clock, same(clock));
        expect(network.requests, hasLength(1));
        final phase = clock.value;
        await t.pump(const Duration(milliseconds: 320));
        expect(clock.value, reduced ? equals(phase) : isNot(phase));
        network.requests.single.complete(network.history(2));
        await t.pumpAndSettle();
        expect(find.byType(SnugLoader), findsNothing);
        expect(t.getRect(lock), lockBefore);
        expect(t.getRect(list), rows);
        expect(find.text('0.002 BTC'), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }

  testWidgets(
    'Pull feedback stays in the header and a late reply cannot reopen a locked wallet',
    (t) async {
      final network = _SlowReads(1);
      await _unlock(t, network);
      final feedback = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(SnugLoader),
      );
      expect(feedback, findsNothing);
      final balance = find.text('0.001 BTC');
      final start = t.getRect(balance);
      final lock = find.byTooltip('Lock');
      final lockBefore = t.getRect(lock);
      // A scroll correction can finish a refresh while Flutter is laying
      // out the next frame. Reproduce that timing without a real network.
      final indicator = find.byType(RefreshIndicator);
      final notify = t.widget<RefreshIndicator>(indicator).onStatusChange!;
      var delivered = false;
      final entry = OverlayEntry(
        builder: (_) => LayoutBuilder(
          builder: (_, _) {
            if (!delivered) {
              delivered = true;
              notify(RefreshIndicatorStatus.drag);
            }
            return const SizedBox.shrink();
          },
        ),
      );
      final overlay = Overlay.of(t.element(indicator));
      overlay.insert(entry);
      try {
        await t.pump();
        expect(delivered, isTrue);
        expect(t.takeException(), isNull);
      } finally {
        entry.remove();
        entry.dispose();
      }
      await t.pump();
      expect(feedback, findsOneWidget);
      expect(t.getRect(balance), start);
      expect(t.getRect(lock), lockBefore);
      notify(RefreshIndicatorStatus.canceled);
      await t.pumpAndSettle();
      expect(feedback, findsNothing);
      expect(network.requests, isEmpty);
      await _pull(t, '0.001 BTC');
      await t.pump(const Duration(milliseconds: 220));
      expect(feedback, findsOneWidget);
      expect(t.widget<SnugLoader>(feedback).stage, SendMotion.process);
      expect(t.getRect(lock), lockBefore);
      expect(t.getRect(feedback).overlaps(lockBefore), isFalse);

      // The real drag moves the balance with the scrolling dashboard. Its
      // spring can still be returning after the toolbar feedback is visible.
      // Wait only for that scroll, since the loader runs until the read ends.
      final dashboard = Scrollable.of(t.element(balance));
      for (var frame = 0; frame < 120; frame++) {
        final scroll = dashboard.position;
        if (!scroll.isScrollingNotifier.value && !scroll.outOfRange) break;
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(dashboard.position.isScrollingNotifier.value, isFalse);
      expect(dashboard.position.pixels, dashboard.position.minScrollExtent);
      expect(network.requests, hasLength(1));
      expect(network.requests.single.isCompleted, isFalse);
      expect(feedback, findsOneWidget);
      expect(t.getRect(balance), start);
      expect(t.getRect(lock), lockBefore);
      expect(t.getRect(feedback).overlaps(lockBefore), isFalse);
      await t.tap(lock);
      await t.pumpAndSettle();
      expect(feedback, findsNothing);
      expect(find.text('Unlock wallet'), findsOneWidget);
      network.requests.single.complete(network.history(2));
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(find.text('0.002 BTC'), findsNothing);
      expect(find.text('Received'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
