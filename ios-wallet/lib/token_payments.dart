part of 'native_rpc.dart';

const _needToken = NativeError(
  'There are not enough available tokens for this amount.',
);
const _unsupportedSpl = NativeError(
  'This Solana token uses features that CoinSnug cannot safely transfer.',
);

// Only allow extensions that leave transfer instructions, target account
// size and the credited amount unchanged. New extensions default to read-only.
bool _tokenCompatible(_Json info, {required bool mint}) {
  const mintExtensions = {
    'metadataPointer',
    'tokenMetadata',
    'groupPointer',
    'groupMemberPointer',
    'tokenGroup',
    'tokenGroupMember',
  };
  final extensions = info['extensions'];
  if (extensions == null) return true;
  return extensions is List &&
      extensions.every((raw) {
        final name = _map(raw)['extension'];
        return mint ? mintExtensions.contains(name) : name == 'immutableOwner';
      });
}

BigInt _issuedUnits(TokenSpec token, Object? value) {
  final number = _trustBalance(value);
  if (number == '0') return BigInt.zero;
  return number.startsWith('-')
      ? -token.parseAmount(number.substring(1))
      : token.parseAmount(number);
}

WatchedToken _checkedToken(TokenSpec token, BigInt amount) {
  final watch = WatchedToken.parse(
    network: token.network,
    address: token.address,
    symbol: token.symbol,
    currency: token.currency,
  );
  if (watch.address != token.address ||
      watch.symbol != token.symbol ||
      watch.currency != token.currency ||
      amount <= BigInt.zero ||
      amount.bitLength > 638 ||
      token.parseAmount(token.format(amount, unit: false)) != amount) {
    throw _unavailable;
  }
  return watch;
}

BigInt _tokenFunds(
  TokenSpec token,
  BigInt balance,
  List<NativeReservation> queue,
) {
  var units = balance;
  for (final hold in queue) {
    if (hold.token?.id != token.id) continue;
    final cap = hold.cap;
    if (hold.token!.decimals != token.decimals ||
        hold.trustSet ||
        cap == null ||
        cap.isNegative) {
      throw _pendingError;
    }
    if (cap < units) units = cap;
  }
  return units;
}

bool _sameSources(Map<String, BigInt>? a, Map<String, BigInt>? b) {
  if (a == null || b == null) return a == b;
  if (a.length != b.length) return false;
  final keys = b.keys.iterator;
  for (final part in a.entries) {
    if (!keys.moveNext() ||
        part.key != keys.current ||
        part.value != b[part.key])
      return false;
  }
  return true;
}

extension _TokenPayments on NativeRpc {
  Future<NativePlan> _reviewToken(
    TokenSpec token,
    String from,
    String to,
    BigInt amount,
    int? tag,
    NativeFee level, {
    NativePlan? old,
    bool trust = false,
  }) async {
    final network = token.network;
    final watched = _checkedToken(token, amount);
    final sender = nativeDestination(network, from);
    final recipient = nativeDestination(network, to);
    if (tag != null &&
        (network != Asset.xrp || trust || tag < 0 || tag > 0xffffffff))
      throw const NativeError('Check the destination tag.');
    if (sender == recipient ||
        sender == token.address ||
        (trust
            ? network != Asset.xrp || recipient != token.address
            : recipient == token.address)) {
      throw const NativeError(
        'Use a different receiving wallet on this network.',
      );
    }
    if (old != null &&
        (old.asset != network || sender != old.from || recipient != old.to))
      throw _changed;
    final ledger = await _identify(network);
    final queue = _queue(network);
    final NativePlan current;
    if (network.evm) {
      current = await _evm(
        network,
        sender,
        recipient,
        amount,
        level,
        old,
        queue,
        custom: token,
        watched: watched,
      );
    } else if (network == Asset.sol) {
      current = await _splPlan(
        token,
        sender,
        recipient,
        amount,
        level,
        old,
        queue,
      );
    } else {
      current = await _issuedPlan(
        token,
        watched,
        sender,
        recipient,
        amount,
        tag,
        ledger!,
        level,
        old,
        queue,
        trust,
      );
    }
    _unchanged(network, queue);
    // Every approved signing input and both spendable balances must still
    // match. Never substitute a different source account or rent deposit.
    if (old != null &&
        (current.fee != old.fee ||
            current.balanceBefore != old.balanceBefore ||
            current.feeBalanceBefore != old.feeBalanceBefore ||
            current.nonce != old.nonce ||
            current.gasPrice != old.gasPrice ||
            current.gasLimit != old.gasLimit ||
            current.blockhash != old.blockhash ||
            current.lastValidHeight != old.lastValidHeight ||
            current.lastLedger != old.lastLedger ||
            current.rent != old.rent ||
            current.tokenProgram != old.tokenProgram ||
            !_sameSources(current.sources, old.sources))) {
      throw _changed;
    }
    return current;
  }

  Future<NativePlan> _splPlan(
    TokenSpec token,
    String from,
    String to,
    BigInt amount,
    NativeFee level,
    NativePlan? old,
    List<NativeReservation> queue,
  ) async {
    const network = Asset.sol;
    final mint = token.address;
    final owned = await _mintAccounts(mint, from);
    if (token.decimals != owned.decimals) throw _changed;
    if (!_tokenCompatible(owned.mint, mint: true)) throw _unsupportedSpl;
    final program = owned.program;
    final target = associatedTokenAddress(to, mint, program);
    final units = _tokenFunds(token, owned.balance, queue);
    if (units < amount) throw _needToken;
    // Consume the largest available accounts first. Sorting also makes
    // rechecking independent of RPC array order.
    final parts = <String, BigInt>{};
    for (final row in owned.accounts.entries) {
      final info = row.value;
      if (info['state'] != 'initialized') continue;
      final balance = _tokenUnits(_map(info['tokenAmount'])['amount']);
      if (balance == BigInt.zero) continue;
      if (!_tokenCompatible(info, mint: false)) throw _unsupportedSpl;
      parts[row.key] = balance;
    }
    // Holds retain the aggregate cap, not per-account allocations. A frozen
    // second balance must not mask an earlier debit from the usable account.
    if (owned.accounts.length > 1 && queue.any((h) => h.token?.id == token.id))
      throw _pendingError;
    final ordered = parts.keys.toList()
      ..sort((a, b) {
        final order = parts[b]!.compareTo(parts[a]!);
        return order == 0 ? a.compareTo(b) : order;
      });
    final selected = <String, BigInt>{};
    var left = amount;
    for (final key in ordered.take(6)) {
      final raw = parts[key]!;
      final debit = raw < left ? raw : left;
      selected[key] = debit;
      left -= debit;
      if (left == BigInt.zero) break;
    }
    if (left > BigInt.zero) {
      throw const NativeError(
        'Use a smaller amount held in up to six unfrozen token accounts.',
      );
    }
    final sources = Map<String, BigInt>.unmodifiable(selected);
    final config = {..._solConfig, 'minContextSlot': owned.slot};
    final replies = await Future.wait([
      _call(network, 'getMultipleAccounts', [
        [from, to, target],
        {...config, 'encoding': 'jsonParsed'},
      ]),
      _call(network, 'getMinimumBalanceForRentExemption', [0, _solConfig]),
      if (old == null) _solValue('getLatestBlockhash', [config]),
    ]);
    final wallets = _map(replies.first);
    final slot = _int(_map(wallets['context'])['slot'], min: owned.slot);
    final accounts = wallets['value'];
    if (accounts is! List || accounts.length != 3) throw _unavailable;
    for (final entry in accounts.take(2)) {
      if (entry == null) continue;
      final info = _map(entry);
      if (info['owner'] != '11111111111111111111111111111111' ||
          info['executable'] != false ||
          _int(info['space']) != 0) {
        throw const NativeError(
          'Use a Solana wallet address, not a token account.',
        );
      }
    }
    final raw = accounts.first == null
        ? BigInt.zero
        : BigInt.from(_int(_map(accounts.first)['lamports']));
    final funds = _available(network, raw, queue);
    final minimum = BigInt.from(_int(replies[1], min: 1));
    BigInt? rent;
    if (accounts.last == null) {
      // Token-2022 ATAs include an account-type byte and the four-byte
      // ImmutableOwner extension header in addition to the base 165 bytes.
      rent = BigInt.from(
        _int(
          await _call(network, 'getMinimumBalanceForRentExemption', [
            program == _spl ? 165 : 170,
            _solConfig,
          ]),
          min: 1,
          max: 5000000,
        ),
      );
    } else {
      final destination = _parsedToken(_map(accounts.last), program, 'account');
      final credited = _map(destination['tokenAmount']);
      if (destination['mint'] != mint ||
          destination['owner'] != to ||
          destination['state'] != 'initialized' ||
          _int(credited['decimals']) != token.decimals ||
          (_tokenUnits(credited['amount']) + amount).bitLength > 64 ||
          !_tokenCompatible(destination, mint: false)) {
        throw const NativeError(
          'The receiving account cannot accept this token.',
        );
      }
    }
    final block = old == null ? _map(replies.last) : null;
    final hash = old?.blockhash ?? block?['blockhash'];
    final last = _int(
      old?.lastValidHeight ?? block?['lastValidBlockHeight'],
      min: 1,
    );
    if (hash is! String || !_solKey(hash)) throw _changed;
    if (old == null &&
        hash == _lastSolHash &&
        queue.any(
          (h) =>
              h.token?.id == token.id &&
              h.to == to &&
              h.amount == amount &&
              h.fee == BigInt.from(5000 + level.solTip),
        )) {
      throw const NativeError(
        'Wait a few seconds for a new Solana block before repeating this payment.',
      );
    }
    NativePlan plan(BigInt fee) => NativePlan(
      asset: network,
      token: token,
      from: from,
      to: to,
      amount: amount,
      tokenProgram: program,
      sources: sources,
      level: level,
      fee: fee,
      rent: rent,
      blockhash: hash,
      lastValidHeight: last,
      balanceBefore: units,
      feeBalanceBefore: funds,
    );
    final quote = plan(BigInt.zero);
    final fees = await Future.wait([
      _solFee(quote),
      _call(network, 'getBlockHeight', [config]),
    ]);
    final fee = fees.first as BigInt;
    final remaining = funds - fee - (rent ?? BigInt.zero);
    if (remaining.isNegative ||
        remaining < minimum &&
            (remaining != BigInt.zero ||
                _solKeepRent(queue, raw, funds, minimum))) {
      throw const NativeError(
        'Add SOL for the network fee, rent and any new token account.',
      );
    }
    final height = _int(fees.last, min: 1);
    _solWindow(last, height);
    final approved = plan(fee);
    await _simulateSol(approved, minSlot: slot);
    return approved;
  }

  Future<NativePlan> _issuedPlan(
    TokenSpec token,
    WatchedToken watched,
    String from,
    String to,
    BigInt amount,
    int? tag,
    _Json ledger,
    NativeFee level,
    NativePlan? old,
    List<NativeReservation> queue,
    bool trust,
  ) async {
    const network = Asset.xrp;
    final index = _int(ledger['seq']);
    final last = old?.lastLedger ?? index + 20;
    if (last < index + 4 || last > index + 20) throw _changed;
    if (queue.any((h) => h.token?.id == token.id && (trust || h.trustSet)))
      throw _pendingError;
    final data = await Future.wait([
      _account(from, index),
      _account(token.address, index),
      _issuedLine(watched, from, ledger),
      _xrpl('fee', {}),
      _xrpl('account_info', {
        'account': from,
        'ledger_index': 'current',
        'queue': true,
      }),
      if (!trust) _account(to, index),
      if (!trust) _issuedLine(watched, to, ledger),
    ]);
    final source = data[0], issuer = data[1], line = data[2];
    if (source == null) throw _needGas(token);
    if (issuer == null)
      throw const NativeError('The XRP Ledger issuer account was not found.');
    final fee = _xrpFee(data[3]!, level);
    final (sequence, funds) = _xrpNext(source, data[4]!, index, queue);
    final issuerFlags = _int(issuer['Flags'], max: 0xffffffff);
    if (_int(source['Flags'], max: 0xffffffff) & 0x00100000 != 0)
      throw const NativeError(
        'The master key is disabled on this XRP account.',
      );
    if (issuerFlags & 0x00400000 != 0)
      throw const NativeError('The issuer has frozen this token.');
    final balance = line == null
        ? BigInt.zero
        : _issuedUnits(token, line['balance']);
    if (balance.isNegative)
      throw const NativeError('This token has a negative trust-line balance.');
    final units = _tokenFunds(token, balance, queue);
    BigInt? reserve;
    if (trust) {
      if (line == null && issuerFlags & 0x20000000 != 0)
        throw const NativeError('The issuer does not accept new trust lines.');
      final previous = line == null
          ? BigInt.zero
          : _issuedUnits(token, line['limit']);
      if (previous.isNegative || amount <= previous || amount < balance) {
        throw const NativeError(
          'Choose a higher trust limit that covers the current token balance.',
        );
      }
      if (previous == BigInt.zero) {
        // The first two lines may be exempt. Reserve conservatively until
        // account_info reports the actual validated owner count.
        reserve = _reserve(ledger['reserve_inc_xrp']);
        if (reserve > BigInt.from(10000000)) throw _badFee;
      }
    } else {
      final destination = data[5], target = data[6];
      if (line == null || units < amount) throw _needToken;
      if (destination == null || target == null)
        throw const NativeError(
          'The recipient must first open a trust line for this issuer and currency.',
        );
      final flags = _int(destination['Flags'], max: 0xffffffff);
      if (flags & 0x00020000 != 0 && tag == null)
        throw const NativeError('This account requires a destination tag.');
      if (flags & 0x01000000 != 0 ||
          destination.containsKey('AMMID') ||
          destination.containsKey('VaultID'))
        throw const NativeError('The receiving account restricts deposits.');
      if (issuer.containsKey('TransferRate') &&
          _int(issuer['TransferRate']) != 1000000000)
        throw const NativeError(
          'This issuer charges a token transfer fee that CoinSnug cannot support.',
        );
      for (final side in [line, target]) {
        if (_frozenLine(side))
          throw const NativeError('A trust line for this token is frozen.');
        if (issuerFlags & 0x00040000 != 0 && side['peer_authorized'] != true)
          throw const NativeError(
            'Both trust lines need the issuer’s authorization.',
          );
        for (final field in ['quality_in', 'quality_out']) {
          final rate = _int(side[field]);
          if (rate != 0 && rate != 1000000000)
            throw const NativeError(
              'This trust line has a conversion rate that CoinSnug cannot support.',
            );
        }
      }
      if (line['no_ripple_peer'] == true && target['no_ripple_peer'] == true)
        throw const NativeError(
          'The issuer does not allow a transfer between these trust lines.',
        );
      final received = _issuedUnits(token, target['balance']);
      final limit = _issuedUnits(token, target['limit']);
      if (received.isNegative || received + amount > limit)
        throw const NativeError(
          'The recipient needs more room on this trust line.',
        );
      // A valid 16-significant-digit payment can still round away when
      // combined with an existing much larger line. Require exact results.
      for (final after in [
        balance - amount,
        units - amount,
        received + amount,
      ]) {
        if (after == BigInt.zero) continue;
        try {
          token.parseAmount(token.format(after, unit: false));
        } on FormatException {
          throw const NativeError(
            'Use an amount that fits both trust lines without rounding.',
          );
        }
      }
    }
    final required = _xrpReserve(ledger, source) + (reserve ?? BigInt.zero);
    if (funds < fee + required)
      throw NativeError(
        'Keep at least ${network.format(required)} after fees for the XRP reserve.',
      );
    return NativePlan(
      asset: network,
      from: from,
      to: to,
      amount: amount,
      token: token,
      trustSet: trust,
      tag: tag,
      fee: fee,
      level: level,
      nonce: sequence,
      lastLedger: last,
      balanceBefore: units,
      feeBalanceBefore: funds,
      rent: reserve,
    );
  }

  Future<NativeStatus> _checkToken(NativeReservation hold, String from) async {
    final token = hold.token;
    final network = hold.asset;
    if (token == null ||
        hold.to == null ||
        hold.amount == null ||
        hold.fee == null ||
        token.network != network ||
        (hold.nonce == null) != (network == Asset.sol) ||
        (hold.trustSet && network != Asset.xrp) ||
        (hold.tag != null && (network != Asset.xrp || hold.trustSet))) {
      throw _unavailable;
    }
    _checkedToken(token, hold.amount!);
    final sender = nativeDestination(network, from);
    final target = nativeDestination(network, hold.to!);
    if (sender == token.address ||
        sender == target ||
        target != hold.to ||
        (target == token.address) != hold.trustSet)
      throw _unavailable;
    return _status(network, hold.id, sender, hold);
  }

  Future<void> _verifySolReceipt(
    NativeReservation hold,
    String sender,
    _Json status,
  ) async {
    final token = hold.token!;
    final raw = _map(
      await _call(Asset.sol, 'getTransaction', [
        hold.id,
        {
          ..._solConfig,
          'encoding': 'jsonParsed',
          'maxSupportedTransactionVersion': 0,
        },
      ]),
    );
    final meta = _map(raw['meta']);
    final tx = _map(raw['transaction']);
    final signatures = tx['signatures'];
    final keys = _map(tx['message'])['accountKeys'];
    if (raw['slot'] != status['slot'] ||
        signatures is! List ||
        signatures.length != 1 ||
        signatures.single != hold.id ||
        keys is! List ||
        keys.isEmpty ||
        keys.length > 32 ||
        _map(keys.first)['pubkey'] != sender ||
        _map(keys.first)['signer'] != true ||
        BigInt.from(_int(meta['fee'])) != hold.fee ||
        !meta.containsKey('err') ||
        (status['err'] == null) != (meta['err'] == null))
      throw _unavailable;
    if (meta['err'] != null) return;
    // Use finalized owner-level changes so a transfer from multiple source
    // accounts is counted only once. The recipient must be the reviewed ATA.
    (BigInt, BigInt) totals(Object? balances) {
      if (balances is! List || balances.length > keys.length)
        throw _unavailable;
      var debit = BigInt.zero, credit = BigInt.zero;
      final seen = <int>{};
      for (final raw in balances) {
        final item = _map(raw);
        final index = _int(item['accountIndex'], min: 1, max: keys.length - 1);
        if (!seen.add(index) || item['mint'] != token.address)
          throw _unavailable;
        final value = _map(item['uiTokenAmount']);
        final program = item['programId'];
        if (value['decimals'] != token.decimals ||
            (program != _spl && program != _spl2022))
          throw _unavailable;
        final units = _tokenUnits(value['amount']);
        if (item['owner'] == sender) {
          debit += units;
        } else if (item['owner'] == hold.to &&
            _map(keys[index])['pubkey'] ==
                associatedTokenAddress(
                  hold.to!,
                  token.address,
                  program as String,
                )) {
          credit += units;
        } else {
          throw _unavailable;
        }
      }
      return (debit, credit);
    }

    final (sourceBefore, targetBefore) = totals(meta['preTokenBalances']);
    final (sourceAfter, targetAfter) = totals(meta['postTokenBalances']);
    if (sourceBefore - sourceAfter != hold.amount ||
        targetAfter - targetBefore != hold.amount)
      throw _unavailable;
  }

  void _verifyIssuedReceipt(NativeReservation hold, String sender, _Json tx) {
    final token = hold.token!;
    final meta = _map(tx['meta']);
    final ok = meta['TransactionResult'] == 'tesSUCCESS';
    final body = tx.containsKey('tx_json') ? _map(tx['tx_json']) : tx;
    if (body['Account'] != sender ||
        body['Sequence'] != hold.nonce ||
        _drops(body['Fee']) != hold.fee ||
        body['TransactionType'] != (hold.trustSet ? 'TrustSet' : 'Payment') ||
        body['DestinationTag'] != hold.tag)
      throw _unavailable;
    void verify(Object? raw) {
      final amount = _map(raw);
      if (amount['issuer'] != token.address ||
          amount['currency'] != token.currency ||
          _issuedUnits(token, amount['value']) != hold.amount)
        throw _unavailable;
    }

    if (hold.trustSet) {
      if (body['Flags'] != 0x80020000) throw _unavailable;
      verify(body['LimitAmount']);
    } else {
      if (body['Destination'] != hold.to ||
          body['Flags'] != 0x80000000 ||
          body.containsKey('Paths') ||
          body.containsKey('DeliverMin'))
        throw _unavailable;
      verify(body['Amount'] ?? body['DeliverMax']);
      verify(body['SendMax']);
      if (ok) verify(meta['delivered_amount'] ?? meta['DeliveredAmount']);
    }
  }
}
