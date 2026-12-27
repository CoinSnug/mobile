import 'package:crypto/crypto.dart';

/// A checksum-checked, public mainnet address for read-only lookups.
/// Matching the output script establishes its destination, not ownership.
final class BitcoinAddress {
  // First published BIP 84 receiving address. Never display this as a deposit.
  static const publicExample = 'bc1qcr8te4kr609gcawutmrza0j4xv80jy8z306fyu';

  final String text;
  final String scriptHex;

  const BitcoinAddress._(this.text, this.scriptHex);

  /// Only surrounding ASCII spaces are ignored. Never extract a substring
  /// from a payment request, an arbitrary URL, or a multi-line clipboard.
  static BitcoinAddress? parse(String raw) {
    if (raw.length > 128 || raw.codeUnits.any((c) => c < 0x20 || c > 0x7e)) {
      return null;
    }
    final value = raw.trim();
    if (value.startsWith('1') || value.startsWith('3')) {
      return _base58(value);
    }
    final lower = value.toLowerCase();
    if (!lower.startsWith('bc1') ||
        (value != lower && value != value.toUpperCase())) {
      return null;
    }
    return _witness(lower);
  }

  static const _alphabet =
      '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

  static BitcoinAddress? _base58(String value) {
    if (value.length < 26 || value.length > 35) return null;

    // The only supported Base58Check payload is a one-byte version followed
    // by a 20-byte hash and a four-byte double-SHA256 checksum.
    final bytes = List<int>.filled(25, 0);
    for (var i = 0; i < value.length; i++) {
      var carry = _alphabet.indexOf(value[i]);
      if (carry == -1) return null;
      for (var j = bytes.length - 1; j >= 0; j--) {
        carry += 58 * bytes[j];
        bytes[j] = carry & 255;
        carry >>= 8;
      }
      if (carry != 0) return null;
    }
    final zeros = bytes.takeWhile((b) => b == 0).length;
    final ones = value.codeUnits.takeWhile((c) => c == 0x31).length;
    if (ones != zeros || (bytes.first != 0 && bytes.first != 5)) return null;

    final checksum = sha256.convert(sha256.convert(bytes.sublist(0, 21)).bytes);
    for (var i = 0; i < 4; i++) {
      if (bytes[21 + i] != checksum.bytes[i]) return null;
    }
    final hash = _hex(bytes.sublist(1, 21));
    return BitcoinAddress._(
      value,
      bytes.first == 0 ? '76a914${hash}88ac' : 'a914${hash}87',
    );
  }

  static const _bech32 = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l';
  static const _generators = [
    0x3b6a57b2,
    0x26508e6d,
    0x1ea119fa,
    0x3d4233dd,
    0x2a1462b3,
  ];

  /// Public-only BIP 173 encoding of this wallet's existing v0 key hash.
  /// Never accept a test address in the mainnet parser or send flow.
  String? get sandboxP2wpkh {
    if (!text.startsWith('bc1q') || text.length != 42) return null;
    final data = text.substring(3, 36);
    final check =
        _polymod([
          for (var i = 0; i < data.length; i++) _bech32.indexOf(data[i]),
          0,
          0,
          0,
          0,
          0,
          0,
        ], testnet: true) ^
        1;
    final sum = StringBuffer();
    for (var shift = 25; shift >= 0; shift -= 5) {
      sum.write(_bech32[(check >> shift) & 31]);
    }
    return 'tb1$data$sum';
  }

  // BIP 173 and BIP 350. Expanded human-readable prefix ("bc" or "tb").
  static int _polymod(List<int> symbols, {bool testnet = false}) {
    var state = 1;
    final prefix = testnet ? const [3, 3, 0, 20, 2] : const [3, 3, 0, 2, 3];
    for (final symbol in [...prefix, ...symbols]) {
      final top = state >> 25;
      state = ((state & 0x1ffffff) << 5) ^ symbol;
      for (var i = 0; i < 5; i++) {
        if ((top & (1 << i)) != 0) state ^= _generators[i];
      }
    }
    return state;
  }

  static BitcoinAddress? _witness(String value) {
    // Only v0 P2WPKH/P2WSH and v1 P2TR are supported in this preview.
    if (value.length != 42 && value.length != 62) return null;
    final symbols = <int>[];
    for (var i = 3; i < value.length; i++) {
      final symbol = _bech32.indexOf(value[i]);
      if (symbol < 0) return null;
      symbols.add(symbol);
    }
    final version = symbols.first;
    if (version > 1 || (version == 1 && value.length != 62)) return null;
    if (_polymod(symbols) != (version == 0 ? 1 : 0x2bc830a3)) return null;

    final program = <int>[];
    var bits = 0;
    var rest = 0;
    for (var i = 1; i < symbols.length - 6; i++) {
      rest = (rest << 5) | symbols[i];
      bits += 5;
      if (bits >= 8) {
        bits -= 8;
        program.add(rest >> bits);
        rest &= (1 << bits) - 1;
      }
    }
    if (bits >= 5 || rest != 0) return null;
    final opcode = version == 0 ? 0 : 0x51;
    return BitcoinAddress._(value, _hex([opcode, program.length, ...program]));
  }

  static String _hex(List<int> bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  @override
  bool operator ==(Object other) =>
      other is BitcoinAddress && other.text == text;

  @override
  int get hashCode => text.hashCode;
}
