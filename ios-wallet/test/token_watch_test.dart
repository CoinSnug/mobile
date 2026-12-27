// All RPCs in this suite are intercepted. No keys or signing paths are used.
import 'dart:async';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:flutter_test/flutter_test.dart';

const _erc = '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
const _evm = '0xF9297b542BDb5DA50C364f9AE4Cbe1F3933bA40F';
const _wallet = '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w';
const _mint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _first = 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5';
const _second = 'So11111111111111111111111111111111111111112';
const _spl = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const _modern = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const _issuer = 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q';
const _xrp = 'r3u247nGDQcr1JX9fS8s5WY4tVNKK384Zu';
const _rlusd = '524C555344000000000000000000000000000000';
final _bad = throwsA(isA<NativeError>());
String _word(String hex) => '0x${hex.padLeft(64, '0')}';

WatchedToken _watch(
  Asset network, {
  String? address,
  String symbol = 'X',
  String? currency,
}) => WatchedToken.parse(
  network: network,
  symbol: symbol,
  address:
      address ??
      switch (network) {
        Asset.sol => _mint,
        Asset.xrp => _issuer,
        _ => _erc,
      },
  currency: currency ?? (network == Asset.xrp ? 'USD' : ''),
);

typedef _Json = Map<String, Object?>;

_Json _tokenData(String program, String type, _Json info) => {
  'owner': program,
  'executable': false,
  'data': {
    'program': program == _spl ? 'spl-token' : 'spl-token-2022',
    'parsed': {'type': type, 'info': info},
  },
};
_Json _account(
  String key,
  Object amount, {
  String program = _spl,
  String wallet = _wallet,
  String mint = _mint,
  int decimals = 6,
  String state = 'initialized',
  String? extension,
}) => {
  'pubkey': key,
  'account': _tokenData(program, 'account', {
    'state': state,
    'owner': wallet,
    'mint': mint,
    'tokenAmount': {
      'amount': amount,
      'decimals': decimals,
      'uiAmount': 9999.999,
    },
    if (extension != null)
      'extensions': [
        {'extension': extension},
      ],
  }),
};
_Json _line(Object value, {String currency = 'USD', String issuer = _issuer}) =>
    {'account': issuer, 'currency': currency, 'balance': value};
_Json _page(List<_Json> rows, {Object? marker}) => {
  'status': 'success',
  'validated': true,
  'ledger_index': 3000,
  'ledger_hash': 'A' * 64,
  'account': _xrp,
  'lines': rows,
  if (marker != null) 'marker': marker,
};
const _absent = {'status': 'error', 'error': 'actNotFound'};

class _Fixture {
  late final rpc = NativeRpc(post: post);
  final methods = <String>[];
  final args = <String, List<List<Object?>>>{};
  final hosts = <String>{};
  bool wrongChain = false;
  String code = '0x6080';
  String decimals = _word('6'), units = _word('f4241');
  String program = _spl;
  _Json? mint;
  int slot = 851;
  List<_Json> owned = [];
  bool issuerMissing = false, walletMissing = false;
  final lines = <_Json>[];
  final overrides = <String, Object?>{};
  Future<Object?> post(Uri url, _Json body) async {
    final method = body['method'] as String;
    final params = body['params'] as List<Object?>;
    (args[method] ??= []).add(params);
    methods.add(method);
    hosts.add(url.origin);
    Object? answer() {
      if (overrides.containsKey(method)) return overrides[method];
      switch (method) {
        case 'eth_chainId':
          return wrongChain
              ? '0x5'
              : url.host.startsWith('bsc-')
              ? '0x38'
              : '0x1';
        case 'eth_blockNumber':
          return '0x123';
        case 'eth_getCode':
          return code;
        case 'eth_call':
          return (params.first as Map)['data'] == '0x313ce567'
              ? decimals
              : units;
        case 'getGenesisHash':
          return wrongChain
              ? 'devnet'
              : '5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d';
        case 'getAccountInfo':
          return {
            'context': {'slot': 850},
            'value':
                mint ??
                _tokenData(program, 'mint', {
                  'supply': '18446744073709551615',
                  'isInitialized': true,
                  'decimals': 6,
                }),
          };
        case 'getTokenAccountsByOwner':
          return {
            'context': {'slot': slot},
            'value': owned,
          };
        case 'server_info':
          return {
            'status': 'success',
            'info': {
              'network_id': wrongChain ? 1 : 0,
              'validated_ledger': {'seq': 3000, 'age': 2, 'hash': 'A' * 64},
            },
          };
        case 'account_info':
          final account = (params.single as Map)['account'];
          if (account == _issuer ? issuerMissing : walletMissing)
            return _absent;
          return {
            'status': 'success',
            'validated': true,
            'ledger_index': 3000,
            'account_data': {
              'Account': account,
              'LedgerEntryType': 'AccountRoot',
            },
          };
        case 'account_lines':
          return lines.isEmpty ? _page([]) : lines.removeAt(0);
        default:
          throw StateError('Unexpected RPC method');
      }
    }

    return {'jsonrpc': '2.0', 'id': body['id'], 'result': answer()};
  }

  Future<TokenReading> read(Asset a, {String? currency}) =>
      rpc.readToken(_watch(a, currency: currency), switch (a) {
        Asset.sol => _wallet,
        Asset.xrp => _xrp,
        _ => _evm,
      });
}

void main() {
  late _Fixture f;
  setUp(() => f = _Fixture());
  tearDown(() => f.rpc.close());

  test(
    'Canonical IDs include the network and address, independent of display label',
    () {
      final a = _watch(Asset.eth, symbol: 'uSd.c_2-');
      expect(a.symbol, 'uSd.c_2-');
      expect(a.address.toLowerCase(), _erc);
      expect(a.address, isNot(_erc));
      expect(a.id, _watch(Asset.eth, address: a.address, symbol: 'Other').id);
      expect(a.id, isNot(_watch(Asset.bnb).id));
      for (final token in [
        a,
        _watch(Asset.bnb),
        _watch(Asset.sol),
        _watch(Asset.xrp),
      ]) {
        expect(
          token.toMap().keys,
          unorderedEquals(['network', 'address', 'symbol', 'currency']),
        );
        expect(token.toMap()['network'], token.network.name);
        expect(WatchedToken.fromMap(token.toMap()).toMap(), token.toMap());
      }
    },
  );

  test(
    'Invalid networks, symbol spoofing, Ethereum USDT duplicates and damaged records are rejected',
    () {
      for (final a in [Asset.usdt, Asset.btc]) {
        expect(() => _watch(a), _bad);
      }
      for (final label in [
        '',
        '._-',
        'coin token',
        'A' * 13,
        'ＵＳＤ',
        'fake\nETH',
        'A\u202eB',
      ]) {
        expect(() => _watch(Asset.eth, symbol: label), _bad);
      }
      expect(
        () => _watch(Asset.eth, address: usdtContract.toLowerCase()),
        _bad,
      );
      expect(_watch(Asset.bnb, address: usdtContract).address, usdtContract);
      expect(
        () => _watch(Asset.eth, address: _erc.replaceFirst('a', 'A')),
        _bad,
      );
      expect(() => _watch(Asset.eth, address: '0x${'0' * 40}'), _bad);
      final good = _watch(Asset.eth).toMap();
      for (final changed in [
        {...good, 'network': 'ETH'},
        {...good, 'symbol': 1},
        {...good, 'currency': 'USD'},
        {...good, 'endpoint': 'https://bad.invalid'},
      ]) {
        expect(() => WatchedToken.fromMap(changed), _bad);
      }
    },
  );

  test('Solana accepts 32-byte mint keys and rejects malformed encodings', () {
    expect(_watch(Asset.sol, address: _second).address, _second);
    for (final text in [
      '1' * 32,
      '1' * 31,
      'z' * 44,
      '1$_mint',
      '$_mint?amount=1',
      '0000',
    ]) {
      expect(() => _watch(Asset.sol, address: text), _bad);
    }
  });

  test(
    'XRPL IDs keep case-sensitive currency codes and normalize ISO wire aliases',
    () {
      WatchedToken code(String c) => _watch(Asset.xrp, currency: c);
      expect(code('USD').id, isNot(code('usd').id));
      expect(code('${'0' * 24}555344${'0' * 10}').id, code('USD').id);
      expect(code(_rlusd.toLowerCase()).currency, _rlusd);
      expect(code('1@!').currency, '1@!');
      for (final value in [
        'XRP',
        '0' * 40,
        '${'0' * 24}585250${'0' * 10}',
        'US',
        'US D',
        '1234',
        'XXX' * 13,
        '€UR',
      ]) {
        expect(() => code(value), _bad);
      }
      expect(() => _watch(Asset.xrp, address: '${_issuer}1'), _bad);
    },
  );

  test(
    'Chain identity is checked before revealing the contract, issuer, mint or account',
    () async {
      f.wrongChain = true;
      for (final a in [Asset.eth, Asset.bnb, Asset.sol, Asset.xrp]) {
        await expectLater(f.read(a), _bad);
      }
      expect(f.methods, [
        'eth_chainId',
        'eth_chainId',
        'getGenesisHash',
        'server_info',
      ]);
    },
  );

  test(
    'Read-only EVM calls bind the two fixed selectors to one contract and block',
    () async {
      for (final a in [Asset.eth, Asset.bnb]) {
        final result = await f.read(a);
        expect(result.amount, '1.000001');
        expect(result.decimals, 6);
        expect(f.args['eth_getCode']!.last, [_watch(a).address, '0x123']);
        final calls = f.args['eth_call']!;
        expect(calls[calls.length - 2], [
          {'to': _watch(a).address, 'data': '0x313ce567'},
          '0x123',
        ]);
        expect(calls.last, [
          {
            'to': _watch(a).address,
            'data': '0x70a08231${'0' * 24}${_evm.substring(2).toLowerCase()}',
          },
          '0x123',
        ]);
      }
      expect(f.hosts, {
        'https://ethereum-rpc.publicnode.com',
        'https://bsc-dataseed.bnbchain.org',
      });
      expect(f.methods.toSet(), {
        'eth_chainId',
        'eth_blockNumber',
        'eth_getCode',
        'eth_call',
      });
    },
  );

  test(
    'Token display retains full uint256 precision and uint8 decimal scales',
    () async {
      f.decimals = _word('0');
      f.units = _word('f' * 64);
      expect(
        (await f.read(Asset.eth)).amount,
        ((BigInt.one << 256) - BigInt.one).toString(),
      );
      f.decimals = _word('ff');
      f.units = _word('1');
      expect((await f.read(Asset.bnb)).amount, '0.${'0' * 254}1');
      f.units = _word('0');
      expect((await f.read(Asset.bnb)).amount, '0');
    },
  );

  test(
    'EOAs, malformed ABI words, and unknown decimals never imply zero',
    () async {
      for (final code in ['0x', '0xabc', '0xgg']) {
        f.code = code;
        await expectLater(f.read(Asset.bnb), _bad);
      }
      expect(f.methods, isNot(contains('eth_call')));
      f.code = '0x6000';
      for (final scale in ['0x', '0x12', _word('100'), '0x${'0' * 65}']) {
        f.decimals = scale;
        await expectLater(f.read(Asset.eth), _bad);
      }
      f.decimals = _word('6');
      f.units = '0x';
      await expectLater(f.read(Asset.eth), _bad);
    },
  );

  test(
    'SPL Token and Token-2022 sum exact integer balances across all owned accounts',
    () async {
      for (final program in [_spl, _modern]) {
        f.program = program;
        f.owned = [
          _account(_first, '9007199254740993', program: program),
          _account(_second, '8', program: program, state: 'frozen'),
        ];
        final amount = await f.read(Asset.sol);
        expect(amount.decimals, 6);
        expect(amount.amount, '9007199254.741001');
        expect(f.args['getAccountInfo']!.last, [
          _mint,
          {'commitment': 'finalized', 'encoding': 'jsonParsed'},
        ]);
        expect(f.args['getTokenAccountsByOwner']!.last, [
          _wallet,
          {'mint': _mint},
          {
            'commitment': 'finalized',
            'encoding': 'jsonParsed',
            'minContextSlot': 850,
          },
        ]);
      }
      expect(f.hosts, {'https://api.mainnet-beta.solana.com'});
      expect(f.methods.toSet(), {
        'getGenesisHash',
        'getAccountInfo',
        'getTokenAccountsByOwner',
      });
    },
  );

  test('Only an initialized mint can report an empty balance', () async {
    expect((await f.read(Asset.sol)).amount, '0');
    final mint = {'supply': '100', 'isInitialized': true, 'decimals': 6};
    for (final bad in [
      _tokenData(_spl, 'account', mint),
      _tokenData('another-program', 'mint', mint),
      _tokenData(_spl, 'mint', {...mint, 'isInitialized': false}),
      _tokenData(_spl, 'mint', {...mint, 'decimals': 256}),
      _tokenData(_spl, 'mint', {...mint, 'supply': '18446744073709551616'}),
    ]) {
      f.mint = bad;
      await expectLater(f.read(Asset.sol), _bad);
    }
    expect(f.args['getTokenAccountsByOwner'], hasLength(1));
  });

  test(
    'Foreign, duplicate, malformed or stale Solana accounts fail the entire read',
    () async {
      final good = _account(_first, '1');
      for (final bad in [
        good,
        _account(_second, '1', program: _modern),
        _account(_second, '1', wallet: _first),
        _account(_second, '1', mint: _first),
        _account(_second, '1', state: 'uninitialized'),
        _account(_second, '1', decimals: 5),
        _account(_second, '01'),
        _account(_second, 1.0),
        _account(_second, '18446744073709551615'),
      ]) {
        f.owned = [good, bad];
        await expectLater(f.read(Asset.sol), _bad);
      }
      f.owned = [];
      f.slot = 849;
      await expectLater(f.read(Asset.sol), _bad);
    },
  );

  test(
    'Token-2022 special balances never silently become standard UI amounts',
    () async {
      f.program = _modern;
      for (final extension in [
        'scaledUiAmountConfig',
        'interestBearingConfig',
        'unparseableExtension',
      ]) {
        f.mint = _tokenData(_modern, 'mint', {
          'supply': '100',
          'isInitialized': true,
          'decimals': 6,
          'extensions': [
            {'extension': extension},
          ],
        });
        await expectLater(f.read(Asset.sol), _bad);
      }
      f.mint = _tokenData(_modern, 'mint', {
        'supply': '100',
        'isInitialized': true,
        'decimals': 6,
        'extensions': [
          {'extension': 'confidentialTransferMint'},
          {'extension': 'metadataPointer'},
        ],
      });
      expect((await f.read(Asset.sol)).amount, '0');
      f.owned = [
        _account(
          _second,
          '1',
          program: _modern,
          extension: 'confidentialTransferAccount',
        ),
      ];
      await expectLater(f.read(Asset.sol), _bad);
    },
  );

  test(
    'Ledger and peer are pinned even across empty XRPL trust-line pages',
    () async {
      f.lines.addAll([
        _page([], marker: 'A1,2'),
        _page([_line('42', currency: 'usd')], marker: 'A2,3'),
        _page([_line('-1.234567890123456e-9')]),
      ]);
      final result = await f.read(Asset.xrp);
      expect(result.amount, '-0.000000001234567890123456');
      expect(result.decimals, isNull);
      expect(f.args['account_info']!.single.single, {
        'account': _issuer,
        'ledger_index': 3000,
      });
      expect(f.args['account_lines']!.map((p) => (p.single as Map)['marker']), [
        null,
        'A1,2',
        'A2,3',
      ]);
      for (final request in f.args['account_lines']!) {
        final params = request.single as Map;
        expect(params['account'], _xrp);
        expect(params['peer'], _issuer);
        expect(params['ledger_index'], 3000);
      }
      expect(f.hosts, {'https://s1.ripple.com:51234'});
    },
  );

  test(
    'XRP trust-line values preserve decimal extremes and distinguish currency codes',
    () async {
      for (final (raw, expected) in [
        ('1e-81', '0.${'0' * 80}1'),
        ('-0', '0'),
        ('2.5000', '2.5'),
        ('9.999999999999999E+95', '${'9' * 16}${'0' * 80}'),
        ('120000000000000000000', '120000000000000000000'),
      ]) {
        f.lines.add(_page([_line(raw, currency: _rlusd)]));
        expect(
          (await f.read(Asset.xrp, currency: _rlusd.toLowerCase())).amount,
          expected,
        );
      }
      f.lines.add(_page([_line('5', currency: 'usd')]));
      expect((await f.read(Asset.xrp)).amount, '0');
    },
  );

  test(
    'Unknown XRPL issuer fails. Empty validated list and proven unfunded wallet show zero',
    () async {
      f.issuerMissing = true;
      await expectLater(f.read(Asset.xrp), _bad);
      expect(f.args['account_lines'], isNull);
      f.issuerMissing = false;
      expect((await f.read(Asset.xrp)).amount, '0');
      f.lines.add(_absent);
      await expectLater(f.read(Asset.xrp), _bad);
      f.walletMissing = true;
      f.lines.add(_absent);
      expect((await f.read(Asset.xrp)).amount, '0');
      expect(f.args['account_info']!.last.single, {
        'account': _xrp,
        'ledger_index': 3000,
      });
    },
  );

  test(
    'XRPL rejects conflicts, repeated markers, invalid precision and unvalidated data',
    () async {
      for (final bad in [
        {..._page([]), 'validated': false},
        {..._page([]), 'ledger_hash': 'B' * 64},
        {..._page([]), 'ledger_index': 3001},
        {..._page([]), 'account': _issuer},
        _page([_line('1', issuer: _xrp)]),
        _page([_line('1'), _line('2')]),
        _page([], marker: ''),
        for (final invalid in [
          'NaN',
          '-inf',
          '1e-82',
          '1e96',
          '12345678901234567',
          '1.2.3',
          1.0,
        ])
          _page([_line(invalid)]),
      ]) {
        f.lines.add(bad);
        await expectLater(f.read(Asset.xrp), _bad);
      }
      f.lines.addAll([_page([], marker: 'same'), _page([], marker: 'same')]);
      await expectLater(f.read(Asset.xrp), _bad);
      f.lines.addAll([_page([], marker: 'next'), _absent]);
      await expectLater(f.read(Asset.xrp), _bad);
    },
  );

  test('An interrupted request cannot continue after session close', () async {
    final first = Completer<Object?>();
    final calls = <String>[];
    final rpc = NativeRpc(
      post: (_, body) {
        calls.add(body['method'] as String);
        return first.future;
      },
    );
    final reading = rpc.readToken(_watch(Asset.eth), _evm);
    rpc.close();
    first.complete({'jsonrpc': '2.0', 'id': 1, 'result': '0x1'});
    await expectLater(reading, _bad);
    expect(calls, ['eth_chainId']);
  });
}
