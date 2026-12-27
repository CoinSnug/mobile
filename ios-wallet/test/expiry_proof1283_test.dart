// Synthetic read-only fixtures. No account is contacted or payment created.
import 'dart:async';
import 'package:flutter/services.dart';
import 'package:coinsnug_btc/native_session.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'native_rpc_test.dart' show sol, solTo, xrp, xrpTo, sid, xid, blockhash;

typedef _Doc = Map<String, Object?>;
const _spl = TokenSpec(
  network: Asset.sol,
  address: 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v',
  symbol: 'USD',
  decimals: 6,
);
const _issued = TokenSpec(
  network: Asset.xrp,
  address: 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q',
  symbol: 'USD',
  currency: 'USD',
  decimals: 96,
);

NativeReservation _hold(
  Asset a, {
  bool legacy = false,
  String? id,
  int? sequence,
  String hash = blockhash,
  TokenSpec? token,
  bool trust = false,
}) => NativeReservation(
  asset: a,
  id: id ?? (a == Asset.sol ? sid : xid),
  cap: trust ? null : BigInt.zero,
  gasCap: token == null ? null : BigInt.one,
  amount: BigInt.from(1000000),
  fee: BigInt.from(a == Asset.sol ? 5000 : 12),
  nonce: sequence ?? (a == Asset.xrp ? 12 : null),
  lastValidHeight: a == Asset.sol && !legacy ? 4000 : null,
  blockhash: a == Asset.sol && !legacy ? hash : null,
  lastLedger: a == Asset.xrp && !legacy ? 1020 : null,
  time: 1, // Age can never be used as a substitute for a chain check.
  to: trust ? _issued.address : (a == Asset.xrp ? xrpTo : solTo),
  token: token,
  trustSet: trust,
);

final class _Fixture {
  late final rpc = NativeRpc(post: post);
  final calls = <(String, String, List)>[];
  void Function(String method, _Doc envelope)? alter;
  bool offline = false;
  Future<Object?> post(Uri url, _Doc body) async {
    final name = body['method'] as String;
    final params = body['params'] as List;
    final other = {
      'xrplcluster.com',
      'solana-rpc.publicnode.com',
    }.contains(url.host);
    calls.add((url.toString(), name, params));
    if (offline && other) throw const FormatException('RPC unavailable');
    final response = <String, Object?>{
      if (body.containsKey('id')) ...{'jsonrpc': '2.0', 'id': body['id']},
      'result': switch (name) {
        'getGenesisHash' => '5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d',
        'getBalance' => {
          'context': {'slot': 10000},
          'value': 8800000,
        },
        'getBlockHeight' => 4001,
        'isBlockhashValid' => {
          'context': {'slot': 10000},
          'value': false,
        },
        'getSignatureStatuses' => {
          'context': {'slot': 10001},
          'value': [null],
        },
        'getTransaction' => null,
        'server_info' => {
          'status': 'success',
          'info': {
            'network_id': 0,
            'validated_ledger': {'age': 1, 'seq': 1021, 'hash': 'B' * 64},
          },
        },
        'tx' => {
          'status': 'error',
          'error': 'txnNotFound',
          'searched_all': true,
          'request': <String, Object?>{...(params.single as _Doc)},
        },
        'account_info' => {
          'status': 'success',
          'validated': true,
          'ledger_index': 1021,
          'ledger_hash': 'B' * 64,
          'account_data': {
            'LedgerEntryType': 'AccountRoot',
            'Account': xrp,
            'Sequence': 12,
            'Balance': '8800000',
          },
        },
        _ => throw StateError('Unexpected RPC'),
      },
    };
    if (other) alter?.call(name, response);
    return response;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final coin in [Asset.sol, Asset.xrp]) {
    test(
      'Restored ${coin.symbol} releases after proof only, with actual refreshed balance',
      () async {
        final channel = MethodChannel('test.expired.${coin.symbol}');
        final bus =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final store = <String, String>{};
        var writes = 0;
        bus.setMockMethodCallHandler(channel, (c) async {
          if (c.method == 'readNativeHolds') return Map.of(store);
          if (c.method == 'readTokens') return [];
          if (c.method != 'replaceNativeHold') throw StateError(c.method);
          final args = (c.arguments as List).cast<String>();
          if (args[0] != 'owner' ||
              args[1] != coin.symbol ||
              args[2] != (store[coin.symbol] ?? ''))
            return false;
          if (args[3].isEmpty) {
            store.remove(args[1]);
          } else {
            store[args[1]] = args[3];
          }
          writes++;
          return true;
        });
        addTearDown(() => bus.setMockMethodCallHandler(channel, null));
        final sender = coin == Asset.sol ? sol : xrp;
        Future<NativeSession> open(_Fixture net) async {
          final s = NativeSession(
            'owner',
            {coin: sender},
            channel,
            () => net.rpc,
            () {},
          );
          await s.restore();
          s.online();
          await s.refresh();
          return s;
        }

        final first = await open(_Fixture());
        final row = _hold(coin);
        await first.reserve(
          NativePlan(
            asset: coin,
            from: sender,
            to: row.to!,
            nonce: row.nonce,
            amount: row.amount!,
            fee: row.fee!,
            balanceBefore: row.amount! + row.fee!,
            lastLedger: row.lastLedger,
            blockhash: row.blockhash,
            lastValidHeight: row.lastValidHeight,
          ),
          row.id,
        );
        first.finishAttempt(coin);
        expect(first.balance(coin), BigInt.zero);
        first.close();
        final net = _Fixture()..offline = true;
        final reopened = await open(net);
        addTearDown(reopened.close);
        final pending = reopened.pending.single;
        expect(pending.blockhash, row.blockhash);
        expect(pending.lastLedger, row.lastLedger);
        expect(pending.lastValidHeight, row.lastValidHeight);
        await expectLater(
          reopened.reviewRecovery(pending),
          throwsA(isA<NativeError>()),
        );
        expect(store, isNotEmpty);
        expect(reopened.balance(coin), BigInt.zero);
        expect(writes, 1);
        net.offline = false;
        expect(await reopened.reviewRecovery(pending), isNull);
        expect(writes, 2);
        expect(store, isEmpty);
        expect(reopened.releaseFor(coin, row.id), HoldRelease.expired);
        expect(reopened.balance(coin), BigInt.from(8800000));
        expect(
          net.calls.where((c) => ['submit', 'sendTransaction'].contains(c.$2)),
          isEmpty,
        );
      },
    );
  }

  test(
    'SOL and SPL require both finalized blockhash and signature checks',
    () async {
      for (final token in [null, _spl]) {
        final f = _Fixture();
        expect(
          await f.rpc.verifyExpiry(_hold(Asset.sol, token: token), sol),
          isTrue,
        );
        final seen = f.calls.map((c) => c.$1).toSet();
        expect(seen, {
          'https://api.mainnet-beta.solana.com/',
          'https://solana-rpc.publicnode.com/',
        });
        for (final host in seen) {
          final reads = f.calls.where((c) => c.$1 == host);
          expect(reads.map((c) => c.$2), [
            'getGenesisHash',
            'getBlockHeight',
            'isBlockhashValid',
            'getSignatureStatuses',
            'getTransaction',
          ]);
          expect(reads.elementAt(1).$3, [
            {'commitment': 'finalized'},
          ]);
          expect(reads.elementAt(2).$3, [
            blockhash,
            {'commitment': 'finalized'},
          ]);
          expect(reads.elementAt(3).$3, [
            [sid],
            {'searchTransactionHistory': true, 'minContextSlot': 10000},
          ]);
          expect(reads.last.$3.first, sid);
          expect(reads.last.$3.last['commitment'], 'finalized');
        }
        expect(f.calls.toString(), isNot(contains(sol)));
      }
    },
  );

  test(
    'SOL height boundary, wrong network, differing heads or valid blockhash block release',
    () async {
      for (final change in <(String, Object?)>[
        ('getBlockHeight', 4000),
        ('getBlockHeight', 3999),
        ('getBlockHeight', 4400),
        ('getBlockHeight', '4001'),
        ('getGenesisHash', 'devnet'),
        (
          'isBlockhashValid',
          {
            'context': {'slot': 10000},
            'value': true,
          },
        ),
        (
          'isBlockhashValid',
          {
            'context': {'slot': 5},
            'value': false,
          },
        ),
        ('isBlockhashValid', {'value': false}),
      ]) {
        final f = _Fixture()
          ..alter = (method, doc) {
            if (method == change.$1) doc['result'] = change.$2;
          };
        expect(
          await f.rpc.verifyExpiry(_hold(Asset.sol), sol),
          isFalse,
          reason: change.toString(),
        );
      }
    },
  );

  test('SOL history must be current, exact and unanimously empty', () async {
    for (final change in <(String, Object?)>[
      (
        'getSignatureStatuses',
        {
          'context': {'slot': 9999},
          'value': [null],
        },
      ),
      (
        'getSignatureStatuses',
        {
          'context': {'slot': 10001},
          'value': [],
        },
      ),
      (
        'getSignatureStatuses',
        {
          'context': {'slot': 10001},
          'value': [null, null],
        },
      ),
      for (final status in ['processed', 'confirmed', 'finalized'])
        (
          'getSignatureStatuses',
          {
            'context': {'slot': 10001},
            'value': [
              {'confirmationStatus': status},
            ],
          },
        ),
      ('getTransaction', {'slot': 3998}),
    ]) {
      final f = _Fixture()
        ..alter = (method, doc) {
          if (method == change.$1) doc['result'] = change.$2;
        };
      expect(
        await f.rpc.verifyExpiry(_hold(Asset.sol, token: _spl), sol),
        isFalse,
      );
    }
  });

  test(
    'SOL null result differs from a missing result or JSON-RPC error',
    () async {
      for (final mutation in <void Function(_Doc)>[
        (doc) => doc.remove('result'),
        (doc) => doc['id'] = -1,
        (doc) => doc['error'] = {'code': -32000},
      ]) {
        final f = _Fixture()
          ..alter = (method, doc) {
            if (method == 'getTransaction') mutation(doc);
          };
        expect(await f.rpc.verifyExpiry(_hold(Asset.sol), sol), isFalse);
      }
    },
  );

  test(
    'XRP native, issued and trust lines scan every permitted ledger on two clusters',
    () async {
      for (final row in [
        _hold(Asset.xrp),
        _hold(Asset.xrp, token: _issued),
        _hold(Asset.xrp, token: _issued, trust: true),
      ]) {
        final f = _Fixture();
        expect(await f.rpc.verifyExpiry(row, xrp), isTrue);
        final seen = f.calls.map((c) => c.$1).toSet();
        expect(seen, {
          'https://s2.ripple.com:51234/',
          'https://xrplcluster.com/',
        });
        for (final host in seen) {
          final reads = f.calls.where((c) => c.$1 == host);
          expect(reads.map((c) => c.$2), ['server_info', 'tx', 'account_info']);
          expect(reads.elementAt(1).$3.single, {
            'transaction': xid,
            'binary': false,
            'min_ledger': 1000,
            'max_ledger': 1020,
          });
          expect(reads.last.$3.single, {'account': xrp, 'ledger_index': 1021});
        }
      }
    },
  );

  test(
    'XRP must have two recent validated mainnet views beyond LastLedgerSequence',
    () async {
      for (final change in <_Doc>[
        {'seq': 1020},
        {'seq': 1026},
        {'age': 31},
        {'hash': 'C' * 64},
        {'hash': 'bad'},
        {'network_id': 1},
      ]) {
        final f = _Fixture()
          ..alter = (method, doc) {
            if (method != 'server_info') return;
            final info = (doc['result'] as _Doc)['info'] as _Doc;
            if (change.containsKey('network_id')) {
              info.addAll(change);
            } else {
              (info['validated_ledger'] as _Doc).addAll(change);
            }
          };
        expect(await f.rpc.verifyExpiry(_hold(Asset.xrp), xrp), isFalse);
        expect(f.calls.where((c) => c.$2 != 'server_info'), isEmpty);
      }
    },
  );

  test(
    'XRP incomplete search, wrong request range, or a found transaction cannot release',
    () async {
      for (final change in <_Doc>[
        {'searched_all': false},
        {'error': 'notReady'},
        {'status': 'success'},
        {'validated': true},
        {
          'request': {
            'transaction': xid,
            'min_ledger': 1001,
            'max_ledger': 1020,
          },
        },
        {
          'request': {
            'transaction': 'D' * 64,
            'min_ledger': 1000,
            'max_ledger': 1020,
          },
        },
      ]) {
        final f = _Fixture()
          ..alter = (method, doc) {
            if (method == 'tx') (doc['result'] as _Doc).addAll(change);
          };
        expect(await f.rpc.verifyExpiry(_hold(Asset.xrp), xrp), isFalse);
      }
    },
  );

  test(
    'XRP bind the validated source and do not release used or disputed sequence',
    () async {
      for (final change in <_Doc>[
        {'Sequence': 11},
        {'Sequence': 13},
        {'Balance': '7900000'},
        {'Account': xrpTo},
        {'validated': false},
        {'ledger_index': 1019},
        {'ledger_hash': 'E' * 64},
      ]) {
        final f = _Fixture()
          ..alter = (method, doc) {
            if (method != 'account_info') return;
            final result = doc['result'] as _Doc;
            final account = result['account_data'] as _Doc;
            if (account.containsKey(change.keys.first)) {
              account.addAll(change);
            } else {
              result.addAll(change);
            }
          };
        expect(await f.rpc.verifyExpiry(_hold(Asset.xrp), xrp), isFalse);
      }
      expect(
        await _Fixture().rpc.verifyExpiry(_hold(Asset.xrp, sequence: 11), xrp),
        isFalse,
      );
    },
  );

  test(
    'Missing expiry, invalid metadata, malformed sender and unsupported networks cannot start',
    () async {
      final f = _Fixture();
      for (final row in [
        _hold(Asset.sol, legacy: true),
        _hold(Asset.xrp, legacy: true),
        _hold(Asset.sol, hash: '1' * 32),
        _hold(Asset.sol, sequence: 7),
        _hold(Asset.xrp, id: 'A'),
        _hold(Asset.xrp, token: _spl),
        _hold(Asset.btc),
        _hold(Asset.eth),
        _hold(Asset.bnb),
        _hold(Asset.usdt),
      ]) {
        expect(
          await f.rpc.verifyExpiry(row, row.asset == Asset.sol ? sol : xrp),
          isFalse,
        );
      }
      expect(await f.rpc.verifyExpiry(_hold(Asset.xrp), sol), isFalse);
      expect(f.calls, isEmpty);
    },
  );

  test(
    'One unavailable provider or a closed session never establishes expiry',
    () async {
      for (final a in [Asset.sol, Asset.xrp]) {
        final f = _Fixture()..offline = true;
        final address = a == Asset.sol ? sol : xrp;
        expect(await f.rpc.verifyExpiry(_hold(a), address), isFalse);
        f.offline = false;
        final pending = f.rpc.verifyExpiry(_hold(a), address);
        f.rpc.close();
        expect(await pending, isFalse);
      }
    },
  );

  testWidgets('Timeout ends the check without any late follow-up reads', (
    tester,
  ) async {
    final lateReply = Completer<Object?>();
    var calls = 0;
    final rpc = NativeRpc(
      post: (url, body) {
        calls++;
        return lateReply.future;
      },
    );
    final pending = rpc.verifyExpiry(_hold(Asset.xrp), xrp);
    await tester.pump(const Duration(seconds: 9));
    expect(await pending, isFalse);
    lateReply.complete({
      'result': {'status': 'success'},
    });
    await tester.pump();
    expect(calls, 2);
  });
}
