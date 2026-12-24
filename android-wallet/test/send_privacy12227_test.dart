// Synthetic wallet and provider responses only. No phone, keys, or broadcast.
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/fee_picker.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'accounting11821_test.dart' as data;
import 'flow_test.dart' show Offline;
import 'motion122_test.dart' show MotionFixture;
import 'wallet_test.dart' as vector;

class _Provider extends Offline {
  bool cacheOnly = false;

  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    if (cacheOnly) throw StateError('Offline fixture');
    return data.original;
  }
}

class _PrivateSend extends MotionFixture {
  @override
  final _Provider service = _Provider();

  Future<void> open(
    WidgetTester t, {
    bool cacheOnly = false,
    bool manual = false,
  }) async {
    service.cacheOnly = cacheOnly;
    await start(t);
    await t.pumpAndSettle();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async => switch (c.method) {
        'checkStorage' => 'btc-mainnet-v1',
        'preferences' => manual ? 0 : 1,
        'readFolio' => [0, 0, 0],
        'readBalance' =>
          cacheOnly
              ? [100000, DateTime.now().millisecondsSinceEpoch - 60000]
              : null,
        'writeBalance' => true,
        'pending' => '',
        _ => throw StateError(c.method),
      },
    );
    await unlock(t);
    await t.pumpAndSettle();
    if (manual) {
      await t.tap(find.byTooltip('Hide balance'));
      await t.pumpAndSettle();
    }
    expect(find.text('Balance hidden'), findsOneWidget);
    await data.tap(t, 'Send');
  }

  Future<void> finish(WidgetTester t) async {
    expect(service.events, isNot(contains('post')));
    expect(calls, isNot(contains('sendBTC')));
    await t.pumpWidget(const SizedBox.shrink());
  }
}

void _masked(WidgetTester t) {
  final balances = RegExp(r'0\.001\b|0\.00099778|0\.00099445|0\.00000222');
  expect(find.textContaining(balances, findRichText: true), findsNothing);
  expect(find.bySemanticsLabel(balances), findsNothing);
  expect(
    t.widget<TextButton>(find.widgetWithText(TextButton, 'Max')).onPressed,
    isNull,
  );
  expect(find.text('Show balance'), findsOneWidget);
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  for (final cacheOnly in [false, true]) {
    testWidgets(
      'Hidden on unlock masks Send and Max, cache only = $cacheOnly',
      (t) async {
        final f = _PrivateSend();
        await f.open(t, cacheOnly: cacheOnly);
        _masked(t);
        await t.enterText(find.byType(TextField).first, vector.b);
        await t.pumpAndSettle();
        _masked(t);
        await data.tap(t, 'Show balance');
        expect(
          find.text(
            cacheOnly ? 'Last known · 0.001 BTC' : 'Available · 0.001 BTC',
          ),
          findsOneWidget,
        );
        if (!cacheOnly) {
          expect(find.text('0.00099778 BTC'), findsOneWidget);
          await data.tap(t, 'Max');
          expect(
            t.widget<TextField>(find.byType(TextField).at(1)).controller!.text,
            '0.00099778',
          );
        } else {
          expect(
            t
                .widget<TextButton>(find.widgetWithText(TextButton, 'Max'))
                .onPressed,
            isNull,
          );
        }
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(find.text('Balance hidden'), findsOneWidget);
        await data.tap(t, 'Send');
        _masked(t);
        await f.finish(t);
      },
      variant: android,
    );
  }
  testWidgets(
    'Private Send offers public rates only, then reprices Max after reveal',
    (t) async {
      final f = _PrivateSend();
      await f.open(t, manual: true);
      await t.enterText(find.byType(TextField).first, vector.b);
      await t.pumpAndSettle();
      await data.tap(t, 'Customise');
      final picker = t.widget<FeePicker>(find.byType(FeePicker));
      expect(picker.quotes.values.map((q) => q.rate), [1, 2, 5]);
      expect(
        picker.quotes.values.every((q) => q.cost == null && !q.overBalance),
        isTrue,
      );
      expect(find.textContaining('Fees shown for Max'), findsNothing);
      // The blank amount field has a static 0.00 hint. No nonzero
      // figure, including a fee or maximum, may be announced underneath.
      expect(find.bySemanticsLabel(RegExp(r'0\.0*[1-9]')), findsNothing);
      await data.tap(t, 'Fast');
      _masked(t);
      await data.tap(t, 'Show balance');
      expect(find.text('0.00099445 BTC'), findsOneWidget);
      await f.finish(t);
    },
    variant: android,
  );
  testWidgets(
    'Private manual send masks no-change total until explicit review',
    (t) async {
      final f = _PrivateSend();
      await f.open(t);
      await t.enterText(find.byType(TextField).first, vector.b);
      await t.enterText(find.byType(TextField).at(1), '0.000997');
      await t.pumpAndSettle();
      _masked(t);
      expect(find.text('0.000003 BTC'), findsNothing);
      await data.tap(t, 'Review payment');
      expect(find.text('0.000997 BTC'), findsOneWidget);
      expect(find.text('0.000003 BTC'), findsOneWidget);
      expect(find.text('0.001 BTC'), findsOneWidget);
      await data.tap(t, 'Edit payment');
      _masked(t);
      await f.finish(t);
    },
    variant: android,
  );
}
