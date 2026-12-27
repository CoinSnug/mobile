// No real wire bytes. The injected transport receives a submission only
// after durable reservation. A scripted socket exercises the real HTTP path.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/native_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_rpc_test.dart'
    show
        Stub,
        bad,
        blockhash,
        eid,
        evm,
        evmTo,
        million,
        sid,
        sol,
        solTo,
        xid,
        xrp,
        xrpTo;

const _writes = {'eth_sendRawTransaction', 'sendTransaction', 'submit'};
final _unsent = throwsA(isA<NativeNotSubmitted>());
const _channel = MethodChannel('test.coinsnug.dispatch1283');
NativePlan _plan(Asset a) => NativePlan(
  asset: a,
  from: a.evm
      ? evm
      : a == Asset.sol
      ? sol
      : xrp,
  to: a.evm
      ? evmTo
      : a == Asset.sol
      ? solTo
      : xrpTo,
  amount: million,
  fee: BigInt.from(
    a.evm
        ? 21000000000000
        : a == Asset.sol
        ? 5000
        : 12,
  ),
  nonce: a == Asset.sol ? null : 1,
  blockhash: a == Asset.sol ? blockhash : null,
  lastLedger: a == Asset.xrp ? 1020 : null,
  lastValidHeight: a == Asset.sol ? 150 : null,
  gasPrice: a.evm ? BigInt.from(1000000000) : null,
  balanceBefore: BigInt.from(1000000000000000),
  feeBalanceBefore: a == Asset.usdt ? BigInt.from(1000000000000000) : null,
);

NativeWire _wire(Asset a) => NativeWire(
  a.evm
      ? eid
      : a == Asset.sol
      ? sid
      : xid,
  a.evm
      ? '0xff'
      : a == Asset.sol
      ? 'AQ=='
      : 'FF',
  asset: a,
);

class _Headers extends Fake implements HttpHeaders {
  @override
  ContentType? contentType = ContentType.json;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}
  @override
  String? value(String name) => null;
}

class _Result extends Stream<List<int>> implements HttpClientResponse {
  _Result(int id)
    : body = utf8.encode(
        jsonEncode({'id': id, 'jsonrpc': '2.0', 'result': '0x1'}),
      );
  final List<int> body;
  @override
  final headers = _Headers();
  @override
  int get contentLength => body.length;
  @override
  int get statusCode => 200;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(body).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Call extends Fake implements HttpClientRequest {
  @override
  final headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  bool persistentConnection = true;
  @override
  int contentLength = -1;
  final data = <int>[];
  @override
  void add(List<int> chunk) => data.addAll(chunk);
  @override
  Future<HttpClientResponse> close() async {
    final fields = jsonDecode(utf8.decode(data)) as Map;
    if (fields['method'] == 'eth_chainId') return _Result(fields['id'] as int);
    throw const SocketException('Simulated lost reply');
  }
}

class _OfflineClient extends Fake implements HttpClient {
  final calls = <_Call>[];
  bool failConnect = false;
  Completer<HttpClientRequest>? lateConnect;
  @override
  Duration? connectionTimeout;
  @override
  bool autoUncompress = true;
  @override
  String? userAgent;
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    final call = _Call();
    calls.add(call);
    if (calls.length == 2) {
      if (failConnect) throw const SocketException('Simulated TCP error');
      if (lateConnect != null) return lateConnect!.future;
    }
    return call;
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Every native network checks identity and durable storage before a write',
    () async {
      for (final asset in Asset.values.skip(1)) {
        final s = Stub();
        final events = <String>[];
        final rpc = NativeRpc(
          post: (u, b) async {
            if (_writes.contains(b['method'])) events.add('write');
            return s.post(u, b);
          },
        );
        addTearDown(rpc.close);
        final p = _plan(asset), wire = _wire(asset);
        s.wrongChain = true;
        await expectLater(
          rpc.broadcastReviewed(p, wire, () async {
            events.add('save');
          }),
          _unsent,
        );
        expect(events, isEmpty);
        s.wrongChain = false;
        await expectLater(
          rpc.broadcastReviewed(p, wire, () async {
            throw StateError('guard rejected');
          }),
          _unsent,
        );
        expect(events, isEmpty);
        await expectLater(
          rpc.broadcastReviewed(p, wire, () async {
            events.add('denied');
            throw const NativeError('Storage unavailable');
          }),
          _unsent,
        );
        expect(events, ['denied']);
        await rpc.broadcastReviewed(p, wire, () async {
          events.add('save');
        });
        expect(events, ['denied', 'save', 'write']);
        await expectLater(
          rpc.broadcastReviewed(p, wire, () async {
            events.add('repeat');
          }),
          bad,
        );
        expect(events, ['denied', 'save', 'write']);
      }
    },
  );

  test('Expired SOL and XRP plans never enter the commit callback', () async {
    final s = Stub()..height = 1016;
    s.responses['isBlockhashValid'] = {'value': false};
    final rpc = s.rpc;
    addTearDown(rpc.close);
    int saves = 0;
    for (final a in [Asset.sol, Asset.xrp]) {
      await expectLater(
        rpc.broadcastReviewed(_plan(a), _wire(a), () async {
          saves++;
        }),
        _unsent,
      );
    }
    expect(saves, 0);
    expect(s.calls.any(_writes.contains), isFalse);
  });

  test(
    'Closing during a deferred reservation or failing the last guard prevents handoff',
    () async {
      for (final close in [true, false]) {
        final s = Stub();
        final gate = Completer<void>();
        final started = Completer<void>();
        final rpc = s.rpc;
        addTearDown(rpc.close);
        final stop = rpc.broadcastReviewed(
          _plan(Asset.eth),
          _wire(Asset.eth),
          () async {
            started.complete();
            await gate.future;
            if (!close) throw const NativeError('Review expired');
          },
        );
        final result = expectLater(stop, _unsent);
        await started.future;
        expect(s.calls.any(_writes.contains), isFalse);
        if (close) rpc.close();
        gate.complete();
        await result;
        expect(s.calls.any(_writes.contains), isFalse);
      }
    },
  );

  test(
    'A lost reply retains a complete matching durable record on every network',
    () async {
      final bus =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      bus.setMockMethodCallHandler(
        NativeSession.observation,
        (c) async => true,
      );
      addTearDown(() {
        bus.setMockMethodCallHandler(NativeSession.observation, null);
        bus.setMockMethodCallHandler(_channel, null);
      });
      for (final a in Asset.values.skip(1)) {
        final s = Stub();
        final events = <String>[];
        String stored = '';
        final id = _wire(a).id;
        bus.setMockMethodCallHandler(_channel, (c) async {
          if (c.method == 'readNativeHolds') return <String, String>{};
          if (c.method == 'readTokens') return [];
          if (c.method != 'replaceNativeHold') throw StateError(c.method);
          final args = c.arguments as List;
          if (args[1] != a.symbol || args[2] != stored) return false;
          stored = args[3] as String;
          events.add('saved');
          return true;
        });
        final rpc = NativeRpc(
          post: (u, b) async {
            if (_writes.contains(b['method'])) {
              events.add('submitted');
              throw TimeoutException('Lost reply');
            }
            return s.post(u, b);
          },
        );
        final session = NativeSession(
          'fixture',
          const {
            Asset.eth: evm,
            Asset.usdt: evm,
            Asset.bnb: evm,
            Asset.sol: sol,
            Asset.xrp: xrp,
          },
          _channel,
          () => rpc,
          () {},
        );
        addTearDown(session.close);
        await session.restore();
        session.online();
        await Future<void>.delayed(Duration.zero);
        final p = _plan(a);
        await expectLater(
          rpc.broadcastReviewed(p, _wire(a), () => session.reserve(p, id)),
          bad,
        );
        expect(events, ['saved', 'submitted']);
        expect(session.pending.single.id, id);
        expect(stored.startsWith('$id:'), isTrue);
        if (a == Asset.sol) expect(stored, endsWith('~S:150:$blockhash'));
        if (a == Asset.xrp) expect(stored, endsWith('~X:1020'));
        session.close();
      }
    },
  );

  testWidgets(
    'A failed or timed-out connection cannot create a late reservation',
    (t) async {
      for (final delayed in [false, true]) {
        final socket = _OfflineClient()..failConnect = !delayed;
        if (delayed) socket.lateConnect = Completer<HttpClientRequest>();
        int commits = 0;
        await HttpOverrides.runZoned(() async {
          final rpc = NativeRpc();
          final attempt = expectLater(
            rpc.broadcastReviewed(_plan(Asset.eth), _wire(Asset.eth), () async {
              commits++;
            }),
            _unsent,
          );
          await t.pump();
          expect(socket.calls, hasLength(2));
          if (delayed) await t.pump(const Duration(seconds: 11));
          await attempt;
          socket.lateConnect?.complete(socket.calls.last);
          await t.pump();
          expect(commits, 0);
          expect(socket.calls.last.data, isEmpty);
          rpc.close();
        }, createHttpClient: (_) => socket);
      }
    },
  );

  testWidgets(
    'Connected socket waits for the durable callback outside the network timeout',
    (t) async {
      final socket = _OfflineClient();
      final gate = Completer<void>();
      final events = <String>[];
      await HttpOverrides.runZoned(() async {
        final rpc = NativeRpc();
        final attempt = expectLater(
          rpc
              .broadcastReviewed(_plan(Asset.eth), _wire(Asset.eth), () async {
                events.add('start');
                await gate.future;
                events.add('stored');
              })
              .whenComplete(() {
                events.add('done');
              }),
          bad,
        );
        await t.pump();
        expect(socket.calls, hasLength(2));
        await t.pump(const Duration(seconds: 15));
        expect(events, ['start']);
        expect(socket.calls.last.data, isEmpty);
        gate.complete();
        await t.pump();
        await attempt;
        expect(events, ['start', 'stored', 'done']);
        expect(
          jsonDecode(utf8.decode(socket.calls.last.data))['method'],
          'eth_sendRawTransaction',
        );
        rpc.close();
      }, createHttpClient: (_) => socket);
    },
  );
}
