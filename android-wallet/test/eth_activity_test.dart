import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

class EtherFixture {
  final owner = '0x${'1' * 40}',
      peer = '0x${'2' * 40}',
      hash = '0x${'a' * 64}',
      other = '0x${'b' * 64}',
      block = '0x${'c' * 64}';
  bool mined = false,
      outgoing = false,
      failed = false,
      dropped = false,
      offline = false,
      finalized = false,
      noHead = false;
  String chain = '0x1';
  int polls = 0;
  late String current = hash;
  final calls = <String>[];
  final txPatch = <String, Object?>{},
      receiptPatch = <String, Object?>{},
      blockPatch = <String, Object?>{};
  List<Object?>? candidates;
  Map<String, Object?> tx(String id) => {
    'from': outgoing ? owner : peer,
    'to': outgoing ? peer : owner,
    'nonce': '0x7',
    'value': '0xde0b6b3a7640000',
    'hash': id,
    'chainId': '0x1',
    'input': '0x',
    'blockHash': mined ? block : null,
    'blockNumber': mined ? '0x64' : null,
    'transactionIndex': mined ? '0x0' : null,
    ...txPatch,
  };
  Map<String, Object?> receipt(String id) => {
    'transactionHash': id,
    'from': outgoing ? owner : peer,
    'to': outgoing ? peer : owner,
    'blockHash': block,
    'blockNumber': '0x64',
    'transactionIndex': '0x0',
    'status': failed ? '0x0' : '0x1',
    'gasUsed': '0x5208',
    'effectiveGasPrice': '0x3b9aca00',
    ...receiptPatch,
  };
  Object? result(String method, List params) {
    if (method == 'eth_chainId') return chain;
    if (method == 'eth_getBalance') return '0x1bc16d674ec80000';
    if (method == 'eth_blockNumber') return '0x66';
    if (method == 'eth_getBlockByNumber') {
      if (params.first == 'pending') {
        polls++;
        return {
          'transactions':
              candidates ??
              [
                if (!dropped && !outgoing)
                  {
                    ...tx(current),
                    'blockHash': block,
                    'blockNumber': '0x64',
                    'transactionIndex': '0x0',
                  },
              ],
        };
      }
      if (params.first == 'finalized')
        return noHead
            ? null
            : {
                'number': finalized ? '0x64' : '0x59',
                'hash': finalized ? block : other,
              };
      if (params.first == '0x64')
        return {
          'hash': block,
          'number': '0x64',
          'timestamp': '0x6553f100',
          'transactions': [current],
          ...blockPatch,
        };
    }
    if (method == 'eth_getTransactionByHash')
      return dropped || params.first != current ? null : tx(current);
    if (method == 'eth_getTransactionReceipt')
      return !mined || dropped || params.first != current
          ? null
          : receipt(current);
    throw StateError(method);
  }

  Future<Object?> post(Uri url, Map<String, Object?> body) async {
    final method = body['method'] as String;
    calls.add('${url.host}/$method');
    if (offline && url.host == 'ethereum-rpc.publicnode.com')
      throw StateError('offline');
    return {
      'id': body['id'],
      'jsonrpc': '2.0',
      'result': result(method, body['params'] as List),
    };
  }

  late final rpc = NativeRpc(post: post);
  EtherProbe get probe => rpc.etherProbe(owner);
}

void main() {
  test(
    'Speculative block fields are only discovery hints, confirmed by hash',
    () async {
      final f = EtherFixture();
      final probe = f.probe;
      expect(await probe.incoming(), [f.hash]);
      final read = (await probe.lookup(f.hash))!;
      expect(read.pending, isTrue);
      expect(read.finalized, isFalse);
      expect(read.movement.delta, BigInt.from(10).pow(18));
      expect(read.movement.height, 0);
      expect(read.movement.peer, f.peer);
      expect(f.calls.where((m) => m.endsWith('/eth_chainId')), hasLength(1));
      expect(
        f.calls.every((m) => m.startsWith('ethereum-rpc.publicnode.com/')),
        isTrue,
      );
    },
  );
  test(
    'ETH discovery excludes unrelated, self, zero, token, wrong-chain and duplicate candidates',
    () async {
      final f = EtherFixture();
      final t = f.tx(f.other);
      f.candidates = [
        null,
        0,
        {'hash': '?'},
        {...t, 'to': f.peer},
        {...t, 'from': f.owner},
        {...t, 'value': '0x0'},
        {...t, 'value': '0x00'},
        {...t, 'chainId': '0x38'},
        {...t, 'nonce': '-1'},
        f.tx(f.hash),
        f.tx(f.hash),
      ];
      expect(await f.probe.incoming(), [f.hash]);
    },
  );
  test(
    'Unrelated or absent transactions and failed incoming payments are never credits',
    () async {
      final f = EtherFixture();
      f.txPatch['to'] = '0x${'8' * 40}';
      expect(await f.probe.lookup(f.hash), isNull);
      f.txPatch.clear();
      f.mined = true;
      f.failed = true;
      expect(await f.probe.lookup(f.hash), isNull);
      f.dropped = true;
      expect(await f.probe.lookup(f.hash), isNull);
    },
  );
  test(
    'A canonical block confirms a send before the finality-only hold can settle',
    () async {
      final f = EtherFixture()
        ..mined = true
        ..outgoing = true;
      final read = (await f.probe.lookup(f.hash))!;
      expect(read.movement.depth(read.tip), 3);
      expect(read.movement.displayAmount, BigInt.from(10).pow(18));
      expect(read.movement.fee, BigInt.from(21000000000000));
      expect(read.finalized, isFalse);
      expect(await f.rpc.finalizedEther(f.owner, f.hash), isNull);
      expect(
        await f.rpc.status(Asset.eth, f.hash, sender: f.owner),
        NativeStatus.pending,
      );
      f.finalized = true;
      expect((await f.rpc.finalizedEther(f.owner, f.hash))!.finalizedTip, 100);
      expect(
        await f.rpc.status(Asset.eth, f.hash, sender: f.owner),
        NativeStatus.success,
      );
    },
  );
  test(
    'A revert accounts for actual gas and blob gas without debiting the attempted amount',
    () async {
      final f = EtherFixture()
        ..mined = true
        ..outgoing = true
        ..failed = true;
      f.receiptPatch.addAll({'blobGasPrice': '0x2', 'blobGasUsed': '0x7'});
      final read = (await f.probe.lookup(f.hash))!;
      expect(read.movement.failed, isTrue);
      expect(read.movement.feeOnly, isTrue);
      expect(read.movement.delta, BigInt.from(-21000000000014));
    },
  );
  test(
    'Mixed evidence, reorgs and contradictory membership never confirm',
    () async {
      final f = EtherFixture()..mined = true;
      for (final pair in [
        (f.txPatch, {'chainId': '0x38'}),
        (f.txPatch, {'hash': f.other}),
        (f.receiptPatch, {'transactionHash': f.other}),
        (f.receiptPatch, {'status': '0x2'}),
        (f.receiptPatch, {'from': f.owner}),
        (f.receiptPatch, {'to': f.peer}),
        (f.receiptPatch, {'blockNumber': '0x63'}),
        (f.receiptPatch, {'blockHash': f.other}),
        (f.receiptPatch, {'transactionIndex': '0x1'}),
        (f.blockPatch, {'number': '0x65'}),
        (f.blockPatch, {'hash': f.other}),
        (
          f.blockPatch,
          {
            'transactions': [f.other],
          },
        ),
        (
          f.blockPatch,
          {
            'transactions': [f.other, f.hash],
          },
        ),
        (
          f.blockPatch,
          {
            'transactions': [f.hash, f.hash],
          },
        ),
      ]) {
        pair.$1.addAll(pair.$2);
        await expectLater(f.probe.lookup(f.hash), throwsA(isA<NativeError>()));
        pair.$1.clear();
      }
    },
  );
  test(
    'Null receipt is insufficient for pending without unmined fields and chain one',
    () async {
      final f = EtherFixture();
      for (final patch in [
        {'blockNumber': '0x64'},
        {'blockHash': f.block},
        {'transactionIndex': '0x0'},
        {'chainId': null},
      ]) {
        f.txPatch.addAll(patch);
        await expectLater(f.probe.lookup(f.hash), throwsA(isA<NativeError>()));
        f.txPatch.clear();
      }
    },
  );
  test('A missing finality head cannot be turned into a saved proof', () async {
    final f = EtherFixture()
      ..outgoing = true
      ..mined = true
      ..noHead = true;
    expect((await f.probe.lookup(f.hash))!.finalized, isFalse);
    expect(await f.rpc.finalizedEther(f.owner, f.hash), isNull);
  });
  test(
    'An offline primary restarts identity and inclusion checks on dRPC',
    () async {
      final f = EtherFixture()
        ..mined = true
        ..offline = true;
      expect((await f.probe.lookup(f.hash))!.movement.height, 100);
      expect(
        f.calls.where((m) => m.startsWith('eth.drpc.org/')).first,
        'eth.drpc.org/eth_chainId',
      );
      expect(f.calls.where((m) => m.contains('send')), isEmpty);
    },
  );
  test('No transaction IDs on wrong chain or after leaving Activity', () async {
    final f = EtherFixture()..chain = '0x38';
    await expectLater(f.probe.lookup(f.hash), throwsA(isA<NativeError>()));
    expect(f.calls, ['ethereum-rpc.publicnode.com/eth_chainId']);
    final probe = f.rpc.etherProbe(f.owner, active: () => false);
    await expectLater(probe.incoming(), throwsA(isA<NativeError>()));
    f.rpc.close();
    await expectLater(f.probe.lookup(f.hash), throwsA(isA<NativeError>()));
    expect(f.calls, hasLength(1));
  });

  test(
    'The node that supplied a pending candidate is also checked for its hash',
    () async {
      final f = EtherFixture();
      final rpc = NativeRpc(
        post: (uri, body) async {
          if (uri.host == 'ethereum-rpc.publicnode.com' &&
              body['method'] == 'eth_getBlockByNumber') {
            return {
              'jsonrpc': '2.0',
              'id': body['id'],
              'error': {'code': -32000},
            };
          }
          if (uri.host == 'ethereum-rpc.publicnode.com' &&
              body['method'] != 'eth_chainId') {
            return {'jsonrpc': '2.0', 'id': body['id'], 'result': null};
          }
          return f.post(uri, body);
        },
      );
      final probe = rpc.etherProbe(f.owner);
      expect(await probe.incoming(), [f.hash]);
      expect((await probe.lookup(f.hash))!.pending, isTrue);
      expect(f.calls, contains('eth.drpc.org/eth_getTransactionByHash'));
      rpc.close();
    },
  );

  test('A pruned pair or absent block restarts verification on dRPC', () async {
    for (final absentPair in [true, false]) {
      final f = EtherFixture()
        ..mined = true
        ..finalized = true;
      final rpc = NativeRpc(
        post: (uri, body) async {
          final method = body['method'] as String;
          if (uri.host == 'ethereum-rpc.publicnode.com' &&
              (absentPair
                  ? method.startsWith('eth_getTransaction')
                  : method == 'eth_getBlockByNumber')) {
            return {'jsonrpc': '2.0', 'id': body['id'], 'result': null};
          }
          return f.post(uri, body);
        },
      );
      final result = await rpc.etherProbe(f.owner).lookup(f.hash);
      expect(result?.finalized, isTrue);
      expect(
        f.calls.where((call) => call.startsWith('eth.drpc.org/')),
        containsAll([
          'eth.drpc.org/eth_chainId',
          'eth.drpc.org/eth_getTransactionByHash',
          'eth.drpc.org/eth_getTransactionReceipt',
          'eth.drpc.org/eth_getBlockByNumber',
        ]),
      );
      rpc.close();
    }
  });

  test('An absent hash is checked once per node and remains absent', () async {
    final f = EtherFixture()..dropped = true;
    expect(await f.probe.lookup(f.hash), isNull);
    expect(
      f.calls.where((call) => call.endsWith('/eth_getTransactionByHash')),
      hasLength(2),
    );
    f.rpc.close();
  });
}
