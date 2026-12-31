part of 'native_rpc.dart';

final class _IndexSlotDenied implements Exception {
  const _IndexSlotDenied();
}

/// A page belongs to one token and one account. A partial response may
/// contain verified rows, but is not evidence of an empty account.
final class TokenPage {
  const TokenPage({
    required this.rows,
    required this.tip,
    this.next,
    this.complete = true,
  });
  final List<Movement> rows;
  final String? next;
  final int tip;
  final bool complete;
}

extension TokenHistory on NativeRpc {
  Future<TokenPage> tokenHistory(
    TokenSpec token,
    String account, {
    String? cursor,
  }) async {
    try {
      final asset = token.network;
      final watch = WatchedToken.parse(
        network: asset,
        address: token.address,
        symbol: token.symbol,
        currency: token.currency,
      );
      if (watch.id != token.id ||
          watch.symbol != token.symbol ||
          (asset == Asset.xrp
              ? token.decimals != 96
              : token.decimals < 0 || token.decimals > 255)) {
        throw _unavailable;
      }
      final wallet = nativeDestination(asset, account);
      Object? continuation;
      if (cursor != null) {
        if (cursor.length > 8192) throw _unavailable;
        final page = await explorerJson(utf8.encode(cursor));
        if (page is! List ||
            page.length != 3 ||
            page[0] != token.id ||
            page[1] != wallet ||
            page.last == null)
          throw _unavailable;
        continuation = page.last;
      }
      if (asset != Asset.xrp) await _identify(asset);
      final page = asset.evm
          ? await _ercHistory(token, wallet, continuation)
          : asset == Asset.sol
          ? await _splHistory(token, wallet, continuation)
          : await _issuedHistory(token, wallet, continuation);
      if (_closed || cursor != null && page.next == cursor) throw _unavailable;
      return page;
    } catch (_) {
      throw const NativeError('Could not load token activity. Try again.');
    }
  }

  // Only the two existing, fixed network indexes are used for discovery.
  // Never trust an indexer's transfer amount, fee or confirmation status.
  Future<_Json> _index(Uri endpoint) async {
    if (_closed) throw _unavailable;
    final quota = endpoint.host == 'api.routescan.io' ? _ethereumIndex : null;
    if (quota != null) {
      try {
        await quota(0);
      } catch (_) {
        throw const _IndexSlotDenied();
      }
      if (_closed) throw _unavailable;
    }
    final body = _fixture != null
        ? _map(await _fixture(endpoint, const {'method': 'tokenHistory'}))
        : await _fetchIndex(endpoint, quota);
    if (_closed) throw _unavailable;
    if (quota != null) {
      final error = body['error'];
      final limited =
          error is Map && (error['code'] == 429 || error['code'] == -32005);
      if (limited ||
          body['status'] == '0' &&
              [body['message'], body['result']].whereType<String>().any(
                (text) => text.toLowerCase().contains('rate limit'),
              )) {
        await quota(2);
        throw _unavailable;
      }
    }
    return body;
  }

  Future<_Json> _fetchIndex(
    Uri endpoint,
    Future<void> Function(int)? quota,
  ) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..autoUncompress = false
      ..userAgent = null;
    _active.add(client);
    Future<_Json> fetch() async {
      final request = await client.getUrl(endpoint);
      if (_closed) throw _unavailable;
      request.followRedirects = false;
      request.persistentConnection = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      request.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      final response = await request.close();
      if (_closed) throw _unavailable;
      if (quota != null &&
          ServiceLimits.observeHttp(ServiceGroup.routescan, response)) {
        final wait = ServiceLimits.remaining(ServiceGroup.routescan);
        await quota(((wait.inMilliseconds + 999) ~/ 1000).clamp(1, 3600));
        throw _unavailable;
      }
      const limit = 256 * 1024;
      if (response.statusCode != 200 ||
          response.headers.contentType?.mimeType != 'application/json' ||
          response.contentLength > limit ||
          (response.headers.value('content-encoding') ?? 'identity') !=
              'identity') {
        throw _unavailable;
      }
      final data = BytesBuilder(copy: false);
      await for (final chunk in response) {
        if (_closed || data.length + chunk.length > limit) throw _unavailable;
        data.add(chunk);
      }
      return _map(await explorerJson(data.takeBytes()));
    }

    try {
      return await fetch().timeout(const Duration(seconds: 10));
    } finally {
      client.close(force: true);
      _active.remove(client);
    }
  }

  Future<TokenPage> _ercHistory(
    TokenSpec token,
    String wallet,
    Object? cursor,
  ) async {
    final chain = token.network;
    final eth = chain == Asset.eth;
    final owner = wallet.toLowerCase();
    final contract = token.address.toLowerCase();
    final head = _map(
      await _call(chain, 'eth_getBlockByNumber', ['finalized', false]),
    );
    final tip = _height(head['number']);
    _hexField(head['hash'], 64);
    final upper = cursor == null ? null : _int(cursor, min: 1, max: 0xffffffff);
    const window = 12;
    Uri bnbIndex({bool filtered = true}) =>
        Uri.https('api.binplorer.com', '/getAddressHistory/$owner', {
          'apiKey': 'freekey',
          if (filtered) 'token': contract,
          'limit': '$window',
          if (upper != null) 'timestamp': '$upper',
        });

    final found = <String, _Candidate>{};
    var complete = true;
    List items;
    try {
      final feed = await _index(
        eth
            ? _routescan({
                'module': 'account',
                'action': 'tokentx',
                'contractaddress': contract,
                'address': owner,
                'page': '1',
                'offset': '$window',
                'sort': 'desc',
                'startblock': '0',
                'endblock': '${upper ?? 99999999}',
              })
            : bnbIndex(),
      );
      items = feed[eth ? 'result' : 'operations'] as List;
      if (items.length > window ||
          eth &&
              feed['status'] != '1' &&
              !(items.isEmpty && feed['message'] == 'No transactions found')) {
        throw _unavailable;
      }
    } on _IndexSlotDenied {
      // An inactive session or a shared cooldown must not turn every
      // queued token lookup into two extra RPC queries.
      rethrow;
    } catch (_) {
      // A failed index can still leave recent transfers visible. The
      // recovery window is deliberately small and always retryable. Never
      // spend additional requests on a successful empty result.
      if (_closed || upper != null) rethrow;
      complete = false;
      if (eth) {
        final account = '0x${_addressWord(owner)}';
        final start = (tip - 63).clamp(1, tip);
        final filters = [
          [_transferTopic, account],
          [_transferTopic, null, account],
        ];
        // A provider may throttle one direction independently. Preserve
        // verified transfers from the other and keep the page retryable.
        Future<void> discover(List<String?> topics) async {
          final logs = await _call(chain, 'eth_getLogs', [
            {
              'fromBlock': '0x${start.toRadixString(16)}',
              'toBlock': 'latest',
              'address': contract,
              'topics': topics,
            },
          ]);
          if (logs is! List || logs.length > 256) throw _unavailable;
          for (final raw in logs) {
            final log = _map(raw);
            final id = _hexField(log['transactionHash'], 64);
            final height = _height(log['blockNumber']);
            if (height < start ||
                log['removed'] != false ||
                _hexField(log['address'], 40) != contract)
              throw _unavailable;
            found[id] = _Candidate(
              id,
              log['blockTimestamp'] == null
                  ? 0
                  : _height(log['blockTimestamp']),
              height,
              _hexField(log['blockHash'], 64),
            );
          }
        }

        await Future.wait(
          filters.map((topics) async {
            try {
              await discover(topics);
            } catch (_) {
              // The index failure above has already marked this page partial.
            }
          }),
        );
        items = const [];
      } else {
        // The configured BSC node disables eth_getLogs. Try the same
        // index's account-wide list and filter the token locally.
        final broad = await _index(bnbIndex(filtered: false));
        final data = broad['operations'];
        if (data is! List || data.length > window) throw _unavailable;
        items = data;
      }
    }
    var previous = upper ?? 0xffffffff;
    for (final raw in items) {
      try {
        final tx = _map(raw);
        final time = _number(tx[eth ? 'timeStamp' : 'timestamp']);
        final block = eth ? _number(tx['blockNumber']) : null;
        final key = block ?? time;
        if (key > previous) throw _unavailable;
        previous = key;
        final info = eth ? tx : _map(tx['tokenInfo']);
        if (_hexField(info[eth ? 'contractAddress' : 'address'], 40) !=
                contract ||
            '${info[eth ? 'tokenDecimal' : 'decimals']}' !=
                '${token.decimals}') {
          throw _unavailable;
        }
        final id = _hexField(tx[eth ? 'hash' : 'transactionHash'], 64);
        final item = _Candidate(
          id,
          time,
          block,
          tx['blockHash'] == null ? null : _hexField(tx['blockHash'], 64),
        );
        if (found.containsKey(id) && found[id]!.key != item.key)
          throw _unavailable;
        found[id] = item;
      } catch (_) {
        complete = false;
      }
    }

    // Both indexes use inclusive boundaries. Never divide a block/second
    // between pages. An unusually dense group can overflow the provider's
    // window, in which case keep the verified subset but flag a gap.
    final candidates = found.values.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    int? next = items.length == window && candidates.isNotEmpty
        ? previous
        : null;
    if (candidates.length > 6) next = candidates[6].key;
    var selected = candidates
        .where((c) => next == null || c.key > next)
        .toList();
    if (selected.isEmpty && candidates.isNotEmpty) {
      // A single block/second can contain more than the usual six
      // transfers. Finish that group within the bounded discovery window
      // instead of dropping its seventh and subsequent transactions.
      final first = candidates.first.key;
      selected = candidates
          .takeWhile((c) => c.key == first)
          .take(window)
          .toList();
      final following = candidates.skip(selected.length).firstOrNull;
      if (following?.key == first ||
          following == null && items.length == window) {
        complete = false;
        next = first > 1 ? first - 1 : null;
      } else {
        next = following?.key;
      }
    }
    final rows = <Movement>[];
    for (int i = 0; i < selected.length; i += 2) {
      if (_closed) throw _unavailable;
      await Future.wait(
        selected.skip(i).take(2).map((candidate) async {
          try {
            final row = await _ercReceipt(token, owner, candidate);
            if (row != null) rows.add(row);
          } catch (_) {
            complete = false;
          }
        }),
      );
    }
    return _page(token, wallet, tip, rows, next, complete);
  }

  Future<Movement?> _ercReceipt(
    TokenSpec token,
    String owner,
    _Candidate item,
  ) async {
    final chain = token.network;
    Object? raw;
    try {
      raw = await _call(chain, 'eth_getTransactionReceipt', [item.id]);
    } catch (_) {
      // Pruned nodes can return an RPC error instead of a null receipt.
      if (_closed || chain != Asset.eth) rethrow;
    }
    final archived = raw == null && chain == Asset.eth;
    final receipt = _map(
      archived
          ? (await _index(
              _routescan({
                'module': 'proxy',
                'action': 'eth_getTransactionReceipt',
                'txhash': item.id,
              }),
            ))['result']
          : raw,
    );
    final height = _height(receipt['blockNumber']);
    final block = _hexField(receipt['blockHash'], 64);
    final sender = _hexField(receipt['from'], 40);
    final events = receipt['logs'];
    if (_hexField(receipt['transactionHash'], 64) != item.id ||
        _quantity(receipt['status']) != BigInt.one ||
        item.block != null && item.block != block ||
        item.height != null && item.height != height ||
        events is! List ||
        events.length > 4096)
      throw _unavailable;
    final peers = <String>{};
    final used = <BigInt>{};
    var delta = BigInt.zero;
    var time = item.time;
    var timestamped = false;
    void verifyTime(Object? raw) {
      final timestamp = _height(raw);
      if (time != 0 && timestamp != time) throw _unavailable;
      time = timestamp;
      timestamped = true;
    }

    var matched = false;
    for (final raw in events) {
      final log = _map(raw);
      if (_hexField(log['address'], 40) != token.address.toLowerCase())
        continue;
      final topics = log['topics'];
      if (topics is! List) throw _unavailable;
      if (topics.isEmpty || _hexField(topics.first, 64) != _transferTopic)
        continue;
      if (topics.length != 3 ||
          log['removed'] != false ||
          _hexField(log['transactionHash'], 64) != item.id ||
          _height(log['blockNumber']) != height ||
          _hexField(log['blockHash'], 64) != block ||
          !used.add(_quantity(log['logIndex'])))
        throw _unavailable;
      if (log['blockTimestamp'] != null) verifyTime(log['blockTimestamp']);
      String address(Object? topic) {
        final encoded = _hexField(topic, 64);
        if (!encoded.startsWith('0x${'0' * 24}')) throw _unavailable;
        return '0x${encoded.substring(26)}';
      }

      final from = address(topics[1]), to = address(topics[2]);
      if (from != owner && to != owner) continue;
      matched = true;
      final units = _word(log['data']);
      if (from == to || units == BigInt.zero) continue;
      delta += from == owner ? -units : units;
      peers.add(from == owner ? to : from);
    }
    if (!matched || delta.abs().bitLength > 256) throw _unavailable;
    if (delta == BigInt.zero) return null;
    if (archived || !timestamped) {
      final header = _map(
        await _call(chain, 'eth_getBlockByNumber', [
          receipt['blockNumber'],
          false,
        ]),
      );
      final ids = header['transactions'];
      if (_height(header['number']) != height ||
          _hexField(header['hash'], 64) != block ||
          ids is! List ||
          !ids.contains(item.id)) {
        throw _unavailable;
      }
      verifyTime(header['timestamp']);
    }
    final fee =
        sender == owner &&
            receipt['effectiveGasPrice'] != null &&
            receipt['gasUsed'] != null
        ? _quantity(receipt['gasUsed']) *
              _quantity(receipt['effectiveGasPrice'])
        : BigInt.zero;
    if (fee.bitLength > 256) throw _unavailable;
    return Movement(
      asset: chain,
      token: token,
      id: item.id,
      time: time,
      height: height,
      delta: delta,
      fee: fee,
      peer: peers.length == 1 ? peers.single : null,
    );
  }

  Future<TokenPage> _splHistory(
    TokenSpec token,
    String wallet,
    Object? cursor,
  ) async {
    const options = {..._solConfig, 'encoding': 'jsonParsed'};
    final holdings = await _mintAccounts(token.address, wallet);
    if (holdings.decimals != token.decimals) throw _unavailable;
    final tip = holdings.slot, program = holdings.program;
    final keys = holdings.accounts.keys;
    // Transfers to existing accounts need not mention the wallet itself.
    // Also check the canonical account after closure and wallet signatures
    // for earlier ownership. Arbitrary closed accounts may not be indexed.
    final ata = associatedTokenAddress(wallet, token.address, program);
    // A busy auxiliary account must not push the canonical account and
    // wallet behind an unbounded number of pages.
    final sources = <String>{ata, wallet, ...(keys.toList()..sort())}.toList();
    int group = 0;
    _Json markers = {};
    if (cursor != null) {
      if (cursor is! List || cursor.length != 2) throw _unavailable;
      group = _int(cursor.first, max: sources.length - 1);
      markers = _map(cursor.last);
    }
    // Rotate a bounded set of account cursors. A wallet with a long
    // signature history must not starve other owned token accounts. At
    // most three sources and six transactions are read per page, and
    // even 24 full key/signature pairs fit the cursor size limit.
    final chunk = sources.skip(group).take(24).toList();
    if (!chunk.toSet().containsAll(markers.keys)) throw _unavailable;
    final queue = markers.isEmpty ? chunk : markers.keys.toList();
    for (final before in markers.values) {
      if (before != null &&
          (before is! String || !RegExp(_base58Id).hasMatch(before))) {
        throw _unavailable;
      }
    }
    final active = queue.take(3);
    final size = 6 ~/ active.length;
    final pending = <String, String?>{
      for (final source in queue.skip(3)) source: markers[source] as String?,
    };
    final signatures = <String, _Candidate>{};
    var complete = true;
    for (final source in active) {
      final before = markers[source];
      try {
        final list = await _call(Asset.sol, 'getSignaturesForAddress', [
          source,
          {
            ..._solConfig,
            'limit': size,
            'minContextSlot': tip,
            if (before != null) 'before': before,
          },
        ]);
        if (list is! List || list.length > size) throw _unavailable;
        final seen = <String>{};
        for (final raw in list) {
          try {
            final item = _map(raw);
            final id = item['signature'];
            if (id is! String ||
                !RegExp(_base58Id).hasMatch(id) ||
                id == before ||
                !seen.add(id) ||
                !item.containsKey('err') ||
                item['confirmationStatus'] != null &&
                    item['confirmationStatus'] != 'finalized') {
              throw _unavailable;
            }
            if (item['err'] != null) continue;
            final height = _int(item['slot'], min: 1);
            final time = _int(item['blockTime'] ?? 0, max: 0xffffffff);
            final prior = signatures[id];
            if (prior != null && (prior.height != height || prior.time != time))
              throw _unavailable;
            (signatures[id] ??= _Candidate(
              id,
              time,
              height,
              null,
            )).sources.add(source);
          } catch (_) {
            // A malformed signature is a gap, not an end-of-history
            // marker. Still inspect later entries in this same response.
            complete = false;
          }
        }
        if (list.length == size && seen.isNotEmpty) pending[source] = seen.last;
      } catch (_) {
        complete = false;
        // The page itself is retryable. Repeating a failed cursor here
        // would discard other successful sources or block later groups.
      }
    }
    final rows = <Movement>[];
    final entries = signatures.values.toList();
    for (int i = 0; i < entries.length; i += 2) {
      if (_closed) throw _unavailable;
      await Future.wait(
        entries.skip(i).take(2).map((item) async {
          try {
            final result = _map(
              await _call(Asset.sol, 'getTransaction', [
                item.id,
                {...options, 'maxSupportedTransactionVersion': 1},
              ]),
            );
            final row = _splMovement(token, wallet, program, item, result);
            if (row != null) rows.add(row);
          } catch (_) {
            complete = false;
          }
        }),
      );
    }
    final start = pending.isEmpty ? group + chunk.length : group;
    return _page(
      token,
      wallet,
      tip,
      rows,
      start >= sources.length ? null : [start, pending],
      complete,
    );
  }

  // Use the full-history service for both identity and account lookups.
  // A general-purpose node can return a successful empty, pruned range.
  Future<_Json> _historyXrpl(String method, _Json params) async {
    if (_closed || method != 'account_tx' && method != 'server_info') {
      throw _unavailable;
    }
    final doc = _map(
      await (_fixture ?? _post)(Uri.parse('https://s2.ripple.com:51234/'), {
        'method': method,
        'params': [params],
      }),
    );
    final result = _map(doc['result']);
    if (_closed ||
        doc.containsKey('error') ||
        result.containsKey('error') ||
        result['status'] != 'success')
      throw _unavailable;
    return result;
  }

  Future<TokenPage> _issuedHistory(
    TokenSpec token,
    String wallet,
    Object? cursor,
  ) async {
    if (token.address == wallet) throw _unavailable;
    final info = _map((await _historyXrpl('server_info', {}))['info']);
    if (_int(info['network_id']) != 0) throw _unavailable;
    final ledger = _map(info['validated_ledger']);
    _int(ledger['age'], max: 30);
    final tip = _int(ledger['seq'], min: 1, max: 0xffffffff - 20);
    var upper = tip;
    _Json? marker;
    if (cursor != null) {
      if (cursor is! List || cursor.length != 2) throw _unavailable;
      upper = _int(cursor.first, min: 1, max: tip);
      marker = _ledgerMarker(cursor.last, upper);
    }
    final page = await _historyXrpl('account_tx', {
      'account': wallet,
      'api_version': 2,
      'forward': false,
      'binary': false,
      'ledger_index_min': -1,
      'ledger_index_max': upper,
      'limit': 12,
      if (marker != null) 'marker': marker,
    });
    final entries = page['transactions'];
    if (page['validated'] != true ||
        page['account'] != wallet ||
        _int(page['ledger_index_max']) != upper ||
        entries is! List ||
        // account_tx can return more entries than its requested limit.
        // The transport also caps the full response at one MiB.
        entries.length > 200) {
      throw _unavailable;
    }
    final lower = _int(page['ledger_index_min'], min: 1, max: upper);
    final next = page['marker'] == null
        ? null
        : _ledgerMarker(page['marker'], upper);
    if (marker != null &&
        next != null &&
        (next['ledger'] > marker['ledger'] ||
            next['ledger'] == marker['ledger'] && next['seq'] >= marker['seq']))
      throw _unavailable;
    final rows = <Movement>[];
    final seen = <String>{};
    var complete = true;
    for (final raw in entries) {
      try {
        final entry = _map(raw);
        if (entry['validated'] != true) throw _unavailable;
        final tx = _map(entry['tx_json']);
        final meta = _map(entry['meta']);
        if (meta['TransactionResult'] != 'tesSUCCESS') continue;
        if (tx['TransactionType'] is! String) throw _unavailable;
        final from = nativeDestination(Asset.xrp, tx['Account']);
        final payment = tx['TransactionType'] == 'Payment';
        final to = payment
            ? nativeDestination(Asset.xrp, tx['Destination'])
            : null;
        final sent = from == wallet;
        final direct = payment && from != to && (sent || to == wallet);
        final change = _trustChange(token, wallet, meta['AffectedNodes']);
        BigInt delta;
        if (direct) {
          final delivered = meta['delivered_amount'];
          final native =
              delivered is String && RegExp(r'^[0-9]+$').hasMatch(delivered);
          final actual = native ? null : _map(delivered);
          final same =
              actual != null &&
              actual['issuer'] == token.address &&
              _currencyCode(actual['currency']) == token.currency;
          if (!sent) {
            if (!same) continue;
            // A partial payment can deliver less than the requested amount.
            delta = token.parseAmount(_trustBalance(actual['value']));
            if (change != null && change != delta) throw _unavailable;
          } else {
            // A routed payment can debit a different token than it delivers.
            // Never use SendMax, Amount or DeliverMax as an actual debit.
            final routed = tx.containsKey('SendMax') || tx.containsKey('Paths');
            if (!same && !routed) continue;
            if (change == null || !change.isNegative) {
              if (routed) continue;
              throw _unavailable;
            }
            delta = change;
          }
        } else {
          // Offers, swaps, self-directed paths and other successful
          // transactions can settle a trust line without a direct payment.
          // Require the exact issuer, currency and owner on both limits.
          if (change == null || change == BigInt.zero) continue;
          delta = change;
        }
        final height = _int(entry['ledger_index'], min: lower, max: upper);
        if (tx.containsKey('ledger_index') && tx['ledger_index'] != height)
          throw _unavailable;
        final id = entry['hash'];
        if (id is! String || !seen.add(id)) throw _unavailable;
        _checkId(Asset.xrp, id);
        rows.add(
          Movement(
            asset: Asset.xrp,
            token: token,
            id: id,
            peer: direct ? (sent ? to : from) : null,
            height: height,
            time: _int(tx['date'], max: 0xffffffff - 946684800) + 946684800,
            tag: !direct || tx['DestinationTag'] == null
                ? null
                : _int(tx['DestinationTag'], max: 0xffffffff),
            delta: delta,
            fee: sent ? _drops(tx['Fee']) : BigInt.zero,
          ),
        );
      } catch (_) {
        complete = false;
      }
    }
    return _page(
      token,
      wallet,
      tip,
      rows,
      next == null ? null : [upper, next],
      complete,
    );
  }
}

final class _Candidate {
  _Candidate(this.id, this.time, this.height, this.block);
  final sources = <String>{};
  final String id;
  final int time;
  final int? height;
  final String? block;
  int get key => height ?? time;
}

TokenPage _page(
  TokenSpec token,
  String wallet,
  int tip,
  List<Movement> rows,
  Object? continuation,
  bool complete,
) {
  rows.sort((a, b) {
    final order = b.height.compareTo(a.height);
    return order != 0 ? order : a.id.compareTo(b.id);
  });
  return TokenPage(
    rows: List.unmodifiable(rows),
    tip: tip,
    complete: complete,
    next: continuation == null
        ? null
        : jsonEncode([token.id, wallet, continuation]),
  );
}

Uri _routescan(Map<String, String> query) => Uri.https(
  'api.routescan.io',
  '/v2/network/mainnet/evm/1/etherscan/api',
  query,
);

int _number(Object? value) {
  if (value is String && RegExp(r'^[1-9][0-9]{0,9}$').hasMatch(value)) {
    value = int.parse(value);
  }
  return _int(value, min: 1, max: 0xffffffff);
}

int _height(Object? value) {
  final n = _quantity(value);
  if (n <= BigInt.zero || n.bitLength > 32) throw _unavailable;
  return n.toInt();
}

String _hexField(Object? value, int length) {
  if (value is! String ||
      value.length != length + 2 ||
      !RegExp(r'^0x[0-9a-fA-F]+$').hasMatch(value))
    throw _unavailable;
  return value.toLowerCase();
}

Movement? _splMovement(
  TokenSpec token,
  String wallet,
  String program,
  _Candidate item,
  _Json result,
) {
  final tx = _map(result['transaction']);
  final meta = _map(result['meta']);
  final keys = _map(tx['message'])['accountKeys'];
  final ids = tx['signatures'];
  final height = _int(result['slot'], min: 1);
  final time = _int(result['blockTime'] ?? item.time, max: 0xffffffff);
  if (height != item.height ||
      item.time != 0 && time != item.time ||
      !meta.containsKey('err') ||
      meta['err'] != null ||
      ids is! List ||
      ids.isEmpty ||
      ids.first != item.id ||
      keys is! List ||
      keys.isEmpty ||
      keys.length > 256 ||
      !const [null, 'legacy', 0, 1].contains(result['version']))
    throw _unavailable;
  final payer = _map(keys.first);
  final keySet = <String>{};
  for (final raw in keys) {
    final key = _map(raw)['pubkey'];
    if (key is! String ||
        !RegExp(_base58Hash).hasMatch(key) ||
        !keySet.add(key))
      throw _unavailable;
  }
  if (payer['signer'] != true || !keySet.containsAll(item.sources))
    throw _unavailable;
  final changes = <String, BigInt>{};
  void apply(Object? balances, bool credit) {
    if (balances is! List || balances.length > keys.length) throw _unavailable;
    final seen = <int>{};
    for (final raw in balances) {
      final row = _map(raw);
      final index = _int(row['accountIndex'], max: keys.length - 1);
      if (!seen.add(index)) throw _unavailable;
      if (row['mint'] != token.address) continue;
      final owner = row['owner'];
      final amount = _map(row['uiTokenAmount']);
      if (owner is! String ||
          !_solKey(owner) ||
          row['programId'] != null && row['programId'] != program ||
          _int(amount['decimals'], max: 255) != token.decimals)
        throw _unavailable;
      final units = _tokenUnits(amount['amount']);
      changes[owner] =
          (changes[owner] ?? BigInt.zero) + (credit ? units : -units);
    }
  }

  // Sum by the owner reported at each side of the transaction, never a
  // current owner inferred from an account index. This includes newly
  // created accounts, closures and transfers involving multiple accounts.
  apply(meta['preTokenBalances'], false);
  apply(meta['postTokenBalances'], true);
  final delta = changes.remove(wallet);
  if (delta == null || delta == BigInt.zero) return null;
  if (delta.abs().bitLength > 64) throw _unavailable;
  changes.removeWhere((_, n) => n == BigInt.zero);
  return Movement(
    asset: Asset.sol,
    token: token,
    id: item.id,
    height: height,
    time: time,
    delta: delta,
    fee: payer['pubkey'] == wallet
        ? BigInt.from(_int(meta['fee']))
        : BigInt.zero,
    peer: changes.length == 1 && changes.values.single == -delta
        ? changes.keys.single
        : null,
  );
}

_Json _ledgerMarker(Object? value, int upper) {
  final fields = _map(value);
  if (fields.length != 2) throw _unavailable;
  return {
    'ledger': _int(fields['ledger'], min: 1, max: upper),
    'seq': _int(fields['seq'], max: 0xffffffff),
  };
}

/// The balance in RippleState is from the low account's perspective.
/// Sender debits may include an issuer transfer rate in addition to the
/// exact amount delivered. XRP network fees remain distinct.
BigInt? _trustChange(TokenSpec token, String wallet, Object? nodes) {
  if (nodes == null) return null;
  if (nodes is! List) throw _unavailable;
  BigInt? change;
  BigInt units(Object? raw) {
    final amount = _map(raw);
    if (_currencyCode(amount['currency']) != token.currency) throw _unavailable;
    return _issuedUnits(token, amount['value']);
  }

  for (final raw in nodes) {
    final entry = _map(raw);
    final node = _map(entry.values.single);
    if (node['LedgerEntryType'] != 'RippleState') continue;
    final type = entry.keys.single;
    if (!const {'ModifiedNode', 'CreatedNode', 'DeletedNode'}.contains(type))
      throw _unavailable;
    final fields = _map(
      type == 'CreatedNode' ? node['NewFields'] : node['FinalFields'],
    );
    final low = _map(fields['LowLimit']), high = _map(fields['HighLimit']);
    final first = low['issuer'] == wallet;
    if (!(first && high['issuer'] == token.address ||
            high['issuer'] == wallet && low['issuer'] == token.address) ||
        _currencyCode(low['currency']) != token.currency ||
        _currencyCode(high['currency']) != token.currency)
      continue;
    if (change != null) throw _unavailable;
    final old = node['PreviousFields']?['Balance'];
    if (old == null && type == 'ModifiedNode') continue;
    final before = type == 'CreatedNode'
        ? BigInt.zero
        : units(old ?? fields['Balance']);
    final after = type == 'DeletedNode'
        ? BigInt.zero
        : units(fields['Balance']);
    change = first ? after - before : before - after;
  }
  return change;
}
