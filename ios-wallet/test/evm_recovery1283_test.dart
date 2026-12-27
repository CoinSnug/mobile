// Offline public RPC fixtures. No private key, signed transaction or network.
import 'dart:async';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

const _sender = '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F';
const _to = '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d';
final _id = '0x${'a' * 64}';
final _cancel = '0x${'b' * 64}';
final _other = '0x${'c' * 64}';
const _gwei = 1000000000;
const _old = 2 * _gwei;
const _retry = 3 * _gwei;
const _gas = 21000;
const _units = 123456;
String _hex(int n) => '0x${n.toRadixString(16)}';
String _block(int n) => '0x${n.toRadixString(16).padLeft(64, '0')}';
typedef _Json = Map<String, Object?>;
typedef _Change = void Function(String, List, _Json);

NativeReservation _hold(
  Asset asset, {
  bool retry = false,
  bool custom = false,
  int? nonce = 7,
  int price = _old,
  String? destination = _to,
  String? id,
}) {
  final token = custom
      ? TokenSpec(
          network: asset,
          address: '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48',
          symbol: 'USDC',
          decimals: 6,
        )
      : null;
  final contract = custom || asset == Asset.usdt;
  return NativeReservation(
    asset: asset,
    id: id ?? _id,
    cap: BigInt.zero,
    gasCap: contract ? BigInt.zero : null,
    nonce: nonce,
    amount: BigInt.from(_units),
    fee: BigInt.from(price * (contract ? 60000 : _gas)),
    time: 1,
    to: destination,
    token: token,
    replacementId: retry ? _cancel : null,
    replacementPrice: retry ? BigInt.from(_retry) : null,
  );
}

final class _Node {
  _Node(this.coin);
  final Asset coin;
  int latest = 7, pending = 7, finalized = 7;
  int? atAnchor;
  int head = 150;
  int balance = 1000000000000000000;
  int market = _gwei;
  String code = '0x';
  final transactions = <String, _Json>{};
  final receipts = <String, _Json>{};
  final members = <int, List<String>>{};
  _Change? change;
  final calls = <(String, List)>[];

  void see(NativeReservation row, {bool replacement = false, int? height}) {
    final id = replacement ? _cancel : _id;
    final contract = row.asset == Asset.usdt
        ? usdtContract
        : row.token?.address;
    final token = contract != null && !replacement;
    final price = replacement ? _retry : _old;
    final tx = <String, Object?>{
      'hash': id,
      'from': _sender.toLowerCase(),
      'to': replacement
          ? _sender.toLowerCase()
          : token
          ? contract
          : _to.toLowerCase(),
      'chainId': _hex(coin.chainId),
      'nonce': '0x7',
      'gasPrice': _hex(price),
      'type': '0x0',
      'gas': _hex(token ? 60000 : _gas),
      'value': replacement || token ? '0x0' : _hex(_units),
      'input': token ? tokenCall(contract, _to, row.amount!) : '0x',
      'blockHash': height == null ? null : _block(height),
      'blockNumber': height == null ? null : _hex(height),
      'transactionIndex': height == null ? null : '0x0',
    };
    transactions[id] = tx;
    if (height == null) {
      pending = 8;
    } else {
      finalized = latest = pending = 8;
      members[height] = [id];
      receipts[id] = {
        'status': '0x1',
        'transactionHash': id,
        'from': tx['from'],
        'to': tx['to'],
        'transactionIndex': '0x0',
        'blockNumber': _hex(height),
        'blockHash': _block(height),
        'gasUsed': tx['gas'],
        'effectiveGasPrice': tx['gasPrice'],
        'logs': <Object?>[],
      };
    }
  }

  _Json read(_Json body) {
    final name = body['method'] as String;
    final args = body['params'] as List;
    calls.add((name, args));
    final doc = <String, Object?>{
      'id': body['id'],
      'jsonrpc': '2.0',
      'result': switch (name) {
        'eth_chainId' => _hex(coin.chainId),
        'eth_getTransactionCount' => _hex(switch (args.last) {
          'pending' => pending,
          'latest' => latest,
          'finalized' => finalized,
          _ => atAnchor ?? finalized,
        }),
        'eth_getBalance' => _hex(balance),
        'eth_getCode' => code,
        'eth_getTransactionReceipt' => receipts[args.single],
        'eth_getTransactionByHash' => transactions[args.single],
        'eth_getBlockByNumber' => _header(args.first),
        'eth_gasPrice' => _hex(market),
        'eth_feeHistory' => {
          'oldestBlock': '0x90',
          'baseFeePerGas': ['0x64', '0x64', '0x64', '0x64'],
          'reward': [
            ['0x1'],
            ['0x2'],
            ['0x3'],
          ],
        },
        _ => throw StateError('Unexpected method'),
      },
    };
    change?.call(name, args, doc);
    return doc;
  }

  _Json _header(String tag) {
    final n = tag == 'finalized' ? head : int.parse(tag);
    return {
      'number': _hex(n),
      'hash': _block(n),
      'transactions': members[n] ?? <String>[],
    };
  }
}

final class _Pair {
  _Pair([Asset coin = Asset.eth]) : a = _Node(coin), b = _Node(coin);
  final _Node a, b;
  String get primary => a.coin == Asset.eth
      ? 'https://ethereum-rpc.publicnode.com/'
      : 'https://bsc-dataseed.bnbchain.org/';
  String get secondary => a.coin == Asset.eth
      ? 'https://eth.drpc.org/'
      : 'https://bsc-rpc.publicnode.com/';
  final seen = <String>{};
  final methods = <String>{};
  late final rpc = NativeRpc(
    post: (url, body) async {
      seen.add(url.toString());
      methods.add(body['method'] as String);
      if (url.toString() == primary) return a.read(body);
      if (url.toString() == secondary) return b.read(body);
      throw StateError('Unexpected host');
    },
  );
  List<_Node> get nodes => [a, b];
  Future<HoldRelease?> status(NativeReservation row) =>
      rpc.checkConsumed(row, _sender);
  Future<CancellationQuote> quote(NativeReservation row) =>
      rpc.cancellationQuote(row, _sender);
  void readOnly() {
    expect(seen, {primary, secondary});
    const allowed = {
      'eth_chainId',
      'eth_getTransactionCount',
      'eth_getBlockByNumber',
      'eth_getTransactionByHash',
      'eth_getTransactionReceipt',
      'eth_getBalance',
      'eth_getCode',
      'eth_gasPrice',
      'eth_feeHistory',
    };
    expect(methods.difference(allowed), isEmpty);
    for (final n in nodes) {
      expect(n.calls.first.$1, 'eth_chainId');
      for (final (name, args) in n.calls) {
        if ({
          'eth_getTransactionCount',
          'eth_getBalance',
          'eth_getCode',
        }.contains(name)) {
          expect(args.first, _sender);
        } else if ({
          'eth_getTransactionByHash',
          'eth_getTransactionReceipt',
        }.contains(name)) {
          expect(args.single, anyOf(_id, _cancel));
        }
      }
    }
  }
}

final _denied = throwsA(isA<NativeError>());
Future<void> _noRelease(Future<HoldRelease?> future) async {
  try {
    expect(await future, isNull);
  } on NativeError {
    // Contradictory evidence can report an error to the user.
  }
}

void main() {
  test('Missing hash and any elapsed time never consume a nonce', () async {
    for (final coin in [Asset.eth, Asset.bnb]) {
      final pair = _Pair(coin);
      pair.a.latest = pair.a.pending = 8;
      pair.b.finalized = 8;
      expect(await pair.status(_hold(coin)), isNull);
      pair.readOnly();
    }
  });

  test(
    'Recovery needs matching nonce state at a common finalized height',
    () async {
      for (final coin in [Asset.eth, Asset.bnb]) {
        final f = _Pair(coin);
        f.a.finalized = 8;
        f.b.finalized = 9;
        f.b.head = 151;
        f.b.atAnchor = 8;
        expect(await f.status(_hold(coin)), HoldRelease.nonceUsed);
        for (final n in f.nodes) {
          expect(
            n.calls
                .where((c) => c.$1 == 'eth_getTransactionCount')
                .map((c) => c.$2.last),
            containsAll(['finalized', '0x96']),
          );
        }
        expect(
          f.b.calls.any(
            (c) => c.$1 == 'eth_getBlockByNumber' && c.$2.first == '0x96',
          ),
          isTrue,
        );
        f.readOnly();
      }
    },
  );

  test(
    'Fork, missing block, disputed count or missing membership cannot authorize recovery',
    () async {
      for (final scenario in [
        'fork',
        'noBlock',
        'number',
        'old',
        'count',
        'missingList',
        'originalMember',
      ]) {
        final f = _Pair();
        f.a.finalized = f.b.finalized = 8;
        if (scenario == 'count') f.b.atAnchor = 9;
        if (scenario == 'old') f.b.atAnchor = 7;
        f.b.change = (name, args, doc) {
          if (name != 'eth_getBlockByNumber') return;
          final block = doc['result'] as _Json;
          if (scenario == 'fork') block['hash'] = _other;
          if (scenario == 'noBlock') doc['result'] = null;
          if (scenario == 'number') block['number'] = '0x0';
          if (scenario == 'missingList') block.remove('transactions');
          if (scenario == 'originalMember') block['transactions'] = [_id];
        };
        await _noRelease(f.status(_hold(Asset.eth)));
      }
    },
  );

  test(
    'Original receipt or transaction at either provider prevents declaring cancellation',
    () async {
      for (final original in ['receipt', 'transaction']) {
        final row = _hold(Asset.eth, retry: true);
        final f = _Pair();
        for (final n in f.nodes) {
          n.see(row, replacement: true, height: 149);
        }
        if (original == 'receipt') f.b.receipts[_id] = {'status': '0x1'};
        if (original == 'transaction') f.a.transactions[_id] = {'hash': _id};
        await _noRelease(f.status(row));
      }
    },
  );

  test(
    'Only matching finalized, included, zero-value self-transfers confirm cancellation',
    () async {
      for (final row in [
        _hold(Asset.eth, retry: true),
        _hold(Asset.bnb, retry: true),
        _hold(Asset.usdt, retry: true),
      ]) {
        final f = _Pair(row.asset.feeAsset);
        for (final n in f.nodes) {
          n.see(row, replacement: true, height: 149);
        }
        expect(await f.status(row), HoldRelease.cancelled);
        f.readOnly();
      }
    },
  );

  test(
    'A one-sided, failed, post-anchor or excluded cancellation receipt cannot release',
    () async {
      for (final scenario in [
        'one',
        'failed',
        'unfinalized',
        'sender',
        'receiver',
        'excluded',
        'forkAtAnchor',
      ]) {
        final row = _hold(Asset.eth, retry: true);
        final f = _Pair();
        for (final n in f.nodes) {
          n.see(
            row,
            replacement: true,
            height: scenario == 'unfinalized'
                ? 151
                : scenario == 'forkAtAnchor'
                ? 150
                : 149,
          );
        }
        final receipt = f.b.receipts[_cancel]!;
        if (scenario == 'one') f.b.receipts.clear();
        if (scenario == 'failed') receipt['status'] = '0x0';
        if (scenario == 'sender') receipt['from'] = _to;
        if (scenario == 'receiver') receipt['to'] = _to;
        if (scenario == 'excluded') f.b.members.clear();
        if (scenario == 'forkAtAnchor') {
          for (final n in f.nodes) {
            n.receipts[_cancel]!['blockHash'] = _other;
            n.transactions[_cancel]!['blockHash'] = _other;
            n.change = (name, args, doc) {
              if (name == 'eth_getBlockByNumber' && args.first == '0x96') {
                (doc['result'] as _Json)['hash'] = _other;
              }
            };
          }
        }
        await _noRelease(f.status(row));
      }
    },
  );

  test(
    'Cancellation receipt cannot outrank a mismatched replacement transaction',
    () async {
      for (final entry in <String, Object?>{
        'nonce': '0x8',
        'gas': '0x5207',
        'from': _to,
        'to': _to,
        'value': '0x1',
        'input': '0xffff',
        'gasPrice': '0x1',
        'chainId': '0x38',
        'blockHash': _other,
        'hash': _id,
      }.entries) {
        final row = _hold(Asset.eth, retry: true);
        final f = _Pair();
        for (final n in f.nodes) {
          n.see(row, replacement: true, height: 149);
        }
        f.b.transactions[_cancel]![entry.key] = entry.value;
        await _noRelease(f.status(row));
      }
    },
  );

  test(
    'Orphan review on Ethereum, USDT and BNB uses market price and one native gas limit',
    () async {
      for (final asset in [Asset.eth, Asset.usdt, Asset.bnb]) {
        final row = _hold(asset, destination: null);
        final f = _Pair(asset.feeAsset);
        final quote = await f.quote(row);
        expect(quote.hold, same(row));
        expect(quote.network, asset.feeAsset);
        expect(quote.from, _sender);
        expect(quote.seen, isFalse);
        expect(quote.fee, BigInt.from(1250000000 * _gas));
        f.readOnly();
      }
    },
  );

  test(
    'Known pending asset and token price bumps preserve nonce and network identity',
    () async {
      for (final row in [
        _hold(Asset.eth),
        _hold(Asset.usdt),
        _hold(Asset.bnb),
        _hold(Asset.eth, custom: true),
        _hold(Asset.bnb, custom: true),
      ]) {
        final f = _Pair(row.asset.feeAsset);
        f.a.see(row);
        final quote = await f.quote(row);
        expect(quote.seen, isTrue);
        expect(quote.gasPrice, BigInt.from(2500000000));
        expect(quote.hold.nonce, 7);
        expect(quote.fee, BigInt.from(2500000000 * _gas));
        f.readOnly();
      }
    },
  );

  test(
    'Nonce occupied by a competitor, queue gap or inclusion blocks a review',
    () async {
      for (final scenario in [
        'occupied',
        'gap',
        'earlier',
        'included',
        'receipt',
        'chain',
        'nonce',
        'mined',
        'index',
        'price',
        'hash',
        'sender',
      ]) {
        final f = _Pair();
        final row = _hold(Asset.eth);
        f.a.see(row);
        if (scenario == 'occupied') f.b.pending = 8;
        if (scenario == 'gap') f.b.pending = 9;
        if (scenario == 'earlier') f.b.latest = f.b.pending = 6;
        if (scenario == 'included') f.b.latest = f.b.pending = 8;
        if (scenario == 'receipt') f.b.receipts[_id] = {'status': '0x1'};
        final tx = f.a.transactions[_id]!;
        if (scenario == 'chain') tx['chainId'] = '0x38';
        if (scenario == 'nonce') tx['nonce'] = '0x8';
        if (scenario == 'mined') tx['blockNumber'] = '0x99';
        if (scenario == 'index') tx['transactionIndex'] = '0x0';
        if (scenario == 'price') tx['gasPrice'] = '0x1';
        if (scenario == 'hash') tx['hash'] = _other;
        if (scenario == 'sender') tx['from'] = _to;
        await expectLater(f.quote(row), _denied, reason: scenario);
      }
    },
  );

  test(
    'A matching fee product cannot hide altered gas, amount, calldata or recipient',
    () async {
      for (final change in <_Json>[
        {'gas': _hex(42000), 'gasPrice': _hex(_gwei)},
        {'value': '0x1'},
        {'input': '0xdeadbeef'},
        {'to': _sender},
      ]) {
        final f = _Pair();
        final row = _hold(Asset.eth);
        f.b.see(row);
        f.b.transactions[_id]!.addAll(change);
        await expectLater(f.quote(row), _denied, reason: change.toString());
      }
      for (final row in [_hold(Asset.usdt), _hold(Asset.bnb, custom: true)]) {
        final f = _Pair(row.asset.feeAsset);
        f.a.see(row);
        f.a.transactions[_id]!['input'] = '0x';
        await expectLater(f.quote(row), _denied);
      }
    },
  );

  test(
    'Retry bumps prior cancellation rate, including after the first reply was lost',
    () async {
      for (final visible in [true, false]) {
        final f = _Pair();
        final row = _hold(Asset.eth, retry: true);
        if (visible) f.b.see(row, replacement: true);
        final quote = await f.quote(row);
        expect(quote.gasPrice, BigInt.from(3750000000));
        expect(quote.seen, visible);
        f.readOnly();
      }
    },
  );

  test(
    'Retry refuses competing same-node hashes, mined cancellation or invalid self-transfer',
    () async {
      for (final scenario in [
        'both',
        'receipt',
        'input',
        'gas',
        'price',
        'receiver',
        'value',
      ]) {
        final row = _hold(Asset.eth, retry: true);
        final f = _Pair();
        f.b.see(row, replacement: true);
        final tx = f.b.transactions[_cancel]!;
        if (scenario == 'both') f.b.see(row);
        if (scenario == 'receipt') f.b.receipts[_cancel] = {'status': '0x1'};
        if (scenario == 'input') tx['input'] = '0x01';
        if (scenario == 'gas') tx['gas'] = '0x5209';
        if (scenario == 'price') tx['gasPrice'] = '0x1';
        if (scenario == 'receiver') tx['to'] = _to;
        if (scenario == 'value') tx['value'] = '0x1';
        await expectLater(f.quote(row), _denied, reason: scenario);
      }
    },
  );

  test(
    'Gas rate, network fee cap and exact balance bounds apply on each chain',
    () async {
      for (final asset in [Asset.eth, Asset.bnb]) {
        final highest = asset == Asset.eth ? 240 * _gwei : 8 * _gwei;
        final limit = highest * 5 ~/ 4 * _gas;
        final row = _hold(asset);
        final f = _Pair(asset);
        f.a.market = highest;
        f.a.balance = f.b.balance = limit;
        expect((await f.quote(row)).fee, BigInt.from(limit));
        f.a.balance = f.b.balance = limit - 1;
        await expectLater(f.quote(row), _denied);
        f.a.balance = f.b.balance = limit * 2;
        f.a.market = highest + 1;
        await expectLater(f.quote(row), _denied);
        f.a.market = 0;
        await expectLater(f.quote(row), _denied);
      }
    },
  );

  test(
    'Contract or delegated wallets and conflicting balances never get a quote',
    () async {
      for (final code in ['0x00', '0xef0100${'01' * 20}', '']) {
        final f = _Pair();
        f.b.code = code;
        await expectLater(f.quote(_hold(Asset.eth)), _denied);
      }
      final f = _Pair();
      f.a.balance--;
      await expectLater(f.quote(_hold(Asset.eth)), _denied);
    },
  );

  test(
    'Both chain IDs are checked before disclosing account or transaction details',
    () async {
      for (final status in [true, false]) {
        final f = _Pair();
        f.b.change = (name, args, doc) => doc['result'] = '0x38';
        final row = _hold(Asset.eth);
        if (status) {
          await _noRelease(f.status(row));
        } else {
          await expectLater(f.quote(row), _denied);
        }
        expect(f.methods, {'eth_chainId'});
        f.readOnly();
      }
    },
  );

  test(
    'Wrong IDs, provider errors and missing replies fail closed without signing',
    () async {
      for (final malformed in ['id', 'result', 'error', 'offline']) {
        final f = _Pair();
        f.a.finalized = f.b.finalized = 8;
        f.b.change = (name, args, doc) {
          if (name != 'eth_getTransactionReceipt') return;
          if (malformed == 'id') doc['id'] = -1;
          if (malformed == 'result') doc.remove('result');
          if (malformed == 'error')
            doc['error'] = {'message': 'private fixture text'};
          if (malformed == 'offline') throw const NativeError('Offline');
        };
        final row = _hold(Asset.eth);
        await _noRelease(f.status(row));
        await expectLater(f.quote(row), _denied);
        f.readOnly();
      }
    },
  );

  test(
    'Legacy holds without nonce and malformed IDs issue no requests',
    () async {
      for (final row in [
        _hold(Asset.eth, nonce: null),
        _hold(Asset.eth, id: 'bad'),
        _hold(Asset.bnb, nonce: -1),
      ]) {
        final f = _Pair(row.asset);
        await expectLater(f.quote(row), _denied);
        await _noRelease(f.status(row));
        expect(f.methods, isEmpty);
      }
    },
  );

  test(
    'Closing during network checks invalidates the review and status proof',
    () async {
      final f = _Pair();
      final row = _hold(Asset.eth);
      final denied = expectLater(f.quote(row), _denied);
      final held = _noRelease(f.status(row));
      f.rpc.close();
      await Future.wait([denied, held]);
      expect(f.methods, {'eth_chainId'});
    },
  );

  testWidgets('Silent provider checks have finite deadlines', (tester) async {
    final never = Completer<Object?>();
    final rpc = NativeRpc(post: (url, body) => never.future);
    final row = _hold(Asset.eth);
    final blocked = throwsA(anyOf(isA<TimeoutException>(), isA<NativeError>()));
    final a = expectLater(rpc.cancellationQuote(row, _sender), blocked);
    final b = expectLater(rpc.checkConsumed(row, _sender), blocked);
    await tester.pump(const Duration(seconds: 30));
    await Future.wait([a, b]);
    rpc.close();
  });
}
