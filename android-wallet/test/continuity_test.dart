import 'dart:async';

import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/qr.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as vector;

// Deliberately leave the network request pending while the user interacts.
class _DelayedQuote extends Offline {
  final quote = Completer<int>();
  int reads = 0;

  @override
  Future<NetworkFees> fees() {
    reads++;
    return quote.future.then((rate) => NetworkFees.fromJson({'3': rate}));
  }
}

class _LargeBalance extends Offline {
  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    const sats = 1234567890123;
    final address = BitcoinAddress.parse(owner)!;
    final stats = stats112(address: address, count: 1, pending: 0);
    final page = page112(address: address, count: 1, pending: 0);
    stats['chain_stats']['funded_txo_sum'] = sats;
    page.single['vin'][0]['prevout']['value'] = sats + 100;
    page.single['vout'][0]['value'] = sats;
    return AddressHistory.reconcile(
      address: address,
      tip: tip112,
      firstStats: stats,
      secondStats: stats,
      firstPage: page,
      secondPage: page,
    );
  }
}

class _Feed extends Offline {
  final incoming = Completer<void>();

  @override
  Future<AddressHistory> sync(String owner) async {
    events.add('read');
    final refresh = events.length > 1;
    if (refresh) await incoming.future;
    return history112(
      address: BitcoinAddress.parse(owner)!,
      count: 16,
      pending: refresh ? 1 : 0,
    );
  }
}

Future<void> _contrast(WidgetTester t, Set<String> values) async {
  final labels = find.byWidgetPredicate(
    (w) => w is Text && values.contains(w.data ?? w.textSpan?.toPlainText()),
  );
  expect(labels, findsNWidgets(values.length));
  await expectLater(
    t,
    meetsGuideline(CustomMinimumContrastGuideline(finder: labels)),
  );
}

Future<void> _show(WidgetTester t, String label) async {
  await t.ensureVisible(find.text(label));
  await t.pumpAndSettle();
}

Future<void> _open(
  WidgetTester t,
  Offline service, {
  Size size = const Size(430, 932),
  double scale = 1,
  bool reduced = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = size;
  addTearDown(t.view.reset);
  t.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  t.platformDispatcher.accessibilityFeaturesTestValue =
      FakeAccessibilityFeatures(disableAnimations: reduced);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);

  final bus = t.binding.defaultBinaryMessenger;
  bus.setMockMethodCallHandler(
    const MethodChannel('com.coinsnug.bitcoin/local'),
    (call) async => switch (call.method) {
      'checkStorage' => 'btc-mainnet-v1',
      'pending' => '',
      'preferences' => 0,
      'setPreferences' => call.arguments == 2,
      'readFolio' => [0, 0, 0],
      'readBalance' => null,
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
  t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  await t.pumpWidget(BitcoinApp(connect: () => service));
  await t.pumpAndSettle();
  await _show(t, 'Unlock wallet');
  await t.tap(find.text('Unlock wallet'));
  for (int i = 0; i < 200 && find.text('Receive').evaluate().isEmpty; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await t.pump();
  }
  await t.pumpAndSettle();
  expect(service.events, ['read']);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader('SnugFigures')
          ..addFont(rootBundle.load('assets/SnugFigures_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/SnugFigures_700Bold.ttf')))
        .load();
    await (FontLoader('DMSans')
          ..addFont(rootBundle.load('assets/DMSans_400Regular.ttf'))
          ..addFont(rootBundle.load('assets/DMSans_700Bold.ttf')))
        .load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  testWidgets(
    'Fee and total hold their baselines as Max and an exact amount replace each other',
    (t) async {
      final live = Offline();
      await _open(t, live, size: const Size(390, 844));
      await t.tap(find.text('Send'));
      await t.pumpAndSettle();
      final fields = find.byType(TextField);
      final action = find.text('Review payment');
      final names = ['Network fee', 'Total to pay'];
      final before = [for (final n in names) t.getTopLeft(find.text(n)).dy];
      final button = t.getCenter(action);
      await t.enterText(fields.first, vector.b);
      await t.pumpAndSettle();
      await t.tap(find.text('Max'));
      await t.pumpAndSettle();
      expect(find.text('0.002 BTC'), findsOneWidget);
      expect(t.getCenter(action), button);
      for (final draft in ['0.00005001', '0.00000000', '0.00007']) {
        await t.enterText(fields.last, draft);
        await t.pumpAndSettle();
        expect([for (final n in names) t.getTopLeft(find.text(n)).dy], before);
        expect(t.getCenter(action), button);
      }
      await t.tap(action);
      await t.pumpAndSettle();
      final gate = Completer<void>();
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (method) async {
          if (method.method == 'sendBTC') {
            await gate.future;
            return [method.method, method.arguments, vector.fixture()];
          }
          if (method.method == 'statusBTC') return 'stored';
          expectSync(method.method, 'cancel1120');
          return null;
        },
      );
      await t.tap(find.text('Confirm and send'));
      await t.pump();
      expect(find.text('0.00007 BTC'), findsOneWidget);
      expect(find.text(vector.b, skipOffstage: false), findsNothing);
      await t.tap(find.byTooltip('Lock'));
      await t.pump();
      expect(find.text('0.00007 BTC', skipOffstage: false), findsNothing);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(live.events, isNot(contains('post')));
      expect(find.text('Bitcoin sent'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Fast Send and Review taps start one request each. Back keeps the exact draft',
    (t) async {
      final service = _DelayedQuote();
      await _open(t, service);
      await _show(t, 'Send');
      await _contrast(t, {'0.002 BTC', 'Send', 'Receive'});
      // Deliberately tap the old control twice before the next rendered frame.
      await t.tap(find.text('Send'));
      await t.tap(find.text('Send'));
      await t.pump();
      expect(find.byTooltip('Scan QR code'), findsOneWidget);
      expect(find.byTooltip('Paste address'), findsNothing);
      expect(find.text('Receive'), findsNothing);
      await t.pump(const Duration(milliseconds: 550));
      expect(service.reads, 1);

      final fields = find.byType(TextField);
      await t.enterText(fields.first, vector.b);
      await t.enterText(fields.last, '0.00005001');
      t.view.viewInsets = const FakeViewPadding(bottom: 310);
      await t.pump();
      service.quote.complete(2);
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isTrue);
      expect(find.text('0.00005285 BTC'), findsOneWidget);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await _show(t, 'Review payment');
      await t.tap(find.text('Review payment'));
      await t.tap(find.text('Review payment'));
      await t.pumpAndSettle();
      expect(service.events, ['read', 'read']);
      expect(service.reads, 2);
      expect(find.text('0.00005001 BTC'), findsOneWidget);
      expect(find.text('0.00005285 BTC'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(t.widget<TextField>(fields.first).controller!.text, vector.b);
      expect(t.widget<TextField>(fields.last).controller!.text, '0.00005001');
      expect(service.events, ['read', 'read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A late system text edit cannot revive a locked Send draft', (
    t,
  ) async {
    final service = Offline();
    await _open(t, service, size: const Size(320, 640), scale: 2);
    var clipboardReads = 0;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.getData') clipboardReads++;
        return null;
      },
    );
    await _show(t, 'Send');
    await t.tap(find.text('Send'));
    await t.pumpAndSettle();
    final address = find.byType(TextField).first;
    await t.ensureVisible(address);
    await t.pumpAndSettle();
    await t.enterText(address, vector.b);
    t.view.viewInsets = const FakeViewPadding(bottom: 240);
    await t.pumpAndSettle();
    expect(t.widget<TextField>(address).controller!.text, vector.b);
    expect(clipboardReads, 0);
    final client =
        t.testTextInput.log
                .lastWhere((call) => call.method == 'TextInput.setClient')
                .arguments[0]
            as int;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(find.byType(EditableText, skipOffstage: false), findsNothing);
    expect(find.text(vector.b, skipOffstage: false), findsNothing);
    // Simulate the keyboard finishing an edit for the previous input client.
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.textInput.name,
      SystemChannels.textInput.codec.encodeMethodCall(
        MethodCall('TextInputClient.updateEditingState', [
          client,
          TextEditingValue(text: vector.a).toJSON(),
        ]),
      ),
      (_) {},
    );
    t.view.resetViewInsets();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(find.text('Unlock wallet'), findsOneWidget);
    expect(find.text(vector.a), findsNothing);
    expect(service.events, ['read']);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Expanded activity stays readable when an incoming payment arrives above it',
    (t) async {
      final service = _Feed();
      await _open(t, service, size: const Size(360, 740), scale: 1.5);
      await _show(t, 'Activity');
      await t.tap(find.text('Activity'));
      await t.pumpAndSettle();
      final receipts = find.text('Received').hitTestable();
      await t.drag(receipts.last, const Offset(0, -380));
      await t.pumpAndSettle();
      await t.tap(receipts.first);
      await t.pumpAndSettle();
      await _show(t, 'Transaction ID');
      final id = t
          .widget<Text>(find.textContaining(RegExp(r'^[a-f0-9]{64}$')))
          .data!;
      final current = find.text(id);
      final before = t.getTopLeft(current);
      await t.pump(const Duration(seconds: 31));
      expect(service.events, ['read', 'read']);
      expect(t.getTopLeft(current), before);
      service.incoming.complete();
      await t.pumpAndSettle();
      expect(current.hitTestable(), findsOneWidget);
      expect(find.text('Copy ID'), findsOneWidget);
      expect(find.text('View on mempool.space'), findsOneWidget);
      expect(t.getTopLeft(current).dy, closeTo(before.dy, 1));
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'A narrow wallet keeps full BTC and sat values private on the first frame of concealment',
    (t) async {
      await _open(t, _LargeBalance(), size: const Size(320, 640), scale: 2);
      Future<void> conceal(String value) async {
        final amount = find.text(value);
        final spoken = find.bySemanticsLabel(RegExp(RegExp.escape(value)));
        expect(amount.hitTestable(), findsOneWidget);
        expect(spoken, findsWidgets);
        await t.tap(find.byTooltip('Hide balance'));
        await t.pump();
        expect(find.textContaining(value, skipOffstage: false), findsNothing);
        expect(spoken, findsNothing);
        await t.tap(find.byTooltip('Show balance'));
        await t.pumpAndSettle();
        expect(amount, findsOneWidget);
      }

      await conceal('12,345.67890123 BTC');
      for (final option in ['Settings', 'sats', 'Wallet']) {
        await _show(t, option);
        await t.tap(find.text(option));
        await t.pumpAndSettle();
      }
      await conceal('1,234,567,890,123 sat');
    },
  );

  testWidgets(
    'Back from Verify backup restores scrolled Settings and allows recovery details to reopen',
    (t) async {
      final service = Offline();
      await _open(t, service, size: const Size(320, 640), scale: 1.5);
      Future<void> choose(String label) async {
        await _show(t, label);
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await choose('Settings');
      final details = find.text('Review backup');
      final verify = find.text('Verify backup');
      double offset() => Scrollable.of(t.element(details)).position.pixels;
      await _show(t, 'Review backup');
      final before = offset();
      expect(before, greaterThan(0));
      await t.tap(details);
      await t.pumpAndSettle();
      expect(find.text('Recovery details'), findsOneWidget);
      await choose('Verify backup');
      expect(find.text('0 / 24'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('folio-title')), findsOneWidget);
      expect(find.text('0 / 24'), findsNothing);
      expect(offset(), closeTo(before, 1));
      expect(verify, findsNothing);
      await choose('Review backup');
      expect(verify, findsOneWidget);
      await choose('Verify backup');
      expect(find.text('0 / 24'), findsOneWidget);
      expect(service.events, ['read']);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final reduced in [false, true]) {
    testWidgets(
      'Copy is single-flight and leaves the QR still. Reduced motion $reduced',
      (t) async {
        final service = Offline();
        await _open(t, service, reduced: reduced, scale: reduced ? 2 : 1);
        final write = Completer<void>();
        final copied = <String>[];
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'Clipboard.setData') {
              copied.add(call.arguments['text'] as String);
              await write.future;
            }
            return null;
          },
        );
        await _show(t, 'Receive');
        await t.tap(find.text('Receive'));
        await t.pumpAndSettle();
        await _show(t, 'Copy address');
        await _contrast(t, {vector.a, 'Copy address'});
        final qr = find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is AddressPainter,
        );
        final rect = t.getRect(qr);
        expect(rect.width, rect.height);
        expect(rect.width % AddressQR.size, 0);
        expect(
          find.bySemanticsLabel(RegExp('Bitcoin address QR code')),
          findsOneWidget,
        );
        await t.tap(find.text('Copy address'));
        await t.tap(find.text('Copy address'));
        await t.pump(const Duration(milliseconds: 350));
        expect(copied, [vector.a]);
        expect(find.text('Address copied.'), findsNothing);
        write.complete();
        await t.pump();
        for (final ms in [0, 75, 110, 300]) {
          await t.pump(Duration(milliseconds: ms));
          expect(t.getRect(qr), rect);
          expect(find.text('Address copied.'), findsOneWidget);
        }
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        expect(find.text('Copy address'), findsOneWidget);
        expect(t.getRect(qr), rect);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        expect(qr, findsNothing);
        expect(find.text(vector.a, skipOffstage: false), findsNothing);
        expect(
          find.bySemanticsLabel(RegExp('Bitcoin address QR code')),
          findsNothing,
        );
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
