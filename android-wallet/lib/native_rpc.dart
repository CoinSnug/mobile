// Only public account data and signed transactions cross this boundary.
// One client belongs to one unlocked, online session. No automatic writes.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'assets.dart';
import 'explorer_json.dart' show explorerJson;
import 'movement.dart' show Movement;
import 'service_limits.dart' show ServiceGroup, ServiceLimits;
import 'wallet.dart'
    show
        associatedTokenAddress,
        maxNativeFee,
        maxTokenFee,
        nativeDestination,
        solanaMessage,
        solanaTokenMessage;

part 'token_watch.dart';
part 'token_payments.dart';
part 'token_history.dart';
part 'expiry_proof.dart';
part 'evm_recovery.dart';
part 'eth_activity.dart';

typedef _Json = Map<String, dynamic>;
typedef NativePost = Future<Object?> Function(
  Uri url,
  Map<String, Object?> body,
);

/// Only for a first attempt stopped *before* any request carrying a signed
/// payment. No timeout, rejection or malformed reply to a write uses this type.
final class NativeNotSubmitted implements Exception {
  const NativeNotSubmitted();
}

// Raised by the real transport only, before any signed byte has been added.
// Errors reported by the remote provider never establish this condition.
final class _BeforeHandoff implements Exception {
  const _BeforeHandoff();
}

const _unavailable = NativeError(
  'The network could not verify this request. Try again.',
);
const _changed = NativeError(
  'Network details changed. Review a fresh payment.',
);
const _badFee = NativeError(
  'The network fee is unavailable or too high. Try again later.',
);
const _insufficient = NativeError(
  'You need enough balance for the amount and network fee.',
);
const _pendingError = NativeError(
  'Check earlier payments in Activity and wait for the network to confirm them.',
);
const _solConfig = {'commitment': 'finalized'};
const _genesis = '5eykt4UsFv8P8NJdTREpY1vzqKqZKvdpKuc147dw2N9d';
const _transferTopic =
    '0xddf252ad1be2c89b69c2b068fc378daa952ba7f163c4a11628f55a4df523b3ef';
const _base58 = r'[1-9A-HJ-NP-Za-km-z]';
final _gas = BigInt.from(21000);
final _xrplLimit = BigInt.from(100000000000000000);

_Json _map(Object? x) {
  if (x is! _Json) throw _unavailable;
  return x;
}

int _int(Object? x, {int min = 0, int max = 0x7fffffffffffffff}) {
  if (x is! int || x < min || x > max) throw _unavailable;
  return x;
}

BigInt _quantity(Object? x) {
  if (x is! String ||
      !RegExp(r'^0x(?:0|[1-9a-fA-F][0-9a-fA-F]{0,63})$').hasMatch(x)) {
    throw _unavailable;
  }
  return BigInt.parse(x.substring(2), radix: 16);
}

// ABI words are exactly 32 bytes. Unlike RPC quantities, leading zeroes are
// mandatory and an empty return must never be interpreted as a zero balance.
BigInt _word(Object? x) {
  if (x is! String || !RegExp(r'^0x[0-9a-fA-F]{64}$').hasMatch(x)) {
    throw _unavailable;
  }
  return BigInt.parse(x.substring(2), radix: 16);
}

String _addressWord(String account) =>
    account.substring(2).toLowerCase().padLeft(64, '0');

BigInt _drops(Object? x) {
  if (x is! String || !RegExp(r'^(?:0|[1-9][0-9]{0,17})$').hasMatch(x))
    throw _unavailable;
  final value = BigInt.parse(x);
  if (value > _xrplLimit) throw _unavailable;
  return value;
}

void _fee(Asset asset, BigInt value) {
  if (value <= BigInt.zero || value > maxNativeFee(asset)) throw _badFee;
}

void _checkId(Asset asset, String id) {
  final pattern = switch (asset) {
    Asset.eth || Asset.bnb || Asset.usdt => r'^0x[0-9a-fA-F]{64}$',
    Asset.xrp => r'^[0-9A-F]{64}$',
    Asset.sol => _base58Id,
    Asset.btc => throw _unavailable,
  };
  if (!RegExp(pattern).hasMatch(id)) throw _unavailable;
}

const _base58Id =
    '^$_base58'
    r'{64,88}$';
const _base58Hash =
    '^$_base58'
    r'{32,44}$';

final class NativeRpc
    implements NativeService, NativeQueueAware, TokenReader, TokenPayments {
  NativeRpc({NativePost? post}) : _fixture = post;

  @override
  Future<TokenReading> readToken(WatchedToken token, String account) =>
      _readWatch(token, account);

  @override
  Future<NativePlan> prepareToken(
    TokenSpec token,
    String from,
    String to,
    BigInt amount, {
    int? tag,
    NativeFee level = NativeFee.standard,
  }) => _reviewToken(token, from, to, amount, tag, level);

  @override
  Future<NativePlan> prepareTrust(
    TokenSpec token,
    String from,
    BigInt limit, {
    NativeFee level = NativeFee.standard,
  }) =>
      _reviewToken(token, from, token.address, limit, null, level, trust: true);

  @override
  Future<NativeStatus> tokenStatus(NativeReservation hold, String from) =>
      _checkToken(hold, from);

  final NativePost? _fixture;
  static const _hosts = {
    Asset.eth: 'https://ethereum-rpc.publicnode.com/',
    Asset.bnb: 'https://bsc-dataseed.bnbchain.org/',
    Asset.sol: 'https://api.mainnet-beta.solana.com/',
    Asset.xrp: 'https://s1.ripple.com:51234/',
  };
  final _active = <HttpClient>{};
  final _attempts = <(Asset, String)>{};
  bool _closed = false;
  int _counter = 0;
  List<NativeReservation> Function() _readPending = () => const [];
  String? _lastSolHash;
  bool _bound = false;
  Future<void> Function(int)? _ethereumIndex;

  void bindEthereumIndex(Future<void> Function(int) quota) {
    if (_closed || _ethereumIndex != null) throw _unavailable;
    _ethereumIndex = quota;
  }

  @override
  void bindPending(List<NativeReservation> Function() read) {
    if (_closed) throw _unavailable;
    _readPending = read;
    _bound = true;
  }

  List<NativeReservation> _queue(Asset coin) => [
    for (final hold in _readPending())
      if (hold.asset.feeAsset == coin.feeAsset) hold,
  ];

  // Each saved cap is already net of earlier reservations. Subtracting
  // them again would double-charge both mined and unmined payments.
  BigInt _available(Asset coin, BigInt raw, List<NativeReservation> queue) {
    var funds = raw;
    for (final hold in queue) {
      final native = hold.token == null && hold.asset == coin;
      if (!native && coin != hold.asset.feeAsset) continue;
      final cap = native ? hold.cap : hold.gasCap;
      if (cap == null || cap.isNegative) throw _pendingError;
      if (cap < funds) funds = cap;
    }
    return funds;
  }

  // A queue may change while a provider is checking balances, gas or a
  // previous transaction. Never approve a mixture of two snapshots.
  void _unchanged(Asset coin, List<NativeReservation> queue) {
    final now = _queue(coin);
    if (_closed || now.length != queue.length) throw _changed;
    for (var i = 0; i < queue.length; i++) {
      final a = now[i], b = queue[i];
      if (a.id != b.id ||
          a.asset != b.asset ||
          a.token?.id != b.token?.id ||
          a.token?.decimals != b.token?.decimals ||
          a.trustSet != b.trustSet ||
          a.rent != b.rent ||
          a.tag != b.tag ||
          a.lastLedger != b.lastLedger ||
          a.blockhash != b.blockhash ||
          a.lastValidHeight != b.lastValidHeight ||
          a.replacementId != b.replacementId ||
          a.replacementPrice != b.replacementPrice ||
          a.cap != b.cap ||
          a.gasCap != b.gasCap ||
          a.nonce != b.nonce ||
          a.amount != b.amount ||
          a.fee != b.fee ||
          a.to != b.to)
        throw _changed;
    }
  }

  // A mined transaction can stay in the local journal until finality.
  // Its cap still applies, but the network has already advanced its nonce.
  Map<int, NativeReservation> _unmined(
    List<NativeReservation> queue,
    int first,
    int limit,
  ) {
    final active = <int, NativeReservation>{};
    final nonces = <int>{};
    final ids = <String>{};
    for (final hold in queue) {
      final n = hold.nonce;
      if (n == null ||
          n < 0 ||
          !nonces.add(n) ||
          !ids.add(hold.id.toLowerCase())) {
        throw _pendingError;
      }
      if (n >= first) active[n] = hold;
    }
    if (first >= limit - active.length) throw _pendingError;
    for (var i = 0; i < active.length; i++) {
      if (!active.containsKey(first + i)) throw _pendingError;
    }
    return active;
  }

  @override
  void close() {
    _closed = true;
    for (final client in _active) {
      client.close(force: true);
    }
    _active.clear();
    _attempts.clear();
    _ethereumIndex = null;
    _readPending = () => const [];
    _lastSolHash = null;
  }

  Future<Object?> _post(
    Uri url,
    Map<String, Object?> body, {
    Future<void> Function()? beforeWrite,
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..userAgent = null
      ..autoUncompress = false;
    _active.add(client);
    var handedOff = false;
    try {
      // The connection must be ready before asking for durable storage.
      // Timeout this future only. A late socket cannot continue past await.
      final request = await client
          .postUrl(url)
          .timeout(const Duration(seconds: 10));
      if (_closed) throw _unavailable;
      request.followRedirects = false;
      request.persistentConnection = false;
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
      final payload = utf8.encode(jsonEncode(body));
      request.contentLength = payload.length;
      // Never wrap a storage commit in the network timeout. A late commit
      // must not race a "nothing sent" return or a second approval.
      if (beforeWrite != null) await beforeWrite();
      if (_closed) throw _unavailable;
      handedOff = true;
      request.add(payload);
      return await _response(
        request,
        body,
      ).timeout(const Duration(seconds: 10));
    } catch (_) {
      const writes = {'eth_sendRawTransaction', 'sendTransaction', 'submit'};
      if (!handedOff && writes.contains(body['method'])) {
        throw const _BeforeHandoff();
      }
      rethrow;
    } finally {
      _active.remove(client);
      client.close(force: true);
    }
  }

  Future<Object?> _response(
    HttpClientRequest request,
    Map<String, Object?> body,
  ) async {
    final response = await request.close();
    // Large histories, receipts and token-account listings are bounded
    // separately. Small balance and fee replies retain the tighter cap.
    final limit = switch (body['method']) {
      'eth_getBlockByNumber' ||
      'eth_getTransactionReceipt' ||
      'getTokenAccountsByOwner' ||
      'getTransaction' ||
      'account_tx' => 1024 * 1024,
      _ => 128 * 1024,
    };
    if (response.statusCode != 200 ||
        response.headers.contentType?.mimeType != 'application/json' ||
        response.contentLength > limit ||
        (response.headers.value('content-encoding') ?? 'identity') !=
            'identity') {
      throw _unavailable;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (_closed || chunk.length > limit - bytes.length) throw _unavailable;
      bytes.add(chunk);
    }
    if (bytes.isEmpty ||
        (response.contentLength >= 0 &&
            bytes.length != response.contentLength)) {
      throw _unavailable;
    }
    // Use the same bounded, duplicate-key rejecting decoder as Bitcoin.
    return explorerJson(bytes.takeBytes());
  }

  Future<Object?> _call(
    Asset coin,
    String method, [
    List<Object?> params = const [],
    Future<void> Function()? beforeWrite,
  ]) async {
    // The pinned ERC-20 contract always uses Ethereum's provider, nonce
    // and fee currency. There is no USDT route to BNB Smart Chain.
    final endpoint = _hosts[coin.feeAsset];
    if (_closed || endpoint == null) throw _unavailable;
    final id = ++_counter;
    final body = <String, Object?>{
      if (coin != Asset.xrp) ...{'jsonrpc': '2.0', 'id': id},
      'method': method,
      'params': params,
    };
    try {
      final uri = Uri.parse(endpoint);
      final fixture = _fixture;
      final _Json doc;
      if (fixture == null) {
        doc = _map(await _post(uri, body, beforeWrite: beforeWrite));
      } else {
        // Keep scripted transports on the same side of the journal boundary.
        if (beforeWrite != null) {
          try {
            if (_closed) throw _unavailable;
            await beforeWrite();
            if (_closed) throw _unavailable;
          } catch (_) {
            throw const _BeforeHandoff();
          }
        }
        doc = _map(await fixture(uri, body));
      }
      if (_closed || doc.containsKey('error') || !doc.containsKey('result'))
        throw _unavailable;
      if (coin != Asset.xrp &&
          (doc['jsonrpc'] != '2.0' || doc['id'] is! int || doc['id'] != id))
        throw _unavailable;
      return doc['result'];
    } on _BeforeHandoff {
      throw const NativeNotSubmitted();
    } catch (_) {
      // Provider errors can contain arbitrary text or reflect the user's request.
      throw _unavailable;
    }
  }

  Future<_Json> _xrpl(
    String method,
    _Json params, {
    String? allowedError,
    Future<void> Function()? beforeWrite,
  }) async {
    final result = _map(await _call(Asset.xrp, method, [params], beforeWrite));
    if (allowedError != null &&
        result['status'] == 'error' &&
        result['error'] == allowedError) {
      return result;
    }
    if (result['status'] != 'success' || result.containsKey('error'))
      throw _unavailable;
    return result;
  }

  // Check identity before sending an address, looking up a hash or submitting.
  Future<_Json?> _identify(Asset asset) async {
    if (asset.evm) {
      if (asset == Asset.usdt &&
          (asset.chainId != 1 ||
              asset.feeAsset != Asset.eth ||
              asset.decimals != 6)) {
        throw _unavailable;
      }
      if (_quantity(await _call(asset, 'eth_chainId')) !=
          BigInt.from(asset.chainId))
        throw _unavailable;
    } else if (asset == Asset.sol) {
      if (await _call(asset, 'getGenesisHash') != _genesis) throw _unavailable;
    } else if (asset == Asset.xrp) {
      final info = _map((await _xrpl('server_info', {}))['info']);
      if (_int(info['network_id']) != 0) throw _unavailable;
      final ledger = _map(info['validated_ledger']);
      _int(ledger['age'], max: 30);
      _int(ledger['seq'], min: 1, max: 0xffffffff - 20);
      return ledger;
    } else {
      throw _unavailable;
    }
    return null;
  }

  Future<BigInt> _usdtBalance(String account) async {
    Future<Object?> read(String data) => _call(Asset.usdt, 'eth_call', [
      {'to': usdtContract, 'data': data},
      'latest',
    ]);
    final results = await Future.wait([
      read('0x313ce567'), // decimals()
      read('0x70a08231${_addressWord(account)}'), // balanceOf(address)
    ]);
    if (_word(results.first) != BigInt.from(6)) throw _unavailable;
    return _word(results.last);
  }

  @override
  Future<BigInt> balance(Asset asset, String address) async {
    final account = nativeDestination(asset, address);
    final ledger = await _identify(asset);
    if (asset == Asset.usdt) return _usdtBalance(account);
    if (asset.evm)
      return _quantity(
        await _call(asset, 'eth_getBalance', [account, 'latest']),
      );
    if (asset == Asset.sol) {
      final result = _map(
        await _call(asset, 'getBalance', [account, _solConfig]),
      );
      return BigInt.from(_int(result['value']));
    }
    final data = await _account(account, _int(ledger!['seq']));
    return data == null ? BigInt.zero : _drops(data['Balance']);
  }

  @override
  Future<NativeQuote> quote(
    Asset asset,
    String from, {
    String? to,
    BigInt? amount,
    NativeFee level = NativeFee.standard,
  }) async {
    final sender = nativeDestination(asset, from);
    final recipient = to == null || to.isEmpty
        ? null
        : nativeDestination(asset, to);
    if (recipient == sender)
      throw const NativeError('Enter a different receiving address.');
    if (amount != null &&
        (amount <= BigInt.zero ||
            amount.bitLength > (asset.evm ? 256 : 63) ||
            (asset == Asset.xrp && amount > _xrplLimit)))
      throw _unavailable;
    final ledger = await _identify(asset);
    final queue = _queue(asset);
    // The quote is display-only. No nonce, blockhash, recipient or serialized
    // message survives it. Review always re-reads spendable funds and fees.
    NativeQuote result(
      BigInt funds,
      BigInt fee, {
      BigInt? reserve,
      bool exact = true,
    }) {
      _unchanged(asset, queue);
      _fee(asset, fee);
      final net = asset == Asset.usdt
          ? funds
          : funds - fee - (reserve ?? BigInt.zero);
      return NativeQuote(
        fee: fee,
        maximum: net.isNegative ? BigInt.zero : net,
        level: level,
        exact: exact,
        reserve: reserve,
      );
    }

    if (asset.evm) {
      final token = asset == Asset.usdt;
      final readings = await Future.wait([
        _freshGasPrice(asset, level),
        if (token)
          _usdtBalance(sender)
        else
          _call(asset, 'eth_getBalance', [sender, 'latest']),
      ]);
      final price = readings.first as BigInt;
      if (!token)
        return result(
          _available(asset, _quantity(readings.last), queue),
          price * _gas,
        );
      // Max never subtracts ETH from USDT. Before a transfer can be simulated
      // display the bounded gas ceiling, not a speculative token deduction.
      final units = _available(asset, readings.last as BigInt, queue);
      final value = amount ?? units;
      if (recipient == null || value <= BigInt.zero || value > units) {
        return result(units, price * BigInt.from(150000), exact: false);
      }
      final limit = await _tokenGas(sender, recipient, value);
      return result(units, price * BigInt.from(limit));
    }
    if (asset == Asset.sol) {
      final readings = await Future.wait([
        _solValue('getBalance', [sender, _solConfig]),
        _solValue('getLatestBlockhash', [_solConfig]),
        if (queue.isNotEmpty)
          _call(asset, 'getMinimumBalanceForRentExemption', [0, _solConfig]),
      ]);
      final raw = BigInt.from(_int(readings.first));
      final funds = _available(asset, raw, queue);
      final block = _map(readings[1]);
      final hash = block['blockhash'];
      if (hash is! String || !RegExp(_base58Hash).hasMatch(hash))
        throw _unavailable;
      // Before the recipient is known, use a public test-vector key and a
      // one-lamport example solely for getFeeForMessage. No plan is returned.
      const fixture = 'FQRNewwabATLGZxNkiAMUpnroC45YEU1pXJxNzuhGwE5';
      const alternate = '5Pobwp6d9ihN9Nz38f87gVCEBFMgipFiSM2VtUhVit6w';
      final fee = await _solFee(
        NativePlan(
          asset: asset,
          from: sender,
          to: recipient ?? (sender == fixture ? alternate : fixture),
          amount: recipient == null ? BigInt.one : amount ?? BigInt.one,
          fee: BigInt.zero,
          level: level,
          blockhash: hash,
          lastValidHeight: _int(block['lastValidBlockHeight'], min: 1),
        ),
      );
      // An ordinary SOL account may be fully drained. Partial sends still
      // have to leave a rent-exempt balance, checked in _sol at review.
      final rent = queue.isEmpty
          ? null
          : BigInt.from(_int(readings[2], min: 1));
      return result(
        funds,
        fee,
        exact: recipient != null && amount != null,
        reserve: rent != null && _solKeepRent(queue, raw, funds, rent)
            ? rent
            : null,
      );
    }
    final entries = await Future.wait([
      _account(sender, _int(ledger!['seq'])),
      _xrpl('fee', {}),
    ]);
    final source = entries.first;
    final funds = source == null ? BigInt.zero : _drops(source['Balance']);
    return result(
      _available(asset, funds, queue),
      _xrpFee(entries.last!, level),
      reserve: _xrpReserve(ledger, source),
    );
  }

  @override
  Future<NativePlan> prepare(
    Asset asset,
    String from,
    String to,
    BigInt amount, {
    int? tag,
    NativeFee level = NativeFee.standard,
  }) {
    return _review(asset, from, to, amount, tag, level, null);
  }

  @override
  Future<void> recheck(NativePlan plan) async {
    final token = plan.token;
    if (token != null) {
      await _reviewToken(
        token,
        plan.from,
        plan.to,
        plan.amount,
        plan.tag,
        plan.level,
        old: plan,
        trust: plan.trustSet,
      );
      if (plan.asset == Asset.sol) _lastSolHash = plan.blockhash;
      return;
    }
    if (plan.trustSet ||
        plan.tokenProgram != null ||
        plan.sources != null ||
        plan.rent != null)
      throw _changed;
    final current = await _review(
      plan.asset,
      plan.from,
      plan.to,
      plan.amount,
      plan.tag,
      plan.level,
      plan,
    );
    if (current.level != plan.level ||
        (plan.balanceBefore != null &&
            current.balanceBefore != plan.balanceBefore) ||
        (plan.feeBalanceBefore != null &&
            current.feeBalanceBefore != plan.feeBalanceBefore)) {
      throw _changed;
    }
    if (plan.asset == Asset.sol) _lastSolHash = plan.blockhash;
  }

  Future<NativePlan> _review(
    Asset coin,
    String from,
    String to,
    BigInt amount,
    int? tag,
    NativeFee level,
    NativePlan? old,
  ) async {
    if (old != null && (old.gasLimit != null) != (coin == Asset.usdt))
      throw _changed;
    final sender = nativeDestination(coin, from);
    final recipient = nativeDestination(coin, to);
    if (sender == recipient)
      throw const NativeError('Enter a different receiving address.');
    if (amount <= BigInt.zero ||
        amount.bitLength > (coin.evm ? 256 : 63) ||
        (coin == Asset.xrp && amount > _xrplLimit) ||
        (tag != null && (coin != Asset.xrp || tag < 0 || tag > 0xffffffff)))
      throw _unavailable;
    if (old != null && (old.from != sender || old.to != recipient))
      throw _changed;
    final ledger = await _identify(coin);
    final queue = _queue(coin);
    final NativePlan plan;
    if (coin.evm) {
      plan = await _evm(coin, sender, recipient, amount, level, old, queue);
    } else if (coin == Asset.sol) {
      plan = await _sol(sender, recipient, amount, level, old, queue);
    } else {
      plan = await _xrp(
        sender,
        recipient,
        amount,
        tag,
        ledger!,
        level,
        old,
        queue,
      );
    }
    _unchanged(coin, queue);
    return plan;
  }

  // A legacy transaction pays the reviewed gas price, so the maximum
  // must use exactly the same integer price as preparation and signing.
  // On Ethereum a provider's generic quote may lag a rising base fee.
  // Include the next base fee, one further full block of headroom and
  // the median of three observed median priority fees. Never raise a
  // signed price or silently fall back to a partial network response.
  Future<BigInt> _freshGasPrice(Asset coin, NativeFee level) async {
    if (!coin.evm) throw _unavailable;
    final result = await Future.wait([
      _call(coin, 'eth_gasPrice'),
      if (coin.ethereum)
        _call(coin, 'eth_feeHistory', const [
          '0x3',
          'latest',
          [50],
        ]),
    ]);
    var base = _quantity(result.first);
    _fee(coin.feeAsset, base * _gas);
    if (coin.ethereum) {
      final history = _map(result.last);
      final fees = history['baseFeePerGas'];
      final rewards = history['reward'];
      if (_quantity(history['oldestBlock']) == BigInt.zero ||
          fees is! List ||
          fees.length != 4 ||
          rewards is! List ||
          rewards.length != 3) {
        throw _badFee;
      }
      for (final item in fees) {
        if (_quantity(item) == BigInt.zero) throw _badFee;
      }
      final tips = <BigInt>[];
      for (final row in rewards) {
        if (row is! List || row.length != 1) throw _badFee;
        tips.add(_quantity(row.single));
      }
      tips.sort();
      final next = _quantity(fees.last);
      final cushion = (next + BigInt.from(7)) ~/ BigInt.from(8);
      final floor =
          next + cushion + (tips[1] == BigInt.zero ? BigInt.one : tips[1]);
      if (floor > base) base = floor;
    }
    final adjusted = level.adjust(base);
    _fee(coin.feeAsset, adjusted * _gas);
    return adjusted;
  }

  // A matching pending count alone cannot distinguish one of our sends
  // from a replacement made in another wallet. Check each outstanding
  // nonce by its locally computed hash before reserving the next one.
  Future<void> _verifyWaiting(String from, NativeReservation hold) async {
    final coin = hold.asset;
    _checkId(coin, hold.id);
    final tx = _map(await _call(coin, 'eth_getTransactionByHash', [hold.id]));
    _verifyWaitingFields(from, hold, tx);
  }

  void _verifyWaitingFields(String from, NativeReservation hold, _Json tx) {
    final coin = hold.asset;
    final target = tx['to'];
    final gas = _quantity(tx['gas']);
    final price = _quantity(tx['gasPrice']);
    final input = tx['input'];
    final amount = hold.amount;
    if (tx['hash'] != hold.id ||
        tx['blockHash'] != null ||
        tx['blockNumber'] != null ||
        tx['transactionIndex'] != null ||
        tx['from'] is! String ||
        (tx['from'] as String).toLowerCase() != from.toLowerCase() ||
        _quantity(tx['nonce']) != BigInt.from(hold.nonce!) ||
        _quantity(tx['chainId']) != BigInt.from(coin.chainId) ||
        target is! String ||
        amount == null ||
        amount <= BigInt.zero ||
        price <= BigInt.zero ||
        price * gas != hold.fee)
      throw _pendingError;
    final custom = hold.token;
    if (coin == Asset.usdt || custom != null) {
      final contract = custom?.address ?? usdtContract;
      if ((custom != null && (custom.network != coin || hold.to == null)) ||
          target.toLowerCase() != contract.toLowerCase() ||
          _quantity(tx['value']) != BigInt.zero ||
          gas <= _gas ||
          gas > BigInt.from(custom == null ? 150000 : 300000) ||
          input is! String ||
          input.length != 138)
        throw _pendingError;
      final to = '0x${input.substring(34, 74).toLowerCase()}';
      if (tokenCall(contract, to, amount) != input.toLowerCase() ||
          (hold.to != null && hold.to!.toLowerCase() != to))
        throw _pendingError;
    } else if (input != '0x' ||
        gas != _gas ||
        _quantity(tx['value']) != amount ||
        !RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(target) ||
        (hold.to != null && hold.to!.toLowerCase() != target.toLowerCase())) {
      throw _pendingError;
    }
  }

  Future<int> _evmNonce(
    String from,
    List<NativeReservation> queue,
    BigInt latest,
    BigInt pending,
  ) async {
    if (latest.bitLength > 63 ||
        pending < latest ||
        queue.any((hold) => hold.replacementId != null))
      throw _pendingError;
    final first = latest.toInt();
    final waiting = _unmined(queue, first, 0x7fffffffffffffff);
    final next = first + waiting.length;
    // A node can know a queued transaction while its pending block
    // excludes it. Never build on a gap or a conflicting pending view.
    if (pending != BigInt.from(next)) throw _pendingError;
    try {
      for (var i = 0; i < waiting.length; i += 4) {
        await Future.wait([
          for (var j = i; j < waiting.length && j - i < 4; j++)
            _verifyWaiting(from, waiting[first + j]!),
        ]);
      }
    } catch (_) {
      throw _pendingError;
    }
    return next;
  }

  Future<NativePlan> _evm(
    Asset coin,
    String from,
    String to,
    BigInt amount,
    NativeFee level,
    NativePlan? old,
    List<NativeReservation> queue, {
    TokenSpec? custom,
    WatchedToken? watched,
  }) async {
    final token = coin == Asset.usdt || custom != null;
    if (old != null &&
        (old.lastValidHeight != null ||
            old.lastLedger != null ||
            old.tag != null ||
            old.blockhash != null))
      throw _changed;
    final results = await Future.wait([
      _call(coin, 'eth_getTransactionCount', [from, 'latest']),
      _call(coin, 'eth_getTransactionCount', [from, 'pending']),
      _call(coin, 'eth_getBalance', [from, 'latest']),
      _call(coin, 'eth_getCode', [to, 'latest']),
      _freshGasPrice(coin, level),
      if (custom != null)
        _ercBalance(watched!, from)
      else if (token)
        _usdtBalance(from),
    ]);
    final nonce = await _evmNonce(
      from,
      queue,
      _quantity(results[0]),
      _quantity(results[1]),
    );
    if (results[3] != '0x')
      throw const NativeError(
        'Use a personal wallet address. Contracts are not supported.',
      );
    final quote = results[4] as BigInt;
    // Never replace the gas price in an approved transaction. A lower quote
    // can be used as a floor, but a large price drop merits a fresh review.
    final price = old?.gasPrice ?? quote;
    _fee(coin.feeAsset, price * _gas);
    if (old != null &&
        (old.nonce != nonce ||
            old.gasPrice == null ||
            quote > price ||
            price > quote * BigInt.two))
      throw _changed;
    final available = _available(coin.feeAsset, _quantity(results[2]), queue);
    final BigInt units;
    if (custom != null) {
      final (raw, scale) = results[5] as (BigInt, int);
      if (scale != custom.decimals) throw _changed;
      units = _tokenFunds(custom, raw, queue);
    } else {
      units = token ? _available(coin, results[5] as BigInt, queue) : available;
    }
    int? gasLimit;
    if (token) {
      if (custom != null && units < amount) throw _needToken;
      if (units < amount) {
        throw const NativeError(
          'You need more USDT on Ethereum for this amount.',
        );
      }
      if (available < price * _gas) throw _needGas(custom);
      gasLimit = await _tokenGas(from, to, amount, custom, price);
      if (old != null && old.gasLimit != gasLimit) throw _changed;
    } else {
      if (available < amount + price * _gas) throw _insufficient;
      final estimate = _quantity(
        await _call(coin, 'eth_estimateGas', [
          {
            'from': from,
            'to': to,
            'value': '0x${amount.toRadixString(16)}',
            'gasPrice': '0x${price.toRadixString(16)}',
            'gas': '0x5208',
          },
        ]),
      );
      if (estimate != _gas)
        throw const NativeError(
          'Only standard wallet transfers are supported.',
        );
    }
    final fee = price * BigInt.from(gasLimit ?? 21000);
    if (custom != null) {
      if (fee <= BigInt.zero || fee > maxTokenFee(coin)) throw _badFee;
    } else {
      _fee(coin, fee);
    }
    if (token && available < fee) throw _needGas(custom);
    if (old != null && old.fee != fee) throw _changed;
    return NativePlan(
      asset: coin,
      from: from,
      to: to,
      amount: amount,
      fee: fee,
      nonce: nonce,
      gasPrice: price,
      gasLimit: gasLimit,
      level: level,
      balanceBefore: units,
      feeBalanceBefore: token ? available : null,
      token: custom,
    );
  }

  static const _needEth = NativeError(
    'Add ETH to this Ethereum address to cover the USDT network fee.',
  );

  NativeError _needGas(TokenSpec? token) => token == null
      ? _needEth
      : NativeError(
          'Add ${token.network.symbol} to this address to cover the token transfer fee.',
        );

  Future<int> _tokenGas(
    String from,
    String to,
    BigInt amount, [
    TokenSpec? token,
    BigInt? price,
  ]) async {
    // The simulation runs the same locally encoded transfer as the signer.
    // Tether's original contract returns no data. Never accept ABI false.
    final asset = token?.network ?? Asset.usdt;
    final contract = token?.address ?? usdtContract;
    final call = {
      'from': from,
      'to': contract,
      'value': '0x0',
      'data': tokenCall(contract, to, amount),
      if (price != null) 'gasPrice': '0x${price.toRadixString(16)}',
    };
    final result = await Future.wait([
      _call(asset, 'eth_call', [call, 'latest']),
      _call(asset, 'eth_estimateGas', [call]),
    ]);
    if (result.first != '0x' && _word(result.first) != BigInt.one)
      throw _unavailable;
    final estimate = _quantity(result.last);
    if (estimate <= _gas ||
        estimate > BigInt.from(token == null ? 125000 : 250000))
      throw _badFee;
    // Round up 20%, bounded to 150,000 gas for USDT and 300,000 otherwise.
    return (estimate.toInt() * 6 + 4) ~/ 5;
  }

  Future<Object?> _solValue(String method, List<Object?> params) async {
    final result = _map(await _call(Asset.sol, method, params));
    if (!result.containsKey('value')) throw _unavailable;
    return result['value'];
  }

  Future<BigInt> _solFee(NativePlan plan) async {
    final message = base64Encode(
      plan.token == null ? solanaMessage(plan) : solanaTokenMessage(plan),
    );
    final raw = await _solValue('getFeeForMessage', [message, _solConfig]);
    if (raw == null) throw _changed;
    // One signature. The compute budget tip is already in the network's
    // answer. Do not add it again or accept a reply that omits it.
    final fee = _int(raw);
    if (fee != 5000 + plan.level.solTip) throw _badFee;
    return BigInt.from(fee);
  }

  // SOL payments can land in either order. A drain must not leave a
  // nonzero balance below rent while a small debit is still outstanding.
  bool _solKeepRent(
    List<NativeReservation> queue,
    BigInt raw,
    BigInt funds,
    BigInt rent,
  ) {
    if (raw == funds) return false;
    return raw - funds < rent ||
        queue.any(
          (hold) =>
              hold.amount == null ||
              hold.fee == null ||
              // Idempotent ATA creation can become free before settlement.
              // Only the fee is guaranteed to leave the native account.
              (hold.token == null ? hold.amount! : BigInt.zero) + hold.fee! <
                  rent,
        );
  }

  Future<NativePlan> _sol(
    String from,
    String to,
    BigInt amount,
    NativeFee level,
    NativePlan? old,
    List<NativeReservation> queue,
  ) async {
    const coin = Asset.sol;
    final block = old == null
        ? _map(await _solValue('getLatestBlockhash', [_solConfig]))
        : null;
    final hash = old?.blockhash ?? block?['blockhash'];
    if (hash is! String || !RegExp(_base58Hash).hasMatch(hash)) throw _changed;
    if (old == null &&
        hash == _lastSolHash &&
        queue.any(
          (hold) =>
              hold.token == null &&
              hold.to == to &&
              hold.amount == amount &&
              hold.fee == BigInt.from(5000 + level.solTip),
        )) {
      throw const NativeError(
        'Wait a few seconds for a new Solana block before repeating this payment.',
      );
    }
    final last = _int(
      old?.lastValidHeight ?? block?['lastValidBlockHeight'],
      min: 1,
    );
    NativePlan plan(BigInt fee, {BigInt? balance}) => NativePlan(
      asset: coin,
      from: from,
      to: to,
      amount: amount,
      blockhash: hash,
      lastValidHeight: last,
      fee: fee,
      level: level,
      balanceBefore: balance,
    );
    // Estimate the actual locally-constructed message, never a provider's payload.
    final results = await Future.wait([
      _solFee(plan(BigInt.zero)),
      _solValue('getMultipleAccounts', [
        [from, to],
        {
          ..._solConfig,
          'encoding': 'base64',
          'dataSlice': {'offset': 0, 'length': 0},
        },
      ]),
      _call(coin, 'getMinimumBalanceForRentExemption', [0, _solConfig]),
      _call(coin, 'getBlockHeight', [_solConfig]),
    ]);
    _solWindow(last, _int(results[3], min: 1));
    final fee = results[0] as BigInt;
    _fee(coin, fee);
    if (old != null && fee != old.fee) throw _changed;
    final accounts = results[1];
    if (accounts is! List || accounts.length != 2) throw _unavailable;
    BigInt lamports(Object? raw) {
      if (raw == null) return BigInt.zero;
      final info = _map(raw);
      if (info['owner'] != '11111111111111111111111111111111' ||
          info['executable'] != false ||
          _int(info['space']) != 0) {
        throw const NativeError(
          'Use a standard Solana wallet address for this transfer.',
        );
      }
      return BigInt.from(_int(info['lamports']));
    }

    final raw = lamports(accounts.first);
    final funds = _available(coin, raw, queue);
    final remaining = funds - amount - fee;
    if (remaining.isNegative) throw _insufficient;
    final rent = BigInt.from(_int(results[2], min: 1));
    if (remaining < rent &&
        (remaining != BigInt.zero || _solKeepRent(queue, raw, funds, rent))) {
      throw NativeError(
        'Leave at least ${coin.format(rent)} after fees or empty this account.',
      );
    }
    if (lamports(accounts.last) + amount < rent) {
      throw NativeError(
        'The destination needs at least ${coin.format(rent)} to meet Solana’s minimum balance.',
      );
    }
    final approved = plan(fee, balance: funds);
    await _simulateSol(approved);
    return approved;
  }

  void _solWindow(int last, int finalized) {
    // Finalized height trails the tip. Preserve room for that lag, the
    // preflight and the network request, including on a recheck.
    final left = last - finalized;
    if (left < 55 || left > 200) throw _changed;
  }

  Future<void> _simulateSol(NativePlan plan, {int? minSlot}) async {
    // One empty signature. The exact locally assembled message cannot
    // execute on chain, even if a simulation response is lost.
    final native = plan.token == null;
    final message = native ? solanaMessage(plan) : solanaTokenMessage(plan);
    final wire = base64Encode([1, ...List<int>.filled(64, 0), ...message]);
    final outcome = _map(
      await _call(Asset.sol, 'simulateTransaction', [
        wire,
        {
          ..._solConfig,
          if (minSlot != null) 'minContextSlot': minSlot,
          'encoding': 'base64',
          'sigVerify': false,
          'replaceRecentBlockhash': false,
        },
      ]),
    );
    _int(_map(outcome['context'])['slot'], min: minSlot ?? 1);
    final simulation = _map(outcome['value']);
    if (!simulation.containsKey('err') ||
        simulation['err'] != null ||
        simulation['fee'] != null &&
            BigInt.from(_int(simulation['fee'])) != plan.fee) {
      throw const NativeError(
        'Solana could not verify this transfer. Check the accounts and try again.',
      );
    }
    // If reported, the debit must equal the reviewed native amount or
    // token account deposit plus its fee. Check native credits as well.
    final before = simulation['preBalances'],
        after = simulation['postBalances'];
    if (before != null || after != null) {
      final debit =
          plan.fee + (native ? plan.amount : plan.rent ?? BigInt.zero);
      if (before is! List ||
          after is! List ||
          before.isEmpty ||
          before.length != after.length ||
          before.length > 32 ||
          BigInt.from(_int(before.first) - _int(after.first)) != debit ||
          native &&
              (before.length < 2 ||
                  BigInt.from(_int(after[1]) - _int(before[1])) !=
                      plan.amount)) {
        throw _changed;
      }
    }
  }

  Future<_Json?> _account(String address, int ledger) async {
    final result = await _xrpl('account_info', {
      'account': address,
      'ledger_index': ledger,
    }, allowedError: 'actNotFound');
    if (result['error'] == 'actNotFound') return null;
    final data = _map(result['account_data']);
    if (result['validated'] != true ||
        _int(result['ledger_index']) != ledger ||
        data['Account'] != address ||
        data['LedgerEntryType'] != 'AccountRoot')
      throw _unavailable;
    return data;
  }

  BigInt _reserve(Object? x) {
    // server_info reports the two reserves in XRP. Parse only decimal
    // representations with whole drops. Account balances use integer strings.
    if (x is! num || !x.isFinite || x <= 0 || x > 100000) throw _unavailable;
    return Asset.xrp.parseAmount(x.toString());
  }

  BigInt _xrpFee(_Json answer, NativeFee level) {
    final drops = _map(answer['drops']);
    final base = [
      _drops(drops['base_fee']),
      _drops(drops['open_ledger_fee']),
      _drops(drops['minimum_fee']),
    ].reduce((x, y) => x > y ? x : y);
    _fee(Asset.xrp, base);
    final adjusted = level.adjust(base);
    _fee(Asset.xrp, adjusted);
    return adjusted;
  }

  BigInt _xrpReserve(_Json ledger, _Json? source) {
    final owners = source == null
        ? 0
        : _int(source['OwnerCount'], max: 0xffffffff);
    return _reserve(ledger['reserve_base_xrp']) +
        _reserve(ledger['reserve_inc_xrp']) * BigInt.from(owners);
  }

  // account_info only exposes the queue on the open ledger. Keep the
  // validated ledger as the source of truth for funds and reserve and use
  // the open view only to tighten those bounds and check pending sequences.
  (int, BigInt) _xrpNext(
    _Json source,
    _Json live,
    int index,
    List<NativeReservation> queue,
  ) {
    final first = _int(source['Sequence'], min: 1, max: 0xffffffff);
    final active = _unmined(queue, first, 0xffffffff);
    final next = first + active.length;
    final open = _map(live['account_data']);
    final current = _int(open['Sequence'], min: 1, max: 0xffffffff);
    final pending = _map(live['queue_data']);
    final count = _int(pending['txn_count'], max: 10);
    final height = _int(live['ledger_current_index'], max: 0xffffffff);
    if (live['validated'] != false ||
        height <= index ||
        height > index + 4 ||
        open['Account'] != source['Account'] ||
        open['LedgerEntryType'] != 'AccountRoot' ||
        open['OwnerCount'] != source['OwnerCount'] ||
        open['Flags'] != source['Flags'] ||
        current < first ||
        current + count != next ||
        count == 10 ||
        pending['auth_change_queued'] == true ||
        (current > first && open['PreviousTxnID'] != active[current - 1]!.id)) {
      throw _pendingError;
    }
    var spend = BigInt.zero;
    if (count == 0) {
      final list = pending['transactions'];
      if ((list != null && (list is! List || list.isNotEmpty)) ||
          pending.containsKey('lowest_sequence') ||
          pending.containsKey('highest_sequence') ||
          (pending.containsKey('max_spend_drops_total') &&
              _drops(pending['max_spend_drops_total']) != BigInt.zero)) {
        throw _pendingError;
      }
    } else {
      final list = pending['transactions'];
      if (list is! List ||
          list.length != count ||
          pending['lowest_sequence'] != current ||
          pending['highest_sequence'] != next - 1 ||
          pending['auth_change_queued'] != false)
        throw _pendingError;
      final seen = <int>{};
      for (final entry in list) {
        final tx = _map(entry);
        final n = _int(tx['seq'], min: current, max: next - 1);
        final hold = active[n]!;
        final fee = _drops(tx['fee']);
        final maximum = _drops(tx['max_spend_drops']);
        if (!seen.add(n) ||
            tx['auth_change'] != false ||
            hold.amount == null ||
            hold.fee != fee ||
            maximum != (hold.token == null ? hold.amount! : BigInt.zero) + fee)
          throw _pendingError;
        spend += maximum;
      }
      if (_drops(pending['max_spend_drops_total']) != spend)
        throw _pendingError;
    }
    final funds = _available(Asset.xrp, _drops(source['Balance']), queue);
    final remaining = _drops(open['Balance']) - spend;
    return (next, remaining < funds ? remaining : funds);
  }

  Future<NativePlan> _xrp(
    String from,
    String to,
    BigInt amount,
    int? tag,
    _Json ledger,
    NativeFee level,
    NativePlan? old,
    List<NativeReservation> queue,
  ) async {
    const coin = Asset.xrp;
    final index = _int(ledger['seq']);
    final last = old?.lastLedger ?? index + 20;
    if (last < index + 4 ||
        last > index + 20 ||
        (old != null && old.lastLedger == null))
      throw _changed;
    final base = _reserve(ledger['reserve_base_xrp']);
    final parts = await Future.wait([
      _account(from, index),
      _account(to, index),
      _xrpl('fee', {}),
      _xrpl('account_info', {
        'account': from,
        'ledger_index': 'current',
        'queue': true,
      }),
    ]);
    final source = parts[0];
    if (source == null) throw _insufficient;
    final target = parts[1];
    final fee = _xrpFee(parts[2]!, level);
    final (sequence, funds) = _xrpNext(source, parts[3]!, index, queue);
    if (old != null && (old.nonce != sequence || old.fee != fee))
      throw _changed;
    if (_int(source['Flags'], max: 0xffffffff) & 0x00100000 != 0) {
      throw const NativeError(
        'The master key is disabled on this XRP account.',
      );
    }
    final reserve = _xrpReserve(ledger, source);
    if (funds < amount + fee + reserve) {
      throw NativeError(
        'Leave ${coin.format(reserve)} in this account after the network fee for the XRP reserve.',
      );
    }
    if (target == null) {
      if (amount < base)
        throw NativeError(
          'A new XRP account needs at least ${coin.format(base)}.',
        );
    } else {
      final flags = _int(target['Flags'], max: 0xffffffff);
      if (flags & 0x00020000 != 0 && tag == null) {
        throw const NativeError('This account requires a destination tag.');
      }
      if (flags & (0x00080000 | 0x01000000) != 0 ||
          target.containsKey('AMMID') ||
          target.containsKey('VaultID')) {
        throw const NativeError(
          'This address restricts incoming XRP. Use a different address.',
        );
      }
    }
    return NativePlan(
      asset: coin,
      from: from,
      to: to,
      amount: amount,
      fee: fee,
      tag: tag,
      nonce: sequence,
      lastLedger: last,
      level: level,
      balanceBefore: funds,
    );
  }

  @override
  Future<void> broadcast(Asset asset, NativeWire wire) =>
      _dispatch(asset, wire);

  /// Fresh sends enter here after signing and rechecking the approved plan.
  /// Cancellation uses broadcast() with its marker already persisted.
  Future<void> broadcastReviewed(
    NativePlan plan,
    NativeWire wire,
    Future<void> Function() beforeWrite,
  ) => _dispatch(plan.asset, wire, plan: plan, beforeWrite: beforeWrite);

  Future<void> _dispatch(
    Asset asset,
    NativeWire wire, {
    NativePlan? plan,
    Future<void> Function()? beforeWrite,
  }) async {
    if (wire.asset != asset || (plan == null) != (beforeWrite == null)) {
      throw const NativeNotSubmitted();
    }
    final queue = plan == null ? null : _queue(asset);
    final validity = Stopwatch()..start();
    final key = (asset.feeAsset, wire.id);
    // If there was a previous attempt its outcome may be unknown.
    if (!_attempts.add(key)) throw _unavailable;
    try {
      _checkId(asset, wire.id);
      if (wire.payload.isEmpty || wire.payload.length > 2048)
        throw _unavailable;
      if (asset.evm) {
        if (!RegExp(r'^0x(?:[0-9a-fA-F]{2})+$').hasMatch(wire.payload))
          throw _unavailable;
      } else if (asset == Asset.sol) {
        if (base64Encode(base64Decode(wire.payload)) != wire.payload)
          throw _unavailable;
      } else if (!RegExp(r'^(?:[0-9A-F]{2})+$').hasMatch(wire.payload)) {
        throw _unavailable;
      }
      final ledger = await _identify(asset);
      if (asset == Asset.xrp || asset == Asset.sol) {
        final hold = _queue(asset).where((h) => h.id == wire.id).firstOrNull;
        if (plan == null && _bound && hold == null) throw _changed;
        if (plan != null || hold != null) {
          // Fresh sends use the exact reviewed expiry before any hold.
          // An already journaled transfer must use its stored expiry.
          if (asset == Asset.xrp) {
            final last = plan != null ? plan.lastLedger : hold!.lastLedger;
            final index = _int(ledger!['seq']);
            if (last == null ||
                last < index + 6 ||
                last > index + 20 ||
                _int(ledger['age']) > 10)
              throw _changed;
          } else {
            final last = plan != null
                ? plan.lastValidHeight
                : hold!.lastValidHeight;
            final hash = plan != null ? plan.blockhash : hold!.blockhash;
            if (last == null ||
                hash == null ||
                !RegExp(_base58Hash).hasMatch(hash)) {
              throw _changed;
            }
            const live = {'commitment': 'confirmed'};
            final checks = await Future.wait([
              _call(asset, 'getBlockHeight', [live]),
              _solValue('isBlockhashValid', [hash, live]),
            ]);
            final left = last - _int(checks.first, min: 1);
            if (checks.last != true ||
                left < (plan == null ? 15 : 35) ||
                left > 200)
              throw _changed;
          }
        }
      }
      if (_closed) throw _unavailable;
    } catch (_) {
      _attempts.remove(key);
      throw const NativeNotSubmitted();
    }
    void current() {
      if (_closed ||
          ((asset == Asset.sol || asset == Asset.xrp) &&
              validity.elapsed >= const Duration(seconds: 10))) {
        throw _changed;
      }
    }

    Future<void> persist() async {
      current();
      _unchanged(asset, queue!);
      await beforeWrite!();
      current();
      if (!_bound) return;
      final row = _queue(asset).singleWhere((h) => h.id == wire.id);
      if (row.asset != asset ||
          row.amount != plan!.amount ||
          row.fee != plan.fee ||
          row.nonce != plan.nonce ||
          row.lastLedger != plan.lastLedger ||
          row.lastValidHeight != plan.lastValidHeight ||
          row.blockhash != plan.blockhash ||
          row.token?.id != plan.token?.id ||
          row.trustSet != plan.trustSet ||
          row.to != plan.to ||
          row.tag != plan.tag ||
          row.replacementId != null)
        throw _changed;
    }

    try {
      await _submit(asset, wire, beforeWrite == null ? null : persist);
    } on NativeNotSubmitted {
      _attempts.remove(key);
      rethrow;
    }
  }

  Future<void> _submit(
    Asset asset,
    NativeWire wire,
    Future<void> Function()? beforeWrite,
  ) async {
    if (asset.evm) {
      final returned = await _call(asset, 'eth_sendRawTransaction', [
        wire.payload,
      ], beforeWrite);
      if (returned is! String ||
          returned.toLowerCase() != wire.id.toLowerCase())
        throw _unavailable;
    } else if (asset == Asset.sol) {
      final returned = await _call(asset, 'sendTransaction', [
        wire.payload,
        {
          'encoding': 'base64',
          'skipPreflight': false,
          'preflightCommitment': 'finalized',
          'maxRetries': 0,
        },
      ], beforeWrite);
      if (returned != wire.id) throw _unavailable;
    } else {
      final result = await _xrpl('submit', {
        'tx_blob': wire.payload,
        'fail_hard': true,
      }, beforeWrite: beforeWrite);
      final queued =
          result['engine_result'] == 'terQUEUED' &&
          result['accepted'] == true &&
          result['queued'] == true;
      if ((result['engine_result'] != 'tesSUCCESS' && !queued) ||
          result['accepted'] == false ||
          _map(result['tx_json'])['hash'] != wire.id)
        throw _unavailable;
    }
    // An exact acknowledgement still means pending. Only status() can settle it.
  }

  @override
  Future<NativeStatus> status(Asset asset, String id, {String? sender}) =>
      _status(asset, id, sender, null);

  Future<NativeStatus> _status(
    Asset asset,
    String id,
    String? sender,
    NativeReservation? hold,
  ) async {
    _checkId(asset, id);
    if (asset == Asset.usdt) {
      if (sender == null) throw _unavailable;
      sender = nativeDestination(asset, sender);
    }
    await _identify(asset);
    if (asset.evm) {
      final raw = await _call(asset, 'eth_getTransactionReceipt', [id]);
      if (raw == null) {
        // A missing receipt is normal while a transaction is in a pool.
        // Presence is informative only. It never settles a reservation.
        final waiting = await _call(asset, 'eth_getTransactionByHash', [id]);
        if (waiting == null) return NativeStatus.unknown;
        final tx = _map(waiting);
        final from = tx['from'];
        if (tx['hash'] != id ||
            from is! String ||
            !RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(from) ||
            (sender != null && from.toLowerCase() != sender.toLowerCase()) ||
            (tx['chainId'] != null &&
                _quantity(tx['chainId']) != BigInt.from(asset.chainId))) {
          throw _unavailable;
        }
        return NativeStatus.pending;
      }
      final receipt = _map(raw);
      if (receipt['transactionHash'] != id) throw _unavailable;
      final height = _quantity(receipt['blockNumber']);
      final blockId = receipt['blockHash'];
      if (height == BigInt.zero || blockId is! String) throw _unavailable;
      _checkId(asset, blockId);
      final finalized = _map(
        await _call(asset, 'eth_getBlockByNumber', ['finalized', false]),
      );
      if (_quantity(finalized['number']) < height) return NativeStatus.pending;
      final block = _map(
        await _call(asset, 'eth_getBlockByNumber', [
          receipt['blockNumber'],
          false,
        ]),
      );
      if (_quantity(block['number']) != height ||
          block['hash'] != blockId ||
          block['transactions'] is! List ||
          !(block['transactions'] as List).contains(id))
        throw _unavailable;
      if (asset == Asset.usdt || hold != null) {
        await _verifyTokenReceipt(receipt, sender!, id, hold);
      }
      return switch (receipt['status']) {
        '0x1' => NativeStatus.success,
        '0x0' => NativeStatus.failed,
        _ => throw _unavailable,
      };
    }
    if (asset == Asset.sol) {
      final values = await _solValue('getSignatureStatuses', [
        [id],
        {'searchTransactionHistory': true},
      ]);
      if (values is! List || values.length != 1) throw _unavailable;
      if (values.single == null) return NativeStatus.unknown;
      final item = _map(values.single);
      if (item['confirmationStatus'] != 'finalized')
        return NativeStatus.pending;
      _int(item['slot'], min: 1);
      if (!item.containsKey('err')) throw _unavailable;
      final error = item['err'];
      if (hold != null) {
        await _verifySolReceipt(hold, sender!, item);
      }
      if (error == null) return NativeStatus.success;
      if ((error is String && error.isNotEmpty) ||
          (error is _Json && error.length == 1)) {
        return NativeStatus.failed;
      }
      throw _unavailable;
    }
    final tx = await _xrpl('tx', {
      'transaction': id,
      'binary': false,
    }, allowedError: 'txnNotFound');
    if (tx['error'] == 'txnNotFound') return NativeStatus.unknown;
    if (tx['hash'] != id) throw _unavailable;
    if (tx['validated'] != true) return NativeStatus.pending;
    _int(tx['ledger_index'], min: 1, max: 0xffffffff);
    final code = _map(tx['meta'])['TransactionResult'];
    if (hold != null) _verifyIssuedReceipt(hold, sender!, tx);
    if (code == 'tesSUCCESS') return NativeStatus.success;
    if (code is String && RegExp(r'^tec[A-Z0-9_]+$').hasMatch(code))
      return NativeStatus.failed;
    throw _unavailable;
  }

  // The journal stores the hash, not a reusable payment instruction. Fetch
  // that exact mined transaction to bind the event to its transfer arguments.
  // Missing or conflicting evidence leaves the wallet's reservation intact.
  Future<void> _verifyTokenReceipt(
    _Json receipt,
    String sender,
    String id,
    NativeReservation? hold,
  ) async {
    final coin = hold?.asset ?? Asset.usdt;
    final contract = hold?.token?.address ?? usdtContract;
    bool matches(Object? x, String expected) =>
        x is String && x.toLowerCase() == expected.toLowerCase();
    if (!matches(receipt['from'], sender) || !matches(receipt['to'], contract))
      throw _unavailable;
    final tx = _map(await _call(coin, 'eth_getTransactionByHash', [id]));
    final input = tx['input'];
    if (tx['hash'] != id ||
        tx['blockHash'] != receipt['blockHash'] ||
        tx['blockNumber'] != receipt['blockNumber'] ||
        !matches(tx['from'], sender) ||
        !matches(tx['to'], contract) ||
        _quantity(tx['chainId']) != BigInt.from(coin.chainId) ||
        _quantity(tx['value']) != BigInt.zero ||
        input is! String ||
        !RegExp(r'^0xa9059cbb0{24}[0-9a-fA-F]{104}$').hasMatch(input)) {
      throw _unavailable;
    }
    final recipient = nativeDestination(
      coin,
      '0x${input.substring(34, 74).toLowerCase()}',
    );
    final units = _word('0x${input.substring(74)}');
    if (recipient == sender ||
        units == BigInt.zero ||
        tokenCall(contract, recipient, units) != input.toLowerCase()) {
      throw _unavailable;
    }
    if (hold != null &&
        (hold.to != recipient ||
            hold.amount != units ||
            _quantity(tx['nonce']) != BigInt.from(hold.nonce!) ||
            _quantity(tx['gasPrice']) * _quantity(tx['gas']) != hold.fee)) {
      throw _unavailable;
    }
    final logs = receipt['logs'];
    if (logs is! List) throw _unavailable;
    if (receipt['status'] == '0x0' && logs.isEmpty) return;
    if (receipt['status'] != '0x1' || logs.length > 256) throw _unavailable;
    // External tokens may also emit approval and accounting events. Require
    // exactly one direct Transfer by the reviewed contract. A missing event
    // or split (taxed) payment is not evidence of the promised receipt.
    final transfers = hold == null
        ? logs
        : logs.where((raw) {
            final event = _map(raw);
            final topics = event['topics'];
            return matches(event['address'], contract) &&
                topics is List &&
                topics.isNotEmpty &&
                matches(topics.first, _transferTopic);
          });
    if (transfers.length != 1) throw _unavailable;
    final event = _map(transfers.single);
    final topics = event['topics'];
    if (!matches(event['address'], contract) ||
        event['removed'] != false ||
        event['transactionHash'] != id ||
        event['blockHash'] != receipt['blockHash'] ||
        event['blockNumber'] != receipt['blockNumber'] ||
        topics is! List ||
        topics.length != 3 ||
        !matches(topics[0], _transferTopic) ||
        !matches(topics[1], '0x${_addressWord(sender)}') ||
        !matches(topics[2], '0x${_addressWord(recipient)}') ||
        _word(event['data']) != units)
      throw _unavailable;
  }
}
