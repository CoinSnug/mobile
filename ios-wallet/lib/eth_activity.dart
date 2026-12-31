part of 'native_rpc.dart';

// These are transient Activity observations. They have no path to signing,
// submission, reservation settlement, available balances or chart inputs.
final class EtherReading {
  const EtherReading._(
    this.movement,
    this.sender,
    this.nonce,
    this.tip,
    this.finalizedTip,
  );
  final Movement movement;
  final String sender;
  final int nonce, tip, finalizedTip;
  bool get pending => movement.height == 0;
  bool get finalized => !pending && movement.height <= finalizedTip;
}

String _ethAddress(Object? value) {
  if (value is! String || !RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(value))
    throw _unavailable;
  return value.toLowerCase();
}

String _ethHash(Object? value) {
  if (value is! String) throw _unavailable;
  _checkId(Asset.eth, value);
  return value.toLowerCase();
}

int _ethNumber(Object? value, {int min = 0, int max = 0xffffffff}) {
  final n = _quantity(value);
  if (n < BigInt.from(min) || n > BigInt.from(max)) throw _unavailable;
  return n.toInt();
}

extension EtherActivity on NativeRpc {
  EtherProbe etherProbe(String owner, {bool Function()? active}) =>
      EtherProbe._(this, _ethAddress(owner), active);

  // A finalized outgoing transfer can outlive its local hold even when
  // Routescan has not seen it yet. Retain only fresh, complete public facts.
  Future<({Movement movement, int finalizedTip})?> finalizedEther(
    String owner,
    String id,
  ) async {
    try {
      final read = await etherProbe(owner).lookup(id);
      if (read != null &&
          read.finalized &&
          read.sender == owner.toLowerCase() &&
          !_closed) {
        return (movement: read.movement, finalizedTip: read.finalizedTip);
      }
    } catch (_) {
      // The ordinary paged history can still recover the payment later.
    }
    return null;
  }
}

// A single polling pass shares identity checks, heads and canonical blocks.
// A fallback re-reads the entire proof on dRPC, never a mix of two chains.
final class EtherProbe {
  EtherProbe._(this._rpc, this._owner, this._active);
  final NativeRpc _rpc;
  final String _owner;
  final bool Function()? _active;
  final _secondaryIds = <String>{};
  late final _first = _EtherNode(_rpc, false, _check);
  late final _second = _EtherNode(_rpc, true, _check);

  void _check() {
    if (_rpc._closed || _active?.call() == false) throw _unavailable;
  }

  Future<T> _read<T>(
    Future<T> Function(_EtherNode node) read, {
    bool secondary = false,
  }) async {
    _check();
    try {
      final result = await read(secondary ? _second : _first);
      _check();
      return result;
    } on _EtherOffline {
      _check();
      final result = await read(secondary ? _first : _second);
      _check();
      return result;
    }
  }

  /// A pending block is only a candidate list. Some clients fill in all
  /// block fields on speculative transactions, others alias the latest block.
  /// Never show a candidate without its own independent by-hash lookup.
  Future<List<String>> incoming() => _read((node) async {
    final raw = _map(
      await node.call('eth_getBlockByNumber', ['pending', true]),
    );
    final rows = raw['transactions'];
    if (rows is! List || rows.length > 8192) throw _unavailable;
    final ids = <String>{};
    for (final row in rows) {
      if (row is! _Json ||
          row['to'] is! String ||
          (row['to'] as String).toLowerCase() != _owner)
        continue;
      try {
        if (_ethAddress(row['from']) == _owner ||
            _quantity(row['value']) == BigInt.zero ||
            row['chainId'] != null && _quantity(row['chainId']) != BigInt.one)
          continue;
        final id = _ethHash(row['hash']);
        _ethNumber(row['nonce'], max: 0x1fffffffffffff);
        ids.add(id);
        if (ids.length == 6) break;
      } catch (_) {
        // A bad candidate must not suppress an unrelated valid transfer.
      }
    }
    // The two nodes can see different pools. Start by checking the node
    // that actually returned the candidate, even if the first is online.
    if (node.secondary) _secondaryIds.addAll(ids);
    return ids.toList(growable: false);
  });

  Future<EtherReading?> lookup(String hash) {
    final id = _ethHash(hash);
    var visited = false;
    return _read((node) async {
      final retry = visited;
      visited = true;
      final facts = await Future.wait([
        node.call('eth_getTransactionByHash', [id]),
        node.call('eth_getTransactionReceipt', [id]),
      ]);
      // A lagging or pruned node can successfully return two nulls. Give
      // the other node one independent check before dropping a known ID.
      // Unrelated or contradictory non-null evidence never enters this path.
      if (facts.first == null && facts.last == null) {
        if (!retry) throw const _EtherOffline();
        return null;
      }
      final tx = _map(facts.first);
      final from = _ethAddress(tx['from']), to = _ethAddress(tx['to']);
      final own = from == _owner;
      final value = _quantity(tx['value']);
      if (_ethHash(tx['hash']) != id ||
          (tx['chainId'] != null && _quantity(tx['chainId']) != BigInt.one))
        throw _unavailable;
      if ((!own && to != _owner) || to == from || value == BigInt.zero)
        return null;
      final nonce = _ethNumber(tx['nonce'], max: 0x1fffffffffffff);
      if (facts.last == null) {
        for (final key in ['blockHash', 'blockNumber', 'transactionIndex']) {
          if (!tx.containsKey(key) || tx[key] != null) throw _unavailable;
        }
        if (own || _quantity(tx['chainId']) != BigInt.one) return null;
        return EtherReading._(
          Movement(
            asset: Asset.eth,
            id: id,
            time: 0,
            height: 0,
            delta: value,
            fee: BigInt.zero,
            peer: from,
          ),
          from,
          nonce,
          0,
          0,
        );
      }

      final receipt = _map(facts.last);
      final height = _ethNumber(tx['blockNumber'], min: 1);
      final blockId = _ethHash(tx['blockHash']);
      final position = _ethNumber(tx['transactionIndex'], max: 8191);
      final failed = _ethNumber(receipt['status'], max: 1) == 0;
      if (_ethHash(receipt['transactionHash']) != id ||
          _ethAddress(receipt['from']) != from ||
          _ethAddress(receipt['to']) != to ||
          _ethHash(receipt['blockHash']) != blockId ||
          _ethNumber(receipt['blockNumber']) != height ||
          _ethNumber(receipt['transactionIndex']) != position)
        throw _unavailable;
      if (!own && failed) return null;
      final block = await node.block(tx['blockNumber'] as String);
      final ids = block['transactions'];
      final stamp = _ethNumber(
        block['timestamp'],
        min: 1438269973,
        max: 4102444800,
      );
      if (_ethHash(block['hash']) != blockId ||
          _ethNumber(block['number']) != height ||
          tx['blockTimestamp'] != null &&
              _ethNumber(tx['blockTimestamp']) != stamp ||
          ids is! List ||
          ids.length > 8192 ||
          position >= ids.length ||
          _ethHash(ids[position]) != id ||
          ids.map(_ethHash).toSet().length != ids.length)
        throw _unavailable;

      var fee = BigInt.zero;
      if (own) {
        final gas = _ethNumber(receipt['gasUsed'], min: 1, max: 10000000000);
        final price = _quantity(receipt['effectiveGasPrice'] ?? tx['gasPrice']);
        if (price.bitLength > 64 || price == BigInt.zero) throw _unavailable;
        fee = BigInt.from(gas) * price;
        if (receipt['blobGasUsed'] != null || receipt['blobGasPrice'] != null) {
          final blob = _ethNumber(receipt['blobGasUsed'], max: 10000000000);
          final blobPrice = _quantity(receipt['blobGasPrice']);
          if (blobPrice.bitLength > 64) throw _unavailable;
          fee += BigInt.from(blob) * blobPrice;
        }
        if ((value + fee).bitLength > 256) throw _unavailable;
      }
      final heads = await node.heads;
      if (heads.tip != null && heads.tip! < height ||
          heads.tip != null && heads.finalized > heads.tip! ||
          heads.finalized == height && heads.hash != blockId)
        throw _unavailable;
      final tip =
          heads.tip ?? (heads.finalized > height ? heads.finalized : height);
      return EtherReading._(
        Movement(
          asset: Asset.eth,
          id: id,
          time: stamp,
          height: height,
          delta: own ? -(fee + (failed ? BigInt.zero : value)) : value,
          fee: fee,
          peer: own ? to : from,
          nonce: own ? nonce : null,
          failed: failed,
        ),
        from,
        nonce,
        tip,
        heads.finalized,
      );
    }, secondary: _secondaryIds.contains(id));
  }
}

final class _EtherOffline implements Exception {
  const _EtherOffline();
}

final class _EtherNode {
  _EtherNode(this.rpc, this.secondary, this.check);
  final NativeRpc rpc;
  final bool secondary;
  final void Function() check;
  late final _identity = _identify();
  final _blocks = <String, Future<_Json>>{};
  late final heads = _heads();

  Future<void> _identify() async {
    if (_quantity(await _send('eth_chainId', const [])) != BigInt.one)
      throw _unavailable;
  }

  Future<Object?> call(String method, List<Object?> args) async {
    await _identity;
    return _send(method, args);
  }

  Future<Object?> _send(String method, List<Object?> args) async {
    check();
    if (!const {
      'eth_chainId',
      'eth_blockNumber',
      'eth_getBlockByNumber',
      'eth_getTransactionByHash',
      'eth_getTransactionReceipt',
    }.contains(method))
      throw _unavailable;
    final endpoint = secondary
        ? 'https://eth.drpc.org/'
        : NativeRpc._hosts[Asset.eth]!;
    final id = ++rpc._counter;
    final Object? raw;
    try {
      raw = await (rpc._fixture ?? rpc._post)(Uri.parse(endpoint), {
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        'params': args,
      });
    } catch (_) {
      throw const _EtherOffline();
    }
    check();
    final doc = _map(raw);
    if (doc['jsonrpc'] != '2.0' || doc['id'] is! int || doc['id'] != id)
      throw _unavailable;
    if (doc.containsKey('error') && !doc.containsKey('result'))
      throw const _EtherOffline();
    if (doc.containsKey('error') || !doc.containsKey('result'))
      throw _unavailable;
    return doc['result'];
  }

  Future<_Json> block(String tag) => _blocks.putIfAbsent(tag, () async {
    final value = await call('eth_getBlockByNumber', [tag, false]);
    if (value == null) throw const _EtherOffline();
    return _map(value);
  });

  Future<({int? tip, int finalized, String? hash})> _heads() async {
    // Exact canonical membership alone establishes one inclusion. An
    // unavailable optional head must not become evidence of finality.
    int? tip;
    int finalized = 0;
    String? hash;
    await Future.wait([
      () async {
        try {
          tip = _ethNumber(await call('eth_blockNumber', []), min: 1);
        } catch (_) {}
      }(),
      () async {
        try {
          final head = await block('finalized');
          hash = _ethHash(head['hash']);
          finalized = _ethNumber(head['number'], min: 1);
        } catch (_) {}
      }(),
    ]);
    return (tip: tip, finalized: finalized, hash: hash);
  }
}
