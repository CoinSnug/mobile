// Reopen a 12.8.2 ETH Max reservation through the real Activity route.
// Public test vectors only. Both providers are intercepted before transport.
// The signed test bytes never leave the injected NativePost fixture.
import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'flow_test.dart' show Offline;
import 'native_rpc_test.dart' show Stub, eid, evm;
import 'wallet_test.dart' as vector;

class _Device {
  final Stub public = Stub();
  final events = <String>[];
  final hosts = <String>{};
  final bitcoin = Offline();
  // Seven original fields. The full 1 ETH is reserved, including the fee.
  late final original =
      '$eid:0:-:1:999979000000000000:21000000000000:${DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200}';
  late String stored = original;
  bool approve = false;
  Completer<void>? waitForDevice;

  Future<Object?> post(Uri url, Map<String, Object?> body) async {
    hosts.add(url.host);
    final method = body['method'];
    if (method == 'eth_sendRawTransaction') {
      events.add('submit');
      expectSync(url.host, 'ethereum-rpc.publicnode.com');
      expectSync(stored.startsWith('$original~R:'), true);
      final replacement = stored.split('~R:').last.split(':').first;
      expectSync(replacement, isNot(eid));
      return {'jsonrpc': '2.0', 'id': body['id'], 'result': replacement};
    }
    if (method == 'sendTransaction' || method == 'submit') {
      events.add('unexpected');
      throw StateError('Unexpected submission');
    }
    return public.post(url, body);
  }

  Future<void> start(WidgetTester t) async {
    public.responses['eth_getTransactionReceipt'] = null;
    public.responses['eth_getBalance'] = '0xde0b6b3a7640000';
    t.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/observations'),
      (c) async => switch (c.method) {
        'watchAccounts' => true,
        'history' => {'tip': 1000, 'rows': [], 'complete': true},
        _ => false,
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return 'stored';
        if (c.method == 'cancelETH') {
          events.add('cancelETH');
          if (waitForDevice != null) await waitForDevice!.future;
          if (!approve) return 'cancelled';
        } else if (c.method == 'cancelBNB' || c.method.startsWith('send')) {
          events.add('unexpected');
          return 'cancelled';
        }
        return [c.method, c.arguments, vector.fixture()];
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async {
        switch (c.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'readBalance':
            return null;
          case 'writeBalance':
            return true;
          case 'preferences':
            return 0;
          case 'pending':
            return '';
          case 'readTokens':
            return [];
          case 'readNativeHolds':
            return {'ETH': stored};
          case 'replaceNativeHold':
            final p = c.arguments as List;
            expectSync(p.take(3), [vector.a, 'ETH', stored]);
            events.add('persist');
            stored = p[3] as String;
            return true;
          default:
            throw StateError(c.method);
        }
      },
    );
    await t.pumpWidget(
      BitcoinApp(
        connect: () => bitcoin,
        nativeConnect: () => NativeRpc(post: post),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Unlock wallet'));
    await until(t, find.text('Receive'));
    await tap(t, find.byKey(const ValueKey('asset-ETH')));
    expect(find.text('Send pending'), findsOneWidget);
    final dynamic home = t.state(find.byType(Home));
    expect(home.networks.balance(Asset.eth), BigInt.zero);
    await tap(t, find.text('Activity').last);
    await tap(t, find.byKey(const ValueKey('filter-ETH')));
    await tap(t, find.byKey(ValueKey('tx-ETH:$eid')));
    expect(find.text('Recover funds'), findsOneWidget);
    expect(find.text('Approve cancellation'), findsNothing);
    expect(events, isEmpty);
  }

  Future<void> until(WidgetTester t, Finder target) async {
    for (var i = 0; i < 180 && target.evaluate().isEmpty; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(target, findsOneWidget);
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> review(WidgetTester t) async {
    await tap(t, find.text('Recover funds'));
    expect(find.text('Review cancellation'), findsOneWidget);
    expect(find.textContaining('Neither service found'), findsOneWidget);
    expect(
      find.textContaining('0 ETH to your own wallet\nSame nonce 1'),
      findsOneWidget,
    );
    expect(find.text(evm), findsWidgets);
    expect(find.text('0.00002625 ETH'), findsOneWidget);
    expect(find.text('Approve cancellation'), findsOneWidget);
    expect(hosts, containsAll(['ethereum-rpc.publicnode.com', 'eth.drpc.org']));
    expect(events, isEmpty);
    expect(stored, original);
    expect(bitcoin.events, isNot(contains('post')));
  }

  Future<void> beginApproval(WidgetTester t) async {
    final target = find.byKey(const ValueKey('approve-cancellation'));
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pump();
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  testWidgets(
    'Restored ETH Max recovery checks, Keep waiting and rejected approval never write',
    (t) async {
      final device = _Device();
      await device.start(t);
      await device.review(t);
      await device.tap(t, find.text('Keep waiting'));
      expect(device.events, isEmpty);
      await device.review(t);
      await device.beginApproval(t);
      await device.until(t, find.textContaining('Approval interrupted'));
      expect(device.events, ['cancelETH']);
      expect(device.stored, device.original);
      expect(find.text('Recover funds'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Approved ETH Max cancellation keeps the original hold, persists a replacement, submits once',
    (t) async {
      final device = _Device()..approve = true;
      await device.start(t);
      await device.review(t);
      await device.beginApproval(t);
      await device.until(t, find.textContaining('Cancellation submitted.'));
      expect(device.events, ['cancelETH', 'persist', 'submit']);
      expect(device.stored, startsWith('${device.original}~R:0x'));
      expect(device.stored, endsWith(':1250000000'));
      expect(find.text('Cancellation attempt saved'), findsOneWidget);
      expect(find.text('Check cancellation'), findsOneWidget);
      expect(find.text('Payment sent'), findsNothing);
      final dynamic home = t.state(find.byType(Home));
      expect(home.networks.balance(Asset.eth), BigInt.zero);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Lock before a delayed device approval invalidates the cancellation',
    (t) async {
      final gate = Completer<void>();
      final device = _Device()
        ..approve = true
        ..waitForDevice = gate;
      await device.start(t);
      await device.review(t);
      await device.beginApproval(t);
      expect(device.events, ['cancelETH']);
      final dynamic home = t.state(find.byType(Home));
      home.lock(manual: true);
      gate.complete();
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(find.text('Approve cancellation'), findsNothing);
      expect(device.events, ['cancelETH']);
      expect(device.stored, device.original);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
