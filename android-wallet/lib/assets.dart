/// The built-in USDT asset is pinned to this Ethereum mainnet contract.
const usdtContract = '0xdAC17F958D2ee523a2206206994597C13D831ec7';

/// ERC-20 transfer(address,uint256), with six-decimal integer USDT units.
/// The signer and the RPC simulation construct the same 68-byte call.
String usdtCall(String to, BigInt amount) {
  if (!RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(to) ||
      to.toLowerCase() == usdtContract.toLowerCase() ||
      BigInt.parse(to.substring(2), radix: 16) <= BigInt.from(0xffff) ||
      amount <= BigInt.zero ||
      amount.bitLength > 256) {
    throw const FormatException();
  }
  final address = to.substring(2).toLowerCase().padLeft(64, '0');
  final units = amount.toRadixString(16).padLeft(64, '0');
  return '0xa9059cbb$address$units';
}

enum Asset {
  btc('Bitcoin', 'Bitcoin', 8),
  eth('Ethereum', 'Ethereum', 18),
  sol('Solana', 'Solana', 9),
  bnb('BNB', 'BNB Smart Chain', 18),
  xrp('XRP', 'XRP Ledger', 6),
  usdt('USDT', 'Ethereum', 6);

  const Asset(this.title, this.network, this.decimals);
  final String title, network;
  final int decimals;
  String get symbol => name.toUpperCase();
  bool get ethereum => this == eth || this == usdt;
  bool get evm => ethereum || this == bnb;
  Asset get feeAsset => this == usdt ? eth : this;
  String get networkLabel => this == usdt ? 'Ethereum (ERC-20)' : network;
  int get chainId => switch (this) {
    eth || usdt => 1,
    bnb => 56,
    _ => throw const FormatException(),
  };
  BigInt get scale => BigInt.from(10).pow(decimals);

  BigInt parseAmount(String input) {
    final value = input.trim().replaceFirst(',', '.');
    if (value.length > 80 ||
        !RegExp(r'^(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$').hasMatch(value)) {
      throw const FormatException();
    }
    final parts = value.split('.');
    final fraction = parts.length == 2 ? parts.last : '';
    if (fraction.length > decimals) throw const FormatException();
    final amount = BigInt.parse(parts[0] + fraction.padRight(decimals, '0'));
    if (amount <= BigInt.zero || amount.bitLength > (evm ? 256 : 63)) {
      throw const FormatException();
    }
    return amount;
  }

  String format(BigInt amount, {bool unit = true, int? places}) {
    if (amount.isNegative) throw const FormatException();
    final whole = amount ~/ scale;
    final digits = (amount % scale).toString().padLeft(decimals, '0');
    final precision = places == null || places > decimals ? decimals : places;
    final shown = digits
        .substring(0, precision)
        .replaceFirst(RegExp(r'0+$'), '');
    final tiny = whole == BigInt.zero && shown.isEmpty && amount > BigInt.zero;
    final number = tiny
        ? '<0.' + '0' * (precision - 1) + '1'
        : whole.toString() + (shown.isEmpty ? '' : '.$shown');
    return unit ? '$number $symbol' : number;
  }
}

/// The fee level is chosen locally. Round upwards in the smallest fee unit.
enum NativeFee {
  standard('Standard', 4, 0),
  boosted('Boosted', 5, 1250),
  priority('Priority', 6, 2500);

  const NativeFee(this.label, this._quarters, this.solTip);
  final String label;
  final int _quarters;
  final int solTip;

  BigInt adjust(BigInt base) {
    if (base <= BigInt.zero) throw const FormatException();
    return (base * BigInt.from(_quarters) + BigInt.from(3)) ~/ BigInt.from(4);
  }
}

/// The maximum is in asset units. The fee is in the network's fee currency.
/// A quote never supplies signing data or authorises a payment.
final class NativeQuote {
  const NativeQuote({
    required this.fee,
    required this.maximum,
    required this.exact,
    required this.level,
    this.reserve,
  });
  final BigInt fee, maximum;
  final BigInt? reserve;
  final bool exact;
  final NativeFee level;
}

final class NativePlan {
  const NativePlan({
    required this.asset,
    required this.from,
    required this.to,
    required this.amount,
    required this.fee,
    this.level = NativeFee.standard,
    this.balanceBefore,
    this.feeBalanceBefore,
    this.nonce,
    this.tag,
    this.lastLedger,
    this.lastValidHeight,
    this.gasPrice,
    this.gasLimit,
    this.blockhash,
    this.token,
    this.tokenProgram,
    this.sources,
    this.rent,
    this.trustSet = false,
  });
  final Asset asset;
  final String from, to;

  /// Amount is in asset units. Fee is in feeAsset units, in wei for USDT.
  final BigInt amount, fee;
  final NativeFee level;
  final BigInt? balanceBefore, feeBalanceBefore;
  final int? gasLimit;
  final int? nonce, tag, lastLedger, lastValidHeight;
  final BigInt? gasPrice;
  final String? blockhash;
  final TokenSpec? token;
  final String? tokenProgram;
  final Map<String, BigInt>? sources;
  final BigInt? rent;
  final bool trustSet;
}

final class NativeWire {
  const NativeWire(this.id, this.payload, {required this.asset});
  final Asset asset;
  final String id, payload;
}

final class NativeError implements Exception {
  const NativeError(this.message);
  final String message;
}

enum NativeStatus { unknown, pending, success, failed, released }

enum HoldRelease { expired, cancelled, nonceUsed }

/// Review-only, bound to the exact reservation object in this unlock.
/// A cancellation cannot take an arbitrary recipient, amount or calldata.
final class CancellationQuote {
  CancellationQuote(this.hold, this.from, this.gasPrice, {required this.seen})
    : _age = Stopwatch()..start();
  final NativeReservation hold;
  final String from;
  final BigInt gasPrice;
  final bool seen;
  final Stopwatch _age;
  bool get expired => _age.elapsed >= const Duration(seconds: 60);
  BigInt get fee => gasPrice * BigInt.from(21000);
  Asset get network => hold.asset.feeAsset;
}

abstract interface class NativeService {
  Future<BigInt> balance(Asset asset, String address);
  Future<NativeQuote> quote(
    Asset asset,
    String from, {
    String? to,
    BigInt? amount,
    NativeFee level = NativeFee.standard,
  });
  Future<NativePlan> prepare(
    Asset asset,
    String from,
    String to,
    BigInt amount, {
    int? tag,
    NativeFee level = NativeFee.standard,
  });
  Future<void> recheck(NativePlan plan);
  Future<void> broadcast(Asset asset, NativeWire wire);
  Future<NativeStatus> status(Asset asset, String id, {String? sender});
  void close();
}

/// One outgoing transaction, tracked by the locally computed transaction ID.
/// Bare IDs and cap-only records from older builds have incomplete metadata.
/// Custom transfers retain the public recipient for exact receipt matching.
final class NativeReservation {
  const NativeReservation({
    required this.asset,
    required this.id,
    required this.cap,
    required this.gasCap,
    required this.nonce,
    required this.amount,
    required this.fee,
    required this.time,
    this.token,
    this.rent,
    this.trustSet = false,
    this.to,
    this.tag,
    this.lastLedger,
    this.lastValidHeight,
    this.blockhash,
    this.replacementId,
    this.replacementPrice,
  });
  final Asset asset;
  final String id;
  final BigInt? cap, gasCap, amount, fee;
  final int? nonce, tag, lastLedger, lastValidHeight;
  final String? blockhash, replacementId;
  final BigInt? replacementPrice;
  final int time;
  final TokenSpec? token;
  final BigInt? rent;
  final bool trustSet;
  final String? to;
}

/// A read-only view of this unlock's durable reservations. The network
/// client must still check live funds and sequence state at each review.
abstract interface class NativeQueueAware {
  void bindPending(List<NativeReservation> Function() read);
}

/// Fixed identity at review. A user label is never a lookup key or the
/// sole identifier on the approval screen. Issued currency amounts use a
/// common scale that covers the full ledger exponent range without doubles.
final class TokenSpec {
  const TokenSpec({
    required this.network,
    required this.address,
    required this.symbol,
    required this.decimals,
    this.currency = '',
  });
  final Asset network;
  final String address, symbol, currency;
  final int decimals;
  String get id =>
      [network.name, address, if (currency.isNotEmpty) currency].join(':');
  String get identifier => switch (network) {
    Asset.sol => 'Mint',
    Asset.xrp => 'Issuer',
    _ => 'Contract',
  };

  void _scale() {
    if (network == Asset.xrp
        ? decimals != 96
        : (network != Asset.eth &&
                  network != Asset.sol &&
                  network != Asset.bnb) ||
              decimals < 0 ||
              decimals > 255)
      throw const FormatException();
  }

  BigInt parseAmount(String input) {
    _scale();
    final text = input.trim().replaceFirst(',', '.');
    if (text.length > 338 ||
        !RegExp(r'^(?:[0-9]+(?:\.[0-9]+)?|\.[0-9]+)$').hasMatch(text))
      throw const FormatException();
    final parts = text.split('.');
    final fraction = parts.length == 2 ? parts.last : '';
    if (fraction.length > decimals) throw const FormatException();
    final value = BigInt.parse(parts.first + fraction.padRight(decimals, '0'));
    if (value <= BigInt.zero) throw const FormatException();
    if (network == Asset.xrp) {
      final digits = value.toString();
      if (digits.length < 16 ||
          digits.length > 192 ||
          digits.replaceFirst(RegExp(r'0+$'), '').length > 16)
        throw const FormatException();
    } else if (value.bitLength > (network.evm ? 256 : 64)) {
      throw const FormatException();
    }
    return value;
  }

  String format(BigInt amount, {bool unit = true}) {
    _scale();
    final digits = amount.abs().toString().padLeft(decimals + 1, '0');
    final split = digits.length - decimals;
    final fraction = digits.substring(split).replaceFirst(RegExp(r'0+$'), '');
    final value =
        digits.substring(0, split) + (fraction.isEmpty ? '' : '.$fraction');
    return '${amount.isNegative ? '-' : ''}$value${unit ? ' $symbol' : ''}';
  }
}

String tokenCall(String contract, String to, BigInt amount) {
  if (!RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(contract) ||
      BigInt.parse(contract.substring(2), radix: 16) <= BigInt.from(0xffff) ||
      contract.toLowerCase() == to.toLowerCase() ||
      !RegExp(r'^0x[0-9a-fA-F]{40}$').hasMatch(to) ||
      BigInt.parse(to.substring(2), radix: 16) <= BigInt.from(0xffff) ||
      amount <= BigInt.zero ||
      amount.bitLength > 256)
    throw const FormatException();
  return '0xa9059cbb${to.substring(2).toLowerCase().padLeft(64, '0')}${amount.toRadixString(16).padLeft(64, '0')}';
}

abstract interface class TokenPayments {
  Future<NativePlan> prepareToken(
    TokenSpec token,
    String from,
    String to,
    BigInt amount, {
    int? tag,
    NativeFee level = NativeFee.standard,
  });
  Future<NativePlan> prepareTrust(
    TokenSpec token,
    String from,
    BigInt limit, {
    NativeFee level = NativeFee.standard,
  });
  Future<NativeStatus> tokenStatus(NativeReservation hold, String from);
}
