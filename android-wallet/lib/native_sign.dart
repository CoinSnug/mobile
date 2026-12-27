part of 'wallet.dart';

// Rebuild each supported transfer or trust line from reviewed fields.
// No caller-supplied message, calldata or transaction bytes.
const _solAlphabet =
    '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';
const _computeBudgetProgram = 'ComputeBudget111111111111111111111111111111';
const _transferUnitLimit = 5000;
const _solBaseFee = 5000; // One Ed25519 signature, in lamports.
const _xrpAlphabet =
    'rpshnaf39wBUDNEGHJKLM4PQRST7VWXYZ2bcdeCg65jkm8oFqi1tuvAxyz';

BigInt maxNativeFee(Asset asset) => switch (asset) {
  Asset.eth => BigInt.from(21000 * 300000000000),
  Asset.usdt => BigInt.from(150000 * 300000000000),
  Asset.bnb => BigInt.from(21000 * 10000000000),
  Asset.sol => BigInt.from(_solBaseFee + 2500),
  Asset.xrp => BigInt.from(10000),
  Asset.btc => throw const FormatException(),
};

List<int> _bigEndian(BigInt number, int size) {
  _require(number >= BigInt.zero && number.bitLength <= size * 8);
  return List<int>.generate(
    size,
    (i) => (number >> (8 * (size - 1 - i))).toUnsigned(8).toInt(),
  );
}

String _base58(List<int> bytes, String alphabet) {
  var n = _unsigned(bytes);
  final base = BigInt.from(58);
  var text = '';
  while (n > BigInt.zero) {
    text = alphabet[(n % base).toInt()] + text;
    n ~/= base;
  }
  return alphabet[0] * bytes.takeWhile((b) => b == 0).length + text;
}

List<int> _decode58(String text, String alphabet, int size) {
  _require(text.length >= size && text.length <= (size * 138 + 99) ~/ 100);
  var n = BigInt.zero;
  for (var i = 0; i < text.length; i++) {
    final value = alphabet.indexOf(text[i]);
    _require(value >= 0);
    n = n * BigInt.from(58) + BigInt.from(value);
  }
  final bytes = _bigEndian(n, size);
  _require(_base58(bytes, alphabet) == text);
  return bytes;
}

Uint8List _keccak(List<int> bytes) =>
    pc.KeccakDigest(256).process(Uint8List.fromList(bytes));

String _checksum(String lower) {
  final hash = _keccak(ascii.encode(lower));
  final out = StringBuffer('0x');
  for (var i = 0; i < lower.length; i++) {
    final mask = i.isEven ? 0x80 : 0x08;
    out.write((hash[i ~/ 2] & mask) != 0 ? lower[i].toUpperCase() : lower[i]);
  }
  return out.toString();
}

String _evmAddress(BigInt key) {
  final raw = (ECCurve_secp256k1().G * key)!.getEncoded(false);
  _require(raw.length == 65 && raw.first == 4);
  return _checksum(_hex(_keccak(raw.sublist(1)).skip(12)));
}

List<int> _hash160(List<int> bytes) =>
    RIPEMD160Digest().process(Uint8List.fromList(sha256.convert(bytes).bytes));

String _xrpAddress(List<int> publicKey) {
  final payload = [0, ..._hash160(publicKey)];
  return _base58([...payload, ..._double(payload).take(4)], _xrpAlphabet);
}

List<int> _accountId(String address) {
  final data = _decode58(address, _xrpAlphabet, 25);
  final id = data.sublist(1, 21);
  _require(
    data.first == 0 &&
        _unsigned(id) > BigInt.one &&
        address != 'rrrrrrrrrrrrrrrrrNAMEtxvNvQ' &&
        address != 'rrrrrrrrrrrrrrrrrrrn5RM1rHd' &&
        _hex(_double(data.sublist(0, 21)).take(4)) == _hex(data.skip(21)),
  );
  return id;
}

// Restrict SOL recipients to wallet-style addresses. A 32-byte base58 value
// can also be an off-curve program-derived address. Check public compressed
// Edwards coordinates per RFC 8032 §5.1.3 before allowing a transfer.
bool _walletPoint(List<int> publicKey, {bool pdaCheck = false}) {
  final p = (BigInt.one << 255) - BigInt.from(19);
  final y = _unsigned(publicKey.reversed).toUnsigned(255);
  // PDA derivation tests decompression, including small-order points.
  // A recipient wallet must also pass the stricter address policy.
  if (!pdaCheck && (y <= BigInt.one || y >= p - BigInt.one)) return false;
  final y2 = y * y % p;
  final d = -BigInt.from(121665) * BigInt.from(121666).modInverse(p) % p;
  final denominator = (d * y2 + BigInt.one) % p;
  if (denominator == BigInt.zero) return false;
  final x2 = (y2 - BigInt.one) * denominator.modInverse(p) % p;
  if (x2 == BigInt.zero) return pdaCheck;
  // Euler's criterion on this public value. Use ordinary modular products
  // for parity with the pinned Dart VM's JIT and AOT implementations.
  var value = BigInt.one, factor = x2;
  for (var e = (p - BigInt.one) >> 1; e > BigInt.zero; e >>= 1) {
    if (e.isOdd) value = (value * factor) % p;
    factor = (factor * factor) % p;
  }
  return value == BigInt.one;
}

/// Validates only raw addresses. In particular, a URI or XRP X-address must
/// never silently lose its amount, network or destination tag.
String nativeDestination(Asset asset, String text) {
  try {
    switch (asset) {
      case Asset.eth:
      case Asset.bnb:
      case Asset.usdt:
        _require(
          text.length == 42 && RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(text),
        );
        final body = text.substring(2);
        _require(BigInt.parse(body, radix: 16) > BigInt.from(0xffff));
        final lower = body.toLowerCase();
        final canonical = _checksum(lower);
        _require(asset != Asset.usdt || canonical != usdtContract);
        _require(
          body == lower || body == body.toUpperCase() || text == canonical,
        );
        return canonical;
      case Asset.xrp:
        _accountId(text);
        return text;
      case Asset.sol:
        _require(text != _computeBudgetProgram);
        _require(_walletPoint(_decode58(text, _solAlphabet, 32)));
        return text;
      case Asset.btc:
        throw const FormatException();
    }
  } on FormatException {
    throw FormatException(switch (asset) {
      Asset.xrp => 'Use a classic XRP Ledger address starting with r.',
      Asset.sol => 'Use a valid Solana wallet address.',
      _ => 'Check the ${asset.network} address and its checksum.',
    });
  }
}

Uint8List _seedFromPacket(TransferableTypedData packet) {
  final words = _receiveIndices(packet);
  try {
    return _walletSeed(words);
  } finally {
    words.fillRange(0, words.length, 0);
  }
}

// SLIP-0010 Ed25519. The public account uses m/44'/501'/0'/0'.
// All four child indices are hardened. Dispose the key before the isolate exits.
Future<T> _solKey<T>(
  Uint8List seed,
  Future<T> Function(ed.SimpleKeyPair) use,
) async {
  var node = _keyMaterial(ascii.encode('ed25519 seed'), seed);
  final frame = Uint8List(37);
  try {
    for (final index in const [44, 501, 0, 0]) {
      frame.setRange(1, 33, node);
      ByteData.sublistView(frame).setUint32(33, index | 0x80000000, Endian.big);
      final next = _keyMaterial(Uint8List.sublistView(node, 32), frame);
      node.fillRange(0, node.length, 0);
      node = next;
    }
    final pair = await ed.Ed25519().newKeyPairFromSeed(
      Uint8List.sublistView(node, 0, 32),
    );
    try {
      return await use(pair);
    } finally {
      pair.destroy();
    }
  } finally {
    node.fillRange(0, node.length, 0);
    frame.fillRange(0, frame.length, 0);
  }
}

/// Consumes a temporary copy of the authenticated vault entropy. Only public
/// addresses return to the session. USDT uses the existing Ethereum account.
Future<Map<Asset, String>> nativeAddresses(Uint8List entropy) async =>
    _addressPacket(_takeEntropy(entropy));

Future<Map<Asset, String>> _addressPacket(TransferableTypedData packet) =>
    Isolate.run(() async {
      final seed = _seedFromPacket(packet);
      try {
        final evm = _evmAddress(_bip32Key(seed, 44, 60));
        final xrp = _xrpAddress(
          (ECCurve_secp256k1().G * _bip32Key(seed, 44, 144))!.getEncoded(true),
        );
        final sol = await _solKey(
          seed,
          (pair) async =>
              _base58((await pair.extractPublicKey()).bytes, _solAlphabet),
        );
        final addresses = {
          Asset.eth: evm,
          Asset.usdt: evm,
          Asset.sol: sol,
          Asset.bnb: evm,
          Asset.xrp: xrp,
        };
        for (final entry in addresses.entries) {
          _require(nativeDestination(entry.key, entry.value) == entry.value);
        }
        return addresses;
      } finally {
        seed.fillRange(0, seed.length, 0);
      }
    });

pc.ECSignature _signDigest(BigInt key, Uint8List digest) {
  _require(digest.length == 32);
  final curve = ECCurve_secp256k1();
  final signer = pc.ECDSASigner(null, pc.HMac(pc.SHA256Digest(), 64))
    ..init(
      true,
      pc.PrivateKeyParameter<pc.ECPrivateKey>(pc.ECPrivateKey(key, curve)),
    );
  final signature = signer.generateSignature(digest) as pc.ECSignature;
  final s = signature.s > (curve.n >> 1) ? curve.n - signature.s : signature.s;
  final normalized = pc.ECSignature(signature.r, s);
  final verifier = pc.ECDSASigner()
    ..init(
      false,
      pc.PublicKeyParameter<pc.ECPublicKey>(
        pc.ECPublicKey((curve.G * key)!, curve),
      ),
    );
  _require(verifier.verifySignature(digest, normalized));
  return normalized;
}

// Only flat lists of RLP byte strings are needed for legacy EIP-155.
List<int> _rlpFrame(List<int> body, int prefix) {
  if (body.length < 56) return [prefix + body.length, ...body];
  final n = BigInt.from(body.length);
  final size = _bigEndian(n, (n.bitLength + 7) ~/ 8);
  return [prefix + 55 + size.length, ...size, ...body];
}

List<int> _rlp(List<List<int>> fields) => _rlpFrame([
  for (final field in fields)
    if (field.length == 1 && field.single < 128)
      field.single
    else
      ..._rlpFrame(field, 0x80),
], 0xc0);

List<int> _quantity(BigInt n) => _bigEndian(n, (n.bitLength + 7) ~/ 8);

NativeWire _evmWire(Uint8List seed, NativePlan plan) {
  final gas = plan.gasPrice, nonce = plan.nonce;
  if (gas == null || nonce == null) throw const FormatException();
  final custom = plan.token;
  final contract = plan.asset == Asset.usdt ? usdtContract : custom?.address;
  final token = contract != null;
  final limit = plan.gasLimit ?? 21000;
  _require(
    nonce >= 0 &&
        plan.amount.bitLength <= 256 &&
        gas > BigInt.zero &&
        gas <=
            BigInt.from(plan.asset == Asset.bnb ? 10000000000 : 300000000000) &&
        limit >= 21000 &&
        limit <= (custom == null ? 150000 : 300000) &&
        gas * BigInt.from(limit) == plan.fee &&
        plan.tag == null &&
        plan.lastLedger == null &&
        plan.lastValidHeight == null &&
        plan.blockhash == null,
  );
  final key = _bip32Key(seed, 44, 60);
  _require(_evmAddress(key) == plan.from);
  final chain = plan.asset.chainId;
  _require(
    (plan.asset.ethereum && chain == 1) ||
        (plan.asset == Asset.bnb && chain == 56),
  );
  // Pay zero wei to the reviewed contract. Encode the reviewed recipient and
  // smallest-unit amount locally and check the exact selector and both slots.
  var data = const <int>[];
  if (contract != null) {
    _require(
      contract != plan.to &&
          contract != plan.from &&
          nativeDestination(plan.asset.feeAsset, contract) == contract &&
          (custom == null ||
              plan.asset != Asset.eth ||
              contract != usdtContract),
    );
    final call = custom == null
        ? usdtCall(plan.to, plan.amount)
        : tokenCall(contract, plan.to, plan.amount);
    data = _bytes(call.substring(2));
    _require(
      data.length == 68 &&
          _hex(data.take(4)) == 'a9059cbb' &&
          _unsigned(data.getRange(4, 36)) ==
              BigInt.parse(plan.to.substring(2), radix: 16) &&
          _unsigned(data.skip(36)) == plan.amount,
    );
  }
  final fields = <List<int>>[
    _quantity(BigInt.from(nonce)),
    _quantity(gas),
    _quantity(BigInt.from(limit)),
    _bytes((contract ?? plan.to).substring(2)),
    _quantity(token ? BigInt.zero : plan.amount),
    data,
  ];
  final hash = _keccak(
    _rlp([
      ...fields,
      [chain],
      const [],
      const [],
    ]),
  );
  final signature = _signDigest(key, hash);

  // Use the verification point of the normalized signature for EIP-155
  // parity. Reject the rare x >= n case which cannot be encoded in one bit.
  final curve = ECCurve_secp256k1();
  final inverse = signature.s.modInverse(curve.n);
  final owner = (curve.G * key)!;
  final left = (curve.G * ((_unsigned(hash) * inverse) % curve.n))!;
  final right = (owner * ((signature.r * inverse) % curve.n))!;
  final point = (left + right)!;
  _require(!point.isInfinity);
  final encoded = point.getEncoded(true);
  _require(encoded.length == 33 && _unsigned(encoded.skip(1)) == signature.r);
  final v = chain * 2 + 35 + (encoded.first & 1);
  final wire = _rlp([
    ...fields,
    _quantity(BigInt.from(v)),
    _quantity(signature.r),
    _quantity(signature.s),
  ]);
  return NativeWire(
    '0x${_hex(_keccak(wire))}',
    '0x${_hex(wire)}',
    asset: plan.asset,
  );
}

// XRPL Payment and TrustSet fields in canonical type/field order.
NativeWire _xrpWire(Uint8List seed, NativePlan plan) {
  final sequence = plan.nonce, ledger = plan.lastLedger, tag = plan.tag;
  if (sequence == null || ledger == null) throw const FormatException();
  _require(
    sequence > 0 &&
        ledger > 0 &&
        (plan.token != null ||
            plan.amount <= BigInt.from(100000000000000000)) &&
        plan.gasPrice == null &&
        plan.blockhash == null &&
        plan.lastValidHeight == null,
  );
  final key = _bip32Key(seed, 44, 144);
  final pub = (ECCurve_secp256k1().G * key)!.getEncoded(true);
  _require(_xrpAddress(pub) == plan.from);
  List<int> uint32(int v) => _bigEndian(BigInt.from(v), 4);
  List<int> drops(BigInt v) => _bigEndian(v | (BigInt.one << 62), 8);
  final issued = plan.token == null ? null : _issuedAmount(plan);
  final trust = plan.trustSet;
  final start = [
    0x12, 0, trust ? 20 : 0, // TrustSet or Payment
    0x22, 0x80, trust ? 2 : 0, 0, 0, // Canonical, plus NoRipple on TrustSet
    0x24, ...uint32(sequence),
    if (tag != null) ...[0x2e, ...uint32(tag)],
    0x20, 0x1b, ...uint32(ledger), // LastLedgerSequence
    trust ? 0x63 : 0x61, ...issued ?? drops(plan.amount),
    0x68, ...drops(plan.fee),
    // Pin SendMax to the same amount and issuer. No paths, partial
    // payments, alternate currencies or unreviewed transfer fees.
    if (!trust && issued != null) ...[0x69, ...issued],
    0x73, pub.length, ...pub,
  ];
  final end = [
    0x81,
    20,
    ..._accountId(plan.from),
    if (!trust) ...[0x83, 20, ..._accountId(plan.to)],
  ];
  Uint8List half(List<int> bytes) =>
      Uint8List.fromList(sha512.convert(bytes).bytes.sublist(0, 32));
  final hash = half([0x53, 0x54, 0x58, 0, ...start, ...end]);
  final signature = _signDigest(key, hash);
  final ints = [..._integer(signature.r), ..._integer(signature.s)];
  final der = [0x30, ints.length, ...ints];
  final wire = [...start, 0x74, der.length, ...der, ...end];
  final id = half([0x54, 0x58, 0x4e, 0, ...wire]);
  return NativeWire(
    _hex(id).toUpperCase(),
    _hex(wire).toUpperCase(),
    asset: plan.asset,
  );
}

/// Same legacy message for getFeeForMessage and the final Ed25519 signature.
/// Each short-vector length fits in one byte in this fixed transaction.
Uint8List solanaMessage(NativePlan plan) {
  _require(plan.token == null);
  final block = _solanaBlock(plan);
  final tip = plan.level.solTip;
  final priority = tip != 0;
  final price = tip * 1000000 ~/ _transferUnitLimit;
  _require(price * _transferUnitLimit == tip * 1000000);
  return Uint8List.fromList([
    1, 0, priority ? 2 : 1, // One signer. Program accounts are read-only.
    priority ? 4 : 3,
    ..._decode58(plan.from, _solAlphabet, 32),
    ..._decode58(plan.to, _solAlphabet, 32),
    ...List<int>.filled(32, 0), // System Program
    if (priority) ..._decode58(_computeBudgetProgram, _solAlphabet, 32),
    ...block,
    priority ? 3 : 1,
    if (priority) ...[
      // Each instruction invokes program 3 with no account indices.
      3, 0, 5, 2, ..._little(_transferUnitLimit, 4), // SetComputeUnitLimit
      3, 0, 9, 3, ..._little(price, 8), // SetComputeUnitPrice
    ],
    2, 2, 0, 1, // Program at index 2, accounts at 0 and 1.
    12, 2, 0, 0, 0, // Transfer instruction.
    ..._bigEndian(plan.amount, 8).reversed,
  ]);
}

List<int> _solanaBlock(NativePlan plan) {
  _checkTokenFields(plan);
  final hash = plan.blockhash;
  if (hash == null) throw const FormatException();
  _require(
    plan.asset == Asset.sol &&
        plan.amount > BigInt.zero &&
        plan.amount.bitLength <= 64 &&
        plan.from != plan.to &&
        nativeDestination(Asset.sol, plan.from) == plan.from &&
        nativeDestination(Asset.sol, plan.to) == plan.to &&
        plan.nonce == null &&
        plan.gasLimit == null &&
        plan.gasPrice == null &&
        plan.lastLedger == null &&
        plan.tag == null,
  );
  final block = _decode58(hash, _solAlphabet, 32);
  _require(block.any((n) => n != 0));
  final tip = plan.level.solTip;
  // Legacy messages pay ceil(CU limit * micro-lamports per CU / 1e6).
  // Use an exact integer product. A zero fee is for getFeeForMessage only.
  _require(tip == 0 || tip == 1250 || tip == 2500);
  _require(
    plan.fee == BigInt.zero || plan.fee == BigInt.from(_solBaseFee + tip),
  );
  return block;
}

Future<NativeWire> _solWire(Uint8List seed, NativePlan plan) async {
  _require((plan.lastValidHeight ?? 0) > 0);
  final message = plan.token == null
      ? solanaMessage(plan)
      : solanaTokenMessage(plan);
  return _solKey(seed, (pair) async {
    final pub = await pair.extractPublicKey();
    _require(_base58(pub.bytes, _solAlphabet) == plan.from);
    final algorithm = ed.Ed25519();
    final signature = await algorithm.sign(message, keyPair: pair);
    _require(
      signature.bytes.length == 64 &&
          await algorithm.verify(message, signature: signature),
    );
    return NativeWire(
      _base58(signature.bytes, _solAlphabet),
      base64Encode([1, ...signature.bytes, ...message]),
      asset: plan.asset,
    );
  });
}

/// Consumes a fresh vault buffer only after the user reviewed and approved
/// this immutable plan. Rebuilds the payload and verifies the account locally.
Future<NativeWire> signNative(Uint8List entropy, NativePlan plan) async =>
    _nativePacket(_takeEntropy(entropy), plan);

Future<NativeWire> _nativePacket(
  TransferableTypedData packet,
  NativePlan plan,
) => Isolate.run(() async {
  final seed = _seedFromPacket(packet);
  try {
    _checkTokenFields(plan);
    _require(
      plan.amount > BigInt.zero &&
          plan.fee > BigInt.zero &&
          plan.fee <=
              (plan.token == null
                  ? maxNativeFee(plan.asset)
                  : maxTokenFee(plan.asset)) &&
          (plan.gasLimit != null) ==
              (plan.asset == Asset.usdt ||
                  plan.token != null && plan.asset.evm) &&
          plan.from != plan.to &&
          nativeDestination(plan.asset, plan.to) == plan.to,
    );
    switch (plan.asset) {
      case Asset.eth:
      case Asset.bnb:
      case Asset.usdt:
        return _evmWire(seed, plan);
      case Asset.xrp:
        return _xrpWire(seed, plan);
      case Asset.sol:
        return await _solWire(seed, plan);
      case Asset.btc:
        throw const FormatException();
    }
  } finally {
    seed.fillRange(0, seed.length, 0);
  }
});

/// Dedicated zero-value self transfer. Regular signNative still forbids
/// zero amounts and self payments. No arbitrary transaction bytes accepted.
Future<NativeWire> signCancellation(
  Uint8List entropy,
  CancellationQuote quote,
) async {
  final packet = _takeEntropy(entropy);
  final asset = quote.network,
      nonce = quote.hold.nonce,
      from = quote.from,
      price = quote.gasPrice;
  final fee = quote.fee;
  _require(
    !quote.expired &&
        quote.hold.amount != null &&
        nonce != null &&
        nonce >= 0 &&
        (asset == Asset.eth || asset == Asset.bnb) &&
        nativeDestination(asset, from) == from &&
        price > BigInt.zero &&
        fee <= maxNativeFee(asset),
  );
  final plan = NativePlan(
    asset: asset,
    from: from,
    to: from,
    amount: BigInt.zero,
    fee: fee,
    gasPrice: price,
    nonce: nonce,
  );
  return _signSelfTransfer(packet, plan);
}

Future<NativeWire> _signSelfTransfer(
  TransferableTypedData packet,
  NativePlan plan,
) => Isolate.run(() {
  final seed = _seedFromPacket(packet);
  try {
    _require(
      plan.from == plan.to &&
          plan.amount == BigInt.zero &&
          plan.token == null &&
          plan.gasLimit == null &&
          (plan.asset == Asset.eth || plan.asset == Asset.bnb) &&
          plan.fee <= maxNativeFee(plan.asset),
    );
    return _evmWire(seed, plan);
  } finally {
    seed.fillRange(0, seed.length, 0);
  }
});
