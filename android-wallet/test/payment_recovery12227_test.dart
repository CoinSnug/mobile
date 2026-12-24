// Regression cases from the 12.2.26 review. Only simulated storage,
// local fixtures, and a fake HTTP connection. No external transactions.
import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:coinsnug_btc/main.dart';
import 'package:coinsnug_btc/bitcoin_activity.dart';
import 'package:coinsnug_btc/network_fees.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:coinsnug_btc/wallet_material.dart';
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
  Future<HttpClientResponse> close() async =>
      throw const SocketException('Reply lost');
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

  List<dynamic>? cache;
  AddressHistory chain = data.original;

  @override
  void close() {}
  @override
  Future<NetworkFees> fees() async => NetworkFees.fromJson({'3': 2});
  @override
  Future<AddressHistory> sync(String address) async {
    reads++;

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
            return 0;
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
        expectSync(c.method, anyOf('openBTC', 'sendBTC'));
        if (c.method == 'sendBTC') approvals++;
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
  expect(find.text('Bitcoin sent'), findsNothing);
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);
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
    }, variant: android);
  }
  testWidgets(
    'A. Lost reply keeps Max reserved and reopens exact review, failed retry stays held',
    (t) async {
      final s = _Scenario();
      final request = _LostReply();
      s.fake.reply = request;
      await _sweep(t, s);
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
    variant: android,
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
