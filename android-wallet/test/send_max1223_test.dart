import 'dart:async';

import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'motion122_test.dart' show MotionFixture;
import 'wallet_test.dart' as vector;

// Two 100,000-sat inputs. At 2 sat/vB the fee is 360 sats for a
// P2WPKH recipient, or 366 for a P2PKH recipient.
const _legacy = '1BoatSLRHtKNngkdXEeobR76b53LETtpyT';
const _nativeMax = '0.0019964';
const _legacyMax = '0.00199634';

class _Network extends Offline {
  int quotes = 0;
  int payments = 2;
  Completer<int>? firstQuote;

  @override
  Future<NetworkFees> fees() async {
    final n = ++quotes == 1 && firstQuote != null
        ? await firstQuote!.future
        : price;
    return NetworkFees.fromJson({'3': n});
  }

  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    expectSync(owner, vector.a);
    return history112(
      address: BitcoinAddress.parse(owner)!,
      count: payments,
      pending: 0,
    );
  }
}

class _Send extends MotionFixture {
  final network = _Network();
  @override
  Offline get service => network;

  Future<void> open(WidgetTester t) async {
    await start(t);
    t.view.physicalSize = const Size(860, 1864);
    await t.pumpAndSettle();
    await unlock(t);
    await t.pumpAndSettle();
    expect(network.events, ['read']);
    await enterSend(t);
  }

  Future<void> enterSend(WidgetTester t) async {
    await t.tap(find.text('Send'));
    await t.pump();
    // Allow the screen entrance to finish without waiting for the fee.
    await t.pump(const Duration(milliseconds: 600));
    expect(
      find.text('Available · ${network.payments == 0 ? '0' : '0.002'} BTC'),
      findsOneWidget,
    );
  }

  Future<void> finish(WidgetTester t) async {
    expect(network.events, isNot(contains('post')));
    expect(calls, isNot(contains('sendBTC')));
    await t.pumpWidget(const SizedBox.shrink());
  }
}

Finder get _address => find.byType(TextField).first;
Finder get _amount => find.byType(TextField).at(1);
String _value(WidgetTester t) => t.widget<TextField>(_amount).controller!.text;

bool _enabled(WidgetTester t, String name) =>
    t
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text(name),
            matching: find.bySubtype<ButtonStyleButton>(),
          ),
        )
        .onPressed !=
    null;

Future<void> _max(WidgetTester t) async {
  expect(_enabled(t, 'Max'), isTrue);
  await t.ensureVisible(find.text('Max'));
  await t.pump();
  await t.tap(find.text('Max'));
  await t.pump();
}

// Exercise Flutter's text-editing action directly, without an app paste button.
Future<void> _pasteFromMenu(WidgetTester t) => t
    .state<EditableTextState>(
      find.descendant(of: _address, matching: find.byType(EditableText)),
    )
    .pasteText(SelectionChangedCause.toolbar);

void _waiting(WidgetTester t) {
  expect(_value(t), isEmpty);
  expect(_enabled(t, 'Review payment'), isFalse);
  expect(find.text('Confirm and send'), findsNothing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  testWidgets(
    'Max waits for the pasted destination when its fee arrives first',
    (t) async {
      final app = _Send();
      final quote = app.network.firstQuote = Completer<int>();
      final clipboard = Completer<String>();
      await app.open(t);
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (c) async => c.method == 'Clipboard.getData'
            ? {'text': await clipboard.future}
            : null,
      );
      await _max(t);
      await t.showKeyboard(_address);
      final paste = _pasteFromMenu(t);
      await t.pump();
      quote.complete(2);
      await t.pump();
      _waiting(t);
      expect(t.widget<TextField>(_address).controller!.text, isEmpty);
      clipboard.complete(_legacy);
      await paste;
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_address).controller!.text, _legacy);
      expect(_value(t), _legacyMax);
      expect(_enabled(t, 'Review payment'), isTrue);
      expect(app.network.quotes, 1);
      await app.finish(t);
    },
    variant: android,
  );

  for (final cancel in [true, false]) {
    testWidgets(
      'A pending Max is cancelled by ${cancel ? "a second tap" : "replacing the address"}',
      (t) async {
        final app = _Send();
        final quote = app.network.firstQuote = Completer<int>();
        await app.open(t);
        await t.enterText(_address, vector.b);
        await t.pump();
        await _max(t);
        _waiting(t);
        if (cancel) {
          await _max(t);
        } else {
          await t.enterText(_address, _legacy);
        }
        quote.complete(2);
        await t.pumpAndSettle();
        _waiting(t);
        await _max(t);
        expect(_value(t), cancel ? _nativeMax : _legacyMax);
        await app.finish(t);
      },
      variant: android,
    );
  }

  for (final paste in [false, true]) {
    testWidgets(
      'Select Max before ${paste ? "pasting" : "typing"} the destination',
      (t) async {
        final app = _Send();
        await app.open(t);
        await _max(t);
        _waiting(t);
        if (paste) {
          t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            (call) async =>
                call.method == 'Clipboard.getData' ? {'text': _legacy} : null,
          );
          await t.showKeyboard(_address);
          await _pasteFromMenu(t);
        } else {
          await t.enterText(_address, vector.b.substring(0, 8));
          await t.pump();
          _waiting(t);
          await t.enterText(_address, vector.b);
        }
        await t.pumpAndSettle();
        expect(_value(t), paste ? _legacyMax : _nativeMax);
        expect(_enabled(t, 'Review payment'), isTrue);
        expect(app.network.quotes, 1);

        // Never carry an already calculated sweep over to a different script.
        await t.enterText(_address, paste ? vector.b : _legacy);
        await t.pumpAndSettle();
        _waiting(t);
        await _max(t);
        expect(_value(t), paste ? _nativeMax : _legacyMax);
        await app.finish(t);
      },
      variant: android,
    );
  }

  testWidgets('A queued Max uses the destination returned by the QR scanner', (
    t,
  ) async {
    final app = _Send();
    await app.open(t);
    final calls = <String>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/scan'),
      (method) async {
        calls.add(method.method);
        return switch (method.method) {
          'permit' => true,
          'start' => 'ok',
          'frame' => 'bitcoin:$_legacy',
          'stop' => null,
          _ => throw StateError(method.method),
        };
      },
    );
    await _max(t);
    _waiting(t);
    await t.tap(find.byTooltip('Scan QR code'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 150));
    await t.pumpAndSettle();
    expect(calls, ['permit', 'start', 'frame', 'stop']);
    expect(t.widget<TextField>(_address).controller!.text, _legacy);
    expect(_value(t), _legacyMax);
    expect(_enabled(t, 'Review payment'), isTrue);
    await app.finish(t);
  }, variant: android);

  for (final lock in [false, true]) {
    testWidgets(
      'A saved fee estimate expires after ${lock ? "locking" : "30 seconds"}',
      (t) async {
        final app = _Send();
        await app.open(t);
        await t.pumpAndSettle();
        expect(app.network.quotes, 1);
        await t.tap(lock ? find.byTooltip('Lock') : find.byType(BackButton));
        await t.pumpAndSettle();
        app.network.price = 3;
        if (lock) {
          await app.unlock(t);
        } else {
          await t.pump(const Duration(seconds: 31));
        }
        await t.pumpAndSettle();
        await app.enterSend(t);
        await t.enterText(_address, vector.b);
        await t.pumpAndSettle();
        await _max(t);
        expect(app.network.quotes, 2);
        expect(_value(t), '0.0019946');
        await app.finish(t);
      },
      variant: android,
    );
  }

  for (final edit in [false, true]) {
    testWidgets('Max during a slow fee lookup, manual edit = $edit', (t) async {
      final app = _Send();
      final quote = app.network.firstQuote = Completer<int>();
      await app.open(t);
      await t.enterText(_address, vector.b);
      await t.pump();
      await _max(t);
      await t.pump(const Duration(seconds: 2));
      _waiting(t);
      expect(app.network.quotes, 1);
      if (edit) {
        await t.enterText(_amount, '0.00005');
        await t.pump();
        expect(_enabled(t, 'Review payment'), isFalse);
      }
      quote.complete(3);
      await t.pumpAndSettle();
      expect(_value(t), edit ? '0.00005' : '0.0019946');
      expect(_enabled(t, 'Review payment'), isTrue);
      expect(app.network.quotes, 1);
      await app.finish(t);
    }, variant: android);
  }

  for (final lock in [false, true]) {
    testWidgets(
      'A late Max quote cannot alter a new draft after ${lock ? "Lock" : "Back"}',
      (t) async {
        final app = _Send();
        final stale = app.network.firstQuote = Completer<int>();
        await app.open(t);
        await t.enterText(_address, vector.b);
        await t.pump();
        await _max(t);
        _waiting(t);
        await t.tap(lock ? find.byTooltip('Lock') : find.byType(BackButton));
        await t.pumpAndSettle();
        if (lock) {
          await app.unlock(t);
          await t.pumpAndSettle();
        }
        await app.enterSend(t);
        await t.enterText(_address, _legacy);
        await t.pumpAndSettle();
        expect(app.network.quotes, 2);
        _waiting(t);
        stale.complete(4);
        await t.pumpAndSettle();
        _waiting(t);
        await _max(t);
        expect(_value(t), _legacyMax);
        await app.finish(t);
      },
      variant: android,
    );
  }

  testWidgets(
    'Max cannot fill for a malformed address, this wallet or a published example',
    (t) async {
      final app = _Send();
      await app.open(t);
      await _max(t);
      for (final raw in ['invalid', vector.a, BitcoinAddress.publicExample]) {
        await t.enterText(_address, raw);
        await t.pumpAndSettle();
        _waiting(t);
      }
      await app.finish(t);
    },
    variant: android,
  );

  testWidgets('Max stays disabled for a wallet with no spendable coins', (
    t,
  ) async {
    final app = _Send();
    app.network.payments = 0;
    await app.open(t);
    expect(_enabled(t, 'Max'), isFalse);
    await t.enterText(_address, vector.b);
    await t.pumpAndSettle();
    expect(_enabled(t, 'Max'), isFalse);
    _waiting(t);
    await app.finish(t);
  }, variant: android);

  testWidgets(
    'Reopening Send reuses a recent estimate but Review rechecks and rejects a changed fee',
    (t) async {
      final app = _Send();
      await app.open(t);
      await t.pumpAndSettle();
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      app.network.price = 3;
      await app.enterSend(t);
      await t.enterText(_address, vector.b);
      await t.pumpAndSettle();
      await _max(t);
      expect(_value(t), _nativeMax);
      expect(app.network.quotes, 1);
      final review = find.text('Review payment');
      await t.ensureVisible(review);
      await t.pumpAndSettle();
      await t.tap(review);
      await t.pumpAndSettle();
      expect(app.network.events, ['read', 'read']);
      expect(app.network.quotes, 2);
      expect(find.textContaining('Network fee updated'), findsOneWidget);
      _waiting(t);
      await _max(t);
      expect(_value(t), '0.0019946');
      await app.finish(t);
    },
    variant: android,
  );
}
