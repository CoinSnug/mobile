// Regression cases from the 12.2.26 review. Only simulated storage,
// local fixtures, and a fake HTTP connection. No external transactions.
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/bitcoin_probe.dart' show ProbeFailure;
import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'accounting11821_test.dart' as data;
import 'wallet_test.dart' as fixture;

class _Headers extends Fake implements HttpHeaders {
  @override
  ContentType? contentType;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _LostReply extends Fake implements HttpClientRequest {
  Completer<void>? hold;
  @override
  final headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  int contentLength = -1;
  final bytes = <int>[];
  @override
  void add(List<int> data) => bytes.addAll(data);
  @override
  Future<HttpClientResponse> close() async {
    if (hold != null) await hold!.future;
    throw const SocketException('Reply lost');
  }
}

class _OfflineHTTP extends Fake implements HttpClient {
  int connectionAttempts = 0;
  _LostReply? reply;
  Completer<HttpClientRequest>? delayed;

  @override
  set connectionTimeout(Duration? t) {}
  @override
  set autoUncompress(bool v) {}
  @override
  Future<HttpClientRequest> postUrl(Uri u) async {
    expectSync(u, Uri.https('blockstream.info', '/api/tx'));
    connectionAttempts++;
    if (delayed != null) return delayed!.future;
    if (reply != null) return reply!;
    throw const SocketException('Offline fixture, no request created');
  }

  @override
  void close({bool force = false}) {}
}

class _Scenario extends Live {
  final fake = _OfflineHTTP();
  String journal = '';
  bool rejectUndo = false;
  bool declineDispatch = false;
  final writes = <String>[];

  int attempts = 0;
  int approvals = 0;
  int reads = 0;
  int preferences = 0;
  ProbeFailure? failNextRead;
  Future<Object?> Function(MethodCall)? approve;
  AddressHistory? afterWrite;

  List<dynamic>? cache;
  AddressHistory chain = data.original;

  @override
  void close() {}
  @override
  Future<NetworkFees> fees() async => NetworkFees.fromJson({'3': 2});
  @override
  Future<AddressHistory> sync(String address) async {
    reads++;
    final failure = failNextRead;
    failNextRead = null;
    if (failure != null) throw failure;
    if (afterWrite != null && fake.reply?.bytes.isNotEmpty == true) {
      return afterWrite!;
    }
    return chain;
  }

  @override
  Future<void> broadcast(
    String wire,
    String expected, {
    required Future<void> Function() beforeWrite,
  }) {
    attempts++;
    return HttpOverrides.runZoned(
      () => super.broadcast(wire, expected, beforeWrite: beforeWrite),
      createHttpClient: (_) => fake,
    );
  }

  Future<void> open(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(393, 852);
    addTearDown(t.view.reset);
    final bus = t.binding.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/local'),
      (c) async {
        switch (c.method) {
          case 'checkStorage':
            return 'btc-mainnet-v1';
          case 'readFolio':
            return [0, 0, 0];
          case 'preferences':
            return preferences;
          case 'readBalance':
            return cache;
          case 'writeBalance':
            cache = (c.arguments as List).sublist(1);
            return true;
          case 'pending':
            return c.arguments == null && journal.isNotEmpty
                ? 'pending'
                : journal;
          case 'replacePending':
            expectSync(c.arguments[1], journal);
            final next = c.arguments[2] as String;
            if (rejectUndo && next.isEmpty) return false;
            if (declineDispatch && next.startsWith('["dispatch-v1"'))
              return false;
            journal = next;
            writes.add(next);
            return true;
          default:
            throw StateError(c.method);
        }
      },
    );
    bus.setMockMethodCallHandler(
      const MethodChannel('com.coinsnug.bitcoin/vault'),
      (c) async {
        if (c.method == 'statusBTC') return 'stored';
        if (c.method == 'cancel1120') return null;
        expectSync(c.method, anyOf('openBTC', 'sendBTC'));
        if (c.method == 'sendBTC') {
          approvals++;
          if (approve != null) return approve!(c);
        }
        return [c.method, c.arguments, fixture.fixture()];
      },
    );
    await t.pumpWidget(const SizedBox.shrink());
    await t.pumpWidget(BitcoinApp(connect: () => this));
    await t.pumpAndSettle();
    await wait(t, 'Unlock wallet');
  }

  Future<void> wait(WidgetTester t, String label) async {
    final b = find.text(label);
    await t.ensureVisible(b);
    await t.pumpAndSettle();
    await t.tap(b);
    for (int i = 0; i < 300; i++) {
      await t.pump();
      if (find.text('Receive').evaluate().isNotEmpty) break;
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
    }
    await t.pumpAndSettle();
    expect(find.text('Receive'), findsOneWidget);
  }
}

Future<void> _sweep(WidgetTester t, _Scenario s) async {
  await s.open(t);
  await data.tap(t, 'Send');
  await t.enterText(find.byType(TextField).first, fixture.b);
  await t.pumpAndSettle();
  await data.tap(t, 'Max');
  await data.tap(t, 'Review payment');
  await s.wait(t, 'Confirm and send');
  expect(s.approvals, 1);
  expect(s.fake.connectionAttempts, 1);
  expect(find.text('Payment sent'), findsNothing);
}

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);
  const notice = ValueKey('wallet-payment-result');

  Future<void> review(WidgetTester t, _Scenario s) async {
    await s.open(t);
    await data.tap(t, 'Send');
    await t.enterText(find.byType(TextField).first, fixture.b);
    await t.enterText(find.byType(TextField).at(1), '0.00005');
    await t.pumpAndSettle();
    await data.tap(t, 'Review payment');
    expect(find.text('Confirm and send'), findsOneWidget);
  }

  for (final mode in ['interrupted', 'blocked', 'disagreement']) {
    testWidgets('An interrupted send reports the failing step · $mode', (
      t,
    ) async {
      final s = _Scenario();
      await review(t, s);
      if (mode == 'disagreement') {
        s.failNextRead = ProbeFailure.disagreement;
      } else {
        s.approve = (_) async => mode;
      }
      await s.wait(t, 'Confirm and send');
      final reason = switch (mode) {
        'interrupted' => 'approval was cancelled or interrupted',
        'blocked' => 'couldn’t complete approval',
        _ => 'Bitcoin services disagreed',
      };
      expect(find.textContaining(reason).hitTestable(), findsOneWidget);
      expect(find.textContaining('Nothing sent.'), findsOneWidget);
      expect(s.attempts, 0);
      expect(s.journal, isEmpty);
      await t.pump(const Duration(seconds: 31));
      await t.pumpAndSettle();
      expect(find.byKey(notice), findsOneWidget);
      await t.tap(find.byTooltip('Dismiss payment message'));
      await t.pumpAndSettle();
      expect(find.byKey(notice), findsNothing);
      expect(s.approvals, 1);
      expect(s.attempts, 0);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: ios);
  }

  for (final mode in ['pending', 'confirmed', 'hidden', 'retry']) {
    testWidgets(
      'An exact match replaces a lost reply without a blank return · $mode',
      (t) async {
        final s = _Scenario()..preferences = mode == 'hidden' ? 1 : 0;
        s.fake.reply = _LostReply();
        await review(t, s);
        final observed = data.observed(data.a, confirmed: mode == 'confirmed');
        if (mode != 'retry') s.afterWrite = observed;
        await s.wait(t, 'Confirm and send');
        if (mode == 'retry') {
          expect(find.textContaining('Status uncertain.'), findsOneWidget);
          expect(find.textContaining('Send pending'), findsOneWidget);
          expect(find.text('Review same transaction'), findsNothing);
          await data.tap(t, 'Activity');
          await data.tap(t, 'Review same transaction');
          s.afterWrite = observed;
          await data.tap(t, 'Review payment');
          expect(find.text('Submit same transaction'), findsNothing);
        }
        final confirmed = mode == 'confirmed';
        await t.pump(const Duration(seconds: 4));
        await t.pumpAndSettle();
        expect(find.byKey(notice), findsNothing);
        expect(find.text('Checking payment status'), findsNothing);
        if (mode != 'hidden') {
          expect(
            find.textContaining(confirmed ? '· Confirmed' : 'Send pending'),
            findsOneWidget,
          );
        }
        expect(find.textContaining('Nothing sent.'), findsNothing);
        expect(find.textContaining('Status uncertain.'), findsNothing);
        expect(find.text('Payment sent'), findsNothing);
        expect(find.text('Review same transaction'), findsNothing);
        expect(s.attempts, 1);
        expect(s.approvals, 1);
        expect(s.fake.connectionAttempts, 1);
        expect(s.fake.reply!.bytes, isNotEmpty);
        if (mode == 'hidden') {
          expect(find.text('Balance hidden'), findsOneWidget);
          expect(find.textContaining(data.a.txid), findsNothing);
          expect(find.textContaining(fixture.b), findsNothing);
          expect(find.textContaining('0.00005'), findsNothing);
        }
        if (confirmed) {
          expect(s.journal, isEmpty);
        } else {
          expect(Outbox.decode(s.journal).items[data.a.txid]?.accepted, true);
          s.afterWrite = data.observed(data.a);
          await t.pump(const Duration(seconds: 31));
          await t.pumpAndSettle();
          expect(find.byKey(notice), findsNothing);
          expect(find.textContaining('Send pending'), findsNothing);
          expect(
            find.textContaining(
              mode == 'hidden' ? 'Balance hidden' : '· Confirmed',
            ),
            findsOneWidget,
          );
          expect(s.journal, isEmpty);
        }
        expect(s.attempts, 1);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: ios,
    );
  }

  for (final dispatched in [false, true]) {
    testWidgets(
      'Lock during a send waits for unlock to report the result · dispatched $dispatched',
      (t) async {
        final s = _Scenario();
        final lateReply = Completer<void>();
        final request = _LostReply()..hold = lateReply;
        s.fake.reply = request;
        if (!dispatched) {
          s.approve = (call) async {
            await lateReply.future;
            return [call.method, call.arguments, fixture.fixture()];
          };
        }
        await review(t, s);
        final send = find.text('Confirm and send');
        await t.ensureVisible(send);
        await t.pumpAndSettle();
        await t.tap(send);
        for (var i = 0; i < 250; i++) {
          await t.pump();
          if (dispatched ? request.bytes.isNotEmpty : s.approvals == 1) break;
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 25)),
          );
        }
        expect(s.approvals, 1);
        expect(request.bytes.isNotEmpty, dispatched);
        final change = t.binding.handleAppLifecycleStateChanged;
        change(AppLifecycleState.inactive);
        change(AppLifecycleState.hidden);
        change(AppLifecycleState.paused);
        await t.pump();
        change(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        expect(find.text('Unlock wallet'), findsOneWidget);
        expect(find.byKey(notice, skipOffstage: false), findsNothing);
        expect(
          find.textContaining(fixture.b, skipOffstage: false),
          findsNothing,
        );
        await s.wait(t, 'Unlock wallet');
        lateReply.complete();
        await t.pumpAndSettle();
        final message = dispatched ? 'Status uncertain.' : 'Nothing sent.';
        expect(find.textContaining(message).hitTestable(), findsOneWidget);
        expect(find.text('Payment sent'), findsNothing);
        expect(s.journal.isEmpty, !dispatched);
        expect(s.attempts, dispatched ? 1 : 0);
        expect(s.approvals, 1);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: ios,
    );
  }

  for (final mode in [
    'connection failure',
    'another hold',
    'storage unavailable',
    'dispatch denied',
  ]) {
    testWidgets('A. Pre-write failure releases only the new hold · $mode', (
      t,
    ) async {
      final s = _Scenario();
      if (mode == 'another hold') {
        s.chain = data.allPages(2);
        s.journal = data.box.raw;
      }
      if (mode == 'storage unavailable') s.rejectUndo = true;
      if (mode == 'dispatch denied') {
        s.declineDispatch = true;
        s.fake.reply = _LostReply();
      }
      final previous = s.journal;
      await _sweep(t, s);
      expect(
        find.textContaining('Nothing sent.').hitTestable(),
        findsOneWidget,
      );
      if (mode == 'connection failure') {
        expect(
          find.textContaining('Couldn’t connect to submit'),
          findsOneWidget,
        );
      }
      expect(s.writes.first, startsWith('["prepare-v1"'));
      expect(s.writes.where((v) => v.startsWith('["dispatch-v1"')), isEmpty);
      expect(s.fake.reply?.bytes ?? [], isEmpty);
      if (s.rejectUndo) {
        expect(Outbox.decode(s.journal).beforeDispatch!.raw, previous);
        s.rejectUndo = false;
      } else {
        expect(s.journal, previous);
      }
      await s.open(t);
      expect(s.journal, previous);
      expect(Outbox.decode(s.journal).available(s.chain).single.sats, 100000);
      await data.tap(t, 'Send');
      expect(find.text('Available · 0.001 BTC'), findsOneWidget);
      expect(s.attempts, 1);
      await t.pumpWidget(const SizedBox.shrink());
    }, variant: ios);
  }
  testWidgets(
    'A. Lost reply keeps Max reserved and reopens exact review, failed retry stays held',
    (t) async {
      final s = _Scenario();
      final request = _LostReply();
      s.fake.reply = request;
      await _sweep(t, s);
      expect(
        find.textContaining('Status uncertain.').hitTestable(),
        findsOneWidget,
      );
      expect(request.bytes.length, request.contentLength);
      expect(request.bytes, isNotEmpty);
      expect(request.followRedirects, isFalse);
      expect(s.writes.last, startsWith('["dispatch-v1"'));
      final dispatched = s.journal;
      expect(dispatched, isNot(contains(ascii.decode(request.bytes))));
      final p = Plan.maximum(fixture.a, spendable(s.chain), fixture.b, 2);
      final box = Outbox.decode(dispatched);
      expect(box.available(s.chain), isEmpty);
      expect(box.originalPayment(s.chain, p.txid)!.binding, p.binding);
      await s.open(t);
      expect(s.journal, dispatched);
      expect(s.attempts, 1);
      expect(find.textContaining('Send pending'), findsOneWidget);
      expect(find.text('Review same transaction'), findsNothing);
      await data.tap(t, 'Activity');
      await data.tap(t, 'Review same transaction');
      final fields = t.widgetList<TextField>(find.byType(TextField));
      expect(fields.take(2).map((v) => v.controller!.text), [
        fixture.b,
        btcInput(p.amount),
      ]);
      await data.tap(t, 'Review payment');
      expect(find.text('Same transaction ID · ${p.txid}'), findsOneWidget);
      expect(s.attempts, 1);
      expect(s.approvals, 1);
      s.fake.reply = null;
      await s.wait(t, 'Submit same transaction');
      expect(s.approvals, 2);
      expect(s.attempts, 2);
      await s.open(t);
      final retry = Outbox.decode(s.journal);
      expect(retry.items.keys, [p.txid]);
      expect(retry.available(s.chain), isEmpty);
      expect(retry.originalPayment(s.chain, p.txid)!.binding, p.binding);
      expect(s.attempts, 2);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: ios,
  );
  testWidgets('A. A timed out connection cannot later start a submission', (
    t,
  ) async {
    final client = _OfflineHTTP()..delayed = Completer<HttpClientRequest>();
    final request = _LostReply();
    int commits = 0;
    await HttpOverrides.runZoned(() async {
      final pending = expectLater(
        Live().broadcast(
          '00',
          'a' * 64,
          beforeWrite: () async {
            commits++;
          },
        ),
        throwsA(isA<TimeoutException>()),
      );
      await t.pump(const Duration(seconds: 9));
      await pending;
      client.delayed!.complete(request);
      await t.pump();
    }, createHttpClient: (_) => client);
    expect(client.connectionAttempts, 1);
    expect(commits, 0);
    expect(request.bytes, isEmpty);
  });
  test(
    'A. Old journals still require manual recipient entry and upgrade only on an identical retry',
    () {
      final p = data.a;
      final row = PendingSend.plan(p).data()..removeLast();
      final raw = jsonEncode([row]);
      final legacy = Outbox.decode(raw);
      expect(legacy.raw, raw);
      expect(legacy.originalPayment(data.original, p.txid), isNull);
      expect(
        () => legacy.reserve(data.b, retry: p.txid),
        throwsFormatException,
      );
      final updated = legacy.reserve(p, retry: p.txid);
      expect(
        updated.originalPayment(data.original, p.txid)!.binding,
        p.binding,
      );
      expect(
        updated.acknowledge(p.txid).reconcile(data.observed(p)).raw,
        isEmpty,
      );
    },
  );
  test('A. Invalid or substituted saved details never authorise a retry', () {
    final p = data.a;
    String record(Object? value) =>
        jsonEncode([PendingSend.plan(p).data()..last = value]);
    for (final value in [
      null,
      7,
      fixture.b.toUpperCase(),
      ' ${fixture.b}',
      'bitcoin:${fixture.b}',
      'bc1qbad',
    ]) {
      expect(() => Outbox.decode(record(value)), throwsFormatException);
    }
    final replaced = Outbox.decode(
      record('1BoatSLRHtKNngkdXEeobR76b53LETtpyT'),
    );
    expect(
      () => replaced.originalPayment(data.original, p.txid),
      throwsFormatException,
    );
    expect(() => replaced.reserve(p, retry: p.txid), throwsFormatException);
    expect(replaced.available(data.original), isEmpty);
  });
}
