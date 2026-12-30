// CS-04. Normal widget tests stop at the payment review. The separate,
// isolated Core runner provides synthetic outpoints and captures signed
// transactions before any real transport. Never use a personal wallet.
import 'dart:convert';
import 'dart:io';

import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'flow_test.dart' show Offline;
import 'wallet_test.dart' as fixture;

const _run = String.fromEnvironment('CS04_RUN');

// Independent literals. Do not derive the expected labels using the wallet's
// display functions. Each mocked funding output is 100,000 sats.
const _examples = {
  'native': (fixture.b, '0.00005 BTC', '0.00000284 BTC', '0.00005284 BTC', 1),
  'legacy': (
    '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa',
    '0.0012 BTC',
    '0.00000428 BTC',
    '0.00120428 BTC',
    2,
  ),
  'nested': (
    '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy',
    '0.00199638 BTC',
    '0.00000362 BTC',
    '0.002 BTC',
    2,
  ),
  'witness': (
    'bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3',
    '0.00006 BTC',
    '0.00000308 BTC',
    '0.00006308 BTC',
    1,
  ),
  'taproot': (
    'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0',
    '0.0012 BTC',
    '0.00000446 BTC',
    '0.00120446 BTC',
    2,
  ),
};

class _Capture extends Offline {
  _Capture(this.ids);
  final List<String> ids;
  String journal = '';
  String? capturedWire, capturedId;

  @override
  Future<AddressHistory> sync(String owner) async {
    expectSync(owner, fixture.a);
    final address = BitcoinAddress.parse(owner)!;
    final stats = stats112(address: address, count: ids.length, pending: 0);
    final page = page112(address: address, count: ids.length, pending: 0);
    for (var i = 0; i < ids.length; i++) {
      page[i]['txid'] = ids[i];
    }
    return AddressHistory.reconcile(
      address: address,
      tip: tip112,
      firstStats: stats,
      secondStats: stats,
      firstPage: page,
      secondPage: page,
    );
  }

  @override
  Future<void> broadcast(
    String wire,
    String expected, {
    required Future<void> Function() beforeWrite,
  }) async {
    expectSync(_run, isNotEmpty);
    expectSync(capturedWire, isNull);
    await beforeWrite();
    final state = Outbox.decode(journal);
    expectSync(state.items.keys.single, expected);
    expectSync(state.beforeDispatch, isNull);
    expectSync(state.items[expected]!.accepted, isFalse);
    capturedId = expected;
    capturedWire = wire;
  }
}

Future<void> _press(
  WidgetTester t,
  String label, {
  bool awaitWallet = false,
}) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  if (awaitWallet) {
    for (int i = 0; i < 300 && find.text('Receive').evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 60));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
    }
  }
  await t.pumpAndSettle();
  if (awaitWallet) expect(find.text('Receive'), findsOneWidget);
}

void main() {
  for (final example in _examples.entries) {
    final name = example.key;
    final (address, amount, fee, debit, count) = example.value;
    testWidgets('CS-04 reviewed destination and totals • $name', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(430, 932);
      addTearDown(t.view.reset);
      final ids = <String>[];
      if (_run.isNotEmpty) {
        expect(_run, matches(RegExp(r'^cs04-[a-zA-Z0-9_-]+$')));
        final file = File('build/$_run/funding.json');
        final map = jsonDecode(file.readAsStringSync()) as Map;
        ids.addAll((map[name] as List).cast<String>());
      } else {
        ids.addAll(List.generate(count, (i) => '${i + 1}'.padLeft(64, '0')));
      }
      expect(ids, hasLength(count));
      expect(ids.toSet(), hasLength(count));
      expect(ids, everyElement(matches(RegExp(r'^[0-9a-f]{64}$'))));
      final capture = _Capture(ids);
      final bus = t.binding.defaultBinaryMessenger;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/local'),
        (c) async {
          switch (c.method) {
            case 'checkStorage':
              return 'btc-mainnet-v1';
            case 'preferences':
              return 0;
            case 'readFolio':
              return [0, 0, 0];
            case 'readBalance':
              return null;
            case 'writeBalance':
              return true;
            case 'pending':
              return capture.journal;
            case 'replacePending':
              expectSync(c.arguments[0], fixture.a);
              expectSync(c.arguments[1], capture.journal);
              capture.journal = c.arguments[2] as String;
              return true;
            default:
              throw StateError(c.method);
          }
        },
      );
      var approvals = 0;
      bus.setMockMethodCallHandler(
        const MethodChannel('com.coinsnug.bitcoin/vault'),
        (c) async {
          if (c.method == 'statusBTC') return 'stored';
          if (c.method == 'sendBTC') {
            expectSync(_run, isNotEmpty);
            approvals++;
          } else {
            expectSync(c.method, 'openBTC');
          }
          return [c.method, c.arguments, fixture.fixture()];
        },
      );
      await t.pumpWidget(BitcoinApp(connect: () => capture));
      await t.pumpAndSettle();
      await _press(t, 'Unlock wallet', awaitWallet: true);
      await _press(t, 'Send');
      await t.enterText(find.byType(EditableText).first, address);
      await t.pumpAndSettle();
      if (name == 'nested') {
        await _press(t, 'Max');
      } else {
        await t.enterText(
          find.byType(EditableText).at(1),
          amount.split(' ').first,
        );
        await t.pumpAndSettle();
      }
      await _press(t, 'Review payment');
      expect(find.text('Confirm and send'), findsOneWidget);
      expect(find.text('Recipient gets'), findsOneWidget);
      expect(find.text('Bitcoin address'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('Recipient gets')).dy,
        lessThan(t.getTopLeft(find.text(amount)).dy),
      );
      expect(
        t.getTopLeft(find.text('Bitcoin address')).dy,
        lessThan(t.getTopLeft(find.text(address)).dy),
      );
      String displayed(String text, [String? label]) {
        final value = label == null
            ? find.text(text)
            : find.descendant(
                of: find.ancestor(
                  of: find.text(label),
                  matching: find.byType(Wrap),
                ),
                matching: find.text(text),
              );
        expect(value, findsOneWidget);
        // Silk uses two font sizes for the quantity and its currency.
        // Read the complete rendered label, including both spans.
        final labelWidget = t.widget<Text>(value);
        return labelWidget.data ?? labelWidget.textSpan!.toPlainText();
      }

      final observed = [
        displayed(address),
        displayed(amount),
        displayed(fee, 'Network fee'),
        displayed(debit, 'Total to pay'),
      ];
      expect(approvals, 0);
      expect(capture.capturedWire, isNull);
      if (_run.isNotEmpty) {
        await _press(t, 'Confirm and send', awaitWallet: true);
        expect(approvals, 1);
        final stored = Outbox.decode(capture.journal).items.values.single;
        expect(stored.id, capture.capturedId);
        expect(stored.recipient, address);
        expect(stored.accepted, isTrue);
        expect(stored.inputs.keys.toSet(), ids.map((id) => '$id:0').toSet());
        expect(capture.capturedWire, isNotNull);
        final out = File('build/$_run/$name.json');
        out.createSync(exclusive: true);
        out.writeAsStringSync(
          jsonEncode({
            'txid': capture.capturedId,
            'wire': capture.capturedWire,
            'labels': observed,
          }),
        );
      }
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }
}
