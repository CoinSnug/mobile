import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' as ed;
import 'package:pointycastle/digests/ripemd160.dart';
import 'package:pointycastle/ecc/curves/secp256k1.dart';

import 'package:pointycastle/export.dart' as pc;
import 'assets.dart';
import 'bitcoin_address.dart';
import 'bitcoin_activity.dart';
part 'english1154.dart';
part 'native_sign.dart';
part 'token_sign.dart';

typedef Coin = ({String txid, int vout, int sats, String script});
// English BIP39 has one checksum bit per 32 bits of entropy, giving
// three words per four bytes. Creation always uses the existing 32 bytes.
const recoveryWordCounts = [12, 15, 18, 21, 24];

int? recoveryWordCountForBytes(int bytes) {
  if (bytes < 16 || bytes > 32 || bytes % 4 != 0) return null;
  return bytes ~/ 4 * 3;
}

List<int> backupIndices(Uint8List entropy) {
  final count = recoveryWordCountForBytes(entropy.length);
  if (count == null) throw const FormatException();
  final entropyBits = entropy.length * 8;
  // Use just the leading checksum bits. Never pad a shorter phrase to 24.
  final checksum = sha256.convert(entropy).bytes.first;
  return List.generate(count, (i) {
    var value = 0;
    for (var j = i * 11; j < i * 11 + 11; j++) {
      final byte = j < entropyBits ? entropy[j ~/ 8] : checksum;
      value = (value << 1) | ((byte >> (7 - j % 8)) & 1);
    }
    return value;
  });
}

List<int> newBackup() {
  final random = Random.secure();
  final bytes = Uint8List(32);
  try {
    for (var i = 0; i < 32; i++) {
      bytes[i] = random.nextInt(256);
    }
    if (bytes.every((e) => e == bytes.first)) throw StateError('Unavailable');
    return backupIndices(bytes);
  } finally {
    bytes.fillRange(0, 32, 0);
  }
}

// The caller owns a successful result. Clear the temporary buffer on
// invalid checksums or errors as well as after validation-only calls.
Uint8List? _checkedEntropy(List<int> indices) {
  if (!recoveryWordCounts.contains(indices.length) ||
      indices.any((i) => i < 0 || i >= 2048)) {
    return null;
  }
  final checksumBits = indices.length ~/ 3;
  final entropy = Uint8List(checksumBits * 4);
  var valid = false;
  try {
    for (var i = 0; i < entropy.length * 8; i++) {
      entropy[i ~/ 8] |=
          ((indices[i ~/ 11] >> (10 - i % 11)) & 1) << (7 - i % 8);
    }
    final expected = sha256.convert(entropy).bytes.first >> (8 - checksumBits);
    valid = (indices.last & ((1 << checksumBits) - 1)) == expected;
    return valid ? entropy : null;
  } finally {
    if (!valid) entropy.fillRange(0, entropy.length, 0);
  }
}

bool backupValid(List<int> indices) {
  final bytes = _checkedEntropy(indices);
  if (bytes == null) return false;
  bytes.fillRange(0, bytes.length, 0);
  return true;
}

Uint8List verifiedEntropy(List<int> words) =>
    _checkedEntropy(words) ?? (throw const FormatException());

String _paperRows(List<int> input, List<BigInt> keys) =>
    _derive(_walletSeed(input), keys);

Uint8List _walletSeed(List<int> input) {
  if (!backupValid(input)) throw const FormatException();
  // Write the English words directly to the buffer cleared below. Building
  // a spread list first would leave a second, unmanaged copy of the phrase.
  var length = input.length - 1;
  for (final n in input) {
    length += backupEnglish[n].length;
  }
  final password = Uint8List(length);
  try {
    var offset = 0;
    for (final n in input) {
      if (offset != 0) password[offset++] = 32;
      final word = backupEnglish[n];
      password.setRange(offset, offset + word.length, word.codeUnits);
      offset += word.length;
    }
    final kdf = pc.PBKDF2KeyDerivator(pc.HMac(pc.SHA512Digest(), 128))
      ..init(
        pc.Pbkdf2Parameters(
          Uint8List.fromList(ascii.encode('mnemonic')),
          2048,
          64,
        ),
      );
    return kdf.process(password);
  } finally {
    password.fillRange(0, password.length, 0);
  }
}

BigInt _unsigned(Iterable<int> bytes) =>
    bytes.fold<BigInt>(BigInt.zero, (n, b) => (n << 8) | BigInt.from(b));

String _hex(Iterable<int> data) =>
    data.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

// crypto 3.0.7 returns a fresh Uint8List. Keep it writable for cleanup
// and never construct immutable hex strings of private key material.
Uint8List _keyMaterial(List<int> key, Uint8List message) {
  final bytes = Hmac(sha512, key).convert(message).bytes;
  return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
}

// Paths are fixed by the account type. No caller-supplied derivation paths.
BigInt _bip32Key(Uint8List seed, int purpose, int coinType) {
  if (seed.length != 64 || seed.every((b) => b == seed.first))
    throw const FormatException();
  final curve = ECCurve_secp256k1();
  var node = _keyMaterial(ascii.encode('Bitcoin seed'), seed);
  final frame = Uint8List(37);
  try {
    var key = _unsigned(node.take(32));
    if (key == BigInt.zero || key >= curve.n) throw const FormatException();
    for (final index in [
      purpose | 0x80000000,
      coinType | 0x80000000,
      0x80000000,
      0,
      0,
    ]) {
      if (index >= 0x80000000) {
        frame[0] = 0;
        var n = key;
        for (int i = 32; i > 0; i--) {
          frame[i] = n.toUnsigned(8).toInt();
          n >>= 8;
        }
      } else {
        frame.setRange(0, 33, (curve.G * key)!.getEncoded(true));
      }
      ByteData.sublistView(frame).setUint32(33, index, Endian.big);
      final next = _keyMaterial(Uint8List.sublistView(node, 32), frame);
      node.fillRange(0, node.length, 0);
      node = next;
      final tweak = _unsigned(node.take(32));
      key = (key + tweak) % curve.n;
      if (tweak >= curve.n || key == BigInt.zero) throw const FormatException();
    }
    return key;
  } finally {
    node.fillRange(0, node.length, 0);
    frame.fillRange(0, frame.length, 0);
  }
}

String _derive(Uint8List seed, List<BigInt> keys) {
  try {
    final key = _bip32Key(seed, 84, 0);
    keys.add(key);
    final hash = RIPEMD160Digest().process(
      Uint8List.fromList(
        sha256.convert((ECCurve_secp256k1().G * key)!.getEncoded(true)).bytes,
      ),
    );
    return _encode(BigInt.parse(_hex(hash), radix: 16));
  } finally {
    seed.fillRange(0, seed.length, 0);
  }
}

const _alphabet = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
const _generators = [
  0x3b6a57b2,
  0x26508e6d,
  0x1ea119fa,
  0x3d4233dd,
  0x2a1462b3,
];

String _encode(BigInt program) {
  final symbols = [
    for (var shift = 155; shift >= 0; shift -= 5)
      (program >> shift).toUnsigned(5).toInt(),
  ];
  // BIP 173. Expanded "bc", version 0, program and six checksum slots.
  const prefix = [3, 3, 0, 2, 3, 0];
  var state = 1;
  for (final value in [...prefix, ...symbols, 0, 0, 0, 0, 0, 0]) {
    final top = state >> 25;
    state = ((state & 0x1ffffff) << 5) ^ value;
    for (var i = 0; i < 5; i++) {
      if ((top & (1 << i)) != 0) state ^= _generators[i];
    }
  }
  state ^= 1;
  final text = StringBuffer('bc1q');
  for (final value in symbols) {
    text.write(_alphabet[value]);
  }
  for (var shift = 25; shift >= 0; shift -= 5) {
    text.write(_alphabet[(state >> shift) & 31]);
  }

  final value = text.toString();
  _require(
    BitcoinAddress.parse(value)?.scriptHex ==
        "0014${program.toRadixString(16).padLeft(40, '0')}",
  );
  return value;
}

void _require(bool condition) {
  if (!condition) throw const FormatException('Payment verification failed.');
}

Uint8List _bytes(String hex) => Uint8List.fromList([
  for (int i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
List<int> _double(List<int> b) => sha256.convert(sha256.convert(b).bytes).bytes;
List<int> _little(int n, int width) =>
    List.generate(width, (i) => (n >> (8 * i)) & 255);
List<int> _point(Coin c) => [..._bytes(c.txid).reversed, ..._little(c.vout, 4)];

// BIP143 SIGHASH_ALL for the fixed version-2 P2WPKH format only.
Uint8List _digest(List<Coin> inputs, Coin coin, Uint8List raw) {
  final start = 6 + 41 * inputs.length;
  return Uint8List.fromList(
    _double([
      ...raw.take(4),
      ..._double([for (final c in inputs) ..._point(c)]),
      ..._double(List.filled(4 * inputs.length, 255)),
      ..._point(coin),
      25,
      0x76,
      0xa9,
      20,
      ..._bytes(coin.script.substring(4)),
      0x88,
      0xac,
      ..._little(coin.sats, 8),
      255,
      255,
      255,
      255,
      ..._double(raw.sublist(start, raw.length - 4)),
      0,
      0,
      0,
      0,
      1,
      0,
      0,
      0,
    ]),
  );
}

List<int> _integer(BigInt n) {
  final hex = n.toRadixString(16);
  final bytes = _bytes(hex.length.isOdd ? '0$hex' : hex);
  final pad = bytes.first >= 128;
  return [2, bytes.length + (pad ? 1 : 0), if (pad) 0, ...bytes];
}

Uint8List _witness(List<Coin> inputs, Coin coin, BigInt key, Uint8List raw) {
  final curve = ECCurve_secp256k1();
  final point = (curve.G * key)!;
  final pub = point.getEncoded(true);
  _require(
    _hex(
          RIPEMD160Digest().process(
            Uint8List.fromList(sha256.convert(pub).bytes),
          ),
        ) ==
        coin.script.substring(4),
  );
  final signer = pc.ECDSASigner(null, pc.HMac(pc.SHA256Digest(), 64))
    ..init(
      true,
      pc.PrivateKeyParameter<pc.ECPrivateKey>(pc.ECPrivateKey(key, curve)),
    );
  final signature =
      signer.generateSignature(_digest(inputs, coin, raw)) as pc.ECSignature;
  final s = signature.s > (curve.n >> 1) ? curve.n - signature.s : signature.s;
  final normalized = pc.ECSignature(signature.r, s);
  final verifier = pc.ECDSASigner()
    ..init(
      false,
      pc.PublicKeyParameter<pc.ECPublicKey>(pc.ECPublicKey(point, curve)),
    );
  _require(verifier.verifySignature(_digest(inputs, coin, raw), normalized));
  final der = [..._integer(normalized.r), ..._integer(s)];
  return Uint8List.fromList([
    2,
    der.length + 3,
    0x30,
    der.length,
    ...der,
    1,
    33,
    ...pub,
  ]);
}

String challenge() =>
    _hex(List.generate(32, (_) => Random.secure().nextInt(256)));

String deriveAddress(List<int> words) {
  final keys = <BigInt>[];
  try {
    return _paperRows(words, keys);
  } finally {
    keys.fillRange(0, keys.length, BigInt.zero);
  }
}

// Move only the original entropy to the worker. Zero the caller's mutable
// buffer before returning a Future, even when validation or dispatch fails.
// This is best-effort cleanup, not a guarantee about managed memory.
TransferableTypedData _takeEntropy(Uint8List entropy) {
  try {
    if (recoveryWordCountForBytes(entropy.length) == null) {
      throw const FormatException();
    }
    return TransferableTypedData.fromList([entropy]);
  } finally {
    entropy.fillRange(0, entropy.length, 0);
  }
}

List<int> _receiveIndices(TransferableTypedData packet) {
  final entropy = packet.materialize().asUint8List();
  try {
    return backupIndices(entropy);
  } finally {
    entropy.fillRange(0, entropy.length, 0);
  }
}

/// Consumes [words]. The caller must supply a writable temporary list.
Future<String> rebuild(List<int> words) async {
  final Uint8List entropy;
  try {
    entropy = verifiedEntropy(words);
  } finally {
    words.fillRange(0, words.length, 0);
  }
  return rebuildFromEntropy(entropy);
}

/// Consumes [entropy]. Setup retains only its displayed words, and unlock
/// never creates a second list of word indices in the main isolate.
Future<String> rebuildFromEntropy(Uint8List entropy) async =>
    _rebuildPacket(_takeEntropy(entropy));

Future<String> _rebuildPacket(TransferableTypedData packet) => Isolate.run(() {
  final words = _receiveIndices(packet);
  try {
    return deriveAddress(words);
  } finally {
    words.fillRange(0, words.length, 0);
  }
});

/// Consume a fresh vault response. Only return display indices for the
/// already-open wallet. The caller owns and clears the returned list.
Future<List<int>> recoveryForOwner(Uint8List entropy, String owner) async {
  final packet = _takeEntropy(entropy);
  return Isolate.run(() {
    final indices = _receiveIndices(packet);
    try {
      if (deriveAddress(indices) != owner) throw StateError('Wallet changed');
      return indices;
    } catch (_) {
      indices.fillRange(0, indices.length, 0);
      rethrow;
    }
  });
}

// Reconstruct the confirmed UTXO set first, before considering any
// unconfirmed rows. The two independent lookups must have agreed on all rows.
List<Coin> spendable(
  AddressHistory h, {
  Set<String> reserved = const {},
  Set<String> trustedChange = const {},
}) {
  _require(
    !h.pendingTruncated &&
        h.entries.length == h.confirmedCount + h.pendingCount,
  );
  final coins = <String, Coin>{};
  final spent = <String>{}, pendingSpent = <String>{};
  final immature = <String>{};
  final own = <BitcoinActivity>[];
  Coin coin(String key, int value) {
    final id = key.split(':');
    return (
      txid: id.first,
      vout: int.parse(id.last),
      sats: value,
      script: h.address.scriptHex,
    );
  }

  for (final e in h.entries) {
    if (e.height == null) {
      _require(e.outgoing.keys.every(pendingSpent.add));
      if (trustedChange.contains(e.txid)) own.add(e);
      continue;
    }
    if (e.coinbase && h.tip.height - e.height! + 1 < 100) immature.add(e.txid);
    _require(e.outgoing.keys.every(spent.add));
    for (final p in e.incoming.entries) {
      _require(!coins.containsKey(p.key) && p.key.startsWith('${e.txid}:'));
      coins[p.key] = coin(p.key, p.value);
    }
  }
  for (final id in spent) {
    _require(coins.remove(id) != null);
  }
  _require(coins.values.fold<int>(0, (a, c) => a + c.sats) == h.balance);
  coins.removeWhere((_, c) => c.sats <= 0 || immature.contains(c.txid));

  // A pending receipt from elsewhere never qualifies. For the wallet's own
  // signed payments, prove the full parent chain even if rows arrive reversed.
  // Delay removing spent inputs until the parent checks have finished.
  while (own.isNotEmpty) {
    final before = own.length;
    own.removeWhere((e) {
      if (e.outgoing.isEmpty ||
          !e.outgoing.entries.every((p) => coins[p.key]?.sats == p.value))
        return false;
      final key = '${e.txid}:1';
      final change = e.incoming[key];
      _require(
        e.incoming.length == 1 && change != null && change > 0 && e.delta < 0,
      );
      coins[key] = coin(key, change!);
      return true;
    });
    if (own.length == before) break;
  }
  coins.removeWhere((k, _) => pendingSpent.contains(k) || reserved.contains(k));
  return coins.values.toList();
}

// Parse decimal BTC without floating-point rounding or silent truncation.
int? parseBtc(String input) {
  final value = input.replaceAll(',', '.');
  if (!RegExp(
    r'^(?:[0-9]{1,8}(?:\.[0-9]{0,8})?|\.[0-9]{1,8})$',
  ).hasMatch(value))
    return null;
  final parts = value.split('.');
  final whole = int.parse(parts.first.isEmpty ? '0' : parts.first);
  final fraction = parts.length == 1
      ? 0
      : int.parse(parts.last.padRight(8, '0'));
  final sats = whole * 100000000 + fraction;
  return sats <= 2100000000000000 ? sats : null;
}

String btcInput(int sats) {
  final fraction = (sats % 100000000)
      .toString()
      .padLeft(8, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return '${sats ~/ 100000000}${fraction.isEmpty ? '' : '.$fraction'}';
}

class Plan {
  final String source, recipient, raw, txid;
  final List<Coin> coins;
  final int amount, rate, fee, change;
  final Plan? _returning;
  const Plan._(
    this.source,
    this.recipient,
    this.coins,
    this.raw,
    this.txid,
    this.amount,
    this.rate,
    this.fee,
    this.change, [
    this._returning,
  ]);

  static List<Coin> _ordered(List<Coin> available) {
    return available.toList()..sort((a, b) {
      final n = b.sats.compareTo(a.sats);
      if (n != 0) return n;
      final m = a.txid.compareTo(b.txid);
      return m == 0 ? a.vout.compareTo(b.vout) : m;
    });
  }

  static int _size(int inputs, int outputBytes) =>
      11 + 69 * inputs + 9 + outputBytes;

  // A sweep has no change output. Consider every prefix of the exact input
  // ordering used by make(), as extra inputs can cost more than their value.
  static Plan maximum(
    String source,
    List<Coin> available,
    String to,
    int rate,
  ) {
    final dest = BitcoinAddress.parse(to);
    if (dest == null || rate < 1 || rate > 1000)
      throw const FormatException('Check the address and fee.');
    int best = 0, total = 0, n = 0;
    for (final c in _ordered(available).take(64)) {
      total += c.sats;
      final fee = _size(++n, dest.scriptHex.length ~/ 2) * rate;
      if (fee > 100000) break;
      final net = total - fee;
      if (net >= 546 && net >= fee && net > best) best = net;
    }
    if (best == 0)
      throw const FormatException(
        'No spendable amount at the current network fee.',
      );
    final result = make(source, available, to, best, rate);
    _require(result.change == 0);
    return result;
  }

  static Plan make(
    String source,
    List<Coin> available,
    String to,
    int amount,
    int rate,
  ) {
    final owner = BitcoinAddress.parse(source), dest = BitcoinAddress.parse(to);
    if (owner == null ||
        owner.text != source ||
        !source.startsWith('bc1q') ||
        source.length != 42 ||
        dest == null ||
        owner == dest ||
        dest.text == BitcoinAddress.publicExample)
      throw const FormatException(
        'Use a different valid Bitcoin mainnet address.',
      );
    if (amount < 546 || amount > 2100000000000000)
      throw const FormatException('Enter at least 0.00000546 BTC.');
    if (rate < 1 || rate > 1000)
      throw const FormatException('Check the fee rate.');
    final sorted = _ordered(available);
    final inputs = <Coin>[];
    final ids = <String>{};
    final out = _bytes(dest.scriptHex), back = _bytes(owner.scriptHex);
    int total = 0;
    for (final c in sorted) {
      _require(
        c.script == owner.scriptHex &&
            RegExp('^[a-f0-9]{64}\$').hasMatch(c.txid) &&
            c.txid != '0' * 64 &&
            c.vout >= 0 &&
            c.vout < 112000 &&
            c.sats > 0 &&
            ids.add('${c.txid}:${c.vout}'),
      );
      if (inputs.length >= 64) break;
      inputs.add(c);
      total += c.sats;
      _require(total <= 2100000000000000);
      // Upper bound for low-S P2WPKH witnesses, including marker and flag.
      final size = _size(inputs.length, out.length);
      if (total < amount + size * rate) continue;
      final remainder = total - amount - (size + 31) * rate;
      final change = remainder >= 330 ? remainder : 0;
      final fee = total - amount - change;
      if (fee > amount || fee > 100000)
        throw const FormatException('Network fee too high. Try again later.');
      final bytes = Uint8List.fromList([
        2,
        0,
        0,
        0,
        inputs.length,
        for (final c in inputs) ...[..._point(c), 0, 255, 255, 255, 255],
        change > 0 ? 2 : 1,
        ..._little(amount, 8),
        out.length,
        ...out,
        if (change > 0) ...[..._little(change, 8), back.length, ...back],
        0,
        0,
        0,
        0,
      ]);
      return Plan._(
        source,
        dest.text,
        List.unmodifiable(inputs),
        _hex(bytes),
        _hex(_double(bytes).reversed),
        amount,
        rate,
        fee,
        change,
      );
    }
    throw const FormatException(
      'The amount and fee exceed your available balance.',
    );
  }

  // For a missing payment only. Outbox.returnPlan must first verify the
  // journal against current history. Repeat the original construction here
  // and in the signing worker so a return cannot add or drop any input.
  static Plan returnToSelf(Plan original, int marketRate) {
    _require(
      original._returning == null && marketRate >= 1 && marketRate <= 1000,
    );
    final payment = make(
      original.source,
      original.coins,
      original.recipient,
      original.amount,
      original.rate,
    );
    _require(
      payment.txid == original.txid && payment.binding == original.binding,
    );
    final back = _bytes(BitcoinAddress.parse(payment.source)!.scriptHex);
    final size = _size(payment.coins.length, back.length);
    // Include the original's actual fee (including any dust remainder)
    // plus at least one sat/vB of the new transaction. Even a lower market
    // quote cannot reduce the rate or the absolute fee.
    final rate = max(
      marketRate,
      max(payment.rate + 1, (payment.fee + size - 1) ~/ size + 1),
    );
    final fee = size * rate;
    final amount = payment.amount + payment.fee + payment.change - fee;
    if (rate > 1000 ||
        fee > 100000 ||
        fee > payment.amount ||
        fee > amount ||
        amount < 546) {
      throw const FormatException(
        'A higher Bitcoin fee would exceed the return limit.',
      );
    }
    // Copy the verified version and entire fixed P2WPKH input section.
    // Replace all outputs with just the wallet's own script at index 0.
    final bytes = Uint8List.fromList([
      ..._bytes(payment.raw).take(5 + 41 * payment.coins.length),
      1,
      ..._little(amount, 8),
      back.length,
      ...back,
      0,
      0,
      0,
      0,
    ]);
    final id = _hex(_double(bytes).reversed);
    _require(id != payment.txid);
    return Plan._(
      payment.source,
      payment.source,
      payment.coins,
      _hex(bytes),
      id,
      amount,
      rate,
      fee,
      0,
      payment,
    );
  }

  String get binding => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            source,
            recipient,
            raw,
            amount,
            rate,
            fee,
            change,
            if (_returning != null)
              ['bitcoin-return-v1', _returning.txid, _returning.binding],
            for (final c in coins) [c.txid, c.vout, c.sats, c.script],
          ]),
        ),
      )
      .toString();
}

/// Consumes [entropy] before the signing worker starts.
Future<String> signPayment(
  Uint8List entropy,
  Plan plan,
  String expected,
) async => _signPacket(_takeEntropy(entropy), plan, expected);

/// Consumes [entropy]. Requires separate approval of the exact return plan.
Future<String> signBitcoinReturn(
  Uint8List entropy,
  Plan plan,
  String expected,
) async => _signPacket(_takeEntropy(entropy), plan, expected, returning: true);

Future<String> _signPacket(
  TransferableTypedData packet,
  Plan plan,
  String expected, {
  bool returning = false,
}) => Isolate.run(() {
  final keys = <BigInt>[];
  final words = _receiveIndices(packet);
  try {
    final owner = _paperRows(words, keys);
    final original = plan._returning;
    final Plan rebuilt;
    if (returning) {
      _require(
        original != null &&
            original.source == owner &&
            plan.source == owner &&
            plan.recipient == owner &&
            plan.change == 0,
      );
      rebuilt = Plan.returnToSelf(original!, plan.rate);
    } else {
      _require(original == null);
      rebuilt = Plan.make(
        owner,
        plan.coins,
        plan.recipient,
        plan.amount,
        plan.rate,
      );
    }
    _require(
      rebuilt.binding == expected &&
          plan.binding == expected &&
          plan.txid == rebuilt.txid,
    );
    final raw = _bytes(rebuilt.raw);
    final b = BytesBuilder()
      ..add(raw.take(4).toList())
      ..add([0, 1])
      ..add(raw.sublist(4, raw.length - 4));
    for (final coin in rebuilt.coins) {
      final w = _witness(rebuilt.coins, coin, keys.single, raw);
      b.add(w);
      w.fillRange(0, w.length, 0);
    }
    b.add([0, 0, 0, 0]);
    final wire = b.takeBytes();
    _require(
      rebuilt.fee >= ((raw.length * 3 + wire.length + 3) ~/ 4) * rebuilt.rate,
    );
    return _hex(wire);
  } finally {
    words.fillRange(0, words.length, 0);
    keys.fillRange(0, keys.length, BigInt.zero);
  }
});
