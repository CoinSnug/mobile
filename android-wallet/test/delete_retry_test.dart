// Synthetic wallet and method channels only. No real storage, keys or payments.
import 'dart:async';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'accounting11821_test.dart' as data;
import 'fixtures112.dart';
import 'wallet_test.dart' as vector;

final _empty = history112(address: data.owner, count: 0, pending: 0);
final _incoming = history112(address: data.owner, count: 0, pending: 1);

class _Removal extends data.Simulated {
  _Removal(this.results) : super(_empty);
  final List<AddressHistory?> results;
  int reads = 0, checks = 0;
  final requests = <List>[];
  bool stored = true;
  bool hidden = false;
  String? second = '';
  String response = 'deleted';
  bool keepStored = false;
  Completer<AddressHistory>? stalled;
  Completer<String>? localCheck;
  Completer<String>? reply;
  final events = <String>[];

  @override
  Future<AddressHistory> sync(String address) async {
    expectSync(address, vector.a);
    if (++reads == 1) return _empty;
    if (stalled != null) return stalled!.future;
    final next = results.removeAt(0);
    if (next == null) throw TimeoutException('Simulated interruption');
    return next;
  }

  Future<void> open(WidgetTester t, {bool locked = false}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (call) async {
        if (call.method == 'pending') {
          if (call.arguments != null) return '';
          checks++;
          events.add('check');
          if (localCheck != null) return localCheck!.future;
          return checks == 1 ? '' : second;
        }
        return switch (call.method) {
          'checkStorage' => 'btc-mainnet-v1',
          'preferences' => hidden ? 1 : 0,
          'readFolio' => [0, 0, 0],
          'readBalance' => null,
          'writeBalance' => true,
          _ => throw StateError(call.method),
        };
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/lifecycle'),
      (call) async {
        events.add(call.method);
        return null;
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (call) async {
        if (call.method == 'statusBTC') return stored ? 'stored' : 'empty';
        if (call.method == 'openBTC')
          return [call.method, call.arguments, vector.fixture()];
        if (call.method == 'cancel1120') return null;
        expectSync(call.method, 'deleteBTC');
        requests.add(call.arguments as List);
        events.add('approve');
        final result = reply == null ? response : await reply!.future;
        if (result == 'deleted' && !keepStored) stored = false;
        return result;
      },
    );
    await t.pumpWidget(BitcoinApp(connect: () => this));
    await t.pumpAndSettle();
    if (locked) {
      await data.tap(t, 'Wallet options');
    } else {
      await t.tap(find.text('Unlock wallet'));
      for (
        int i = 0;
        i < 300 && find.text('Settings').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)),
        );
        await t.pump();
      }
      await t.pumpAndSettle();
      await data.tap(t, 'Settings');
    }
    final button = find.text('Delete wallet');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    if (localCheck == null) await t.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester t, {bool settle = true}) async {
    final check = find.byType(Checkbox);
    expect(t.widget<Checkbox>(check).value, isFalse);
    await t.ensureVisible(check);
    await t.pumpAndSettle();
    await t.tap(check);
    await t.pumpAndSettle();
    await data.tap(t, 'Continue to final warning');
    final input = find.byType(TextField);
    expect(t.widget<TextField>(input).controller!.text, isEmpty);
    await t.enterText(input, 'DELETE');
    await t.pumpAndSettle();
    final action = find.text('Delete permanently');
    await t.ensureVisible(action);
    await t.pumpAndSettle();
    await t.tap(action);
    await t.pump();
    if (settle) await t.pumpAndSettle();
  }

  void approvedOnce({bool locked = false}) {
    expect(checks, 2);
    expect(requests, hasLength(1));
    expect(requests.single, [matches(RegExp('^[a-f0-9]{64}\$')), 'DELETE']);
    expect(events.take(locked ? 3 : 4), [
      'check',
      if (!locked) 'close',
      'check',
      'approve',
    ]);
  }
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  testWidgets(
    'Settings accepts a verified empty recheck after a missed first reading',
    (t) async {
      final f = _Removal([null, _empty]);
      await f.open(t);
      expect(find.textContaining('Balance unverified'), findsOneWidget);
      await f.confirm(t);
      f.approvedOnce();
      expect(find.text('Create wallet'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  testWidgets(
    'A real eight-second timeout keeps the warning and a retry does not loop',
    (t) async {
      final f = _Removal([data.original, data.original])..hidden = true;
      await f.open(t);
      final late = f.stalled = Completer<AddressHistory>();
      await f.confirm(t, settle: false);
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Rechecking Bitcoin…'), findsOneWidget);
      await t.pump(const Duration(seconds: 8));
      await t.pumpAndSettle();
      expect(find.textContaining('couldn’t recheck Bitcoin'), findsOneWidget);
      expect(find.textContaining('Balance unverified'), findsOneWidget);
      expect(find.textContaining('last check showed Bitcoin'), findsOneWidget);
      expect(find.textContaining(' BTC'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(f.requests, isEmpty);
      f.stalled = null;
      late.complete(_empty);
      await t.pumpAndSettle();
      await f.confirm(t);
      f.approvedOnce();
      expect(f.reads, 4);
      expect(find.text('Create wallet'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  testWidgets(
    'New receipt after a failed read requires fresh informed consent',
    (t) async {
      final f = _Removal([null, _incoming, _incoming]);
      await f.open(t);
      await f.confirm(t);
      expect(find.textContaining('Bitcoin payment details'), findsOneWidget);
      expect(find.textContaining('Incoming · 0.000005 BTC'), findsOneWidget);
      expect(f.requests, isEmpty);
      expect(f.checks, 1);
      await f.confirm(t);
      f.approvedOnce();
      expect(find.text('Create wallet'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  testWidgets(
    'A different balance after reaccepting a lost check still blocks approval',
    (t) async {
      final f = _Removal([data.original, null, _incoming]);
      await f.open(t);
      await f.confirm(t);
      expect(find.textContaining('couldn’t recheck Bitcoin'), findsOneWidget);
      await f.confirm(t);
      expect(find.textContaining('Bitcoin payment details'), findsOneWidget);
      expect(find.textContaining('Incoming · 0.000005 BTC'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(f.requests, isEmpty);
      expect(f.checks, 1);
      await data.tap(t, 'Keep wallet');
      expect(find.textContaining('Bitcoin payment details'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  for (final locked in [false, true]) {
    final path = locked ? 'Wallet options' : 'Settings';
    testWidgets('$path blocks an unreadable final pending record', (t) async {
      final f = _Removal([null, _empty])..second = null;
      await f.open(t, locked: locked);
      await f.confirm(t);
      expect(f.reads, locked ? 0 : 3);
      expect(f.checks, 2);
      expect(f.requests, isEmpty);
      expect(
        find.textContaining('Could not check pending payments'),
        findsOneWidget,
      );
      expect(find.text('Unlock wallet'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    }, variant: android);

    testWidgets(
      '$path handles an inactive app and a cancelled approval exactly once',
      (t) async {
        final f = _Removal([null, _empty])..reply = Completer<String>();
        await f.open(t, locked: locked);
        await f.confirm(t, settle: false);
        await t.pump(const Duration(milliseconds: 400));
        f.approvedOnce(locked: locked);
        expect(f.reads, locked ? 0 : 3);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        f.reply!.complete('cancelled');
        await t.pumpAndSettle();
        expect(find.textContaining('Deletion cancelled'), findsOneWidget);
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.text('DELETE', skipOffstage: false), findsNothing);
        expect(f.requests, hasLength(1));
        await t.pumpWidget(const SizedBox());
      },
      variant: android,
    );
  }
  testWidgets(
    'Wallet options shows a slow local check and ignores the result after Back',
    (t) async {
      final f = _Removal([])..localCheck = Completer<String>();
      await f.open(t, locked: true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Checking payments…'), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      f.localCheck!.complete('');
      await t.pumpAndSettle();
      expect(find.text('Unlock wallet'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(f.reads, 0);
      expect(f.requests, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  testWidgets('A reported deletion cannot override a still stored wallet', (
    t,
  ) async {
    final f = _Removal([])..keepStored = true;
    await f.open(t, locked: true);
    await f.confirm(t);
    f.approvedOnce(locked: true);
    expect(find.textContaining('Your wallet is still saved'), findsOneWidget);
    expect(find.text('Wallet removed from this phone.'), findsNothing);
    expect(find.text('Unlock wallet'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  }, variant: android);

  testWidgets(
    'A second outage does not discard the acknowledged unverified warning',
    (t) async {
      final f = _Removal([data.original, null, null]);
      await f.open(t);
      await f.confirm(t);
      expect(find.textContaining('couldn’t recheck Bitcoin'), findsOneWidget);
      expect(find.textContaining('last check showed Bitcoin'), findsOneWidget);
      expect(f.requests, isEmpty);
      await f.confirm(t);
      f.approvedOnce();
      expect(f.reads, 4);
      expect(find.text('Create wallet'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  testWidgets(
    'A changed verified balance explains the drop to zero before another review',
    (t) async {
      final f = _Removal([data.original, _empty, _empty]);
      await f.open(t);
      await f.confirm(t);
      expect(
        find.textContaining('no Bitcoin balance or pending Bitcoin payments'),
        findsOneWidget,
      );
      expect(find.textContaining('Bitcoin payment details'), findsOneWidget);
      expect(f.requests, isEmpty);
      await f.confirm(t);
      f.approvedOnce();
      await t.pumpWidget(const SizedBox());
    },
    variant: android,
  );

  for (final answer in ['busy', 'blocked', 'passcode', 'pending']) {
    testWidgets(
      'Wallet options shows the reason for a native refusal · $answer',
      (t) async {
        final f = _Removal([])..response = answer;
        await f.open(t, locked: true);
        await f.confirm(t);
        f.approvedOnce(locked: true);
        final reason = switch (answer) {
          'passcode' => 'Check your screen lock',
          'pending' => 'Check the pending payment',
          _ => 'approval could not start',
        };
        expect(find.textContaining(reason), findsOneWidget);
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.text('Create wallet'), findsNothing);
        expect(f.reads, 0);
        await t.pumpWidget(const SizedBox());
      },
      variant: android,
    );
  }
}
