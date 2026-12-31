import 'package:coinsnug_btc/main.dart' show BitcoinApp, Home;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'accounting11821_test.dart' show tap;
import 'motion122_test.dart' show MotionFixture;
import 'native_rpc_test.dart' show Stub, evmTo;
import 'wallet_test.dart' as vector;

// Flutter's test clock advances timers but does not advance a real Stopwatch.
class _ReviewClock extends Fake implements Stopwatch {
  @override
  Duration elapsed = Duration.zero;

  @override
  int get elapsedMilliseconds => elapsed.inMilliseconds;
}

Future<void> _press(WidgetTester t, Finder control) async {
  await t.ensureVisible(control);
  await t.pumpAndSettle();
  await t.tap(control);
  await t.pumpAndSettle();
}

void main() {
  for (final (symbol, recipient, quantity, seconds, total) in [
    ('BTC', vector.b, '0.00005', 90, '0.00005284 BTC'),
    ('USDT', evmTo, '1', 45, '1 USDT + 0.000060002 ETH'),
  ]) {
    testWidgets(
      'Silk $symbol review preserves drafts, expires without approval and clears on lock',
      (t) async {
        final fixture = MotionFixture();
        final native = Stub();
        await fixture.start(t);
        await t.pumpAndSettle();
        if (symbol == 'USDT') {
          // Keep the fixture's wallet and vault handlers. Every RPC, including
          // fee estimation for the ERC-20 transfer, uses the local stub.
          final bus = t.binding.defaultBinaryMessenger;
          bus.setMockMethodCallHandler(
            const MethodChannel('com.coinsnug.bitcoin/local'),
            (c) async => switch (c.method) {
              'checkStorage' => 'btc-mainnet-v1',
              'preferences' => 0,
              'readFolio' => [0, 0, 0],
              'readBalance' || 'readActivity' => null,
              'writeBalance' => true,
              'pending' => '',
              'readTokens' => [],
              'readNativeHolds' => <String, String>{},
              _ => throw StateError(c.method),
            },
          );
          bus.setMockMethodCallHandler(
            const MethodChannel('com.coinsnug.bitcoin/observations'),
            (c) async => switch (c.method) {
              'watchAccounts' || 'pollAccounts' => true,
              'history' => {'tip': 1000, 'rows': [], 'complete': true},
              _ => false,
            },
          );
          await t.pumpWidget(
            RepaintBoundary(
              key: fixture.key,
              child: BitcoinApp(
                connect: () => fixture.service,
                nativeConnect: () => native.rpc,
              ),
            ),
          );
        }
        await fixture.unlock(t);
        await t.pumpAndSettle();
        if (symbol == 'USDT') {
          await _press(t, find.byKey(const ValueKey('asset-USDT')));
        }
        await tap(t, 'Send');
        final to = find.byKey(const ValueKey('ripple-recipient'));
        final amount = find.byKey(const ValueKey('ripple-amount'));
        final address = find.byKey(const ValueKey('silk-review-address'));
        final enlarged = find.byKey(const ValueKey('silk-review-expanded'));
        final timer = find.byKey(const ValueKey('silk-review-time'));
        final again = find.byKey(const ValueKey('silk-review-again'));
        await t.enterText(to, recipient);
        await t.enterText(amount, quantity);
        await t.pump(const Duration(milliseconds: 450));
        await t.pumpAndSettle();
        final dynamic home = t.state(find.byType(Home));

        void checkDraft() {
          expect(t.widget<TextField>(to).controller!.text, recipient);
          expect(t.widget<TextField>(amount).controller!.text, quantity);
          expect(home.reviewClock, isNull);
          expect(timer, findsNothing);
          expect(enlarged, findsNothing);
          expect(find.text('Confirm and send'), findsNothing);
        }

        await tap(t, 'Review payment');
        expect(find.text(recipient), findsOneWidget);
        expect(find.text(total), findsOneWidget);
        expect(timer, findsOneWidget);
        final firstClock = home.reviewClock;
        await _press(t, address);
        expect(enlarged, findsOneWidget);
        await _press(t, find.byKey(const ValueKey('silk-review-dismiss')));
        expect(enlarged, findsNothing);
        expect(home.reviewClock, same(firstClock));
        await tap(t, 'Edit payment');
        checkDraft();

        await tap(t, 'Review payment');
        final clock = _ReviewClock()..elapsed = Duration(seconds: seconds - 1);
        home.reviewClock = clock;
        t.element(find.byType(Home)).markNeedsBuild();
        await t.pump();
        expect(find.text('Confirm and send'), findsOneWidget);
        expect(again, findsNothing);
        clock.elapsed = Duration(seconds: seconds);
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(find.text('Confirm and send'), findsNothing);
        await _press(t, again);
        checkDraft();

        await tap(t, 'Review payment');
        expect(find.text('Confirm and send'), findsOneWidget);
        expect(again, findsNothing);
        await _press(t, address);
        expect(enlarged, findsOneWidget);
        await t.tap(find.byTooltip('Lock'));
        await t.pump();
        expect(enlarged, findsNothing);
        expect(find.text(recipient, skipOffstage: false), findsNothing);
        expect(home.reviewClock, isNull);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(fixture.calls.where((c) => c.startsWith('send')), isEmpty);
        expect(fixture.service.events, isNot(contains('post')));
        expect(native.calls, isNot(contains('eth_sendRawTransaction')));
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  }
}
