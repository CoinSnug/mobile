// Scripted RPC and socket responses only. No operational signatures or network.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/wallet.dart' show solanaMessage;
import 'package:flutter_test/flutter_test.dart';

import 'native_rpc_test.dart'
    show Stub, bad, blockhash, eid, evm, evmTo, million, sid, sol, solTo, xid;

final _unsent = throwsA(isA<NativeNotSubmitted>());

Map<String, Object> _history({String next = '0x50'}) => {
  'oldestBlock': '0x99',
  'baseFeePerGas': ['0x4f', '0x4d', '0x50', next],
  'reward': [
    ['0x4'],
    ['0x100000000'],
    ['0x3'],
  ],
};

NativeReservation _reserve(Asset asset, {String? replacement}) =>
    NativeReservation(
      asset: asset,
      id: asset == Asset.xrp
          ? xid
          : asset == Asset.sol
          ? sid
          : eid,
      cap: BigInt.zero,
      gasCap: null,
      nonce: asset == Asset.sol ? null : 1,
      amount: million,
      fee: BigInt.from(asset == Asset.sol ? 5000 : 12),
      time: 1700000000,
      lastLedger: asset == Asset.xrp ? 1020 : null,
      lastValidHeight: asset == Asset.sol ? 150 : null,
      blockhash: asset == Asset.sol ? blockhash : null,
      replacementId: replacement,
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
  late Stub s;
  late NativeRpc rpc;
  setUp(() {
    s = Stub();
    rpc = s.rpc;
  });
  tearDown(() => rpc.close());

  test(
    'ETH Max accounts for rising base fees and uses one reviewed price throughout',
    () async {
      s.responses['eth_feeHistory'] = _history();
      s.responses['eth_gasPrice'] = '0x52';
      s.responses['eth_getBalance'] = '0x1000000';
      final quote = await rpc.quote(Asset.eth, evm);
      expect(s.params['eth_feeHistory'], [
        '0x3',
        'latest',
        [50],
      ]);
      expect(quote.fee, BigInt.from(94 * 21000));
      final plan = await rpc.prepare(Asset.eth, evm, evmTo, quote.maximum);
      expect(plan.fee, quote.fee);
      expect(plan.gasPrice, BigInt.from(94));
      expect(plan.amount + plan.fee, BigInt.from(0x1000000));
      await rpc.recheck(plan);
      expect(s.params['eth_estimateGas']!.single, {
        'from': evm,
        'to': evmTo,
        'value': '0x${quote.maximum.toRadixString(16)}',
        'gasPrice': '0x5e',
        'gas': '0x5208',
      });
      s.responses['eth_feeHistory'] = _history(next: '0x80');
      await expectLater(rpc.recheck(plan), bad);
      expect(s.calls, isNot(contains('eth_sendRawTransaction')));
    },
  );

  test(
    'Missing, malformed or excessive Ethereum fee floors block review',
    () async {
      for (final history in [
        null,
        <String, Object>{},
        _history(next: '0x0'),
        _history(next: '0x00'),
        _history(next: '0xfffffffffffff'),
        {
          ..._history(),
          'reward': [
            [1],
            [2],
            [3],
          ],
        },
        {
          ..._history(),
          'reward': [
            ['0x1'],
            ['0x2'],
          ],
        },
        {
          ..._history(),
          'baseFeePerGas': ['0x1'],
        },
      ]) {
        s.responses['eth_feeHistory'] = history;
        await expectLater(rpc.quote(Asset.usdt, evm), bad);
        await expectLater(rpc.prepare(Asset.eth, evm, evmTo, million), bad);
      }
      final bnb = await rpc.prepare(Asset.bnb, evm, evmTo, million);
      expect(bnb.fee, BigInt.from(21000000000000));
      expect(s.calls, isNot(contains('eth_sendRawTransaction')));
    },
  );

  test('A replacement in flight blocks new sends on its own network', () async {
    final held = _reserve(Asset.eth, replacement: '0x${'d' * 64}');
    rpc.bindPending(() => [held]);
    s.latestNonce = s.pendingNonce = '0x2';
    await expectLater(
      rpc.prepare(Asset.eth, evm, evmTo, million),
      throwsA(
        isA<NativeError>().having(
          (e) => e.message,
          'message',
          contains('Activity'),
        ),
      ),
    );
    expect((await rpc.prepare(Asset.bnb, evm, evmTo, million)).nonce, 2);
  });

  test(
    'No receipt distinguishes missing, matching, and inconsistent transaction data',
    () async {
      s.responses['eth_getTransactionReceipt'] = null;
      Future<NativeStatus> state() => rpc.status(Asset.eth, eid, sender: evm);
      expect(await state(), NativeStatus.unknown);
      s.waiting[eid] = {
        'hash': eid,
        'from': evm.toLowerCase(),
        'chainId': '0x1',
      };
      expect(await state(), NativeStatus.pending);
      for (final entry in {
        'hash': '0x${'e' * 64}',
        'from': evmTo,
        'chainId': '0x38',
      }.entries) {
        final original = s.waiting[eid]![entry.key];
        s.waiting[eid]![entry.key] = entry.value;
        await expectLater(state(), bad);
        s.waiting[eid]![entry.key] = original;
      }
    },
  );

  test(
    'SOL simulates the exact local message with an empty signature before sending',
    () async {
      final plan = await rpc.prepare(Asset.sol, sol, solTo, million);
      final sim = s.params['simulateTransaction']!;
      expect(base64Decode(sim.first as String), [
        1,
        ...List.filled(64, 0),
        ...solanaMessage(plan),
      ]);
      expect(sim.last, {
        'commitment': 'finalized',
        'encoding': 'base64',
        'sigVerify': false,
        'replaceRecentBlockhash': false,
      });
      for (final value in [
        {'err': 'InsufficientFunds'},
        {'err': null, 'fee': 5001},
        {
          'err': null,
          'preBalances': [10000000, 0],
          'postBalances': [8995000, 2],
        },
        {
          'err': null,
          'preBalances': [10000000, 0],
          'postBalances': [8994000, 1000000],
        },
      ]) {
        s.responses['simulateTransaction'] = {
          'context': {'slot': 104},
          'value': value,
        };
        await expectLater(rpc.recheck(plan), bad);
      }
      s.responses['simulateTransaction'] = {
        'context': {'slot': 105},
        'value': {
          'err': null,
          'preBalances': [10000000, 0],
          'postBalances': [8995000, 1000000],
        },
      };
      await rpc.recheck(plan);
      s.responses['getBlockHeight'] = 110;
      await expectLater(rpc.recheck(plan), bad);
      expect(s.calls, isNot(contains('sendTransaction')));
    },
  );

  test(
    'Expired or invalid Solana blockhash stops the first broadcast before any write',
    () async {
      rpc.bindPending(() => [_reserve(Asset.sol)]);
      Future<void> send() =>
          rpc.broadcast(Asset.sol, NativeWire(sid, 'AQ==', asset: Asset.sol));
      s.responses['getBlockHeight'] = 136;
      await expectLater(send(), _unsent);
      s.responses.remove('getBlockHeight');
      s.responses['isBlockhashValid'] = {'value': false};
      await expectLater(send(), _unsent);
      expect(s.params['isBlockhashValid'], [
        blockhash,
        {'commitment': 'confirmed'},
      ]);
      expect(s.calls, isNot(contains('sendTransaction')));
      s.responses.clear();
      await send();
      expect(s.calls.where((m) => m == 'sendTransaction'), hasLength(1));
    },
  );

  test(
    'XRP rechecks the signed expiry window immediately before submission',
    () async {
      rpc.bindPending(() => [_reserve(Asset.xrp)]);
      Future<void> send() =>
          rpc.broadcast(Asset.xrp, NativeWire(xid, 'FF', asset: Asset.xrp));
      s.height = 1015;
      await expectLater(send(), _unsent);
      s.height = 999;
      await expectLater(send(), _unsent);
      expect(s.calls, isNot(contains('submit')));
      s.height = 1001;
      await send();
      expect(s.calls.where((m) => m == 'submit'), hasLength(1));
    },
  );

  test(
    'A rejection or spoofed unsent exception after payload handoff stays ambiguous',
    () async {
      for (final answer in ['reject', 'invalid', 'exception']) {
        int writes = 0;
        final client = NativeRpc(
          post: (uri, body) async {
            if (body['method'] != 'eth_sendRawTransaction')
              return s.post(uri, body);
            writes++;
            if (answer == 'exception') throw const NativeNotSubmitted();
            return {
              'id': body['id'],
              'jsonrpc': '2.0',
              if (answer == 'reject')
                'error': {'code': -32000, 'message': 'not enough funds'},
            };
          },
        );
        final wire = NativeWire(eid, '0xff', asset: Asset.eth);
        await expectLater(client.broadcast(Asset.eth, wire), bad);
        await expectLater(client.broadcast(Asset.eth, wire), bad);
        expect(writes, 1);
        client.close();
      }
    },
  );

  test(
    'A real transport connection failure is unsent only before handing over the body',
    () async {
      final transport = _OfflineClient()..failConnect = true;
      await HttpOverrides.runZoned(() async {
        final client = NativeRpc();
        final wire = NativeWire(eid, '0xff', asset: Asset.eth);
        await expectLater(client.broadcast(Asset.eth, wire), _unsent);
        expect(transport.calls, hasLength(2));
        expect(transport.calls.last.data, isEmpty);
        await expectLater(client.broadcast(Asset.eth, wire), bad);
        expect(transport.calls, hasLength(4));
        final sent = transport.calls.last;
        expect(
          jsonDecode(utf8.decode(sent.data))['method'],
          'eth_sendRawTransaction',
        );
        expect(sent.contentLength, sent.data.length);
        expect(sent.followRedirects, isFalse);
        await expectLater(client.broadcast(Asset.eth, wire), bad);
        expect(transport.calls, hasLength(4));
        client.close();
      }, createHttpClient: (_) => transport);
    },
  );

  testWidgets(
    'A timed-out connection cannot deliver a delayed payment after cleanup',
    (tester) async {
      final gate = Completer<HttpClientRequest>();
      final transport = _OfflineClient()..lateConnect = gate;
      await HttpOverrides.runZoned(() async {
        final client = NativeRpc();
        final wire = NativeWire(eid, '0xff', asset: Asset.eth);
        final result = expectLater(client.broadcast(Asset.eth, wire), _unsent);
        await tester.pump();
        expect(transport.calls, hasLength(2));
        await tester.pump(const Duration(seconds: 11));
        await result;
        final lateRequest = transport.calls.last;
        gate.complete(lateRequest);
        await tester.pump();
        expect(lateRequest.data, isEmpty);
        client.close();
      }, createHttpClient: (_) => transport);
    },
  );
}
