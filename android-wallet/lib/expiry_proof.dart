part of 'native_rpc.dart';

/// Read-only proof for ordinary Solana recent-blockhash transfers and
/// sequence-based XRP Ledger transfers. Never infer expiry from wall time.
/// The caller must recheck the exact journal entry and refresh balances.
extension ExpiryProof on NativeRpc {
  Future<bool> verifyExpiry(NativeReservation row, String sender) async {
    if (_closed ||
        (row.asset != Asset.sol && row.asset != Asset.xrp) ||
        row.amount == null ||
        row.amount! <= BigInt.zero ||
        row.fee == null ||
        row.fee! <= BigInt.zero ||
        row.replacementId != null ||
        (row.token != null && row.token!.network != row.asset)) {
      return false;
    }
    final check = _ExpiryCheck(this, row);
    try {
      _checkId(row.asset, row.id);
      if (nativeDestination(row.asset, sender) != sender) return false;
      final result =
          await (row.asset == Asset.sol ? check.solana() : check.xrpl(sender))
              .timeout(const Duration(seconds: 18));
      return result && !_closed;
    } catch (_) {
      // Incomplete history, rate limits and contradictory responses all
      // leave the reservation in place. Do not reflect RPC errors in the UI.
      return false;
    } finally {
      check.finished = true;
    }
  }
}

final class _ExpiryCheck {
  _ExpiryCheck(this.rpc, this.row);
  final NativeRpc rpc;
  final NativeReservation row;
  bool finished = false;

  // Use the existing size-limited, no-redirect, session-owned HTTPS transport.
  // The only endpoints are the constants in solana() and xrpl() below.
  Future<Object?> _read(
    String host,
    String method,
    List<Object?> params,
  ) async {
    if (finished || rpc._closed) throw _unavailable;
    final sol = row.asset == Asset.sol;
    final id = ++rpc._counter;
    final body = <String, Object?>{
      if (sol) ...{'jsonrpc': '2.0', 'id': id},
      'method': method,
      'params': params,
    };
    final doc = _map(
      await (rpc._fixture ?? rpc._post)(
        Uri.parse(host),
        body,
      ).timeout(const Duration(seconds: 8)),
    );
    if (finished ||
        rpc._closed ||
        doc.containsKey('error') ||
        !doc.containsKey('result') ||
        sol && (doc['jsonrpc'] != '2.0' || _int(doc['id']) != id)) {
      throw _unavailable;
    }
    return doc['result'];
  }

  Future<bool> solana() async {
    final last = _int(row.lastValidHeight, min: 1);
    final hash = row.blockhash;
    if (!_solKey(hash) ||
        row.nonce != null ||
        row.lastLedger != null ||
        row.trustSet ||
        row.tag != null)
      return false;
    final results = await Future.wait([
      for (final host in [
        NativeRpc._hosts[Asset.sol]!,
        'https://solana-rpc.publicnode.com/',
      ])
        _solAt(host, last, hash!),
    ], eagerError: true);
    // Do not compare a slot with a block height. Skipped slots count only
    // towards the former. Reject markedly divergent views of the chain.
    return (results.first.$1 - results.last.$1).abs() <= 64 &&
        (results.first.$2 - results.last.$2).abs() <= 128;
  }

  Future<(int, int)> _solAt(String host, int last, String hash) async {
    if (await _read(host, 'getGenesisHash', const []) != _genesis)
      throw _unavailable;
    final height = _int(
      await _read(host, 'getBlockHeight', const [_solConfig]),
      min: 1,
    );
    if (height <= last) throw _unavailable;
    // Verify the *signed* blockhash itself, independently of the stored
    // lastValidBlockHeight estimate. Durable nonces are never used here.
    final valid = _map(
      await _read(host, 'isBlockhashValid', [hash, _solConfig]),
    );
    final slot = _int(_map(valid['context'])['slot'], min: 1);
    if (valid['value'] != false) throw _unavailable;

    // An expired blockhash alone says nothing about prior settlement. A
    // provisional/finalized signature, a lagging node, or a transaction at
    // either provider prevents an expiry release.
    final history = await Future.wait([
      _read(host, 'getSignatureStatuses', [
        [row.id],
        {'searchTransactionHistory': true, 'minContextSlot': slot},
      ]),
      _read(host, 'getTransaction', [
        row.id,
        {
          ..._solConfig,
          'encoding': 'base64',
          'maxSupportedTransactionVersion': 0,
        },
      ]),
    ], eagerError: true);
    final signatures = _map(history.first);
    final values = signatures['value'];
    if (_int(_map(signatures['context'])['slot']) < slot ||
        values is! List ||
        values.length != 1 ||
        values.single != null ||
        history.last != null)
      throw _unavailable;
    return (height, slot);
  }

  Future<bool> xrpl(String sender) async {
    final last = _int(row.lastLedger, min: 21, max: 0xffffffff);
    final sequence = _int(row.nonce, min: 1, max: 0xffffffff);
    if (row.blockhash != null || row.lastValidHeight != null) return false;
    // Both operators serve history. A general-purpose node may have
    // already pruned the exact ledger interval after a long offline period.
    const hosts = ['https://s2.ripple.com:51234/', 'https://xrplcluster.com/'];
    final heads = await Future.wait([
      for (final host in hosts) _head(host),
    ], eagerError: true);
    final a = heads.first, b = heads.last;
    if ((a.$1 - b.$1).abs() > 4 || a.$1 == b.$1 && a.$2 != b.$2) return false;
    final ledger = a.$1 < b.$1 ? a : b;
    if (ledger.$1 <= last) return false;
    final results = await Future.wait([
      for (final host in hosts) _xrpAt(host, sender, last, ledger),
    ], eagerError: true);
    return results.first == results.last && results.first.$1 <= sequence;
  }

  Future<(int, String)> _head(String host) async {
    final info = _map(
      await _read(host, 'server_info', const [
        {'ledger_index': 'current'},
      ]),
    );
    if (info['status'] != 'success' || info.containsKey('error'))
      throw _unavailable;
    final server = _map(info['info']);
    if (_int(server['network_id']) != 0) throw _unavailable;
    final ledger = _map(server['validated_ledger']);
    _int(ledger['age'], max: 30);
    final hash = ledger['hash'] as String;
    _checkId(Asset.xrp, hash);
    return (_int(ledger['seq'], min: 1, max: 0xffffffff), hash);
  }

  Future<(int, BigInt)> _xrpAt(
    String host,
    String sender,
    int last,
    (int, String) ledger,
  ) async {
    // Both XRP plans set LastLedgerSequence to the review ledger plus 20.
    // Include the review ledger itself. txnNotFound without searched_all
    // does not establish that every possible validated ledger was checked.
    final first = last - 20;
    final results = await Future.wait([
      _read(host, 'tx', [
        {
          'transaction': row.id,
          'binary': false,
          'min_ledger': first,
          'max_ledger': last,
        },
      ]),
      _read(host, 'account_info', [
        {'account': sender, 'ledger_index': ledger.$1},
      ]),
    ], eagerError: true);
    final tx = _map(results.first);
    final request = _map(tx['request']);
    if (tx['status'] != 'error' ||
        tx['error'] != 'txnNotFound' ||
        tx['searched_all'] != true ||
        tx.containsKey('hash') ||
        tx.containsKey('validated') ||
        tx.containsKey('meta') ||
        request['transaction'] != row.id ||
        _int(request['min_ledger']) != first ||
        _int(request['max_ledger']) != last)
      throw _unavailable;
    // The ordinary Sequence must also be unconsumed in the same validated
    // post-expiry ledger at both endpoints. A live queue is not proof.
    final result = _map(results.last);
    final account = _map(result['account_data']);
    if (result['status'] != 'success' ||
        result.containsKey('error') ||
        result['validated'] != true ||
        _int(result['ledger_index']) != ledger.$1 ||
        result.containsKey('ledger_hash') &&
            result['ledger_hash'] != ledger.$2 ||
        account['LedgerEntryType'] != 'AccountRoot' ||
        account['Account'] != sender)
      throw _unavailable;
    return (
      _int(account['Sequence'], min: 1, max: 0xffffffff),
      _drops(account['Balance']),
    );
  }
}
