import 'dart:async';

import 'package:coinsnug_btc/bitcoin_results.dart';
import 'package:coinsnug_btc/finish.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('com.coinsnug.bitcoin/explorer');
const _label = 'View on mempool.space';
final _confirmed = '0123456789abcdef' * 4;
final _pending = 'fe' * 32;

Future<void> _show(WidgetTester t, List<Payment> entries) async {
  await t.pumpWidget(
    MaterialApp(
      theme: Snug.theme(),
      home: Scaffold(
        body: BitcoinResults(
          history: PaymentLog(950000, entries, false),
          sats: false,
          refresh: () async {},
          refreshing: false,
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  for (final status in ['pending', 'confirmed']) {
    testWidgets('Explorer sends only the tapped $status ID', (t) async {
      final calls = <MethodCall>[];
      final bus = t.binding.defaultBinaryMessenger;
      bus.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call);
        return true;
      });
      String? copied;
      bus.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
        return null;
      });
      await _show(t, [
        Payment(_pending, -70000, 120, null, null, false),
        Payment(_confirmed, 90000, 150, 940000, 1700000000, false),
      ]);
      expect(find.text(_label), findsNothing);
      final expected = status == 'pending' ? _pending : _confirmed;
      await _tap(t, find.byKey(ValueKey('tx-$expected')));
      expect(find.text(_label), findsOneWidget);
      expect(find.text('Copy ID'), findsOneWidget);
      expect(calls, isEmpty);
      await _tap(t, find.text(_label));
      expect(calls.single.method, 'openTransaction');
      expect(calls.single.arguments, expected);
      expect(copied, isNull);
      await _tap(t, find.text('Copy ID'));
      expect(copied, expected);
      expect(calls.length, 1);
    });
  }

  testWidgets('Malformed IDs cannot open an external URL', (t) async {
    int opened = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      opened++;
      return true;
    });
    for (final bad in [
      '',
      '0' * 64,
      'g' * 64,
      _confirmed.toUpperCase(),
      'f' * 63,
      'f' * 65,
      '$_confirmed\n',
      '$_pending?x=1',
      'https://example.org/',
    ]) {
      await _show(t, [Payment(bad, 1000, 10, null, null, false)]);
      await _tap(t, find.byKey(ValueKey('tx-$bad')));
      expect(find.text('Transaction ID'), findsOneWidget);
      expect(find.text(_label), findsNothing);
    }
    expect(opened, 0);
  });

  for (final reply in ['missing', 'denied', 'error']) {
    testWidgets('Explorer unavailable ($reply) leaves Copy ID available', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        if (reply == 'missing') throw MissingPluginException();
        if (reply == 'error') throw PlatformException(code: 'unavailable');
        return false;
      });
      await _show(t, [Payment(_pending, -1000, 10, null, null, false)]);
      await _tap(t, find.text('Sent', skipOffstage: false));
      await _tap(t, find.text(_label));
      expect(
        find.textContaining('Couldn’t open mempool.space'),
        findsOneWidget,
      );
      expect(find.text('Copy ID'), findsOneWidget);
      expect(find.text('Transaction ID'), findsOneWidget);
    });
  }

  testWidgets(
    'A double tap opens one explorer and a late reply stays silent after closing',
    (t) async {
      int opened = 0;
      final result = Completer<bool>();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
        call,
      ) async {
        opened++;
        return result.future;
      });
      await _show(t, [
        Payment(_confirmed, 50000, 10, 940000, 1700000000, false),
      ]);
      await _tap(t, find.text('Received'));
      await _tap(t, find.text(_label));
      await _tap(t, find.text(_label));
      expect(opened, 1);
      await _tap(t, find.byTooltip('Close'));
      result.complete(false);
      await t.pumpAndSettle();
      expect(find.textContaining('Couldn’t open'), findsNothing);
    },
  );
}
