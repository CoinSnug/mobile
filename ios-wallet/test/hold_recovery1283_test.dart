// End-to-end reservation transitions with the production session and RPC.
// Only public test vectors, in-memory storage and intercepted RPC responses.
import 'dart:async';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart';
import 'package:coinsnug_btc/native_session.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'native_rpc_test.dart' show Stub, bad, eid, evm, evmTo, sol, xrp;
import 'wallet_test.dart' as vector;

const _local = MethodChannel('test.coinsnug.recovery1283');
const _eth = Asset.eth;
const _one = 1000000000000000000;
final _max = '$eid:0:-:1:999979000000000000:21000000000000:1700000000';
final _other = '0x${'b' * 64}:$_one:-:0:100:21000000000000:1699999999';
final _block = '0x${'c' * 64}';
String _hex(int value) => '0x${value.toRadixString(16)}';

class _Wallet {
  _Wallet() {
    final bus =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bus.setMockMethodCallHandler(NativeSession.observation, (c) async => true);
    bus.setMockMethodCallHandler(_local, (call) async {
      if (call.method == 'readNativeHolds')
        return {if (stored.isNotEmpty) 'ETH': stored};
      if (call.method == 'readTokens') return [];
      if (call.method != 'replaceNativeHold') throw StateError(call.method);
      final args = (call.arguments as List).cast<String>();
      if (args[0] != 'fixture' || args[1] != 'ETH' || args[2] != stored)
        return false;
      if (rejectStorage) return false;
      final undo = args.length == 5 && args.last == 'undo-preflight';
      if (!undo && args.length != 4) return false;
      stored = args[3];
      final edit = undo
          ? 'undo'
          : stored.contains('~R:')
          ? 'save'
          : 'settle';
      events.add(edit);
      if (edit == 'save' && failBefore) rejectIdentity = true;
      return true;
    });
    addTearDown(() {
      bus.setMockMethodCallHandler(_local, null);
      bus.setMockMethodCallHandler(NativeSession.observation, null);
    });
  }
  final public = Stub();
  final events = <String>[];
  final queried = <String>{};
  final shown = <BigInt?>[];
  bool failBefore = false,
      rejectIdentity = false,
      lostReply = false,
      rejectStorage = false,
      conflict = false,
      consumed = false,
      noBalance = false;
  int balance = _one;
  String stored = _max;
  String? winner;
  int approvals = 0;
  String? get replacement =>
      stored.contains('~R:') ? stored.split('~R:').last.split(':').first : null;
  int get price => int.parse(stored.split('~R:').last.split(':').last);

  Future<Object?> post(Uri url, Map<String, Object?> body) async {
    final method = body['method'];
    final args = body['params'] as List;
    final secondary = url.host == 'eth.drpc.org';
    Map<String, Object?> reply(Object? value) => {
      'id': body['id'],
      'jsonrpc': '2.0',
      'result': value,
    };
    if (method == 'eth_chainId' && rejectIdentity) {
      rejectIdentity = false;
      return reply('0x38');
    }
    if (method == 'eth_sendRawTransaction') {
      events.add('submit');
      expectSync(secondary, false);
      expectSync(replacement, isNotNull);
      if (lostReply) throw TimeoutException('simulated');
      return reply(replacement);
    }
    if (method == 'eth_getBalance' && url.host != 'bsc-dataseed.bnbchain.org') {
      if (noBalance) throw TimeoutException('simulated');
      return reply(_hex(balance));
    }
    if (method == 'eth_getTransactionCount') {
      if (args.last == 'finalized') queried.add(url.host);
      return reply(consumed ? '0x2' : '0x1');
    }
    if (method == 'eth_getBlockByNumber') {
      return reply({
        'number': '0x9',
        'hash': secondary && conflict ? '0x${'d' * 64}' : _block,
        'transactions': [if (winner != null) winner],
      });
    }
    if (method == 'eth_getTransactionReceipt' ||
        method == 'eth_getTransactionByHash') {
      if (winner == null || args.first != winner) return reply(null);
      final original = winner == eid;
      final unitPrice = original ? 1000000000 : price;
      final receipt = method == 'eth_getTransactionReceipt';
      return reply({
        'blockNumber': '0x9',
        'blockHash': _block,
        'transactionIndex': '0x0',
        'from': evm,
        'to': original ? evmTo : evm,
        if (receipt) ...{
          'transactionHash': winner,
          'status': '0x1',
          'gasUsed': '0x5208',
          'effectiveGasPrice': _hex(unitPrice),
          'logs': [],
        } else ...{
          'hash': winner,
          'nonce': '0x1',
          'chainId': '0x1',
          'type': '0x0',
          'value': original ? _hex(999979000000000000) : '0x0',
          'gas': '0x5208',
          'gasPrice': _hex(unitPrice),
          'input': '0x',
        },
      });
    }
    return public.post(url, body);
  }

  Future<NativeSession> open() async {
    late final NativeSession session;
    session = NativeSession(
      'fixture',
      const {
        Asset.eth: evm,
        Asset.usdt: evm,
        Asset.bnb: evm,
        Asset.sol: sol,
        Asset.xrp: xrp,
      },
      _local,
      () => NativeRpc(post: post),
      () => shown.add(session.balance(_eth)),
    );
    addTearDown(session.close);
    await session.restore();
    session.online();
    await settle();
    return session;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<CancellationQuote> review(NativeSession session) async {
    final row = session.pending.singleWhere((p) => p.id == eid);
    final quote = await session.reviewRecovery(row);
    expect(quote, isNotNull);
    expect(quote!.hold, same(row));
    expect(quote.from, evm);
    expect(quote.hold.nonce, 1);
    expect(session.balance(_eth), BigInt.zero);
    return quote;
  }

  Future<void> attempt(NativeSession session, CancellationQuote quote) =>
      session.requestCancellation(quote, () async {
        approvals++;
        return vector.fixture();
      }, () => true);

  void reserved(NativeSession s) {
    expect(s.balance(_eth), BigInt.zero);
    expect(s.pending.any((r) => r.id == eid && r.cap == BigInt.zero), isTrue);
    expect(shown.whereType<BigInt>(), everyElement(BigInt.zero));
    expect(s.releaseFor(_eth, eid), isNull);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'A confirmed original outranks a stale quote and never causes a refund',
    () async {
      final wallet = _Wallet();
      final session = await wallet.open();
      final quote = await wallet.review(session);
      wallet
        ..balance = 0
        ..winner = eid
        ..consumed = true;
      await session.refresh();
      expect(session.statusFor(_eth, eid), NativeStatus.success);
      expect(session.releaseFor(_eth, eid), isNull);
      expect(session.balance(_eth), BigInt.zero);
      expect(wallet.shown.whereType<BigInt>(), everyElement(BigInt.zero));
      expect(wallet.stored, isEmpty);
      await expectLater(wallet.attempt(session, quote), bad);
      expect(wallet.approvals, 0);
      expect(wallet.events, ['settle']);
    },
  );

  test(
    'Divergent finalized blocks keep Max held; matching nonce proof removes only its row',
    () async {
      final wallet = _Wallet()
        ..stored = '$_other|$_max'
        ..consumed = true
        ..conflict = true;
      final session = await wallet.open();
      final row = session.pending.singleWhere((p) => p.id == eid);
      await expectLater(session.reviewRecovery(row), bad);
      wallet.reserved(session);
      expect(wallet.events, isEmpty);
      expect(wallet.queried, {'ethereum-rpc.publicnode.com', 'eth.drpc.org'});
      wallet
        ..conflict = false
        ..balance = 792315;
      expect(await session.reviewRecovery(row), isNull);
      await wallet.settle();
      expect(wallet.stored, _other);
      expect(session.pending.single.nonce, 0);
      expect(session.releaseFor(_eth, eid), HoldRelease.nonceUsed);
      expect(session.statusFor(_eth, eid), NativeStatus.released);
      expect(session.balance(_eth), BigInt.from(wallet.balance));
      expect(wallet.shown.whereType<BigInt>().toSet(), {
        BigInt.zero,
        BigInt.from(wallet.balance),
      });
      expect(wallet.events, ['settle']);
      expect(wallet.approvals, 0);
    },
  );

  test(
    'A first-attempt chain check failure undoes only the replacement marker',
    () async {
      final wallet = _Wallet()..failBefore = true;
      final session = await wallet.open();
      final quote = await wallet.review(session);
      await expectLater(
        wallet.attempt(session, quote),
        throwsA(
          isA<NativeError>().having(
            (e) => e.message,
            'reason',
            contains('did not start'),
          ),
        ),
      );
      await wallet.settle();
      expect(wallet.events, ['save', 'undo']);
      expect(wallet.stored, _max);
      expect(session.pending.single.replacementId, isNull);
      wallet.reserved(session);
      session.close();
      wallet.reserved(await wallet.open());
      expect(wallet.events, ['save', 'undo']);
    },
  );

  test(
    'Lost cancellation response survives restart; only two-node finality restores observed funds',
    () async {
      final wallet = _Wallet()..lostReply = true;
      final session = await wallet.open();
      final quote = await wallet.review(session);
      await expectLater(
        wallet.attempt(session, quote),
        throwsA(
          isA<NativeError>().having(
            (e) => e.message,
            'reason',
            contains('uncertain'),
          ),
        ),
      );
      await wallet.settle();
      expect(wallet.events, ['save', 'submit']);
      final replacement = wallet.replacement;
      expect(replacement, isNotNull);
      wallet.reserved(session);
      session.close();
      final reopened = await wallet.open();
      wallet.reserved(reopened);
      expect(reopened.pending.single.replacementId, replacement);
      expect(reopened.pending.single.replacementPrice, quote.gasPrice);
      wallet
        ..winner = replacement
        ..consumed = true
        ..conflict = true;
      await reopened.refresh();
      wallet.reserved(reopened);
      expect(wallet.events, ['save', 'submit']);
      wallet
        ..conflict = false
        ..balance = _one - quote.fee.toInt();
      await reopened.refresh();
      expect(reopened.releaseFor(_eth, eid), HoldRelease.cancelled);
      expect(reopened.statusFor(_eth, eid), NativeStatus.released);
      expect(reopened.pending, isEmpty);
      expect(wallet.stored, isEmpty);
      expect(reopened.balance(_eth), BigInt.from(wallet.balance));
      expect(wallet.shown.whereType<BigInt>().toSet(), {
        BigInt.zero,
        BigInt.from(wallet.balance),
      });
      expect(wallet.events, ['save', 'submit', 'settle']);
      expect(wallet.approvals, 1);
      reopened.close();
      final again = await wallet.open();
      expect(again.pending, isEmpty);
      expect(again.balance(_eth), BigInt.from(wallet.balance));
      expect(wallet.events, ['save', 'submit', 'settle']);
    },
  );

  test(
    'The original can still win after an acknowledged cancellation',
    () async {
      final wallet = _Wallet();
      final session = await wallet.open();
      await wallet.attempt(session, await wallet.review(session));
      await wallet.settle();
      wallet.reserved(session);
      expect(wallet.events, ['save', 'submit']);
      wallet
        ..winner = eid
        ..balance = 0
        ..consumed = true;
      await session.refresh();
      expect(session.statusFor(_eth, eid), NativeStatus.success);
      expect(session.releaseFor(_eth, eid), isNull);
      expect(wallet.events, ['save', 'submit', 'settle']);
      expect(wallet.shown.whereType<BigInt>(), everyElement(BigInt.zero));
      expect(session.balance(_eth), BigInt.zero);
    },
  );

  test(
    'A preflight failure on a higher bid restores the previous uncertain cancellation',
    () async {
      final wallet = _Wallet()..lostReply = true;
      final session = await wallet.open();
      await expectLater(
        wallet.attempt(session, await wallet.review(session)),
        bad,
      );
      await wallet.settle();
      final before = wallet.stored;
      final previous = wallet.replacement;
      final quote = await wallet.review(session);
      expect(quote.gasPrice, greaterThan(BigInt.from(wallet.price)));
      wallet.failBefore = true;
      await expectLater(wallet.attempt(session, quote), bad);
      await wallet.settle();
      expect(wallet.events, ['save', 'submit', 'save', 'undo']);
      expect(wallet.stored, before);
      expect(session.pending.single.replacementId, previous);
      wallet.reserved(session);
    },
  );

  test(
    'Storage conflict retains the reservation, failed post-proof balance reads never credit it',
    () async {
      final wallet = _Wallet()
        ..consumed = true
        ..rejectStorage = true;
      final session = await wallet.open();
      await expectLater(session.reviewRecovery(session.pending.single), bad);
      expect(session.ready, isFalse);
      wallet.reserved(session);
      expect(wallet.stored, _max);
      session.close();
      wallet.rejectStorage = false;
      final reopened = await wallet.open();
      wallet.noBalance = true;
      expect(await reopened.reviewRecovery(reopened.pending.single), isNull);
      await wallet.settle();
      expect(wallet.events, ['settle']);
      expect(reopened.balance(_eth), isNull);
      expect(wallet.shown.whereType<BigInt>(), everyElement(BigInt.zero));
      wallet
        ..noBalance = false
        ..balance = 81273;
      await reopened.refresh();
      expect(reopened.balance(_eth), BigInt.from(81273));
      expect(wallet.approvals, 0);
    },
  );
}
