import 'dart:async';

import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/fee_picker.dart' show FeePicker;
import 'package:coinsnug_btc/main.dart' as app;
import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart' show Plan;
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'motion122_test.dart' show MotionFixture;
import 'resume1221_test.dart' show background, foreground;
import 'wallet_test.dart' as vector;

// Offline's two invented 100,000-sat outputs allow both a sweep and a
// normal payment with change. Exercise the real form and review, never sign.
class _Prices extends Offline {
  Map<String, int> rates = {'6': 2, '3': 4, '1': 8};
  int quotes = 0;
  Completer<NetworkFees>? delayed;

  @override
  Future<NetworkFees> fees() async {
    quotes++;
    if (delayed != null) return delayed!.future;
    return NetworkFees.fromJson(rates);
  }
}

class _Phone extends MotionFixture {
  final prices = _Prices();
  @override
  Offline get service => prices;

  Future<void> open(
    WidgetTester t, {
    String? retry,
    bool reduced = false,
  }) async {
    await start(t, systemQuiet: reduced);
    await t.pumpAndSettle();
    if (retry != null) {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async => switch (c.method) {
          'pending' => retry,
          'preferences' => 0,
          'readFolio' => [0, 0, 0],
          'readBalance' => null,
          'writeBalance' => true,
          _ => throw StateError(c.method),
        },
      );
    }
    await unlock(t);
    await t.pumpAndSettle();
    expect(prices.events, ['read']);
    if (retry != null) {
      expect(find.textContaining('Send pending'), findsOneWidget);
      expect(find.text('Review same transaction'), findsNothing);
      await _hit(t, find.text('Activity'));
    }
    await _hit(
      t,
      find.text(retry == null ? 'Send' : 'Review same transaction'),
      pending: prices.delayed != null,
    );
  }

  Future<void> finish(WidgetTester t) async {
    expect(prices.events, isNot(contains('post')));
    expect(calls, isNot(contains('sendBTC')));
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
  }
}

Finder get _address => find.byType(TextField).first;
Finder get _amount => find.byType(TextField).at(1);
String _value(WidgetTester t) => t.widget<TextField>(_amount).controller!.text;
Finder get _customise => find.text('Customise');
const _tiers = ['Slow', 'Standard', 'Fast'];

Future<void> _hit(WidgetTester t, Finder f, {bool pending = false}) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
  await t.pump();
  if (pending) {
    await t.pump(const Duration(milliseconds: 650));
  } else {
    await t.pumpAndSettle();
  }
}

Future<void> _choose(
  WidgetTester t,
  String speed, {
  bool pending = false,
}) async {
  await _hit(t, _customise, pending: pending);
  for (final label in _tiers) {
    expect(find.text(label), findsOneWidget);
  }
  expect(find.text('Review payment').hitTestable(), findsNothing);
  await _hit(t, find.text(speed), pending: pending);
  expect(find.text('Slow'), findsNothing);
}

Future<void> _enter(WidgetTester t, {String amount = '0.0005'}) async {
  await t.enterText(_address, vector.b);
  await t.enterText(_amount, amount);
  await t.pumpAndSettle();
}

Plan _plan(WidgetTester t) =>
    (t.state(find.byType(app.Home)) as dynamic).plan as Plan;

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets(
    'Standard starts every new payment, even with a cached Fast quote',
    (t) async {
      final f = _Phone();
      await f.open(t);
      expect(find.text('4 sat/vB'), findsOneWidget);
      await _hit(t, _customise);
      expect(find.textContaining('matching estimates'), findsNothing);
      await _hit(t, find.byTooltip('Close'));
      await _enter(t);
      // 142 vB with change, 180 vB for the two-input sweep.
      expect(find.text('0.00000568 BTC'), findsOneWidget);
      expect(find.text('0.00050568 BTC'), findsOneWidget);
      expect(find.text('0.0019928 BTC'), findsOneWidget);
      await _choose(t, 'Fast');
      expect(_value(t), '0.0005');
      expect(find.text('0.00001136 BTC'), findsOneWidget);
      expect(find.text('0.00051136 BTC'), findsOneWidget);
      expect(find.text('0.0019856 BTC'), findsOneWidget);
      await _hit(t, find.byType(BackButton));
      await _hit(t, find.text('Send'));
      expect(_value(t), isEmpty);
      await _enter(t);
      expect(find.text('0.00000568 BTC'), findsOneWidget);
      expect(find.text('0.00050568 BTC'), findsOneWidget);
      expect(f.prices.quotes, 1);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'Max recalculates immediately at each speed and review uses that exact amount',
    (t) async {
      final f = _Phone();
      await f.open(t);
      await t.enterText(_address, vector.b);
      await t.pumpAndSettle();
      await _hit(t, find.text('Max'));
      expect(_value(t), '0.0019928');
      for (final (label, amount, fee) in [
        ('Slow', '0.0019964', '0.0000036 BTC'),
        ('Standard', '0.0019928', '0.0000072 BTC'),
        ('Fast', '0.0019856', '0.0000144 BTC'),
      ]) {
        await _choose(t, label);
        expect(_value(t), amount);
        expect(find.text(fee), findsOneWidget);
        expect(find.text('0.002 BTC'), findsOneWidget);
      }
      expect(f.prices.quotes, 1);
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsOneWidget);
      expect(_customise, findsNothing);
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee, p.change], [8, 198560, 1440, 0]);
      expect(f.prices.quotes, 2);
      await _hit(t, find.byType(BackButton));
      expect(_value(t), '0.0019856');
      await _choose(t, 'Slow');
      expect(_value(t), '0.0019964');
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'A changed Fast quote pauses review even when Standard is unchanged',
    (t) async {
      final f = _Phone();
      await f.open(t);
      await _enter(t);
      await _choose(t, 'Fast');
      f.prices.rates['1'] = 9;
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsNothing);
      expect(find.textContaining('Network fee updated'), findsOneWidget);
      expect(_value(t), '0.0005');
      expect(find.text('0.00001278 BTC'), findsOneWidget);
      expect(find.text('0.00051278 BTC'), findsOneWidget);
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsOneWidget);
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee], [9, 50000, 1278]);
      expect(f.prices.quotes, 3);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'A change in another speed does not replace the selected Slow quote',
    (t) async {
      final f = _Phone();
      await f.open(t);
      await _enter(t);
      await _choose(t, 'Slow');
      f.prices.rates['3'] = 6;
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsOneWidget);
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee], [2, 50000, 284]);
      expect(find.text('0.00050284 BTC'), findsOneWidget);
      await _hit(t, find.text('Edit payment'));
      expect(find.text('0.00000284 BTC'), findsOneWidget);
      expect(_value(t), '0.0005');
      await f.finish(t);
    },
    variant: android,
  );

  for (final reselect in [true, false]) {
    testWidgets(
      'A missing Fast estimate blocks review until ${reselect ? "Standard is chosen" : "Fast returns"}',
      (t) async {
        final f = _Phone();
        await f.open(t);
        await _enter(t);
        await _choose(t, 'Fast');
        f.prices.rates.remove('1');
        await _hit(t, find.text('Review payment'));
        expect(find.text('Confirm and send'), findsNothing);
        expect(find.text('0.00001136 BTC'), findsNothing);
        expect(find.text('0.00000568 BTC'), findsNothing);
        final review = find.widgetWithText(FilledButton, 'Review payment');
        expect(t.widget<FilledButton>(review).onPressed, isNull);
        expect(_value(t), '0.0005');
        if (reselect) {
          await _choose(t, 'Standard');
        } else {
          f.prices.rates['1'] = 8;
          await t.pump(const Duration(seconds: 6));
          await t.pumpAndSettle();
        }
        expect(t.widget<FilledButton>(review).onPressed, isNotNull);
        await _hit(t, find.text('Review payment'));
        expect(find.text('Confirm and send'), findsOneWidget);
        expect(_plan(t).rate, reselect ? 4 : 8);
        await f.finish(t);
      },
      variant: android,
    );
  }

  testWidgets(
    'A late Fast retry cannot reprice a newly selected Standard sweep',
    (t) async {
      final f = _Phone();
      await f.open(t);
      await _enter(t);
      await _choose(t, 'Fast');
      f.prices.rates.remove('1');
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsNothing);
      final old = f.prices.delayed = Completer<NetworkFees>();
      await t.pump(const Duration(seconds: 6));
      await t.pump();
      expect(f.prices.quotes, 3);
      await _choose(t, 'Standard', pending: true);
      await _hit(t, find.text('Max'), pending: true);
      expect(_value(t), '0.0019928');
      old.complete(NetworkFees.fromJson({'6': 2, '3': 6, '1': 8}));
      await t.pumpAndSettle();
      expect(_value(t), '0.0019928');
      expect(find.text('0.0000072 BTC'), findsOneWidget);
      expect(find.text('0.002 BTC'), findsOneWidget);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'Changing speed never silently reduces a typed amount to fit the new fee',
    (t) async {
      final f = _Phone();
      await f.open(t);
      await _enter(t, amount: '0.00199');
      final review = find.widgetWithText(FilledButton, 'Review payment');
      expect(t.widget<FilledButton>(review).onPressed, isNotNull);
      await _choose(t, 'Fast');
      expect(_value(t), '0.00199');
      expect(t.widget<FilledButton>(review).onPressed, isNull);
      await _choose(t, 'Slow');
      expect(_value(t), '0.00199');
      expect(t.widget<FilledButton>(review).onPressed, isNotNull);
      await _hit(t, find.text('Review payment'));
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee], [2, 199000, 422]);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'One pending lookup serves the latest speed choice and queued Max',
    (t) async {
      final f = _Phone();
      final request = f.prices.delayed = Completer<NetworkFees>();
      await f.open(t);
      await t.enterText(_address, vector.b);
      await t.pump();
      await _hit(t, find.text('Max'), pending: true);
      await _choose(t, 'Fast', pending: true);
      await _choose(t, 'Slow', pending: true);
      expect(_value(t), isEmpty);
      expect(f.prices.quotes, 1);
      request.complete(NetworkFees.fromJson(f.prices.rates));
      await t.pumpAndSettle();
      expect(_value(t), '0.0019964');
      expect(find.text('0.0000036 BTC'), findsOneWidget);
      expect(f.prices.quotes, 1);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'QR scanning preserves Fast and computes the sweep for the scanned script',
    (t) async {
      const recipient = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
      final f = _Phone();
      await f.open(t);
      await _choose(t, 'Fast');
      await _hit(t, find.text('Max'));
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/scan'),
        (c) async => switch (c.method) {
          'permit' => true,
          'start' => 'ok',
          'frame' => 'bitcoin:$recipient',
          'stop' => null,
          _ => throw StateError(c.method),
        },
      );
      await t.tap(find.byTooltip('Scan QR code'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 150));
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_address).controller!.text, recipient);
      // A legacy recipient costs three more virtual bytes than P2WPKH.
      expect(_value(t), '0.00198536');
      expect(find.text('0.00001464 BTC'), findsOneWidget);
      expect(f.prices.quotes, 1);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'Equal estimates give three distinct transaction fees and recheck the chosen target',
    (t) async {
      final f = _Phone();
      f.prices.rates = {'6': 2, '3': 2, '1': 2};
      await f.open(t);
      await _enter(t);
      for (final (label, cost) in [
        ('Slow', '0.00000142 BTC'),
        ('Standard', '0.00000284 BTC'),
        ('Fast', '0.00000426 BTC'),
      ]) {
        await _choose(t, label);
        expect(find.text(cost), findsOneWidget);
        expect(_value(t), '0.0005');
      }
      f.prices.rates['1'] = 8;
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsNothing);
      expect(find.textContaining('Network fee updated'), findsOneWidget);
      expect(find.text('0.00001136 BTC'), findsOneWidget);
      await _hit(t, find.text('Review payment'));
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee], [8, 50000, 1136]);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'At the rate floor the picker, Max and review agree on each distinct rate',
    (t) async {
      final f = _Phone();
      f.prices.rates = {'6': 1, '3': 1, '1': 1};
      await f.open(t);
      expect(find.text('2 sat/vB'), findsOneWidget);
      await _hit(t, _customise);
      expect(find.textContaining('matching estimates'), findsOneWidget);
      for (final rate in ['1 sat/vB', '2 sat/vB', '3 sat/vB']) {
        expect(find.text(rate).hitTestable(), findsOneWidget);
      }
      await _hit(t, find.text('Slow'));
      await t.enterText(_address, vector.b);
      await t.pumpAndSettle();
      await _hit(t, find.text('Max'));
      expect(_value(t), '0.0019982');
      await _choose(t, 'Standard');
      expect(_value(t), '0.0019964');
      await _choose(t, 'Fast');
      expect(_value(t), '0.0019946');
      await _hit(t, find.text('Review payment'));
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee, p.change], [3, 199460, 540, 0]);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'A missing quote at review clears a tied fee table and blocks sending until rechecked',
    (t) async {
      final f = _Phone();
      f.prices.rates = {'6': 1, '3': 1, '1': 1};
      await f.open(t);
      await _enter(t);
      await _choose(t, 'Fast');
      expect(find.text('0.00000426 BTC'), findsOneWidget);
      f.prices.rates.clear();
      await _hit(t, find.text('Review payment'));
      final review = find.widgetWithText(FilledButton, 'Review payment');
      expect(t.widget<FilledButton>(review).onPressed, isNull);
      expect(find.text('Confirm and send'), findsNothing);
      expect(find.text('0.00000426 BTC'), findsNothing);
      expect(_value(t), '0.0005');
      f.prices.rates = {'6': 2, '3': 3, '1': 3};
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('0.00000568 BTC'), findsOneWidget);
      await _hit(t, find.text('Review payment'));
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee], [4, 50000, 568]);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets('Ties near the rate ceiling never bypass the total fee cap', (
    t,
  ) async {
    final f = _Phone();
    f.prices.rates = {'6': 1, '3': 1000, '1': 1000};
    await f.open(t);
    await _enter(t);
    final review = find.widgetWithText(FilledButton, 'Review payment');
    expect(t.widget<FilledButton>(review).onPressed, isNull);
    await _hit(t, _customise);
    expect(find.text('999 sat/vB'), findsOneWidget);
    expect(find.text('1000 sat/vB'), findsOneWidget);
    await _hit(t, find.text('Fast'));
    expect(t.widget<FilledButton>(review).onPressed, isNull);
    expect(_value(t), '0.0005');
    await _choose(t, 'Slow');
    expect(t.widget<FilledButton>(review).onPressed, isNotNull);
    await _hit(t, find.text('Review payment'));
    final p = _plan(t);
    expect([p.rate, p.amount, p.fee], [1, 50000, 142]);
    await f.finish(t);
  }, variant: android);

  testWidgets(
    'Presets keep different target rates when a no-change fee is identical',
    (t) async {
      final f = _Phone();
      f.prices.rates = {'6': 2, '3': 2, '1': 2};
      await f.open(t);
      // Spending 99,600 of a 100,000-sat input leaves too little change
      // at any of these rates. All three real transactions cost 400 sats.
      await _enter(t, amount: '0.000996');
      await _hit(t, _customise);
      for (final rate in ['1 sat/vB', '2 sat/vB', '3 sat/vB']) {
        expect(find.text(rate), findsOneWidget);
      }
      expect(find.textContaining('same total fee'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(FeePicker),
          matching: find.text('0.000004 BTC'),
        ),
        findsNWidgets(3),
      );
      await _hit(t, find.text('Fast'));
      // A fresh quote can change the target even if the no-change fee
      // stays the same. The user still has to recheck the payment.
      f.prices.rates = {'3': 1, '1': 1};
      await _hit(t, find.text('Review payment'));
      expect(find.text('Confirm and send'), findsNothing);
      expect(find.textContaining('Network fee updated'), findsOneWidget);
      expect(find.text('0.000004 BTC'), findsOneWidget);
      await _hit(t, find.text('Review payment'));
      final p = _plan(t);
      expect([p.rate, p.amount, p.fee, p.change], [2, 99600, 400, 0]);
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'Back and Close dismiss the fee picker without losing the chosen speed or draft',
    (t) async {
      final f = _Phone();
      await f.open(t);
      await _enter(t);
      await _choose(t, 'Slow');
      for (final back in [true, false]) {
        await _hit(t, _customise);
        if (back) {
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
        } else {
          await _hit(t, find.byTooltip('Close'));
        }
        expect(find.text('Fast'), findsNothing);
        expect(find.text('Send Bitcoin'), findsOneWidget);
        expect(find.text('0.00000284 BTC'), findsOneWidget);
        expect(_value(t), '0.0005');
      }
      await f.finish(t);
    },
    variant: android,
  );

  for (final idle in [true, false]) {
    testWidgets(
      'An open fee sheet clears immediately on ${idle ? "auto-lock" : "background"}',
      (t) async {
        final f = _Phone();
        await f.open(t);
        await _enter(t);
        await _choose(t, 'Fast');
        await _hit(t, _customise);
        if (idle) {
          await t.pump(const Duration(seconds: 121));
        } else {
          background(t);
        }
        await t.pump();
        for (final text in [..._tiers, 'Customise', '0.00001136 BTC']) {
          expect(find.text(text, skipOffstage: false), findsNothing);
        }
        expect(find.byType(EditableText, skipOffstage: false), findsNothing);
        if (!idle) foreground(t);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet').hitTestable(), findsOneWidget);
        await f.unlock(t);
        await t.pumpAndSettle();
        await _hit(t, find.text('Send'));
        await _enter(t);
        expect(find.text('0.00000568 BTC'), findsOneWidget);
        expect(f.prices.quotes, 2);
        await f.finish(t);
      },
      variant: android,
    );
  }

  testWidgets(
    '320 pt, 200% text and Reduce Motion keep all three speeds reachable',
    (t) async {
      final f = _Phone();
      await f.open(t, reduced: true);
      t.view.physicalSize = const Size(640, 1136);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpAndSettle();
      for (final label in _tiers) {
        await _choose(t, label);
        expect(t.takeException(), isNull);
      }
      await f.finish(t);
    },
    variant: android,
  );

  testWidgets(
    'Retrying a saved transaction cannot substitute a different fee',
    (t) async {
      final f = _Phone();
      final original = Plan.make(
        vector.a,
        [
          (
            txid: '1'.padLeft(64, '0'),
            vout: 0,
            sats: 100000,
            script: BitcoinAddress.parse(vector.a)!.scriptHex,
          ),
        ],
        vector.b,
        50000,
        7,
      );
      await f.open(t, retry: Outbox.empty.prepare(original).dispatch.raw);
      expect(find.text('Retry original transaction'), findsOneWidget);
      expect(_customise, findsNothing);
      await _enter(t);
      await _hit(t, find.text('Review payment'));
      expect(find.text('Submit same transaction'), findsOneWidget);
      expect(_plan(t).binding, original.binding);
      expect(_customise, findsNothing);
      expect(f.prices.quotes, 0);
      await f.finish(t);
    },
    variant: android,
  );
}
