// Scripted public data only. Never sign or submit a payment.
import 'dart:convert';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/wallet.dart'
    show associatedTokenAddress, solanaTokenMessage;
import 'package:flutter_test/flutter_test.dart';

import 'native_rpc_test.dart'
    show
        Stub,
        bad,
        eid,
        xid,
        sid,
        evm,
        evmTo,
        sol,
        solTo,
        xrp,
        xrpTo,
        million,
        millionCall,
        word,
        topic,
        transferTopic;

const _mint = 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v';
const _account1 = 'So11111111111111111111111111111111111111112';
const _account2 = '44ZsKstjBY52Zz1iB9Q9HqVPbpK4d6BqAJgqshz1bXPs';
const _classic = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const _modern = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const _issuer = 'rMwjYedjc7qqtKYVLiAccJSmCwih4LnE2q';
const _spl = TokenSpec(
  network: Asset.sol,
  address: _mint,
  symbol: 'USD',
  decimals: 6,
);
const _issued = TokenSpec(
  network: Asset.xrp,
  address: _issuer,
  symbol: 'USD',
  currency: 'USD',
  decimals: 96,
);
final _dollars = _issued.parseAmount('1.2');
TokenSpec _erc(Asset asset) => TokenSpec(
  network: asset,
  address: WatchedToken.parse(
    network: asset,
    address: '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48',
    symbol: 'USD',
  ).address,
  symbol: 'USD',
  decimals: 6,
);

typedef Json = Map<String, Object?>;

class _Fixture extends Stub {
  String program = _classic;
  String? extension;
  int slot = 100;
  int lamports = 10000000;
  final accounts = <String, String>{_account1: '800000', _account2: '600000'};
  final flagsBySource = <String, String>{};
  bool create = true;
  String ataOwner = solTo;
  int rent = 2039280;
  final issuerFields = <String, Object?>{};
  final lines = <String, Json>{
    xrp: {'balance': '1.25', 'limit': '100'},
    xrpTo: {'balance': '0', 'limit': '5'},
  };
  Json parsed(String type, Json info) => {
    'owner': program,
    'executable': false,
    'data': {
      'program': program == _classic ? 'spl-token' : 'spl-token-2022',
      'parsed': {'type': type, 'info': info},
    },
  };
  Json account(String key, String owner, String units) => parsed('account', {
    'mint': _mint,
    'owner': owner,
    'state': flagsBySource[key] ?? 'initialized',
    'tokenAmount': {'amount': units, 'decimals': 6},
    if (program == _modern)
      'extensions': [
        {'extension': 'immutableOwner'},
      ],
  });
  @override
  Object? answer(Uri url, String method, List<Object?> args) {
    if (responses.containsKey(method)) return responses[method];
    final current = {'slot': slot};
    switch (method) {
      case 'eth_getCode':
        return args.first == evmTo ? '0x' : '0x6000';
      case 'eth_blockNumber':
        return '0x2f5';
      case 'eth_estimateGas':
        return (args.first as Map)['data'] == null ? '0x5208' : '0xc350';
      case 'getAccountInfo':
        return {
          'context': current,
          'value': parsed('mint', {
            'isInitialized': true,
            'decimals': 6,
            'supply': '18446744073709551615',
            if (extension != null)
              'extensions': [
                {'extension': extension},
              ],
          }),
        };
      case 'getTokenAccountsByOwner':
        return {
          'context': current,
          'value': [
            for (final pair in accounts.entries)
              {
                'pubkey': pair.key,
                'account': account(pair.key, sol, pair.value),
              },
          ],
        };
      case 'getMultipleAccounts':
        return {
          'context': current,
          'value': [
            system(lamports),
            null,
            create ? null : account('target', ataOwner, '0'),
          ],
        };
      case 'getMinimumBalanceForRentExemption':
        return args.first == 0 ? 890880 : rent;
      case 'simulateTransaction':
        return {
          'context': current,
          'value': {'err': null},
        };
      case 'account_info':
        final result = super.answer(url, method, args) as Json;
        if ((args.first as Map)['account'] == _issuer) {
          (result['account_data'] as Json).addAll(issuerFields);
        }
        return result;
      case 'account_lines':
        final wallet = (args.first as Map)['account'] as String;
        return {
          'status': 'success',
          'account': wallet,
          'validated': true,
          'ledger_index': height,
          'lines': [
            if (lines.containsKey(wallet))
              {
                'account': _issuer,
                'currency': 'USD',
                'quality_in': 0,
                'quality_out': 0,
                ...lines[wallet]!,
              },
          ],
        };
      default:
        return super.answer(url, method, args);
    }
  }
}

NativeReservation _hold(NativePlan p, {BigInt? cap, BigInt? gas}) =>
    NativeReservation(
      asset: p.asset,
      id: p.asset == Asset.sol
          ? sid
          : p.asset == Asset.xrp
          ? xid
          : eid,
      cap: p.trustSet ? null : cap ?? p.balanceBefore! - p.amount,
      gasCap: gas ?? p.feeBalanceBefore! - p.fee - (p.rent ?? BigInt.zero),
      token: p.token,
      amount: p.amount,
      fee: p.fee,
      time: 123,
      nonce: p.nonce,
      to: p.to,
      tag: p.tag,
      rent: p.rent,
      trustSet: p.trustSet,
    );
Json _evmTx(NativePlan p) => {
  'hash': eid,
  'from': evm,
  'to': p.token!.address,
  'blockNumber': '0x8',
  'blockHash': eid,
  'input': millionCall,
  'value': '0x0',
  'gas': '0xea60',
  'nonce': '0x1',
  'gasPrice': '0x3b9aca00',
  'chainId': p.asset == Asset.eth ? '0x1' : '0x38',
};

void main() {
  late _Fixture s;
  late NativeRpc rpc;
  setUp(() {
    s = _Fixture();
    rpc = s.rpc;
  });
  tearDown(() {
    expect(
      s.calls.any(
        {'submit', 'sendTransaction', 'eth_sendRawTransaction'}.contains,
      ),
      isFalse,
    );
    rpc.close();
  });
  for (final network in [Asset.eth, Asset.bnb]) {
    test(
      '${network.symbol} checks contract, scale, recipient, simulation, nonce and fee',
      () async {
        final t = _erc(network);
        s.responses['0xa9059cbb'] = word('1');
        final plan = await rpc.prepareToken(
          t,
          evm,
          evmTo,
          million,
          level: NativeFee.boosted,
        );
        expect(plan.nonce, 1);
        expect(plan.gasPrice, BigInt.from(1250000000));
        expect(plan.gasLimit, 60000);
        expect(plan.balanceBefore, million);
        expect(plan.fee, BigInt.from(75000000000000));
        expect(plan.token, t);
        expect(s.ethCalls.last, {
          'from': evm,
          'to': t.address,
          'value': '0x0',
          'data': millionCall,
          'gasPrice': '0x4a817c80',
        });
        expect(s.urls.map((u) => u.host).toSet(), {
          network == Asset.eth
              ? 'ethereum-rpc.publicnode.com'
              : 'bsc-dataseed.bnbchain.org',
        });
        await rpc.recheck(plan);
        s.responses['eth_estimateGas'] = '0xc351';
        await expectLater(rpc.recheck(plan), bad);
      },
    );
    test(
      '${network.symbol} native currency sees the token gas cap and verifies its pending nonce',
      () async {
        final t = _erc(network);
        final plan = await rpc.prepareToken(t, evm, evmTo, million);
        final gas = BigInt.from(100000000000000);
        final hold = _hold(plan, gas: gas);
        rpc.bindPending(() => [hold]);
        s.pendingNonce = '0x2';
        s.waiting[eid] = {
          ..._evmTx(plan),
          'blockNumber': null,
          'blockHash': null,
        };
        final native = await rpc.prepare(network, evm, evmTo, million);
        expect(native.nonce, 2);
        expect(native.balanceBefore, gas);
        await expectLater(rpc.prepareToken(t, evm, evmTo, BigInt.one), bad);
        s.waiting[eid]!['to'] = evmTo;
        await expectLater(rpc.recheck(native), bad);
      },
    );
    test(
      '${network.symbol} finalized receipt requires the exact reviewed ERC transfer',
      () async {
        final t = _erc(network);
        final plan = await rpc.prepareToken(t, evm, evmTo, million);
        final hold = _hold(plan);
        s.waiting[eid] = _evmTx(plan);
        final event = <String, Object?>{
          'transactionHash': eid,
          'blockNumber': '0x8',
          'blockHash': eid,
          'removed': false,
          'address': t.address,
          'topics': [transferTopic, topic(evm), topic(evmTo)],
          'data': word('f4240'),
        };
        final receipt = <String, Object?>{
          'transactionHash': eid,
          'blockNumber': '0x8',
          'blockHash': eid,
          'status': '0x1',
          'from': evm,
          'to': t.address,
          'logs': [
            {
              'address': t.address,
              'topics': [word('3')],
            },
            event,
          ],
        };
        s.responses['eth_getTransactionReceipt'] = receipt;
        expect(await rpc.tokenStatus(hold, evm), NativeStatus.success);
        event['data'] = word('1');
        await expectLater(rpc.tokenStatus(hold, evm), bad);
        receipt['status'] = '0x0';
        receipt['logs'] = [];
        expect(await rpc.tokenStatus(hold, evm), NativeStatus.failed);
      },
    );
  }
  test(
    'EVM token approvals fail before signing when network, amount, fee or simulation is unsafe',
    () async {
      final token = _erc(Asset.eth);
      Future<NativePlan> plan() => rpc.prepareToken(token, evm, evmTo, million);
      await expectLater(
        rpc.prepareToken(token, evm, token.address, BigInt.one),
        bad,
      );
      await expectLater(
        rpc.prepareToken(
          const TokenSpec(
            network: Asset.eth,
            address: usdtContract,
            symbol: 'T',
            decimals: 6,
          ),
          evm,
          evmTo,
          million,
        ),
        bad,
      );
      expect(s.calls, isEmpty);
      s.wrongChain = true;
      await expectLater(plan(), bad);
      expect(s.calls, ['eth_chainId']);
      s.wrongChain = false;
      for (final pair in {
        'eth_getBalance': '0x1',
        '0x313ce567': word('9'),
        '0x70a08231': word('1'),
        '0xa9059cbb': word('0'),
        'eth_estimateGas': '0x3d091',
        'eth_getCode': '0x6000',
      }.entries) {
        s.responses[pair.key] = pair.value;
        await expectLater(plan(), bad);
        s.responses.clear();
      }
    },
  );
  test(
    'ERC payment shares pending ETH and USDT reservations but keeps separate units',
    () async {
      final token = _erc(Asset.eth);
      final gas = BigInt.from(100000000000000);
      final hold = NativeReservation(
        asset: Asset.usdt,
        id: eid,
        cap: BigInt.zero,
        gasCap: gas,
        nonce: 0,
        amount: million,
        fee: BigInt.from(60000000000000),
        time: 123,
        to: evmTo,
      );
      rpc.bindPending(() => [hold]);
      final plan = await rpc.prepareToken(token, evm, evmTo, million);
      expect(plan.balanceBefore, million);
      expect(plan.feeBalanceBefore, gas);
      rpc.bindPending(() => []);
      await expectLater(rpc.recheck(plan), bad);
    },
  );
  for (final program in [_classic, _modern]) {
    test(
      'SPL ${program == _classic ? "classic" : "2022"} fee is quoted and simulated for exact sources and account creation',
      () async {
        s.program = program;
        if (program == _modern) s.extension = 'metadataPointer';
        s.responses['getFeeForMessage'] = {'value': 7500};
        final p = await rpc.prepareToken(
          _spl,
          sol,
          solTo,
          million,
          level: NativeFee.priority,
        );
        expect(p.tokenProgram, program);
        expect(p.balanceBefore, BigInt.from(1400000));
        expect(p.sources, {
          _account1: BigInt.from(800000),
          _account2: BigInt.from(200000),
        });
        expect(p.fee, BigInt.from(7500));
        expect(p.rent, BigInt.from(2039280));
        expect(
          s.params['getMinimumBalanceForRentExemption']!.first,
          program == _classic ? 165 : 170,
        );
        final message = solanaTokenMessage(p);
        expect(s.params['getFeeForMessage']!.first, base64Encode(message));
        final sim = s.params['simulateTransaction']!;
        expect(
          sim.first,
          base64Encode([1, ...List<int>.filled(64, 0), ...message]),
        );
        expect((sim.last as Map)['sigVerify'], isFalse);
        expect((sim.last as Map)['replaceRecentBlockhash'], isFalse);
        await rpc.recheck(p);
        s.create = false;
        await expectLater(rpc.recheck(p), bad);
        final destination = associatedTokenAddress(solTo, _mint, program);
        expect(
          (s.params['getMultipleAccounts']!.first as List).last,
          destination,
        );
      },
    );
  }
  test(
    'SPL recheck cannot select different accounts or accept a failed simulation',
    () async {
      s.create = false;
      final p = await rpc.prepareToken(_spl, sol, solTo, million);
      expect(p.rent, isNull);
      s.accounts[_account1] = '600000';
      s.accounts[_account2] = '800000';
      await expectLater(rpc.recheck(p), bad);
      s.accounts[_account1] = '800000';
      s.accounts[_account2] = '600000';
      s.responses['simulateTransaction'] = {
        'context': {'slot': 100},
        'value': {
          'err': {
            'InstructionError': [1, 'fail'],
          },
        },
      };
      await expectLater(rpc.recheck(p), bad);
      s.responses.clear();
      s.ataOwner = sol;
      await expectLater(rpc.recheck(p), bad);
    },
  );
  test(
    'SPL rejects frozen sources, unsupported extensions, short rent and expired hashes',
    () async {
      Future<NativePlan> plan() => rpc.prepareToken(_spl, sol, solTo, million);
      s.flagsBySource[_account1] = 'frozen';
      await expectLater(plan(), bad);
      s.flagsBySource.clear();
      s.program = _modern;
      for (final ext in [
        'transferFeeConfig',
        'transferHook',
        'nonTransferable',
        'permanentDelegate',
        'unknown',
      ]) {
        s.extension = ext;
        await expectLater(plan(), bad);
      }
      s.extension = null;
      s.lamports = 2300000;
      await expectLater(plan(), bad);
      s.lamports = 10000000;
      s.rent = 5000001;
      await expectLater(plan(), bad);
      s.rent = 2039280;
      s.responses['getBlockHeight'] = 145;
      await expectLater(plan(), bad);
    },
  );
  test('SPL cap limits spendable tokens and SOL independently', () async {
    s.accounts.remove(_account2);
    s.create = false;
    final p = await rpc.prepareToken(_spl, sol, solTo, BigInt.from(700000));
    final hold = _hold(p);
    rpc.bindPending(() => [hold]);
    await expectLater(
      rpc.prepareToken(_spl, sol, solTo, BigInt.from(100001)),
      bad,
    );
    final next = await rpc.prepareToken(_spl, sol, solTo, BigInt.from(100000));
    expect(next.balanceBefore, BigInt.from(100000));
    expect(next.feeBalanceBefore, BigInt.from(9995000));
    final quote = await rpc.quote(Asset.sol, sol);
    expect(quote.maximum, BigInt.from(9990000 - 890880));
  });
  test(
    'Finalized SOL token receipt verifies authority, exact source debit and recipient ATA credit',
    () async {
      final plan = await rpc.prepareToken(_spl, sol, solTo, million);
      final hold = _hold(plan);
      final destination = associatedTokenAddress(solTo, _mint, _classic);
      Json entry(int index, String owner, String amount) => {
        'accountIndex': index,
        'mint': _mint,
        'owner': owner,
        'programId': _classic,
        'uiTokenAmount': {'amount': amount, 'decimals': 6},
      };
      final status = <String, Object?>{
        'slot': 130,
        'confirmationStatus': 'confirmed',
        'err': null,
      };
      s.responses['getSignatureStatuses'] = {
        'value': [status],
      };
      expect(await rpc.tokenStatus(hold, sol), NativeStatus.pending);
      expect(s.calls, isNot(contains('getTransaction')));
      status['confirmationStatus'] = 'finalized';
      final credit = entry(3, solTo, '1000000');
      s.responses['getTransaction'] = {
        'slot': 130,
        'transaction': {
          'signatures': [sid],
          'message': {
            'accountKeys': [
              {'pubkey': sol, 'signer': true},
              {'pubkey': _account1},
              {'pubkey': _account2},
              {'pubkey': destination},
            ],
          },
        },
        'meta': {
          'err': null,
          'fee': 5000,
          'preTokenBalances': [
            entry(1, sol, '800000'),
            entry(2, sol, '600000'),
          ],
          'postTokenBalances': [
            entry(1, sol, '0'),
            entry(2, sol, '400000'),
            credit,
          ],
        },
      };
      expect(await rpc.tokenStatus(hold, sol), NativeStatus.success);
      credit['uiTokenAmount'] = {'amount': '999999', 'decimals': 6};
      await expectLater(rpc.tokenStatus(hold, sol), bad);
    },
  );

  test(
    'XRPL checks issued balance, trust limit, separate native reserve, tag and sequence',
    () async {
      final w = WatchedToken.parse(
        network: Asset.xrp,
        address: _issuer,
        symbol: 'USD',
        currency: 'USD',
      );
      final read = await rpc.readToken(w, xrp);
      expect(read.amount, '1.25');
      expect(read.trustLimit, '100');
      s.flags = 0x00020000;
      await expectLater(rpc.prepareToken(_issued, xrp, xrpTo, _dollars), bad);
      final p = await rpc.prepareToken(
        _issued,
        xrp,
        xrpTo,
        _dollars,
        tag: 0,
        level: NativeFee.priority,
      );
      expect(p.tag, 0);
      expect(p.nonce, 8);
      expect(p.lastLedger, 1020);
      expect(p.balanceBefore, _issued.parseAmount('1.25'));
      expect(p.feeBalanceBefore, BigInt.from(5000000));
      expect(p.fee, BigInt.from(18));
      expect(p.rent, isNull);
      await rpc.recheck(p);
      s.lines[xrpTo]!['limit'] = '1';
      await expectLater(rpc.recheck(p), bad);
      s.lines[xrpTo]!['limit'] = '5';
      s.xrpBalance = 1400010;
      await expectLater(rpc.recheck(p), bad);
    },
  );
  test(
    'XRPL refuses missing or frozen trust lines, transfer fees, unauthorized lines and issuer destinations',
    () async {
      Future<NativePlan> plan() =>
          rpc.prepareToken(_issued, xrp, xrpTo, _dollars);
      await expectLater(rpc.prepareToken(_issued, xrp, _issuer, _dollars), bad);
      for (final pair in {
        'TransferRate': 1002000000,
        'Flags': 0x00400000,
      }.entries) {
        s.issuerFields[pair.key] = pair.value;
        await expectLater(plan(), bad);
        s.issuerFields.clear();
      }
      for (final field in ['freeze_peer', 'freeze', 'deep_freeze_peer']) {
        s.lines[xrpTo]![field] = true;
        await expectLater(plan(), bad);
        s.lines[xrpTo]!.remove(field);
      }
      s.issuerFields['Flags'] = 0x00040000;
      await expectLater(plan(), bad);
      s.lines[xrp]!['peer_authorized'] = true;
      s.lines[xrpTo]!['peer_authorized'] = true;
      await plan();
      s.lines.remove(xrpTo);
      await expectLater(plan(), bad);
    },
  );
  test(
    'Explicit TrustSet reserves only the possible increment and never reduces a limit',
    () async {
      s.lines.remove(xrp);
      final p = await rpc.prepareTrust(
        _issued,
        xrp,
        _issued.parseAmount('100'),
      );
      expect(p.trustSet, isTrue);
      expect(p.to, _issuer);
      expect(p.rent, BigInt.from(200000));
      expect(p.balanceBefore, BigInt.zero);
      await rpc.recheck(p);
      s.lines[xrp] = {'limit': '50', 'balance': '0'};
      await expectLater(rpc.recheck(p), bad);
      final increase = await rpc.prepareTrust(
        _issued,
        xrp,
        _issued.parseAmount('100'),
      );
      expect(increase.rent, isNull);
      await expectLater(
        rpc.prepareTrust(_issued, xrp, _issued.parseAmount('50')),
        bad,
      );
      rpc.bindPending(() => [_hold(increase)]);
      await expectLater(
        rpc.prepareTrust(_issued, xrp, _issued.parseAmount('150')),
        bad,
      );
    },
  );
  test(
    'XRPL pending issued payment consumes its fee and sequence, never token units as drops',
    () async {
      final p = await rpc.prepareToken(_issued, xrp, xrpTo, _dollars);
      final hold = _hold(p);
      rpc.bindPending(() => [hold]);
      s.xrpQueue = {
        'txn_count': 1,
        'lowest_sequence': 8,
        'highest_sequence': 8,
        'auth_change_queued': false,
        'max_spend_drops_total': '12',
        'transactions': [
          {
            'seq': 8,
            'fee': '12',
            'max_spend_drops': '12',
            'auth_change': false,
          },
        ],
      };
      final next = await rpc.prepare(Asset.xrp, xrp, xrpTo, million);
      expect(next.nonce, 9);
      expect(next.balanceBefore, BigInt.from(4999988));
      await expectLater(rpc.prepareToken(_issued, xrp, xrpTo, _dollars), bad);
    },
  );
  test(
    'SPL simulation cannot exceed the reviewed fee and ATA deposit',
    () async {
      final quote = await rpc.prepareToken(_spl, sol, solTo, million);
      final balances = <String, Object?>{
        'err': null,
        'fee': 5000,
        'preBalances': [10000000, 0],
        'postBalances': [10000000 - 5000 - s.rent, s.rent],
      };
      s.responses['simulateTransaction'] = {
        'context': {'slot': s.slot},
        'value': balances,
      };
      await rpc.recheck(quote);
      balances['postBalances'] = [10000000 - 5001 - s.rent, s.rent + 1];
      await expectLater(rpc.recheck(quote), bad);
      balances['postBalances'] = [10000000 - 5000 - s.rent, s.rent];
      s.slot++;
      await expectLater(rpc.recheck(quote), bad);
    },
  );
  test(
    'An issued payment cannot round away in a larger recipient balance',
    () async {
      s.lines[xrpTo] = {
        'balance': '1000000000000000',
        'limit': '2000000000000000',
      };
      await expectLater(rpc.prepareToken(_issued, xrp, xrpTo, _dollars), bad);
      await rpc.prepareToken(_issued, xrp, xrpTo, _issued.parseAmount('1'));
    },
  );
  test(
    'XRPL receive state distinguishes restricted lines from limits that can be increased',
    () async {
      final w = WatchedToken.parse(
        network: Asset.xrp,
        address: _issuer,
        symbol: 'USD',
        currency: 'USD',
      );
      Future<TokenReading> read() => rpc.readToken(w, xrp);
      expect((await read()).canReceive, isTrue);
      s.issuerFields['Flags'] = 0x00040000;
      final unauthorized = await read();
      expect(unauthorized.canReceive, isFalse);
      expect(unauthorized.receiveIssue, contains('authorize'));
      s.lines[xrp]!['peer_authorized'] = true;
      expect((await read()).canReceive, isTrue);
      s.issuerFields['Flags'] = 0x00400000;
      expect((await read()).receiveIssue, contains('frozen'));
      s.issuerFields.clear();
      s.lines[xrp]!['freeze_peer'] = true;
      final frozen = await read();
      expect(frozen.canReceive, isFalse);
      expect(frozen.receiveIssue, contains('frozen'));
      s.lines[xrp] = {'balance': '1', 'limit': '1'};
      final full = await read();
      expect(full.canReceive, isFalse);
      expect(full.receiveIssue, isNull);
      s.lines.remove(xrp);
      final absent = await read();
      expect(absent.canReceive, isFalse);
      expect(absent.trustLimit, isNull);
      expect(absent.receiveIssue, isNull);
    },
  );
  for (final trust in [true, false]) {
    test(
      'XRPL validated ${trust ? "TrustSet" : "Payment"} must match the reviewed amount and issuer',
      () async {
        final p = trust
            ? await rpc.prepareTrust(_issued, xrp, _issued.parseAmount('200'))
            : await rpc.prepareToken(_issued, xrp, xrpTo, _dollars);
        final amount = {
          'issuer': _issuer,
          'currency': 'USD',
          'value': trust ? '200' : '1.2',
        };
        final result = <String, Object?>{
          'status': 'success',
          'hash': xid,
          'validated': true,
          'ledger_index': 1003,
          'Account': xrp,
          'Sequence': 8,
          'Fee': '12',
          'TransactionType': trust ? 'TrustSet' : 'Payment',
          'Flags': trust ? 0x80020000 : 0x80000000,
          if (trust)
            'LimitAmount': amount
          else ...{
            'Amount': amount,
            'SendMax': amount,
            'Destination': xrpTo,
          },
          'meta': {
            'TransactionResult': 'tesSUCCESS',
            if (!trust) 'delivered_amount': amount,
          },
        };
        s.responses['tx'] = result;
        expect(await rpc.tokenStatus(_hold(p), xrp), NativeStatus.success);
        result[trust ? 'LimitAmount' : 'SendMax'] = {
          ...amount,
          'issuer': xrpTo,
        };
        await expectLater(rpc.tokenStatus(_hold(p), xrp), bad);
      },
    );
  }
}
