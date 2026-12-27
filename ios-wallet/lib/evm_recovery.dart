part of 'native_rpc.dart';

// Read-only. Never pass signed bytes to the secondary service. Both nodes
// must identify the correct network before learning the address or hashes.
typedef _ReadEvm = Future<Object?> Function(String, List<Object?>);

extension EvmRecovery on NativeRpc {
  Future<List<_ReadEvm>> _readers(NativeReservation row, String sender) async {
    final coin = row.asset.feeAsset;
    if (_closed ||
        !coin.evm ||
        row.nonce == null ||
        row.nonce! < 0 ||
        row.amount == null ||
        row.amount! <= BigInt.zero ||
        row.fee == null ||
        row.fee! <= BigInt.zero ||
        nativeDestination(coin, sender) != sender)
      throw _unavailable;
    _checkId(coin, row.id);
    if (row.replacementId != null) _checkId(coin, row.replacementId!);
    final secondary = Uri.parse(
      coin == Asset.eth
          ? 'https://eth.drpc.org/'
          : 'https://bsc-rpc.publicnode.com/',
    );
    Future<Object?> other(String method, List<Object?> params) async {
      if (_closed ||
          !const {
            'eth_chainId',
            'eth_getTransactionCount',
            'eth_getBlockByNumber',
            'eth_getBalance',
            'eth_getCode',
            'eth_getTransactionByHash',
            'eth_getTransactionReceipt',
          }.contains(method)) {
        throw _unavailable;
      }
      final counter = ++_counter;
      final doc = _map(
        await (_fixture ?? _post)(secondary, {
          'id': counter,
          'jsonrpc': '2.0',
          'method': method,
          'params': params,
        }),
      );
      if (_closed ||
          doc.containsKey('error') ||
          !doc.containsKey('result') ||
          doc['jsonrpc'] != '2.0' ||
          doc['id'] is! int ||
          doc['id'] != counter)
        throw _unavailable;
      return doc['result'];
    }

    final readers = <_ReadEvm>[(m, p) => _call(coin, m, p), other];
    await Future.wait(
      readers.map((read) async {
        if (_quantity(await read('eth_chainId', [])) !=
            BigInt.from(coin.chainId))
          throw _unavailable;
      }),
    );
    return readers;
  }

  /// A missing transaction never releases a reservation. Finalized account
  /// state beyond its nonce makes it impossible for the old transaction to
  /// execute later. It does not, by itself, identify the winning transaction.
  Future<HoldRelease?> checkConsumed(NativeReservation row, String sender) =>
      _consumed(row, sender).timeout(const Duration(seconds: 26));

  Future<HoldRelease?> _consumed(NativeReservation row, String sender) async {
    final readers = await _readers(row, sender);
    final nonce = BigInt.from(row.nonce!);
    final network = row.asset.feeAsset;
    final counts = await Future.wait(
      readers.map(
        (read) async => _quantity(
          await read('eth_getTransactionCount', [sender, 'finalized']),
        ),
      ),
    );
    if (counts.any((v) => v <= nonce)) return null;
    final heads = await Future.wait(
      readers.map(
        (read) async =>
            _map(await read('eth_getBlockByNumber', ['finalized', false])),
      ),
    );
    final heights = heads.map((m) => _quantity(m['number'])).toList();
    final height = heights.reduce((a, b) => a < b ? a : b);
    if (height <= BigInt.zero) throw _unavailable;
    final tag = '0x${height.toRadixString(16)}';
    final anchor = await Future.wait([
      for (var i = 0; i < 2; i++)
        heights[i] == height
            ? Future.value(heads[i])
            : readers[i]('eth_getBlockByNumber', [tag, false]).then(_map),
    ]);
    List<String> members(_Json block) {
      final list = block['transactions'];
      if (list is! List) throw _unavailable;
      final seen = <String>{};
      for (final value in list) {
        if (value is! String ||
            value.toLowerCase() == row.id ||
            !seen.add(value.toLowerCase()))
          throw _unavailable;
        _checkId(network, value);
      }
      return list.cast<String>();
    }

    for (final block in anchor) {
      members(block);
      if (block['hash'] is! String ||
          block['hash'] != anchor.first['hash'] ||
          _quantity(block['number']) != height)
        throw _unavailable;
      _checkId(network, block['hash'] as String);
    }
    if (members(anchor.first).join(',') != members(anchor.last).join(','))
      throw _unavailable;
    final replacement = row.replacementId;
    final proofs = await Future.wait(
      readers.map((read) async {
        final responses = await Future.wait([
          read('eth_getTransactionCount', [sender, tag]),
          read('eth_getTransactionReceipt', [row.id]),
          read('eth_getTransactionByHash', [row.id]),
          if (replacement != null)
            read('eth_getTransactionReceipt', [replacement]),
        ]);
        final count = _quantity(responses.first);
        if (count <= nonce || responses[1] != null || responses[2] != null) {
          throw const NativeError(
            'The original may have been included. Check its status and history before making another payment.',
          );
        }
        String? winner;
        if (replacement != null && responses[3] != null) {
          final receipt = _map(responses[3]);
          final hash = receipt['blockHash'];
          if (hash is! String ||
              receipt['transactionHash'] != replacement ||
              _quantity(receipt['blockNumber']) > height ||
              _quantity(receipt['blockNumber']) <= BigInt.zero ||
              receipt['status'] != '0x1' ||
              _quantity(receipt['gasUsed']) != _gas ||
              _quantity(receipt['effectiveGasPrice']) != row.replacementPrice ||
              !_sameAccount(receipt['from'], sender) ||
              !_sameAccount(receipt['to'], sender))
            throw _unavailable;
          _checkId(network, hash);
          final tx = _map(
            await read('eth_getTransactionByHash', [replacement]),
          );
          if (tx['hash'] != replacement ||
              tx['blockHash'] != hash ||
              tx['blockNumber'] != receipt['blockNumber'] ||
              tx['transactionIndex'] != receipt['transactionIndex'] ||
              _quantity(tx['nonce']) != nonce ||
              _quantity(tx['chainId']) != BigInt.from(network.chainId) ||
              !_sameAccount(tx['from'], sender) ||
              !_sameAccount(tx['to'], sender) ||
              _quantity(tx['gas']) != _gas ||
              _quantity(tx['gasPrice']) != row.replacementPrice ||
              _quantity(tx['value']) != BigInt.zero ||
              tx['input'] != '0x')
            throw _unavailable;
          final block = _map(
            await read('eth_getBlockByNumber', [receipt['blockNumber'], false]),
          );
          if (_quantity(receipt['blockNumber']) == height &&
              (hash != anchor.first['hash'] ||
                  members(block).join(',') != members(anchor.first).join(',')))
            throw _unavailable;
          if (block['hash'] != hash ||
              block['number'] != receipt['blockNumber'] ||
              BigInt.from(members(block).indexOf(replacement)) !=
                  _quantity(receipt['transactionIndex']))
            throw _unavailable;
          winner = hash;
        }
        return (count, winner);
      }),
    );
    if (_closed || proofs.first != proofs.last) throw _unavailable;
    return proofs.first.$2 != null
        ? HoldRelease.cancelled
        : HoldRelease.nonceUsed;
  }

  bool _sameAccount(Object? candidate, String account) =>
      candidate is String && candidate.toLowerCase() == account.toLowerCase();

  /// A quote is a review, never permission to sign or transmit. Verify the
  /// pending nonce on each provider to avoid replacing an unrelated payment.
  Future<CancellationQuote> cancellationQuote(
    NativeReservation row,
    String sender,
  ) => _quoteSelf(row, sender).timeout(const Duration(seconds: 24));

  Future<CancellationQuote> _quoteSelf(
    NativeReservation row,
    String sender,
  ) async {
    final readers = await _readers(row, sender);
    final coin = row.asset.feeAsset;
    final nonce = BigInt.from(row.nonce!);
    final checks = await Future.wait(
      readers.map((read) async {
        final results = await Future.wait([
          read('eth_getTransactionCount', [sender, 'latest']),
          read('eth_getTransactionCount', [sender, 'pending']),
          read('eth_getBalance', [sender, 'latest']),
          read('eth_getCode', [sender, 'latest']),
          read('eth_getTransactionReceipt', [row.id]),
          read('eth_getTransactionByHash', [row.id]),
          if (row.replacementId != null) ...[
            read('eth_getTransactionReceipt', [row.replacementId]),
            read('eth_getTransactionByHash', [row.replacementId]),
          ],
        ]);
        final current = _quantity(results[0]), pending = _quantity(results[1]);
        if (current > nonce ||
            results[4] != null ||
            results.length > 6 && results[6] != null) {
          throw const NativeError(
            'This nonce may already be in a block. Wait for finality, then check again.',
          );
        }
        if (current < nonce)
          throw const NativeError(
            'Check the earlier transaction on this network first. This payment is waiting for a lower nonce.',
          );
        if (results[3] != '0x')
          throw const NativeError(
            'Cancellation is unavailable for a wallet with contract code.',
          );
        if (pending < current || pending > current + BigInt.one)
          throw _pendingError;
        if (results.length > 6 && results[5] != null && results[7] != null)
          throw _unavailable;
        BigInt? seenPrice;
        for (int i = 5; i < results.length; i += 2) {
          if (results[i] == null) continue;
          final tx = _map(results[i]);
          if (tx['hash'] != (i == 5 ? row.id : row.replacementId) ||
              !_sameAccount(tx['from'], sender) ||
              _quantity(tx['nonce']) != nonce ||
              _quantity(tx['chainId']) != BigInt.from(coin.chainId) ||
              !tx.containsKey('blockNumber') ||
              tx['blockNumber'] != null ||
              tx['blockHash'] != null ||
              tx['transactionIndex'] != null)
            throw _unavailable;
          if (i == 5) _verifyWaitingFields(sender, row, tx);
          final price = _quantity(tx['gasPrice']);
          if (price <= BigInt.zero ||
              (i == 5 && price * _quantity(tx['gas']) != row.fee) ||
              (i != 5 &&
                  (price != row.replacementPrice ||
                      !_sameAccount(tx['to'], sender) ||
                      _quantity(tx['value']) != BigInt.zero ||
                      tx['input'] != '0x' ||
                      _quantity(tx['gas']) != _gas)))
            throw _unavailable;
          if (seenPrice == null || price > seenPrice) seenPrice = price;
        }
        if (pending != current && seenPrice == null)
          throw const NativeError(
            'Another transaction may be using this nonce. Check the network again before attempting cancellation.',
          );
        return (balance: _quantity(results[2]), seen: seenPrice);
      }),
    );
    if (checks.first.balance != checks.last.balance) throw _changed;
    final market = await _freshGasPrice(coin, NativeFee.standard);
    var previous = row.replacementPrice ?? BigInt.zero;
    for (final check in checks) {
      if (check.seen != null && check.seen! > previous) previous = check.seen!;
    }
    // If neither node saw the original, use a fresh market rate. Never
    // inflate it using the entire (possibly contract-sized) old gas budget.
    final price = NativeFee.boosted.adjust(
      previous > market ? previous : market,
    );
    final fee = price * _gas;
    _fee(coin, fee);
    if (_closed || checks.first.balance < fee) throw _insufficient;
    return CancellationQuote(
      row,
      sender,
      price,
      seen: checks.any((c) => c.seen != null),
    );
  }
}
