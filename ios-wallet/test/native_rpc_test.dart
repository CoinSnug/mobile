import 'dart:async';
import 'dart:convert';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/wallet.dart' show solanaMessage;
import 'package:flutter_test/flutter_test.dart';

// Every transport is intercepted. No network, private material or usable wire.
const evm = '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F';
const evmTo = '0x7a7a3C3CcfaDe71330ebBDe3A114879Cf193D86d';
const sol = '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w';
const solTo = 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5';
const xrp = 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu';
const xrpTo = 'rEKpuPLqAFQpspBqvhRTEDaiBii27c2hpJ';
const blockhash = '1thX6LZfHDZZKUs92febYZhYRcXddmzfzF2NvTkPNE';
final bad = throwsA(isA<NativeError>());
final eid = '0x${'a' * 64}';
final xid = 'A' * 64;
final sid = 'a' * 87;
final million = BigInt.from(1000000);
String word(String hex) => '0x${hex.padLeft(64, '0')}';
String topic(String account) => word(account.substring(2).toLowerCase());
const transferTopic =
    '0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef';
const pinnedTether = '0xdAC17F958D2ee523a2206206994597C13D831ec7';
final millionCall =
    '0xa9059cbb${'0' * 24}7a7a3c3ccfade71330ebbde3a114879cf193d86d${'0' * 59}f4240';

class Stub {
  late final rpc = NativeRpc(post: post);
  final urls = <Uri>[];
  final calls = <String>[];
  final params = <String, List<Object?>>{};
  final responses = <String, Object?>{};
  final ethCalls = <Map>[];
  bool wrongChain = false;
  int height = 1000;
  int xrpBalance = 5000000;
  int owners = 2;
  int flags = 0;
  bool noTarget = false;
  String latestNonce = '0x1';
  String pendingNonce = '0x1';
  final waiting = <String, Map<String, Object?>>{};
  int sequence = 8;
  int? openSequence;
  int? openBalance;
  String? previousXrp;
  Map<String, Object?> xrpQueue = {'txn_count': 0};
  void Function(String)? onMethod;
  String? xrpError;

  Object? answer(Uri url, String method, List<Object?> args) {
    if (responses.containsKey(method)) return responses[method];
    switch (method) {
      case 'eth_chainId':
        if (wrongChain) return '0xaa36a7';
        return url.host == 'bsc-dataseed.bnbchain.org' ? '0x38' : '0x1';
      case 'eth_getBalance':
        return '0x123456789abcdefabcd';
      case 'eth_getTransactionCount':
        return args.last == 'pending' ? pendingNonce : latestNonce;
      case 'eth_getTransactionByHash':
        return waiting[args.first];
      case 'eth_getCode':
        return '0x';
      case 'eth_call':
        final call = args.first as Map;
        ethCalls.add(call);
        final methodId = (call['data'] as String).substring(0, 10);
        if (responses.containsKey(methodId)) return responses[methodId];
        return switch (methodId) {
          '0x313ce567' => word('6'),
          '0x70a08231' => word('f4240'),
          '0xa9059cbb' => '0x',
          _ => throw StateError('Unexpected contract call'),
        };
      case 'eth_gasPrice':
        return '0x3b9aca00';
      case 'eth_feeHistory':
        return {
          'oldestBlock': '0x1',
          'baseFeePerGas': ['0x1', '0x1', '0x1', '0x1'],
          'reward': [
            ['0x1'],
            ['0x1'],
            ['0x1'],
          ],
        };
      case 'eth_estimateGas':
        if ((args.first as Map)['to'] == pinnedTether) return '0xc351'; // 50001
        return '0x5208';
      case 'eth_sendRawTransaction':
        return eid;
      case 'eth_getTransactionReceipt':
        return {
          'transactionHash': eid,
          'blockNumber': '0x8',
          'blockHash': eid,
          'status': '0x1',
        };
      case 'eth_getBlockByNumber':
        return {
          'number': args.first == 'finalized' ? '0x9' : '0x8',
          'hash': eid,
          'transactions': [eid],
        };
      case 'getGenesisHash':
        return wrongChain
            ? 'devnet'
            : '5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d';
      case 'getBalance':
        return {'value': 987654321};
      case 'getLatestBlockhash':
        return {
          'value': {'blockhash': blockhash, 'lastValidBlockHeight': 150},
        };
      case 'getBlockHeight':
        return 80;
      case 'isBlockhashValid':
        return {'value': true};
      case 'simulateTransaction':
        return {
          'context': {'slot': 101},
          'value': {'err': null},
        };
      case 'getFeeForMessage':
        return {'value': 5000};
      case 'getMinimumBalanceForRentExemption':
        return 890880;
      case 'getMultipleAccounts':
        return {
          'value': [system(10000000), null],
        };
      case 'sendTransaction':
        return sid;
      case 'server_info':
        return {
          'status': 'success',
          'info': {
            'network_id': wrongChain ? 1 : 0,
            'validated_ledger': {
              'seq': height,
              'age': 1,
              'reserve_base_xrp': 1,
              'reserve_inc_xrp': 0.2,
            },
          },
        };
      case 'fee':
        return {
          'status': 'success',
          'drops': {
            'base_fee': '10',
            'minimum_fee': '10',
            'open_ledger_fee': '12',
          },
        };
      case 'account_info':
        final account = (args.first as Map)['account'];
        final open = (args.first as Map)['ledger_index'] == 'current';
        if ((noTarget && account == xrpTo) || xrpError != null)
          return {'status': 'error', 'error': xrpError ?? 'actNotFound'};
        return {
          'status': 'success',
          'validated': !open,
          if (open) ...{
            'ledger_current_index': height + 1,
            if ((args.first as Map)['queue'] == true) 'queue_data': xrpQueue,
          } else
            'ledger_index': height,
          'account_data': {
            'Account': account,
            'Balance': (open ? openBalance ?? xrpBalance : xrpBalance)
                .toString(),
            'Flags': account == xrpTo ? flags : 0,
            'OwnerCount': owners,
            'Sequence': open ? openSequence ?? sequence : sequence,
            if (open) 'PreviousTxnID': previousXrp,
            'LedgerEntryType': 'AccountRoot',
          },
        };
      case 'submit':
        return {
          'status': 'success',
          'engine_result': 'tesSUCCESS',
          'tx_json': {'hash': xid},
        };
      default:
        throw StateError('Unexpected method $method');
    }
  }

  Map<String, Object?> system(int amount) => {
    'lamports': amount,
    'owner': '1' * 32,
    'space': 0,
    'executable': false,
  };

  Future<Object?> post(Uri url, Map<String, Object?> body) async {
    urls.add(url);
    final method = body['method'] as String;
    onMethod?.call(method);
    calls.add(method);
    final args = params[method] = body['params'] as List<Object?>;
    return {
      'id': body['id'],
      'jsonrpc': '2.0',
      'result': answer(url, method, args),
    };
  }
}

void main() {
  late Stub s;
  late NativeRpc rpc;
  setUp(() {
    s = Stub();
    rpc = s.rpc;
  });
  tearDown(() => rpc.close());

  group('Independent pending payments', () {
    final queue = <NativeReservation>[];
    setUp(() {
      queue.clear();
      rpc.bindPending(() => List.unmodifiable(queue));
    });
    void hold(
      Asset asset,
      String id,
      int? nonce,
      int? cap, {
      int? gasCap,
      int amount = 1000000,
      int? fee,
      String? to,
    }) {
      final limit = asset == Asset.usdt ? 60002 : 21000;
      final cost =
          fee ??
          switch (asset) {
            Asset.xrp => 12,
            Asset.sol => 5000,
            _ => limit * 1000000000,
          };
      queue.add(
        NativeReservation(
          asset: asset,
          id: id,
          nonce: nonce,
          cap: cap == null ? null : BigInt.from(cap),
          gasCap: gasCap == null ? null : BigInt.from(gasCap),
          amount: cap == null ? null : BigInt.from(amount),
          fee: cap == null ? null : BigInt.from(cost),
          time: 1700000000,
          to: to,
        ),
      );
      if (asset.evm && nonce != null) {
        final token = asset == Asset.usdt;
        s.waiting[id] = {
          'hash': id,
          'chainId': '0x${asset.chainId.toRadixString(16)}',
          'from': evm.toLowerCase(),
          'to': token ? pinnedTether : evmTo,
          'nonce': '0x${nonce.toRadixString(16)}',
          'value': token ? '0x0' : '0x${amount.toRadixString(16)}',
          'gasPrice': '0x3b9aca00',
          'gas': '0x${limit.toRadixString(16)}',
          'input': token ? usdtCall(evmTo, BigInt.from(amount)) : '0x',
        };
      }
    }

    final second = '0x${'b' * 64}';
    final third = '0x${'c' * 64}';

    test(
      'USDT and ETH share contiguous nonces and the tightest ETH cap',
      () async {
        hold(Asset.eth, eid, 1, 900000000000000);
        hold(
          Asset.usdt,
          second,
          2,
          800000,
          gasCap: 700000000000000,
          amount: 200000,
        );
        hold(Asset.eth, third, 3, 400000000000000);
        s.pendingNonce = '0x4';
        final eth = await rpc.quote(Asset.eth, evm);
        expect(eth.maximum, BigInt.from(400000000000000) - eth.fee);
        final token = await rpc.quote(Asset.usdt, evm, to: evmTo);
        expect(token.maximum, BigInt.from(800000));
        final p = await rpc.prepare(Asset.usdt, evm, evmTo, token.maximum);
        expect(p.balanceBefore, token.maximum);
        expect(p.feeBalanceBefore, BigInt.from(400000000000000));
        expect(p.nonce, 4);
        await rpc.recheck(p);
        await expectLater(rpc.prepare(Asset.usdt, evm, evmTo, million), bad);
        await expectLater(
          rpc.prepare(Asset.eth, evm, evmTo, eth.maximum + BigInt.one),
          bad,
        );
        expect(s.calls, isNot(contains('eth_sendRawTransaction')));
      },
    );

    test(
      'ETH fee for USDT uses both pending transfer and token fee ceilings',
      () async {
        hold(Asset.eth, eid, 1, 800000000000000);
        hold(
          Asset.usdt,
          second,
          2,
          300000,
          gasCap: 30000000000000,
          amount: 700000,
        );
        s.pendingNonce = '0x3';
        final q = await rpc.quote(Asset.eth, evm);
        expect(q.maximum, BigInt.from(30000000000000) - q.fee);
        await expectLater(rpc.prepare(Asset.usdt, evm, evmTo, BigInt.one), bad);
        final p = await rpc.prepare(Asset.eth, evm, evmTo, q.maximum);
        expect(p.nonce, 3);
        expect(p.balanceBefore, BigInt.from(30000000000000));
      },
    );

    test(
      'BNB nonce and funds are separate from ETH and token gas on the same address',
      () async {
        hold(Asset.eth, eid, 1, 0);
        hold(Asset.usdt, second, 2, 0, gasCap: 0);
        hold(Asset.bnb, third, 1, 500000000000000);
        s.pendingNonce = '0x2';
        final p = await rpc.prepare(Asset.bnb, evm, evmTo, million);
        expect(p.nonce, 2);
        expect(p.balanceBefore, BigInt.from(500000000000000));
        expect(s.params['eth_getTransactionByHash'], [third]);
        expect(
          s.urls.every((u) => u.host == 'bsc-dataseed.bnbchain.org'),
          isTrue,
        );
        s.responses['eth_getBalance'] = '0x1000000000000';
        await expectLater(rpc.recheck(p), bad);
        final q = await rpc.quote(Asset.bnb, evm);
        expect(q.maximum, BigInt.parse('1000000000000', radix: 16) - q.fee);
      },
    );

    test(
      'Mined but pre-final holds keep their cap without incrementing nonce twice',
      () async {
        hold(Asset.eth, eid, 1, 400000000000000);
        hold(Asset.eth, second, 2, 200000000000000);
        s.latestNonce = '0x2';
        s.pendingNonce = '0x3';
        s.waiting.remove(eid);
        final p = await rpc.prepare(Asset.eth, evm, evmTo, million);
        expect(p.nonce, 3);
        expect(
          s.calls.where((x) => x == 'eth_getTransactionByHash'),
          hasLength(1),
        );
        s.latestNonce = '0x3';
        s.waiting.clear();
        await rpc.recheck(p);
        expect(p.balanceBefore, BigInt.from(200000000000000));
      },
    );

    test(
      'Rejects unacknowledged hashes, changed pending details, gaps, and external nonces',
      () async {
        Future<NativePlan> plan() =>
            rpc.prepare(Asset.eth, evm, evmTo, million);
        hold(Asset.eth, eid, 1, 400000000000000);
        await expectLater(plan(), bad);
        s.pendingNonce = '0x2';
        final p = await plan();
        expect(p.nonce, 2);
        final original = s.waiting.remove(eid)!;
        await expectLater(rpc.recheck(p), bad);
        s.pendingNonce = '0x2';
        for (final entry in {
          'from': evmTo,
          'nonce': '0x2',
          'gasPrice': '0x1',
          'hash': second,
          'chainId': '0x38',
          'value': '0x1',
        }.entries) {
          s.waiting[eid] = {...original, entry.key: entry.value};
          await expectLater(plan(), bad);
        }
        s.waiting[eid] = original;
        s.pendingNonce = '0x3';
        await expectLater(plan(), bad);
        s.pendingNonce = '0x2';
        hold(Asset.eth, second, 3, 300000000000000);
        await expectLater(plan(), bad);
        queue.removeLast();
        hold(Asset.eth, third, 1, 300000000000000);
        await expectLater(plan(), bad);
        queue.removeLast();
        hold(Asset.eth, eid, 2, 300000000000000);
        await expectLater(plan(), bad);
        expect(s.calls, isNot(contains('eth_sendRawTransaction')));
      },
    );

    test(
      'Incomplete older holds affect only spending on their own network',
      () async {
        hold(Asset.eth, eid, null, null);
        await expectLater(rpc.prepare(Asset.usdt, evm, evmTo, million), bad);
        await expectLater(rpc.quote(Asset.eth, evm), bad);
        expect((await rpc.prepare(Asset.bnb, evm, evmTo, million)).nonce, 1);
        queue.clear();
        hold(Asset.usdt, second, null, 400000, gasCap: 700000000000000);
        expect((await rpc.quote(Asset.usdt, evm)).maximum, BigInt.from(400000));
        await expectLater(rpc.prepare(Asset.eth, evm, evmTo, million), bad);
        hold(Asset.sol, sid, null, null);
        hold(Asset.xrp, xid, null, 3000000);
        await expectLater(rpc.prepare(Asset.sol, sol, solTo, million), bad);
        await expectLater(rpc.prepare(Asset.xrp, xrp, xrpTo, million), bad);
        expect((await rpc.prepare(Asset.bnb, evm, evmTo, million)).nonce, 1);
      },
    );

    test(
      'Unchanged nonce with a changed cap and concurrent receipt lookup both invalidate review',
      () async {
        hold(Asset.eth, eid, 1, 400000000000000);
        s.pendingNonce = '0x2';
        final p = await rpc.prepare(Asset.eth, evm, evmTo, million);
        queue.clear();
        hold(Asset.eth, eid, 1, 300000000000000);
        await expectLater(rpc.recheck(p), bad);
        s.onMethod = (method) {
          if (method == 'eth_estimateGas') queue.clear();
        };
        await expectLater(rpc.prepare(Asset.eth, evm, evmTo, million), bad);
      },
    );

    test(
      'SOL uses minimum cap and keeps rent when a small earlier debit may land later',
      () async {
        hold(Asset.sol, sid, null, 9800000, amount: 195000);
        hold(Asset.sol, 'b' * 87, null, 8795000);
        final q = await rpc.quote(Asset.sol, sol);
        expect(q.reserve, BigInt.from(890880));
        expect(q.maximum, BigInt.from(8795000 - 5000 - 890880));
        final p = await rpc.prepare(Asset.sol, sol, solTo, q.maximum);
        expect(p.balanceBefore, BigInt.from(8795000));
        await rpc.recheck(p);
        await expectLater(
          rpc.prepare(Asset.sol, sol, solTo, BigInt.from(8790000)),
          bad,
        );
        queue.removeAt(0);
        final drain = await rpc.prepare(
          Asset.sol,
          sol,
          solTo,
          BigInt.from(8790000),
        );
        expect(drain.balanceBefore, BigInt.from(8795000));
        queue.clear();
        await expectLater(rpc.recheck(drain), bad);
      },
    );

    test('SOL waits for a new blockhash before an identical repeat', () async {
      final first = await rpc.prepare(Asset.sol, sol, solTo, million);
      await rpc.recheck(first);
      hold(Asset.sol, sid, null, 8995000, to: solTo);
      await expectLater(rpc.prepare(Asset.sol, sol, solTo, million), bad);
      s.responses['getLatestBlockhash'] = {
        'value': {'blockhash': sol, 'lastValidBlockHeight': 155},
      };
      final p = await rpc.prepare(Asset.sol, sol, solTo, million);
      expect(p.blockhash, sol);
      expect(p.balanceBefore, BigInt.from(8995000));
      // Editing or abandoning a review must not spend the new blockhash.
      expect(
        (await rpc.prepare(Asset.sol, sol, solTo, million)).blockhash,
        sol,
      );
    });

    test(
      'XRP uses validated funds, an open payment and a queued payment together',
      () async {
        hold(Asset.xrp, xid, 8, 3999988);
        hold(Asset.xrp, 'B' * 64, 9, 2999976);
        s.openSequence = 9;
        s.openBalance = 3999988;
        s.previousXrp = xid;
        s.xrpQueue = {
          'txn_count': 1,
          'lowest_sequence': 9,
          'highest_sequence': 9,
          'max_spend_drops_total': '1000012',
          'auth_change_queued': false,
          'transactions': [
            {
              'seq': 9,
              'auth_change': false,
              'fee': '12',
              'max_spend_drops': '1000012',
            },
          ],
        };
        final q = await rpc.quote(Asset.xrp, xrp);
        expect(q.maximum, BigInt.from(2999976 - 1400000 - 12));
        final p = await rpc.prepare(Asset.xrp, xrp, xrpTo, q.maximum);
        expect(p.nonce, 10);
        expect(p.balanceBefore, BigInt.from(2999976));
        await rpc.recheck(p);
        s.xrpQueue['max_spend_drops_total'] = '2000012';
        await expectLater(rpc.recheck(p), bad);
        s.xrpQueue = {'txn_count': 0};
        s.openSequence = s.sequence = 10;
        s.openBalance = s.xrpBalance = 2999976;
        await rpc.recheck(p);
        await expectLater(
          rpc.prepare(Asset.xrp, xrp, xrpTo, q.maximum + BigInt.one),
          bad,
        );
      },
    );

    test(
      'XRP refuses missing acknowledgements, external transactions, duplicate or exhausted sequences',
      () async {
        Future<NativePlan> plan() =>
            rpc.prepare(Asset.xrp, xrp, xrpTo, million);
        s.openSequence = 9;
        await expectLater(plan(), bad);
        s.openSequence = 8;
        s.xrpQueue = {'txn_count': 1};
        await expectLater(plan(), bad);
        s.xrpQueue = {'txn_count': 0, 'max_spend_drops_total': '1000000'};
        await expectLater(plan(), bad);
        s.xrpQueue = {'txn_count': 0};
        hold(Asset.xrp, xid, 8, 3999988);
        await expectLater(plan(), bad);
        s.openSequence = 9;
        s.previousXrp = 'F' * 64;
        await expectLater(plan(), bad);
        s.previousXrp = xid;
        expect((await plan()).nonce, 9);
        hold(Asset.xrp, 'B' * 64, 8, 2999976);
        await expectLater(plan(), bad);
        queue.clear();
        s.openSequence = s.sequence = 0xffffffff;
        await expectLater(plan(), bad);
      },
    );

    test(
      'XRP accepts only an acknowledged matching queued ID as pending',
      () async {
        for (final (accepted, queued, hash) in [
          (false, true, xid),
          (true, false, xid),
          (true, true, 'B' * 64),
          (true, true, xid),
        ]) {
          s.responses['submit'] = {
            'status': 'success',
            'engine_result': 'terQUEUED',
            'accepted': accepted,
            'queued': queued,
            'tx_json': {'hash': hash},
          };
          final fresh = NativeRpc(post: s.post);
          final response = fresh.broadcast(
            Asset.xrp,
            NativeWire(xid, 'FF', asset: Asset.xrp),
          );
          if (accepted && queued && hash == xid) {
            await response;
          } else {
            await expectLater(response, bad);
          }
          expect(s.params['submit']!.single, {
            'tx_blob': 'FF',
            'fail_hard': true,
          });
          fresh.close();
        }
      },
    );
  });

  group('Max and fee selection', () {
    test(
      'ETH and BNB adjust gas price first and round up to whole wei',
      () async {
        s.responses['eth_gasPrice'] = '0xb';
        final funds = BigInt.parse('123456789abcdefabcd', radix: 16);
        for (final asset in [Asset.eth, Asset.bnb]) {
          for (final (level, price) in [
            (NativeFee.standard, 11),
            (NativeFee.boosted, 14),
            (NativeFee.priority, 17),
          ]) {
            final quote = await rpc.quote(asset, evm, level: level);
            expect(quote.exact, isTrue);
            expect(quote.level, level);
            expect(quote.fee, BigInt.from(price * 21000));
            expect(quote.maximum, funds - quote.fee);
            final p = await rpc.prepare(
              asset,
              evm,
              evmTo,
              quote.maximum,
              level: level,
            );
            expect(p.level, level);
            expect(p.balanceBefore, funds);
            expect(p.gasPrice, BigInt.from(price));
            expect(p.fee, quote.fee);
            await rpc.recheck(p);
            await expectLater(
              rpc.prepare(
                asset,
                evm,
                evmTo,
                quote.maximum + BigInt.one,
                level: level,
              ),
              bad,
            );
          }
        }
      },
    );

    test(
      'Max uses a fresh balance, saturates at zero and respects fee caps',
      () async {
        final quote = await rpc.quote(Asset.eth, evm);
        expect(quote.maximum, greaterThan(BigInt.zero));
        s.responses['eth_getBalance'] = '0x1';
        expect((await rpc.quote(Asset.eth, evm)).maximum, BigInt.zero);
        expect(s.calls.where((m) => m == 'eth_getBalance'), hasLength(2));
        for (final asset in [Asset.bnb, Asset.eth, Asset.usdt]) {
          final price = asset == Asset.bnb ? 10000000000 : 300000000000;
          s.responses['eth_gasPrice'] = '0x${price.toRadixString(16)}';
          await expectLater(
            rpc.quote(asset, evm, level: NativeFee.boosted),
            bad,
          );
          await expectLater(
            rpc.prepare(asset, evm, evmTo, million, level: NativeFee.priority),
            bad,
          );
        }
        expect(s.calls, isNot(contains('eth_sendRawTransaction')));
      },
    );

    test(
      'USDT keeps the entire token balance while charging ETH at the selected price',
      () async {
        const level = NativeFee.priority;
        final preview = await rpc.quote(Asset.usdt, evm, level: level);
        expect(preview.maximum, million);
        expect(preview.exact, isFalse);
        expect(preview.fee, BigInt.from(150000 * 1500000000));
        expect(s.calls, isNot(contains('eth_estimateGas')));
        final exact = await rpc.quote(Asset.usdt, evm, to: evmTo, level: level);
        expect(exact.maximum, million);
        expect(exact.exact, isTrue);
        expect(exact.fee, BigInt.from(60002 * 1500000000));
        expect(s.ethCalls.last['data'], millionCall);
        final p = await rpc.prepare(
          Asset.usdt,
          evm,
          evmTo,
          exact.maximum,
          level: level,
        );
        expect(p.fee, exact.fee);
        expect(p.gasPrice, BigInt.from(1500000000));
        expect(p.balanceBefore, million);
        expect(
          p.feeBalanceBefore,
          BigInt.parse('123456789abcdefabcd', radix: 16),
        );
        await rpc.recheck(p);
        final amount = BigInt.from(234567);
        await rpc.quote(
          Asset.usdt,
          evm,
          to: evmTo,
          amount: amount,
          level: level,
        );
        expect(s.ethCalls.last['data'], usdtCall(evmTo, amount));
      },
    );

    test('USDT quote never deducts tokens to cover missing ETH', () async {
      s.responses['eth_getBalance'] = '0x0';
      final quote = await rpc.quote(
        Asset.usdt,
        evm,
        to: evmTo,
        amount: million,
      );
      expect(quote.maximum, million);
      await expectLater(
        rpc.prepare(Asset.usdt, evm, evmTo, quote.maximum),
        bad,
      );
      s.responses['0x70a08231'] = word('0');
      final empty = await rpc.quote(Asset.usdt, evm, to: evmTo);
      expect(empty.maximum, BigInt.zero);
      expect(empty.exact, isFalse);
      expect(empty.fee, greaterThan(BigInt.zero));
    });

    test(
      'XRP leaves base and owner reserves plus the selected rounded fee',
      () async {
        s.responses['fee'] = {
          'status': 'success',
          'drops': {
            'base_fee': '10',
            'open_ledger_fee': '11',
            'minimum_fee': '10',
          },
        };
        for (final (level, drops) in [
          (NativeFee.standard, 11),
          (NativeFee.boosted, 14),
          (NativeFee.priority, 17),
        ]) {
          final q = await rpc.quote(Asset.xrp, xrp, level: level);
          expect(q.reserve, BigInt.from(1400000));
          expect(q.fee, BigInt.from(drops));
          expect(q.maximum, BigInt.from(3600000 - drops));
          final p = await rpc.prepare(
            Asset.xrp,
            xrp,
            xrpTo,
            q.maximum,
            tag: 0,
            level: level,
          );
          expect(p.balanceBefore, BigInt.from(5000000));
          expect(p.tag, 0);
          expect(p.level, level);
          expect(p.fee, q.fee);
          await rpc.recheck(p);
          await expectLater(
            rpc.prepare(
              Asset.xrp,
              xrp,
              xrpTo,
              q.maximum + BigInt.one,
              level: level,
            ),
            bad,
          );
        }
        s.owners = 3;
        expect((await rpc.quote(Asset.xrp, xrp)).reserve, BigInt.from(1600000));
      },
    );

    test(
      'XRP reports no spendable funds for inactive or reserved accounts',
      () async {
        s.xrpError = 'actNotFound';
        final inactive = await rpc.quote(Asset.xrp, xrp);
        expect(inactive.maximum, BigInt.zero);
        expect(inactive.reserve, million);
        s.xrpError = null;
        s.xrpBalance = 1400000;
        expect((await rpc.quote(Asset.xrp, xrp)).maximum, BigInt.zero);
        s.responses['fee'] = {
          'status': 'success',
          'drops': {
            'base_fee': '10',
            'open_ledger_fee': '8001',
            'minimum_fee': '10',
          },
        };
        await expectLater(
          rpc.quote(Asset.xrp, xrp, level: NativeFee.boosted),
          bad,
        );
      },
    );

    test(
      'SOL queries actual messages including tips and supports a full drain',
      () async {
        s.responses['getBalance'] = {'value': 10000000};
        final encodings = <Object?>{};
        for (final level in NativeFee.values) {
          final lamports = 5000 + level.solTip;
          s.responses['getFeeForMessage'] = {'value': lamports};
          final preview = await rpc.quote(Asset.sol, sol, level: level);
          expect(preview.maximum, BigInt.from(10000000 - lamports));
          expect(preview.fee, BigInt.from(lamports));
          expect(preview.exact, isFalse);
          final q = await rpc.quote(
            Asset.sol,
            sol,
            to: solTo,
            amount: preview.maximum,
            level: level,
          );
          expect(q.exact, isTrue);
          final message = s.params['getFeeForMessage']!.first;
          encodings.add(message);
          final p = await rpc.prepare(
            Asset.sol,
            sol,
            solTo,
            q.maximum,
            level: level,
          );
          expect(p.level, level);
          expect(p.fee, preview.fee);
          expect(p.balanceBefore, BigInt.from(10000000));
          expect(message, base64Encode(solanaMessage(p)));
          await rpc.recheck(p);
        }
        expect(encodings, hasLength(3));
        expect(s.calls, isNot(contains('sendTransaction')));
      },
    );

    test(
      'SOL rejects omitted or doubled tips and expired blockhash estimates',
      () async {
        const level = NativeFee.boosted;
        for (final fee in [null, 5000, 7500]) {
          s.responses['getFeeForMessage'] = {'value': fee};
          await expectLater(rpc.quote(Asset.sol, solTo, level: level), bad);
          await expectLater(
            rpc.prepare(Asset.sol, sol, solTo, million, level: level),
            bad,
          );
        }
        s.responses['getFeeForMessage'] = {'value': 6250};
        final p = await rpc.prepare(
          Asset.sol,
          sol,
          solTo,
          million,
          level: level,
        );
        s.responses['getFeeForMessage'] = {'value': 5000};
        await expectLater(rpc.recheck(p), bad);
      },
    );

    test(
      'recheck catches a changed asset or fee balance even with plenty left',
      () async {
        for (final a in [Asset.eth, Asset.bnb, Asset.usdt]) {
          final p = await rpc.prepare(a, evm, evmTo, million);
          s.responses['eth_getBalance'] = '0x123456789abcdefabce';
          await expectLater(rpc.recheck(p), bad);
          s.responses.clear();
          if (a == Asset.usdt) {
            s.responses['0x70a08231'] = word('f4241');
            await expectLater(rpc.recheck(p), bad);
            s.responses.clear();
          }
        }
        final solPlan = await rpc.prepare(Asset.sol, sol, solTo, million);
        s.responses['getMultipleAccounts'] = {
          'value': [s.system(10000001), null],
        };
        await expectLater(rpc.recheck(solPlan), bad);
        final xrpPlan = await rpc.prepare(Asset.xrp, xrp, xrpTo, million);
        s.xrpBalance++;
        await expectLater(rpc.recheck(xrpPlan), bad);
      },
    );

    test(
      'fee quotes stop before any account lookup on a wrong chain',
      () async {
        s.wrongChain = true;
        for (final entry in {
          Asset.eth: evm,
          Asset.bnb: evm,
          Asset.usdt: evm,
          Asset.xrp: xrp,
          Asset.sol: sol,
        }.entries) {
          await expectLater(rpc.quote(entry.key, entry.value), bad);
        }
        expect(s.calls, [
          'eth_chainId',
          'eth_chainId',
          'eth_chainId',
          'server_info',
          'getGenesisHash',
        ]);
      },
    );
  });

  group('Ethereum USDT', () {
    const usdt = Asset.usdt;
    Future<NativePlan> plan() => rpc.prepare(usdt, evm, evmTo, million);

    test(
      'reads exact six-decimal ABI values only from the pinned contract',
      () async {
        s.responses['0x70a08231'] = word('1000000000000000001');
        final balance = await rpc.balance(usdt, evm);
        expect(balance, BigInt.parse('1000000000000000001', radix: 16));
        expect(usdt.format(million), '1 USDT');
        expect(
          s.urls.every(
            (url) => url.origin == 'https://ethereum-rpc.publicnode.com',
          ),
          isTrue,
        );
        expect(s.calls, ['eth_chainId', 'eth_call', 'eth_call']);
        expect(s.ethCalls, [
          {'to': pinnedTether, 'data': '0x313ce567'},
          {
            'to': pinnedTether,
            'data':
                '0x70a08231${'0' * 24}f9297b542bdb5da50c364f9ae4cbe1f3933ba40f',
          },
        ]);
        s.responses['0x70a08231'] = word('0');
        expect(await rpc.balance(usdt, evm), BigInt.zero);
      },
    );

    test(
      'rejects wrong contract units, empty, short and oversized words',
      () async {
        for (final value in [
          '0x',
          '0x01',
          word('1') + '00',
          '0x${'z' * 64}',
          null,
        ]) {
          s.responses['0x70a08231'] = value;
          await expectLater(rpc.balance(usdt, evm), bad);
        }
        s.responses.clear();
        s.responses['0x313ce567'] = word('12');
        await expectLater(rpc.balance(usdt, evm), bad);
        await expectLater(plan(), bad);
      },
    );

    test(
      'rejects USDT on BSC and cross-asset routing before a write',
      () async {
        final wire = NativeWire(eid, '0xff', asset: usdt);
        for (final wrong in [Asset.eth, Asset.bnb, Asset.sol, Asset.xrp]) {
          await expectLater(
            rpc.broadcast(wrong, wire),
            throwsA(isA<NativeNotSubmitted>()),
          );
        }
        expect(s.calls, isEmpty);
        s.responses['eth_chainId'] = '0x38';
        await expectLater(rpc.balance(usdt, evm), bad);
        await expectLater(plan(), bad);
        await expectLater(
          rpc.broadcast(usdt, wire),
          throwsA(isA<NativeNotSubmitted>()),
        );
        expect(s.calls, everyElement('eth_chainId'));
        s.responses.clear();
        await rpc.broadcast(usdt, wire);
        await expectLater(rpc.broadcast(usdt, wire), bad);
        expect(
          s.calls.where((m) => m == 'eth_sendRawTransaction'),
          hasLength(1),
        );
        expect(s.urls.last.host, 'ethereum-rpc.publicnode.com');
      },
    );

    test(
      'estimates only a zero-ETH ERC-20 transfer with bounded gas',
      () async {
        final p = await plan();
        expect(p.asset, usdt);
        expect(p.amount, million);
        expect(p.gasLimit, 60002);
        expect(p.fee, BigInt.from(60002000000000));
        expect(p.nonce, 1);
        expect(s.params['eth_getCode'], [evmTo, 'latest']);
        expect(s.params['eth_getBalance'], [evm, 'latest']);
        expect(s.ethCalls.last, {
          'to': pinnedTether,
          'from': evm,
          'value': '0x0',
          'data': millionCall,
          'gasPrice': '0x3b9aca00',
        });
        expect(s.params['eth_estimateGas']!.single, s.ethCalls.last);
        await rpc.recheck(p);
        expect(s.calls, isNot(contains('eth_sendRawTransaction')));
      },
    );

    test(
      'accepts legacy empty data and ABI true but rejects false and malformed simulation',
      () async {
        for (final result in ['0x', word('1')]) {
          s.responses['0xa9059cbb'] = result;
          expect((await plan()).amount, million);
        }
        for (final result in [word('0'), word('2'), '0x1', false, null]) {
          s.responses['0xa9059cbb'] = result;
          await expectLater(plan(), bad);
        }
      },
    );

    test(
      'checks the maximum wei charge independently of token units',
      () async {
        final fee = BigInt.from(60002000000000);
        s.responses['eth_getBalance'] = '0x${fee.toRadixString(16)}';
        final p = await plan();
        expect(p.fee, fee);
        s.responses['eth_getBalance'] =
            '0x${(fee - BigInt.one).toRadixString(16)}';
        await expectLater(
          rpc.recheck(p),
          throwsA(
            isA<NativeError>().having(
              (e) => e.message,
              'ETH fee',
              contains('ETH'),
            ),
          ),
        );
        s.responses.remove('eth_getBalance');
        s.responses['0x70a08231'] = word('f423f');
        await expectLater(
          rpc.recheck(p),
          throwsA(
            isA<NativeError>().having(
              (e) => e.message,
              'token balance',
              contains('USDT'),
            ),
          ),
        );
      },
    );

    test(
      'revalidates the nonce, original fee, recipient and gas ceiling',
      () async {
        final p = await plan();
        s.pendingNonce = '0x2';
        await expectLater(rpc.recheck(p), bad);
        s.pendingNonce = '0x1';
        for (final entry in {
          'eth_getCode': '0x6000',
          'eth_gasPrice': '0x3b9aca01',
          'eth_estimateGas': '0xc352',
        }.entries) {
          s.responses[entry.key] = entry.value;
          await expectLater(rpc.recheck(p), bad);
          s.responses.clear();
        }
        for (final gas in [0, 21000, 125001]) {
          s.responses['eth_estimateGas'] = '0x${gas.toRadixString(16)}';
          await expectLater(plan(), bad);
        }
        s.responses['eth_estimateGas'] = '0x1e848';
        expect((await plan()).gasLimit, 150000);
        await expectLater(
          rpc.prepare(usdt, evm, pinnedTether, million),
          throwsFormatException,
        );
      },
    );

    test('cannot reuse a native gas limit or alter the approved fee', () async {
      final p = await plan();
      for (final (asset, limit, fee) in [
        (usdt, null, p.fee),
        (usdt, p.gasLimit, p.fee + BigInt.one),
        (Asset.eth, p.gasLimit, p.fee),
      ]) {
        await expectLater(
          rpc.recheck(
            NativePlan(
              asset: asset,
              from: evm,
              to: evmTo,
              amount: p.amount,
              nonce: p.nonce,
              gasPrice: p.gasPrice,
              gasLimit: limit,
              fee: fee,
            ),
          ),
          bad,
        );
      }
    });

    Map<String, Object?> receipt({bool success = true}) {
      final placement = {'blockNumber': '0x8', 'blockHash': eid};
      final tx = {
        ...placement,
        'from': evm.toLowerCase(),
        'to': pinnedTether.toLowerCase(),
      };
      s.responses['eth_getTransactionByHash'] = {
        ...tx,
        'hash': eid,
        'value': '0x0',
        'chainId': '0x1',
        'input': millionCall,
      };
      final log = <String, Object?>{
        ...placement,
        'removed': false,
        'address': pinnedTether,
        'transactionHash': eid,
        'topics': [transferTopic, topic(evm), topic(evmTo)],
        'data': word('f4240'),
      };
      s.responses['eth_getTransactionReceipt'] = {
        ...tx,
        'transactionHash': eid,
        'status': success ? '0x1' : '0x0',
        'logs': [if (success) log],
      };
      return log;
    }

    test(
      'requires a direct Tether transaction by this wallet on Ethereum',
      () async {
        receipt();
        await expectLater(rpc.status(usdt, eid), bad);
        await expectLater(rpc.status(usdt, eid, sender: evmTo), bad);
        expect(await rpc.status(usdt, eid, sender: evm), NativeStatus.success);
        for (final entry in {
          'from': evmTo,
          'to': evmTo,
          'value': '0x1',
          'chainId': '0x38',
          'input': usdtCall(evmTo, million + BigInt.one),
        }.entries) {
          receipt();
          (s.responses['eth_getTransactionByHash'] as Map)[entry.key] =
              entry.value;
          await expectLater(rpc.status(usdt, eid, sender: evm), bad);
        }
        receipt(success: false);
        expect(await rpc.status(usdt, eid, sender: evm), NativeStatus.failed);
      },
    );

    test('settles only a matching, unremoved Transfer event', () async {
      for (final entry in <String, Object?>{
        'address': evmTo,
        'removed': true,
        'data': word('f423f'),
        'topics': [transferTopic, topic(evmTo), topic(evm)],
        'transactionHash': '0x${'b' * 64}',
      }.entries) {
        receipt()[entry.key] = entry.value;
        await expectLater(rpc.status(usdt, eid, sender: evm), bad);
      }
      receipt();
      (s.responses['eth_getTransactionReceipt'] as Map)['logs'] = [];
      await expectLater(rpc.status(usdt, eid, sender: evm), bad);
      receipt();
      expect(await rpc.status(usdt, eid, sender: evm), NativeStatus.success);
    });
  });

  test(
    'mainnet reads preserve exact atomic units and fixed HTTPS destinations',
    () async {
      for (final asset in [Asset.eth, Asset.bnb]) {
        expect(
          await rpc.balance(asset, evm),
          BigInt.parse('123456789abcdefabcd', radix: 16),
        );
      }
      expect(await rpc.balance(Asset.sol, sol), BigInt.from(987654321));
      expect(await rpc.balance(Asset.xrp, xrp), BigInt.from(5000000));
      expect(s.urls.map((e) => e.origin).toSet(), {
        'https://ethereum-rpc.publicnode.com',
        'https://bsc-dataseed.bnbchain.org',
        'https://api.mainnet-beta.solana.com',
        'https://s1.ripple.com:51234',
      });
      expect(s.params['getBalance']!.last, {'commitment': 'finalized'});
      expect(s.params['account_info']!.single, {
        'account': xrp,
        'ledger_index': 1000,
      });
    },
  );

  test(
    'wrong chain stops every provider before disclosing an address or sending',
    () async {
      s.wrongChain = true;
      for (final entry in {
        Asset.eth: evm,
        Asset.bnb: evm,
        Asset.sol: sol,
        Asset.xrp: xrp,
      }.entries) {
        await expectLater(rpc.balance(entry.key, entry.value), bad);
      }
      await expectLater(
        rpc.broadcast(Asset.bnb, NativeWire(eid, '0xff', asset: Asset.bnb)),
        throwsA(isA<NativeNotSubmitted>()),
      );
      expect(s.calls, [
        'eth_chainId',
        'eth_chainId',
        'getGenesisHash',
        'server_info',
        'eth_chainId',
      ]);
    },
  );

  test(
    'bad IDs, ambiguous balances and unknown XRP errors never imply zero',
    () async {
      final badReply = NativeRpc(
        post: (_, body) async => {'id': -1, 'jsonrpc': '2.0', 'result': '0x1'},
      );
      await expectLater(badReply.balance(Asset.eth, evm), bad);
      badReply.close();
      s.responses['eth_getBalance'] = '0x00';
      await expectLater(rpc.balance(Asset.eth, evm), bad);
      s.responses['getBalance'] = {'value': 3.0};
      await expectLater(rpc.balance(Asset.sol, sol), bad);
      s.xrpError = 'lgrNotFound';
      await expectLater(rpc.balance(Asset.xrp, xrp), bad);
      s.xrpError = 'actNotFound';
      expect(await rpc.balance(Asset.xrp, xrp), BigInt.zero);
    },
  );

  test(
    'wrong address, zero, self, tag overflow, wrong chain tag fail locally',
    () async {
      await expectLater(
        rpc.prepare(Asset.eth, evm, xrp, million),
        throwsFormatException,
      );
      await expectLater(rpc.prepare(Asset.sol, sol, solTo, BigInt.zero), bad);
      await expectLater(
        rpc.prepare(Asset.bnb, evm, evm.toLowerCase(), million),
        bad,
      );
      await expectLater(
        rpc.prepare(Asset.xrp, xrp, xrpTo, million, tag: 0x100000000),
        bad,
      );
      await expectLater(
        rpc.prepare(Asset.eth, evm, evmTo, million, tag: 10),
        bad,
      );
      expect(s.calls, isEmpty);
    },
  );

  test(
    'ETH and BNB bind 21k gas to the same nonce, amount and price',
    () async {
      for (final asset in [Asset.eth, Asset.bnb]) {
        final plan = await rpc.prepare(
          asset,
          evm,
          evmTo.toLowerCase(),
          million,
        );
        expect(plan.to, evmTo);
        expect(plan.nonce, 1);
        expect(plan.fee, BigInt.from(21000000000000));
        expect(s.params['eth_estimateGas']!.single, {
          'from': evm,
          'to': evmTo,
          'value': '0xf4240',
          'gasPrice': '0x3b9aca00',
          'gas': '0x5208',
        });
        await rpc.recheck(plan);
        s.responses['eth_gasPrice'] = '0x3b9aca01';
        await expectLater(rpc.recheck(plan), bad);
        s.responses.clear();
        s.pendingNonce = '0x2';
        await expectLater(rpc.recheck(plan), bad);
        s.pendingNonce = '0x1';
      }
    },
  );

  test(
    'EVM blocks contracts, oversized fees, gas changes and overdrafts',
    () async {
      for (final entry in {
        'eth_getCode': '0xff',
        'eth_estimateGas': '0x5209',
        'eth_gasPrice': '0x10000000000',
        'eth_getBalance': '0x1',
      }.entries) {
        s.responses[entry.key] = entry.value;
        await expectLater(rpc.prepare(Asset.eth, evm, evmTo, million), bad);
        s.responses.clear();
      }
      expect(s.calls, isNot(contains('eth_sendRawTransaction')));
    },
  );

  test(
    'SOL checks the exact unsigned message, fee and blockhash lifetime',
    () async {
      final plan = await rpc.prepare(Asset.sol, sol, solTo, million);
      expect(plan.fee, BigInt.from(5000));
      expect(plan.lastValidHeight, 150);
      expect(
        s.params['getFeeForMessage']!.first,
        base64Encode(solanaMessage(plan)),
      );
      await rpc.recheck(plan);
      expect(s.calls.where((e) => e == 'getLatestBlockhash'), hasLength(1));
      s.responses['getBlockHeight'] = 149;
      await expectLater(rpc.recheck(plan), bad);
      s.responses.remove('getBlockHeight');
      s.responses['getFeeForMessage'] = {'value': null};
      await expectLater(rpc.recheck(plan), bad);
      s.responses['getFeeForMessage'] = {'value': 5001};
      await expectLater(rpc.recheck(plan), bad);
    },
  );

  test(
    'SOL respects both rent thresholds and excludes program destinations',
    () async {
      Future<NativePlan> plan(int amount) =>
          rpc.prepare(Asset.sol, sol, solTo, BigInt.from(amount));
      await expectLater(plan(800000), bad);
      await expectLater(plan(9500000), bad);
      expect((await plan(9995000)).amount, BigInt.from(9995000));
      s.responses['getMultipleAccounts'] = {
        'value': [
          s.system(10000000),
          {...s.system(200), 'owner': 'TokenProgram'},
        ],
      };
      await expectLater(plan(1000000), bad);
    },
  );

  test(
    'XRP ties accounts to validated ledger, enforces tag and expiry',
    () async {
      s.flags = 0x20000;
      await expectLater(rpc.prepare(Asset.xrp, xrp, xrpTo, million), bad);
      final plan = await rpc.prepare(Asset.xrp, xrp, xrpTo, million, tag: 0);
      expect(plan.tag, 0);
      expect(plan.nonce, 8);
      expect(plan.fee, BigInt.from(12));
      expect(plan.lastLedger, 1020);
      s.height = 1005;
      await rpc.recheck(plan);
      s.height = 1019;
      await expectLater(rpc.recheck(plan), bad);
    },
  );

  test(
    'XRP enforces source owner reserve, activation minimum and fee limits',
    () async {
      Future<NativePlan> plan(int amount) =>
          rpc.prepare(Asset.xrp, xrp, xrpTo, BigInt.from(amount));
      s.noTarget = true;
      await expectLater(plan(999999), bad);
      await expectLater(plan(3599989), bad);
      expect((await plan(3599988)).amount, BigInt.from(3599988));
      s.responses['fee'] = {
        'status': 'success',
        'drops': {
          'minimum_fee': '10',
          'base_fee': '10',
          'open_ledger_fee': '10001',
        },
      };
      await expectLater(plan(1000000), bad);
    },
  );

  test(
    'submission calls are single-shot and require a matching ID on each chain',
    () async {
      for (final (asset, method, wire) in [
        (
          Asset.eth,
          'eth_sendRawTransaction',
          NativeWire(eid, '0xff', asset: Asset.eth),
        ),
        (
          Asset.sol,
          'sendTransaction',
          NativeWire(sid, 'AQ==', asset: Asset.sol),
        ),
        (Asset.xrp, 'submit', NativeWire(xid, 'FF', asset: Asset.xrp)),
      ]) {
        s.responses[method] = asset == Asset.xrp
            ? {
                'status': 'success',
                'engine_result': 'tesSUCCESS',
                'tx_json': {'hash': 'B' * 64},
              }
            : 'incorrect';
        await expectLater(rpc.broadcast(asset, wire), bad);
        await expectLater(rpc.broadcast(asset, wire), bad);
        expect(s.calls.where((x) => x == method), hasLength(1));
        s.responses.clear();
        final fresh = NativeRpc(post: s.post);
        await fresh.broadcast(asset, wire);
        fresh.close();
      }
      expect(s.params['submit']!.single, {'tx_blob': 'FF', 'fail_hard': true});
      expect(s.params['sendTransaction']!.last, {
        'encoding': 'base64',
        'skipPreflight': false,
        'preflightCommitment': 'finalized',
        'maxRetries': 0,
      });
    },
  );

  test(
    'EVM settlement requires the exact transaction on a finalized canonical block',
    () async {
      expect(await rpc.status(Asset.eth, eid), NativeStatus.success);
      s.responses['eth_getBlockByNumber'] = {'number': '0x7'};
      expect(await rpc.status(Asset.bnb, eid), NativeStatus.pending);
      s.responses['eth_getBlockByNumber'] = {
        'number': '0x8',
        'hash': eid,
        'transactions': [],
      };
      await expectLater(rpc.status(Asset.eth, eid), bad);
      s.responses['eth_getTransactionReceipt'] = null;
      expect(await rpc.status(Asset.eth, eid), NativeStatus.unknown);
    },
  );

  test(
    'SOL and XRP never settle ambiguous or unvalidated transaction responses',
    () async {
      for (final (phase, err, expected) in [
        ('confirmed', null, NativeStatus.pending),
        ('finalized', null, NativeStatus.success),
        ('finalized', 'InstructionError', NativeStatus.failed),
      ]) {
        s.responses['getSignatureStatuses'] = {
          'value': [
            {'slot': 103, 'err': err, 'confirmationStatus': phase},
          ],
        };
        expect(await rpc.status(Asset.sol, sid), expected);
        s.responses['tx'] = {
          'status': 'success',
          'hash': xid,
          'ledger_index': 109258561,
          'validated': phase == 'finalized',
          'meta': {
            'TransactionResult': err == null ? 'tesSUCCESS' : 'tecNO_DST',
          },
        };
        expect(await rpc.status(Asset.xrp, xid), expected);
      }
      s.responses['getSignatureStatuses'] = {
        'value': [
          {'slot': 103, 'err': false, 'confirmationStatus': 'finalized'},
        ],
      };
      await expectLater(rpc.status(Asset.sol, sid), bad);
      s.responses['tx'] = {
        'status': 'success',
        'hash': xid,
        'validated': true,
        'meta': {'TransactionResult': 'tesSUCCESS'},
      };
      await expectLater(rpc.status(Asset.xrp, xid), bad);
      s.responses['tx'] = {'status': 'error', 'error': 'txnNotFound'};
      expect(await rpc.status(Asset.xrp, xid), NativeStatus.unknown);
      s.responses['getSignatureStatuses'] = {
        'value': [null],
      };
      expect(await rpc.status(Asset.sol, sid), NativeStatus.unknown);
    },
  );

  test(
    'session closure during identity check prevents any further requests',
    () async {
      final gate = Completer<Object?>();
      final methods = <Object?>[];
      final active = NativeRpc(
        post: (_, body) {
          methods.add(body['method']);
          return gate.future;
        },
      );
      final future = active.broadcast(
        Asset.bnb,
        NativeWire(eid, '0xff', asset: Asset.bnb),
      );
      active.close();
      gate.complete({'id': 1, 'jsonrpc': '2.0', 'result': '0x38'});
      await expectLater(future, throwsA(isA<NativeNotSubmitted>()));
      await expectLater(active.balance(Asset.bnb, evm), bad);
      expect(methods, ['eth_chainId']);
    },
  );
}
