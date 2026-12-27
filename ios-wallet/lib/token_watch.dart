part of 'native_rpc.dart';

/// The watch list contains public token information. A label never chooses
/// an RPC address, contract method or asset in the payment flow.
abstract interface class TokenReader {
  Future<TokenReading> readToken(WatchedToken token, String account);
}

final class TokenReading {
  const TokenReading({
    required this.amount,
    this.decimals,
    this.trustLimit,
    this.canReceive = true,
    this.receiveIssue,
  });

  /// Exact units for display without a symbol or an exponent. A trust line
  /// can have a negative balance and does not have a fixed decimal scale.
  final String amount;
  final int? decimals;
  final String? trustLimit;
  final bool canReceive;
  final String? receiveIssue;
}

final class WatchedToken {
  const WatchedToken._(this.network, this.address, this.symbol, this.currency);
  final Asset network;
  final String address, symbol, currency;

  String get id =>
      [network.name, address, if (currency.isNotEmpty) currency].join(':');

  factory WatchedToken.parse({
    required Asset network,
    required String address,
    required String symbol,
    String currency = '',
  }) {
    if (!const {Asset.eth, Asset.bnb, Asset.sol, Asset.xrp}.contains(network)) {
      throw const NativeError(
        'Choose Ethereum, BNB Smart Chain, Solana or XRP Ledger.',
      );
    }
    final label = symbol.trim();
    if (!RegExp(r'^[a-zA-Z0-9._-]{1,12}$').hasMatch(label) ||
        !RegExp(r'[a-zA-Z0-9]').hasMatch(label)) {
      throw const NativeError(
        'Use 1–12 letters, numbers, dots, underscores or hyphens. Include a letter or number.',
      );
    }
    final raw = address.trim();
    final String canonical;
    if (network == Asset.sol) {
      // Mint addresses can be program-derived. The wallet-only curve
      // restriction for transfer destinations does not apply to mints.
      if (!_solKey(raw)) {
        throw const NativeError('Enter a valid Solana mint address.');
      }
      canonical = raw;
    } else {
      try {
        canonical = nativeDestination(network, raw);
      } on FormatException {
        throw NativeError(
          network == Asset.xrp
              ? 'Enter a classic XRP Ledger issuer address starting with r.'
              : 'Check the ${network.network} contract address and checksum.',
        );
      }
    }
    if (network == Asset.eth && canonical == usdtContract) {
      throw const NativeError('USDT on Ethereum is already in your wallet.');
    }
    final code = network == Asset.xrp ? _currencyCode(currency.trim()) : '';
    return WatchedToken._(network, canonical, label, code);
  }

  Map<String, String> toMap() => {
    'network': network.name,
    'address': address,
    'symbol': symbol,
    'currency': currency,
  };

  factory WatchedToken.fromMap(Map<Object?, Object?> map) {
    const invalid = NativeError('Check the saved token details.');
    final network = map['network'], address = map['address'];
    final symbol = map['symbol'], currency = map['currency'];
    if (map.length != 4 ||
        network is! String ||
        address is! String ||
        symbol is! String ||
        currency is! String ||
        (network != 'xrp' && currency.isNotEmpty))
      throw invalid;
    final coin = Asset.values.where((a) => a.name == network).firstOrNull;
    if (coin == null) throw invalid;
    return WatchedToken.parse(
      network: coin,
      address: address,
      symbol: symbol,
      currency: currency,
    );
  }
}

bool _solKey(Object? value) {
  if (value is! String || !RegExp(_base58Hash).hasMatch(value)) return false;
  const alphabet = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
  var n = BigInt.zero;
  for (var i = 0; i < value.length; i++) {
    n = n * BigInt.from(58) + BigInt.from(alphabet.indexOf(value[i]));
  }
  final zeros = value.codeUnits.takeWhile((c) => c == 49).length;
  return n != BigInt.zero && zeros + (n.bitLength + 7) ~/ 8 == 32;
}

String _currencyCode(String raw) {
  // Standard codes are case-sensitive. Canonicalize the same standard
  // code supplied as its 160-bit wire representation to a single identity.
  final standard = RegExp(r'^[a-zA-Z0-9?!@#$%^&*<>(){}\[\]|]{3}$');
  if (standard.hasMatch(raw) && raw != 'XRP') return raw;
  if (RegExp(r'^[0-9a-fA-F]{40}$').hasMatch(raw) && raw != '0' * 40) {
    final code = raw.toUpperCase();
    if (code.startsWith('0' * 24) && code.endsWith('0' * 10)) {
      final text = String.fromCharCodes([
        for (var i = 24; i < 30; i += 2)
          int.parse(code.substring(i, i + 2), radix: 16),
      ]);
      if (standard.hasMatch(text)) return _currencyCode(text);
    }
    return code;
  }
  throw const NativeError(
    'Enter a 3-character issued currency code or 40 hexadecimal digits. XRP is the native asset.',
  );
}

String _decimalDigits(String digits, int scale) {
  digits = digits.replaceFirst(RegExp(r'^0+'), '');
  if (digits.isEmpty) return '0';
  if (scale <= 0) return digits + '0' * -scale;
  final padded = digits.padLeft(scale + 1, '0');
  final split = padded.length - scale;
  final whole = padded.substring(0, split);
  final fraction = padded.substring(split).replaceFirst(RegExp(r'0+$'), '');
  return fraction.isEmpty ? whole : '$whole.$fraction';
}

String _trustBalance(Object? raw) {
  if (raw is! String || raw.length > 128) throw _unavailable;
  final parts = RegExp(
    r'^(-?)(0|[1-9][0-9]*)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]{1,3}))?$',
  ).firstMatch(raw);
  if (parts == null) throw _unavailable;
  final fraction = parts[3] ?? '';
  final digits = (parts[2]! + fraction).replaceFirst(RegExp(r'^0+'), '');
  if (digits.isEmpty) return '0';
  final scale = fraction.length - int.parse(parts[4] ?? '0');
  // A trust-line amount is a signed 16-digit mantissa and a decimal
  // exponent from -96 to 80. Validate the normalized magnitude exactly.
  final power = digits.length - 1 - scale;
  if (power < -81 ||
      power > 95 ||
      digits.replaceFirst(RegExp(r'0+$'), '').length > 16)
    throw _unavailable;
  return parts[1]! + _decimalDigits(digits, scale);
}

bool _frozenLine(_Json line) {
  for (final field in const [
    'freeze',
    'freeze_peer',
    'deep_freeze',
    'deep_freeze_peer',
  ]) {
    if ((line[field] ?? false) != false) return true;
  }
  return false;
}

const _spl = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const _spl2022 = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';

BigInt _tokenUnits(Object? value) {
  if (value is! String ||
      !RegExp(r'^(?:0|[1-9][0-9]{0,19})$').hasMatch(value)) {
    throw _unavailable;
  }
  final amount = BigInt.parse(value);
  if (amount.bitLength > 64) throw _unavailable;
  return amount;
}

_Json _parsedToken(_Json account, String program, String type) {
  if (account['executable'] != false || account['owner'] != program)
    throw _unavailable;
  final data = _map(account['data']);
  final parsed = _map(data['parsed']);
  if (data['program'] != (program == _spl ? 'spl-token' : 'spl-token-2022') ||
      parsed['type'] != type)
    throw _unavailable;
  final info = _map(parsed['info']);
  final extensions = info['extensions'];
  if (extensions != null) {
    if (program != _spl2022 || extensions is! List || extensions.length > 64) {
      throw _unavailable;
    }
    for (final extension in extensions) {
      final name = _map(extension)['extension'];
      if (name is! String || name.isEmpty) throw _unavailable;
      final key = name.toLowerCase();
      // A mint can permit confidential transfers while this wallet holds
      // only ordinary public accounts. Refuse an actual encrypted balance.
      if ((key.startsWith('confidential') &&
              key != 'confidentialtransfermint' &&
              key != 'confidentialtransferfeeconfig') ||
          key.startsWith('scaledui') ||
          key.startsWith('interestbearing') ||
          key.startsWith('unparseable')) {
        throw const NativeError(
          'This Solana token uses a balance format CoinSnug cannot display.',
        );
      }
    }
  }
  return info;
}

extension _WatchReads on NativeRpc {
  Future<TokenReading> _readWatch(WatchedToken token, String account) async {
    final network = token.network;
    final String wallet;
    try {
      wallet = nativeDestination(network, account);
    } on FormatException {
      throw const NativeError('Check the wallet address for this network.');
    }
    final ledger = await _identify(network);
    if (network.evm) return _evmToken(token, wallet);
    if (network == Asset.sol) return _solToken(token.address, wallet);
    if (network == Asset.xrp) return _trustLine(token, wallet, ledger!);
    throw _unavailable;
  }

  Future<TokenReading> _evmToken(WatchedToken token, String wallet) async {
    final (units, decimals) = await _ercBalance(token, wallet);
    return TokenReading(
      amount: _decimalDigits(units.toString(), decimals),
      decimals: decimals,
    );
  }

  Future<(BigInt, int)> _ercBalance(WatchedToken token, String wallet) async {
    final chain = token.network;
    final contract = token.address;
    // Bind decimals() and balanceOf() to the same mainnet block. A missing
    // contract, empty ABI return or missing decimals cannot imply a zero.
    final block = await _call(chain, 'eth_blockNumber');
    if (_quantity(block) == BigInt.zero) throw _unavailable;
    final code = await _call(chain, 'eth_getCode', [contract, block]);
    if (code == '0x') {
      throw NativeError(
        'No token contract was found here on ${chain.network}.',
      );
    }
    if (code is! String || !RegExp(r'^0x(?:[0-9a-fA-F]{2})+$').hasMatch(code)) {
      throw _unavailable;
    }
    Future<Object?> read(String data) => _call(chain, 'eth_call', [
      {'to': contract, 'data': data},
      block,
    ]);
    final values = await Future.wait([
      read('0x313ce567'),
      read('0x70a08231${_addressWord(wallet)}'),
    ]);
    final scale = _word(values.first);
    if (scale.bitLength > 8) throw _unavailable;
    return (_word(values.last), scale.toInt());
  }

  Future<TokenReading> _solToken(String mint, String wallet) async {
    final owned = await _mintAccounts(mint, wallet);
    return TokenReading(
      amount: _decimalDigits(owned.balance.toString(), owned.decimals),
      decimals: owned.decimals,
    );
  }

  Future<
    ({
      int slot,
      int decimals,
      String program,
      _Json mint,
      BigInt balance,
      Map<String, _Json> accounts,
    })
  >
  _mintAccounts(String mint, String wallet) async {
    const config = {..._solConfig, 'encoding': 'jsonParsed'};
    final info = _map(await _call(Asset.sol, 'getAccountInfo', [mint, config]));
    final slot = _int(_map(info['context'])['slot'], min: 1);
    final value = info['value'];
    if (value is! _Json ||
        (value['owner'] != _spl && value['owner'] != _spl2022)) {
      throw const NativeError(
        'Use a Solana token mint from SPL Token or Token-2022.',
      );
    }
    final program = value['owner'] as String;
    final data = _parsedToken(value, program, 'mint');
    if (data['isInitialized'] != true) throw _unavailable;
    final decimals = _int(data['decimals'], max: 255);
    _tokenUnits(data['supply']);
    final accounts = _map(
      await _call(Asset.sol, 'getTokenAccountsByOwner', [
        wallet,
        {'mint': mint},
        {...config, 'minContextSlot': slot},
      ]),
    );
    final updated = _int(_map(accounts['context'])['slot'], min: slot);
    final list = accounts['value'];
    if (list is! List || list.length > 512) throw _unavailable;
    final owned = <String, _Json>{};
    var balance = BigInt.zero;
    // A wallet can own several accounts for the same mint, including
    // frozen balances. Never sum rounded uiAmount fields or count a
    // duplicate listing as an additional token account.
    for (final raw in list) {
      final row = _map(raw);
      final key = row['pubkey'];
      if (key is! String ||
          !_solKey(key) ||
          key == mint ||
          owned.containsKey(key))
        throw _unavailable;
      final item = _parsedToken(_map(row['account']), program, 'account');
      final amount = _map(item['tokenAmount']);
      if (item['mint'] != mint ||
          item['owner'] != wallet ||
          (item['state'] != 'initialized' && item['state'] != 'frozen') ||
          _int(amount['decimals'], max: 255) != decimals)
        throw _unavailable;
      owned[key] = item;
      balance += _tokenUnits(amount['amount']);
      if (balance.bitLength > 64) throw _unavailable;
    }
    return (
      slot: updated,
      decimals: decimals,
      program: program,
      mint: data,
      balance: balance,
      accounts: owned,
    );
  }

  Future<TokenReading> _trustLine(
    WatchedToken token,
    String wallet,
    _Json ledger,
  ) async {
    if (wallet == token.address) {
      throw const NativeError(
        'Enter an issuer address different from your own XRP Ledger address.',
      );
    }
    final index = _int(ledger['seq']);
    final issuer = await _account(token.address, index);
    if (issuer == null) {
      throw const NativeError('The XRP Ledger issuer account was not found.');
    }
    final line = await _issuedLine(token, wallet, ledger);
    if (line == null) return const TokenReading(amount: '0', canReceive: false);
    final amount = _trustBalance(line['balance']);
    final limit = line['limit'] == null ? null : _trustBalance(line['limit']);
    if (limit != null && limit.startsWith('-')) throw _unavailable;
    final spec = TokenSpec(
      network: Asset.xrp,
      address: token.address,
      currency: token.currency,
      symbol: token.symbol,
      decimals: 96,
    );
    final flags = issuer['Flags'];
    final String? issue;
    if (flags is! int || flags < 0 || flags > 0xffffffff) {
      issue = 'The issuer’s permissions could not be verified.';
    } else if (flags & 0x00400000 != 0) {
      issue = 'The issuer has frozen this token.';
    } else if (_frozenLine(line)) {
      issue = 'This trust line is frozen. Contact the issuer before receiving.';
    } else if (flags & 0x00040000 != 0 && line['peer_authorized'] != true) {
      issue =
          'The issuer must authorize this trust line before you can receive tokens.';
    } else {
      issue = null;
    }
    return TokenReading(
      amount: amount,
      trustLimit: limit,
      canReceive:
          issue == null &&
          limit != null &&
          limit != '0' &&
          _issuedUnits(spec, line['balance']) <
              _issuedUnits(spec, line['limit']),
      receiveIssue: issue,
    );
  }

  Future<_Json?> _issuedLine(
    WatchedToken token,
    String wallet,
    _Json ledger,
  ) async {
    final index = _int(ledger['seq']);
    final seen = <String>{};
    String? marker;
    _Json? matched;
    // Peer filtering may return an empty page *with* a marker. Only the
    // end of a fully validated scan establishes that no matching line exists.
    for (var page = 0; page < 16; page++) {
      final result = await _xrpl('account_lines', {
        'account': wallet,
        'peer': token.address,
        'ledger_index': index,
        'limit': 100,
        if (marker != null) 'marker': marker,
      }, allowedError: page == 0 ? 'actNotFound' : null);
      if (result['error'] == 'actNotFound') {
        // Clio omits validated and ledger_index in this error. Confirm
        // absence via account_info on the same pinned ledger before zero.
        if (await _account(wallet, index) != null) throw _unavailable;
        return null;
      }
      final lines = result['lines'];
      if (result['validated'] != true ||
          _int(result['ledger_index']) != index ||
          (ledger['hash'] != null && result['ledger_hash'] != ledger['hash']) ||
          result['account'] != wallet ||
          lines is! List ||
          lines.length > 100) {
        throw _unavailable;
      }
      for (final row in lines) {
        final line = _map(row);
        final code = line['currency'];
        if (line['account'] != token.address || code is! String)
          throw _unavailable;
        if (_currencyCode(code) != token.currency) continue;
        if (matched != null) throw _unavailable;
        matched = line;
      }
      final next = result['marker'];
      if (next == null) return matched;
      if (next is! String ||
          !RegExp(r'^[!-~]{1,512}$').hasMatch(next) ||
          !seen.add(next))
        throw _unavailable;
      marker = next;
    }
    throw _unavailable;
  }
}
