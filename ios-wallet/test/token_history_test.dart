// All requests are intercepted. Public identifiers stand in for a wallet.
import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Map = Map<String, dynamic>;
const _wallet = '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F';
const _contract = '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
const _peer = '0x3333333333333333333333333333333333333333';
const _sol = '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w';
const _account = 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5';
const _mint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _spl = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const _modern = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const _issuer = 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q';
const _xrp = 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu';
const _other = 'r4iScnjwgVG339mrat1sFW5ghYUa5yRoJL';
const _genesis = '5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d';
const _transfer =
    '0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef';
const _stamp = 1700000000;
String _hash(int i) => '0x${i.toRadixString(16).padLeft(64, '0')}';
String _qty(int i) => '0x${i.toRadixString(16)}';
String _topic(String account) =>
    '0x${'0' * 24}${account.substring(2).toLowerCase()}';
final _bad = throwsA(isA<NativeError>());
TokenSpec _spec(Asset network) {
  final watch = WatchedToken.parse(
    network: network,
    symbol: 'TOKEN',
    address: network.evm
        ? _contract
        : network == Asset.sol
        ? _mint
        : _issuer,
    currency: network == Asset.xrp ? 'USD' : '',
  );
  return TokenSpec(
    network: network,
    address: watch.address,
    symbol: watch.symbol,
    currency: watch.currency,
    decimals: network == Asset.xrp ? 96 : 6,
  );
}

class _Chain {
  _Chain(this.network) {
    addTearDown(rpc.close);
  }
  final Asset network;
  late final rpc = NativeRpc(post: post);
  late final spec = _spec(network);
  String get account => network.evm
      ? _wallet
      : network == Asset.sol
      ? _sol
      : _xrp;
  final calls = <String>[];
  final urls = <Uri>[];
  final rpcUrls = <Uri>[];
  final scripted = <String, Object? Function(List)>{};
  bool wrong = false;
  String program = _spl;
  Future<Object?> post(Uri uri, _Map body) async {
    final method = body['method'] as String;
    calls.add(method);
    if (method == 'tokenHistory') {
      urls.add(uri);
      return scripted[method]!([]);
    }
    rpcUrls.add(uri);
    final params = body['params'] as List;
    final value = scripted.containsKey(method)
        ? await scripted[method]!(params)
        : switch (method) {
            'eth_chainId' =>
              wrong
                  ? '0x5'
                  : network == Asset.eth
                  ? '0x1'
                  : '0x38',
            'eth_getBlockByNumber' => {'number': '0x64', 'hash': _hash(100)},
            'getGenesisHash' => wrong ? 'devnet' : _genesis,
            'getAccountInfo' => {
              'context': {'slot': 100},
              'value': parsed('mint', {
                'isInitialized': true,
                'decimals': 6,
                'supply': '10000000000000000',
              }),
            },
            'getTokenAccountsByOwner' => {
              'context': {'slot': 101},
              'value': [
                {
                  'pubkey': _account,
                  'account': parsed('account', {
                    'state': 'initialized',
                    'owner': _sol,
                    'mint': _mint,
                    'tokenAmount': {'amount': '1', 'decimals': 6},
                  }),
                },
              ],
            },
            'server_info' => {
              'status': 'success',
              'info': {
                'network_id': wrong ? 1 : 0,
                'validated_ledger': {'age': 1, 'seq': 1000},
              },
            },
            _ => throw StateError(method),
          };
    return {'jsonrpc': '2.0', 'id': body['id'], 'result': value};
  }

  _Map parsed(String type, _Map info) => {
    'owner': program,
    'executable': false,
    'data': {
      'program': program == _spl ? 'spl-token' : 'spl-token-2022',
      'parsed': {'type': type, 'info': info},
    },
  };

  Future<TokenPage> read({String? cursor}) =>
      rpc.tokenHistory(spec, account, cursor: cursor);
  void discovery(List<int> ids) {
    scripted['tokenHistory'] = (_) => network == Asset.eth
        ? {
            'status': '1',
            'result': [
              for (final i in ids)
                {
                  'blockNumber': '$i',
                  'blockHash': _hash(1000 + i),
                  'timeStamp': '${_stamp + i}',
                  'hash': _hash(i),
                  'contractAddress': _contract,
                  'tokenDecimal': '6',
                  'value': '99999999999',
                },
            ],
          }
        : {
            'operations': [
              for (final i in ids)
                {
                  'timestamp': _stamp + i,
                  'transactionHash': _hash(i),
                  'tokenInfo': {'address': _contract, 'decimals': '6'},
                  'value': '3',
                },
            ],
          };
  }
}

_Map _event(int i, String from, String to, int amount, {int log = 0}) => {
  'address': _contract,
  'topics': [_transfer, _topic(from), _topic(to)],
  'data': _hash(amount),
  'transactionHash': _hash(i),
  'blockNumber': _qty(i),
  'blockHash': _hash(1000 + i),
  'removed': false,
  'logIndex': _qty(log),
  'blockTimestamp': _qty(_stamp + i),
};
_Map _receipt(int i, List<_Map> logs, {String from = _wallet}) => {
  'transactionHash': _hash(i),
  'blockNumber': _qty(i),
  'blockHash': _hash(1000 + i),
  'status': '0x1',
  'logs': logs,
  'from': from,
  'gasUsed': '0x10',
  'effectiveGasPrice': '0x2',
};
_Map _balance(int i, String owner, String amount, String program) => {
  'accountIndex': i,
  'mint': _mint,
  'owner': owner,
  'programId': program,
  'uiTokenAmount': {'amount': amount, 'decimals': 6, 'uiAmount': 9999.99},
};
_Map _signature(String id) => {
  'signature': id,
  'slot': 95,
  'blockTime': _stamp,
  'err': null,
  'confirmationStatus': 'finalized',
};
_Map _solTx(String id, List<_Map> pre, List<_Map> post, {bool payer = false}) =>
    {
      'slot': 95,
      'version': 1,
      'blockTime': _stamp,
      'transaction': {
        'signatures': [id],
        'message': {
          'accountKeys': [
            {'pubkey': payer ? _sol : _mint, 'signer': true},
            {'pubkey': _account, 'signer': false},
            {
              'pubkey': 'So11111111111111111111111111111111111111112',
              'signer': false,
            },
          ],
        },
      },
      'meta': {
        'err': null,
        'fee': 5000,
        'preTokenBalances': pre,
        'postTokenBalances': post,
      },
    };
_Map _issued(String amount) => {
  'issuer': _issuer,
  'currency': 'USD',
  'value': amount,
};
_Map _payment(String id, {bool outgoing = false}) => {
  'validated': true,
  'ledger_index': 900,
  'hash': id * 64,
  'tx_json': {
    'Account': outgoing ? _xrp : _other,
    'Destination': outgoing ? _other : _xrp,
    'TransactionType': 'Payment',
    'date': 100000000,
    'Fee': '24',
    'DestinationTag': 0,
    'DeliverMax': _issued('5000'),
    'Flags': 0x20000,
  },
  'meta': {
    'TransactionResult': 'tesSUCCESS',
    'delivered_amount': _issued('1.25'),
    'AffectedNodes': [
      {
        'ModifiedNode': {
          'LedgerEntryType': 'RippleState',
          'PreviousFields': {'Balance': _issued('-3')},
          'FinalFields': {
            'LowLimit': _issued('0'),
            'HighLimit': {..._issued('100'), 'issuer': _xrp},
            'Balance': _issued(outgoing ? '-1.7' : '-4.25'),
          },
        },
      },
    ],
  },
};
_Map _page(List<_Map> entries, {int? next}) => {
  'status': 'success',
  'validated': true,
  'ledger_index_min': 100,
  'ledger_index_max': 1000,
  'account': _xrp,
  'transactions': entries,
  if (next != null) 'marker': {'ledger': next, 'seq': 2},
};

void main() {
  test(
    'ETH token index waits for its shared slot while BNB can load',
    () async {
      final waiting = Completer<void>();
      final grant = Completer<void>();
      final eth = _Chain(Asset.eth)..discovery([]);
      final bnb = _Chain(Asset.bnb)..discovery([]);
      eth.rpc.bindEthereumIndex((seconds) async {
        expect(seconds, 0);
        waiting.complete();
        await grant.future;
      });
      bnb.rpc.bindEthereumIndex((_) async => fail('BNB used Ethereum quota'));
      final reading = eth.read();
      await waiting.future;
      expect((await bnb.read()).complete, isTrue);
      expect(eth.urls, isEmpty);
      grant.complete();
      expect((await reading).complete, isTrue);
      expect(eth.urls.single.host, 'api.routescan.io');
    },
  );

  test(
    'Denied ETH token slots cannot start index or fallback requests',
    () async {
      final c = _Chain(Asset.eth)..discovery([]);
      c.rpc.bindEthereumIndex((_) async => throw StateError('inactive'));
      await expectLater(c.read(), _bad);
      expect(c.urls, isEmpty);
      expect(c.calls, isNot(contains('eth_getLogs')));
    },
  );

  test(
    'Lock during a token quota wait prevents any late index request',
    () async {
      final waiting = Completer<void>();
      final grant = Completer<void>();
      final c = _Chain(Asset.eth)..discovery([]);
      c.rpc.bindEthereumIndex((_) async {
        waiting.complete();
        await grant.future;
      });
      final reading = c.read();
      await waiting.future;
      c.rpc.close();
      grant.complete();
      await expectLater(reading, _bad);
      expect(c.urls, isEmpty);
      expect(c.calls, isNot(contains('eth_getLogs')));
    },
  );

  test(
    'A token rate limit pauses the shared ETH index and remains retryable',
    () async {
      for (final response in [
        {'status': '0', 'result': 'Max rate limit reached'},
        {'status': '0', 'message': 'Rate limited', 'result': []},
        {
          'error': {'code': 429},
        },
        {
          'error': {'code': -32005},
        },
      ]) {
        final c = _Chain(Asset.eth);
        final delays = <int>[];
        c.rpc.bindEthereumIndex((seconds) async => delays.add(seconds));
        c.scripted['tokenHistory'] = (_) => response;
        c.scripted['eth_getLogs'] = (_) => [];
        final page = await c.read();
        expect(delays, [0, 2]);
        expect(page.complete, isFalse);
        expect(page.rows, isEmpty);
        expect(c.urls, hasLength(1));
      }
    },
  );

  for (final chain in [Asset.eth, Asset.bnb, Asset.sol, Asset.xrp]) {
    test(
      '${chain.symbol} validates mainnet before sending the public account',
      () async {
        final c = _Chain(chain)..wrong = true;
        await expectLater(c.read(), _bad);
        expect(c.calls, hasLength(1));
      },
    );
  }
  for (final chain in [Asset.eth, Asset.bnb]) {
    test(
      '${chain.symbol} uses receipt events, nets many transfers and charges only the signer',
      () async {
        final c = _Chain(chain)..discovery([101, 101, 99]);
        c.scripted['eth_getTransactionReceipt'] = (params) =>
            params.first == _hash(101)
            ? _receipt(101, [
                _event(101, _wallet, _peer, 100),
                _event(101, _peer, _wallet, 30, log: 1),
              ])
            : _receipt(99, [_event(99, _peer, _wallet, 70)], from: _peer);
        final page = await c.read();
        expect(page.complete, isTrue);
        expect(page.rows.map((m) => m.delta), [
          BigInt.from(-70),
          BigInt.from(70),
        ]);
        expect(page.rows.map((m) => m.fee), [BigInt.from(32), BigInt.zero]);
        expect(page.rows.first.peer, _peer);
        expect(page.rows.first.token?.id, c.spec.id);
        expect(page.rows.first.time, _stamp + 101);
        expect(page.rows.first.depth(page.tip), 0);
        expect(page.rows.last.depth(page.tip), 2);
        expect(page.rows.first.displayAmount, BigInt.from(70));
        expect(
          c.calls.where((m) => m == 'eth_getTransactionReceipt'),
          hasLength(2),
        );
        expect(
          c.urls.single.queryParameters[chain == Asset.eth
              ? 'contractaddress'
              : 'token'],
          _contract,
        );
      },
    );
    test(
      '${chain.symbol} pages by inclusive boundary and binds cursors to the wallet and token',
      () async {
        final c = _Chain(chain)..discovery([99, 98, 97, 96, 95, 94, 93, 92]);
        c.scripted['eth_getTransactionReceipt'] = (params) {
          final i = int.parse(params.first as String);
          return _receipt(i, [_event(i, _peer, _wallet, 1)]);
        };
        final first = await c.read();
        expect(first.rows, hasLength(6));
        expect(first.next, isNotNull);
        c.discovery([93, 92]);
        final second = await c.read(cursor: first.next);
        expect(second.rows.map((m) => m.height), [93, 92]);
        expect(second.next, isNull);
        final q = c.urls.last.queryParameters;
        expect(
          chain == Asset.eth ? q['endblock'] : q['timestamp'],
          chain == Asset.eth ? '93' : '${_stamp + 93}',
        );
        await expectLater(
          c.rpc.tokenHistory(c.spec, _peer, cursor: first.next),
          _bad,
        );
        await expectLater(c.read(cursor: 'untrusted'), _bad);
      },
    );
  }

  for (final chain in [Asset.eth, Asset.bnb]) {
    test('${chain.symbol} never repeats a successful empty lookup', () async {
      final c = _Chain(chain)..discovery([]);
      final page = await c.read();
      expect(page.rows, isEmpty);
      expect(page.complete, isTrue);
      expect(c.calls, ['eth_chainId', 'eth_getBlockByNumber', 'tokenHistory']);
    });

    test(
      '${chain.symbol} recovers recent receipts only on an index error',
      () async {
        final c = _Chain(chain)..discovery([98]);
        final valid = c.scripted['tokenHistory']!;
        c.scripted['tokenHistory'] = (params) {
          if (c.urls.length == 1) throw TimeoutException('No response');
          return valid(params);
        };
        c.scripted['eth_getLogs'] = (params) {
          final filter = params.single as Map;
          if ((filter['topics'] as List).length == 2) return [];
          expect(filter['address'], _contract);
          expect(filter['topics'], [_transfer, null, _topic(_wallet)]);
          return [_event(98, _peer, _wallet, 500)];
        };
        c.scripted['eth_getTransactionReceipt'] = (_) =>
            _receipt(98, [_event(98, _peer, _wallet, 7)], from: _peer);
        final page = await c.read();
        expect(page.complete, isFalse);
        expect(page.rows.single.delta, BigInt.from(7));
        if (chain == Asset.eth) {
          expect(c.calls.where((m) => m == 'eth_getLogs'), hasLength(2));
          expect(c.urls, hasLength(1));
        } else {
          expect(c.calls, isNot(contains('eth_getLogs')));
          expect(c.urls, hasLength(2));
          expect(c.urls.first.host, c.urls.last.host);
          expect(c.urls.last.queryParameters.containsKey('token'), isFalse);
        }
      },
    );
  }

  for (final chain in [Asset.eth, Asset.bnb]) {
    test(
      '${chain.symbol} keeps every verified transfer in a dense block or second',
      () async {
        final c = _Chain(chain)..discovery(List.filled(8, 99));
        final valid = c.scripted['tokenHistory']!;
        c.scripted['tokenHistory'] = (params) {
          final data = valid(params) as _Map;
          final records =
              data[chain == Asset.eth ? 'result' : 'operations'] as List;
          for (var i = 0; i < records.length; i++) {
            records[i][chain == Asset.eth ? 'hash' : 'transactionHash'] = _hash(
              i + 1,
            );
          }
          return data;
        };
        c.scripted['eth_getTransactionReceipt'] = (params) {
          final log = _event(99, _peer, _wallet, 41)
            ..['transactionHash'] = params.first;
          return _receipt(99, [log], from: _peer)
            ..['transactionHash'] = params.first;
        };
        final page = await c.read();
        expect(page.rows.map((row) => row.id).toSet(), hasLength(8));
        expect(page.complete, isTrue);
        expect(page.next, isNull);
      },
    );
  }

  test(
    'ETH recovers a missing log time from a linked block when the other filter fails',
    () async {
      final c = _Chain(Asset.eth);
      c.scripted['tokenHistory'] = (_) => throw TimeoutException('offline');
      final log = _event(99, _peer, _wallet, 17)..remove('blockTimestamp');
      c.scripted['eth_getLogs'] = (p) {
        if ((p.single['topics'] as List).length == 2)
          throw TimeoutException('throttled');
        return [log];
      };
      c.scripted['eth_getTransactionReceipt'] = (_) => _receipt(99, [log]);
      var linked = true;
      c.scripted['eth_getBlockByNumber'] = (p) => p.first == 'finalized'
          ? {'number': _qty(100), 'hash': _hash(100)}
          : {
              'number': _qty(99),
              'hash': _hash(1099),
              'timestamp': _qty(_stamp + 99),
              'transactions': [if (linked) _hash(99)],
            };
      final page = await c.read();
      expect(page.rows.single.time, _stamp + 99);
      expect(page.rows.single.delta, BigInt.from(17));
      expect(page.complete, isFalse);
      linked = false;
      expect((await c.read()).rows, isEmpty);
    },
  );

  test(
    'Archived Ethereum receipt must be linked to its block and timestamp',
    () async {
      final c = _Chain(Asset.eth)..discovery([99]);
      final delays = <int>[];
      c.rpc.bindEthereumIndex((seconds) async => delays.add(seconds));
      final valid = c.scripted['tokenHistory']!;
      c.scripted['tokenHistory'] = (params) =>
          c.urls.last.queryParameters['module'] == 'proxy'
          ? {
              'result': _receipt(99, [_event(99, _peer, _wallet, 7)]),
            }
          : valid(params);
      c.scripted['eth_getTransactionReceipt'] = (_) => null;
      bool linked = true;
      c.scripted['eth_getBlockByNumber'] = (params) =>
          params.first == 'finalized'
          ? {'number': _qty(100), 'hash': _hash(100)}
          : {
              'number': _qty(99),
              'hash': _hash(1099),
              'timestamp': _qty(_stamp + 99),
              'transactions': [if (linked) _hash(99)],
            };
      expect((await c.read()).rows.single.delta, BigInt.from(7));
      expect(delays, [0, 0], reason: 'Both discovery and proxy need slots');
      c.scripted['eth_getTransactionReceipt'] = (_) =>
          throw const FormatException();
      expect((await c.read()).rows.single.delta, BigInt.from(7));
      linked = false;
      final unlinked = await c.read();
      expect(unlinked.complete, isFalse);
      expect(unlinked.rows, isEmpty);
    },
  );

  test(
    'A failed or unlinked receipt and duplicated log indexes leave a gap, not a credit',
    () async {
      final c = _Chain(Asset.eth)..discovery([98, 97, 96, 95, 94, 93]);
      c.scripted['eth_getTransactionReceipt'] = (params) {
        final i = int.parse(params.first as String);
        final log = _event(i, _peer, _wallet, 700);
        final receipt = _receipt(i, [log]);
        if (i == 98) receipt['status'] = '0x0';
        if (i == 97) log['transactionHash'] = _hash(20);
        if (i == 96) log['removed'] = true;
        if (i == 95) receipt['logs'] = [log, log];
        if (i == 94) log['address'] = _peer;
        return receipt;
      };
      final page = await c.read();
      expect(page.complete, isFalse);
      expect(page.rows.single.id, _hash(93));
    },
  );
  test('Self transfers cannot manufacture a token credit', () async {
    final c = _Chain(Asset.bnb)..discovery([99]);
    c.scripted['eth_getTransactionReceipt'] = (_) =>
        _receipt(99, [_event(99, _wallet, _wallet, 7)]);
    expect((await c.read()).rows, isEmpty);
  });

  for (final program in [_spl, _modern]) {
    test(
      'SOL $program finds a credit seen only at the owned token account and uses raw units',
      () async {
        final c = _Chain(Asset.sol)..program = program;
        final id = 'A' * 87;
        final accounts = <String>[];
        c.scripted['getSignaturesForAddress'] = (p) {
          accounts.add(p.first);
          return p.first == _account ? [_signature(id)] : [];
        };
        c.scripted['getTransaction'] = (p) {
          expect((p[1] as Map)['maxSupportedTransactionVersion'], 1);
          return _solTx(id, [], [
            _balance(1, _sol, '9007199254740993', program),
          ]);
        };
        final page = await c.read();
        expect(accounts, containsAll([_sol, _account]));
        expect(page.rows.single.delta, BigInt.parse('9007199254740993'));
        expect(page.rows.single.fee, BigInt.zero);
        expect(page.rows.single.time, _stamp);
        expect(page.tip, 101);
        expect(page.complete, isTrue);
      },
    );
  }

  test(
    'SOL coalesces duplicate signatures and sums both sides across accounts',
    () async {
      final c = _Chain(Asset.sol);
      final id = 'B' * 87;
      c.scripted['getSignaturesForAddress'] = (p) =>
          [_account, _sol].contains(p.first) ? [_signature(id)] : [];
      c.scripted['getTransaction'] = (p) => _solTx(
        id,
        [_balance(1, _sol, '110', _spl), _balance(2, _sol, '10', _spl)],
        [_balance(2, _sol, '30', _spl)],
        payer: true,
      );
      final row = (await c.read()).rows.single;
      expect(row.delta, BigInt.from(-90));
      expect(row.fee, BigInt.from(5000));
      expect(c.calls.where((m) => m == 'getTransaction'), hasLength(1));
    },
  );

  test(
    'SOL continuation retains a separate before signature per source',
    () async {
      final c = _Chain(Asset.sol);
      final ids = ['A' * 87, 'B' * 87];
      final before = <String>[];
      c.scripted['getSignaturesForAddress'] = (p) {
        if (p.first != _account) return [];
        final cursor = p.last['before'];
        if (cursor == null) return ids.map(_signature).toList();
        before.add(cursor);
        return [];
      };
      c.scripted['getTransaction'] = (p) =>
          _solTx(p.first, [], [_balance(1, _sol, '17', _spl)]);
      final first = await c.read();
      expect(first.rows, hasLength(2));
      final second = await c.read(cursor: first.next);
      expect(before, [ids.last]);
      expect(second.next, isNull);
    },
  );
  test(
    'SOL malformed signatures do not hide later transfers and a failed source cannot block paging',
    () async {
      final c = _Chain(Asset.sol);
      final id = 'D' * 87;
      c.scripted['getSignaturesForAddress'] = (p) {
        if (p.first == _sol) throw TimeoutException('offline');
        if (p.first != _account || p.last['before'] != null) return [];
        return [_signature('bad'), _signature(id)];
      };
      c.scripted['getTransaction'] = (_) =>
          _solTx(id, [], [_balance(1, _sol, '55', _spl)]);
      final page = await c.read();
      expect(page.complete, isFalse);
      expect(page.rows.single.delta, BigInt.from(55));
      expect(page.next, isNotNull);
      final second = await c.read(cursor: page.next);
      expect(second.next, isNull);
      expect(second.complete, isTrue);
    },
  );

  test(
    'SOL rotates busy sources so a second token account is queried before older wallet history',
    () async {
      final c = _Chain(Asset.sol);
      const extra = 'So11111111111111111111111111111111111111112';
      final id = 'G' * 87;
      c.scripted['getTokenAccountsByOwner'] = (_) => {
        'context': {'slot': 101},
        'value': [
          for (final key in [_genesis, _account, extra])
            {
              'pubkey': key,
              'account': c.parsed('account', {
                'state': 'initialized',
                'owner': _sol,
                'mint': _mint,
                'tokenAmount': {'amount': '1', 'decimals': 6},
              }),
            },
        ],
      };
      final queried = <String>[];
      c.scripted['getSignaturesForAddress'] = (p) {
        queried.add(p.first as String);
        if (p.last['before'] != null) return [];
        if (p.first == extra) return [_signature(id)];
        return [
          for (final letter in ['B', 'C'])
            _signature(letter * 87)..['err'] = 'failed',
        ];
      };
      c.scripted['getTransaction'] = (_) =>
          _solTx(id, [], [_balance(2, _sol, '76', _spl)]);
      final first = await c.read();
      expect(queried, hasLength(3));
      expect(first.rows, isEmpty);
      expect(first.next, isNotNull);
      final second = await c.read(cursor: first.next);
      expect(second.rows.single.delta, BigInt.from(76));
      expect(second.complete, isTrue);
      expect(
        queried.take(5).toSet(),
        containsAll([_account, extra, _genesis, _sol]),
      );
    },
  );

  test(
    'SOL rejects a signature missing the account it was indexed against',
    () async {
      final c = _Chain(Asset.sol);
      final id = 'E' * 87;
      c.scripted['getSignaturesForAddress'] = (p) =>
          p.first == _sol ? [_signature(id)] : [];
      c.scripted['getTransaction'] = (p) =>
          _solTx(id, [], [_balance(1, _sol, '15', _spl)]);
      final page = await c.read();
      expect(page.rows, isEmpty);
      expect(page.complete, isFalse);
    },
  );

  test(
    'SOL rejects malformed or unowned token balances without fabricating payments',
    () async {
      final c = _Chain(Asset.sol);
      final id = 'C' * 87;
      c.scripted['getSignaturesForAddress'] = (p) =>
          p.first == _account ? [_signature(id)] : [];
      c.scripted['getTransaction'] = (p) =>
          _solTx(id, [], [_balance(1, _mint, '111', _spl)]);
      final other = await c.read();
      expect(other.rows, isEmpty);
      expect(other.complete, isTrue);
      c.scripted['getTransaction'] = (p) =>
          _solTx(id, [], [_balance(1, _sol, '111', _modern)]);
      final bad = await c.read();
      expect(bad.rows, isEmpty);
      expect(bad.complete, isFalse);
    },
  );

  test(
    'XRPL checks the full-history host before account lookup and accepts a bounded oversized page',
    () async {
      final c = _Chain(Asset.xrp);
      c.scripted['account_tx'] = (_) => _page([
        for (var i = 0; i < 13; i++)
          _payment(i.toRadixString(16).toUpperCase()),
      ]);
      final page = await c.read();
      expect(page.complete, isTrue);
      expect(page.rows, hasLength(13));
      expect(c.calls, ['server_info', 'account_tx']);
      expect(
        c.rpcUrls,
        everyElement(Uri.parse('https://s2.ripple.com:51234/')),
      );
      c.scripted['server_info'] = (_) => {
        'status': 'success',
        'info': {
          'network_id': 0,
          'validated_ledger': {'seq': 1000, 'age': 31},
        },
      };
      await expectLater(c.read(), _bad);
      expect(c.calls.where((m) => m == 'account_tx'), hasLength(1));
    },
  );

  test(
    'XRPL records routed debits and exact offer balance changes without inferring counterparties',
    () async {
      final c = _Chain(Asset.xrp);
      final routed = _payment('1', outgoing: true);
      routed['tx_json']['SendMax'] = _issued('8');
      routed['meta']['delivered_amount'] = '1000000';
      _Map offer(String id) {
        final entry = _payment(id);
        final tx = entry['tx_json'] as _Map;
        tx['TransactionType'] = 'OfferCreate';
        tx.remove('Destination');
        entry['meta'].remove('delivered_amount');
        return entry;
      }

      final wrong = offer('3');
      wrong['meta']['AffectedNodes']
              .single['ModifiedNode']['FinalFields']['LowLimit']['issuer'] =
          _other;
      final failed = offer('4');
      failed['meta']['TransactionResult'] = 'tecFAILED';
      c.scripted['account_tx'] = (_) =>
          _page([routed, offer('2'), wrong, failed]);
      final page = await c.read();
      expect(page.complete, isTrue);
      expect(page.rows, hasLength(2));
      expect(page.rows.first.delta, -c.spec.parseAmount('1.3'));
      expect(page.rows.first.fee, BigInt.from(24));
      expect(page.rows.last.delta, c.spec.parseAmount('1.25'));
      expect(page.rows.last.peer, isNull);
      expect(page.rows.last.tag, isNull);
      expect(page.rows.last.fee, BigInt.zero);
    },
  );

  test(
    'XRPL uses delivered_amount for partial receipts and ledger debits for issuer fees',
    () async {
      final c = _Chain(Asset.xrp);
      c.scripted['account_tx'] = (_) =>
          _page([_payment('1'), _payment('2', outgoing: true)]);
      final page = await c.read();
      expect(page.rows, hasLength(2));
      expect(page.rows.first.delta, c.spec.parseAmount('1.25'));
      expect(page.rows.first.tag, 0);
      expect(page.rows.first.fee, BigInt.zero);
      expect(page.rows.first.time, 1046684800);
      expect(page.rows.last.delta, -c.spec.parseAmount('1.3'));
      expect(page.rows.last.fee, BigInt.from(24));
    },
  );
  test(
    'XRPL excludes failed, unidentified, wrong-issuer and unvalidated amounts',
    () async {
      final c = _Chain(Asset.xrp);
      final unverified = _payment('1')..['validated'] = false;
      final failed = _payment('2');
      failed['meta']['TransactionResult'] = 'tecFAILED';
      final unavailable = _payment('3');
      unavailable['meta']['delivered_amount'] = 'unavailable';
      final wrong = _payment('4');
      wrong['meta']['delivered_amount']['issuer'] = _other;
      final inconsistent = _payment('5');
      inconsistent['meta']['delivered_amount']['value'] = '5000';
      c.scripted['account_tx'] = (_) =>
          _page([unverified, failed, unavailable, wrong, inconsistent]);
      final page = await c.read();
      expect(page.rows, isEmpty);
      expect(page.complete, isFalse);
    },
  );
  test(
    'XRPL forwards the marker, rejects repeated keys and pins the ledger',
    () async {
      final c = _Chain(Asset.xrp);
      final requests = <_Map>[];
      c.scripted['account_tx'] = (p) {
        requests.add(p.first);
        return _page([], next: 800);
      };
      final cursor = (await c.read()).next;
      await expectLater(c.read(cursor: cursor), _bad);
      expect(requests.last['marker'], {'ledger': 800, 'seq': 2});
      expect(requests.last['ledger_index_max'], 1000);
    },
  );
  test('A late page cannot return after the wallet closes', () async {
    final c = _Chain(Asset.eth);
    final body = Completer<Object?>();
    c.scripted['tokenHistory'] = (_) => body.future;
    final result = expectLater(c.read(), _bad);
    await Future<void>.delayed(Duration.zero);
    c.rpc.close();
    body.complete({'status': '1', 'result': []});
    await result;
  });
}
