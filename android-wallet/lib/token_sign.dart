part of 'wallet.dart';

/// The reviewed fee cap is always denominated in the native network unit.
/// Solana account deposits and XRP trust line reserves are separate.
BigInt maxTokenFee(Asset network) => switch (network) {
  Asset.eth => BigInt.from(300000 * 300000000000),
  Asset.bnb => BigInt.from(300000 * 10000000000),
  Asset.sol || Asset.xrp => maxNativeFee(network),
  _ => throw const FormatException(),
};

void _checkTokenFields(NativePlan plan) {
  final token = plan.token;
  if (token != null) {
    _require(
      token.network == plan.asset &&
          token.network != Asset.btc &&
          token.network != Asset.usdt &&
          token.symbol.length <= 12 &&
          RegExp(r'^[a-zA-Z0-9._-]+$').hasMatch(token.symbol) &&
          RegExp(r'[a-zA-Z0-9]').hasMatch(token.symbol) &&
          (plan.asset == Asset.xrp
              ? token.decimals == 96
              : token.decimals >= 0 &&
                    token.decimals <= 255 &&
                    token.currency.isEmpty),
    );
  }
  if (token == null || plan.asset != Asset.sol) {
    _require(plan.tokenProgram == null && plan.sources == null);
    final reserve = plan.rent;
    _require(
      reserve == null ||
          plan.trustSet &&
              reserve > BigInt.zero &&
              reserve <= BigInt.from(10000000),
    );
  }
  _require(!plan.trustSet || token != null && plan.asset == Asset.xrp);
}

// XRPL issued Amount, LimitAmount and SendMax share the same 48-byte
// representation. Units are scaled by 10^96. Reject any precision loss.
List<int> _issuedAmount(NativePlan plan) {
  final token = plan.token!;
  _require(
    plan.from != token.address &&
        (plan.trustSet
            ? plan.to == token.address && plan.tag == null
            : plan.to != token.address),
  );
  final issuer = _accountId(token.address);
  final code = token.currency;
  final standard = RegExp(r'^[a-zA-Z0-9?!@#$%^&*<>(){}\[\]|]{3}$');
  final List<int> currency;
  if (code.length == 3 && standard.hasMatch(code)) {
    _require(code != 'XRP');
    currency = [...List<int>.filled(12, 0), ...code.codeUnits, 0, 0, 0, 0, 0];
  } else {
    _require(code.length == 40 && RegExp(r'^[0-9A-F]{40}$').hasMatch(code));
    currency = _bytes(code);
    _require(currency.any((b) => b != 0));
    if (currency.take(12).every((b) => b == 0) &&
        currency.skip(15).every((b) => b == 0)) {
      // Standard codes must have the same three-character identity as
      // the saved token, including the reserved native XRP currency.
      _require(
        !standard.hasMatch(String.fromCharCodes(currency.getRange(12, 15))),
      );
    }
  }
  _require(plan.amount > BigInt.zero && plan.amount.bitLength <= 638);
  final shift = plan.amount.toString().length - 16;
  _require(shift >= 0 && shift <= 176);
  final divisor = BigInt.from(10).pow(shift);
  final mantissa = plan.amount ~/ divisor;
  _require(mantissa * divisor == plan.amount && mantissa.bitLength <= 54);
  // Issued and positive bits, exponent (-96...80) biased by 97,
  // then the normalized 16-digit integer mantissa.
  final value =
      (BigInt.from(3) << 62) | (BigInt.from(shift + 1) << 54) | mantissa;
  return [..._bigEndian(value, 8), ...currency, ...issuer];
}

const _splProgram = 'TokenkegQfeZyiNwAJbNbGKPFXCWuBvf9Ss623VQ5DA';
const _spl2022Program = 'TokenzQdBNbLqP5VEhdkAS6EPFLC1PHnBqCXEpPxuEb';
const _associatedProgram = 'ATokenGPvbdGVxr1b2hvZbsiqW5xWH25efTNsLJA8knL';
const _systemProgram = '11111111111111111111111111111111';
const _tokenUnitLimit = 200000;

const _reservedPrograms = {
  _systemProgram,
  _associatedProgram,
  _computeBudgetProgram,
  _splProgram,
  _spl2022Program,
};

List<int> _solBytes(String key) => _decode58(key, _solAlphabet, 32);

/// Canonical associated account for this wallet, program and mint. Only
/// a public wallet address is accepted as the destination owner.
String associatedTokenAddress(String owner, String mint, String program) {
  _require(
    (program == _splProgram || program == _spl2022Program) &&
        !_reservedPrograms.contains(owner) &&
        !_reservedPrograms.contains(mint) &&
        owner != mint &&
        nativeDestination(Asset.sol, owner) == owner,
  );
  final seeds = [
    ..._solBytes(owner),
    ..._solBytes(program),
    ..._solBytes(mint),
  ];
  final suffix = [
    ..._solBytes(_associatedProgram),
    ...ascii.encode('ProgramDerivedAddress'),
  ];
  for (var bump = 255; bump > 0; bump--) {
    final digest = sha256.convert([...seeds, bump, ...suffix]).bytes;
    if (!_walletPoint(digest, pdaCheck: true))
      return _base58(digest, _solAlphabet);
  }
  throw const FormatException();
}

/// Build the same legacy message for fee estimation, simulation and signing.
/// Only the fee payer signs. All transfers terminate at the derived ATA.
Uint8List solanaTokenMessage(NativePlan plan) {
  final block = _solanaBlock(plan);
  final token = plan.token, program = plan.tokenProgram, parts = plan.sources;
  if (token == null ||
      program == null ||
      parts == null ||
      parts.isEmpty ||
      parts.length > 6) {
    throw const FormatException();
  }
  final mint = token.address;
  final destination = associatedTokenAddress(plan.to, mint, program);
  final rent = plan.rent ?? BigInt.zero;
  _require(rent >= BigInt.zero && rent <= BigInt.from(5000000));
  final create = rent > BigInt.zero;
  final tip = plan.level.solTip;
  final reserved = {
    ..._reservedPrograms,
    plan.from,
    plan.to,
    mint,
    destination,
  };
  _require(reserved.length == _reservedPrograms.length + 4);
  final sources = Map<String, BigInt>.of(parts);
  var sum = BigInt.zero;
  for (final source in sources.entries) {
    _require(
      !reserved.contains(source.key) &&
          source.value > BigInt.zero &&
          source.value.bitLength <= 64,
    );
    sum += source.value;
  }
  _require(sum == plan.amount);

  // Match the SDK's canonical order inside each account access group.
  // Source instruction order follows the quote, independent of key order.
  final writable = [...sources.keys, destination];
  final readonly = [
    mint,
    program,
    if (create) ...[plan.to, _systemProgram, _associatedProgram],
    if (tip != 0) _computeBudgetProgram,
  ];
  final bytes = {
    for (final key in [plan.from, ...writable, ...readonly])
      key: _solBytes(key),
  };
  int compare(String a, String b) {
    final x = bytes[a]!, y = bytes[b]!;
    for (var i = 0; i < 32; i++) {
      if (x[i] != y[i]) return x[i].compareTo(y[i]);
    }
    return 0;
  }

  final keys = [
    plan.from,
    ...writable..sort(compare),
    ...readonly..sort(compare),
  ];
  final instructions = <List<int>>[];
  void add(String program, List<String> accounts, List<int> data) {
    final indices = [keys.indexOf(program), ...accounts.map(keys.indexOf)];
    _require(indices.every((i) => i >= 0));
    instructions.add([
      indices.first,
      accounts.length,
      ...indices.skip(1),
      data.length,
      ...data,
    ]);
  }

  if (tip != 0) {
    final price = tip * 1000000 ~/ _tokenUnitLimit;
    _require(price * _tokenUnitLimit == tip * 1000000);
    add(_computeBudgetProgram, [], [2, ..._little(_tokenUnitLimit, 4)]);
    add(_computeBudgetProgram, [], [3, ..._little(price, 8)]);
  }
  if (create) {
    add(
      _associatedProgram,
      [plan.from, destination, plan.to, mint, _systemProgram, program],
      [1],
    ); // CreateIdempotent
  }
  for (final source in sources.entries) {
    add(
      program,
      [source.key, mint, destination, plan.from],
      [
        12,
        ..._bigEndian(source.value, 8).reversed,
        token.decimals, // TransferChecked
      ],
    );
  }
  // All short-vector counts fit in a single byte by construction.
  final message = Uint8List.fromList([
    1,
    0,
    readonly.length,
    keys.length,
    for (final key in keys) ...bytes[key]!,
    ...block,
    instructions.length,
    for (final instruction in instructions) ...instruction,
  ]);
  _require(65 + message.length <= 1232);
  return message;
}
