import 'assets.dart';
import 'payment_log.dart' show Payment;

/// Native movements include the fee paid by this address. A token movement
/// records token units only. The network fee is denominated separately.
final class Movement {
  const Movement({
    required this.asset,
    required this.id,
    required this.time,
    required this.height,
    required this.delta,
    required this.fee,
    this.peer,
    this.tag,
    this.nonce,
    this.failed = false,
    this.missing = false,
    this.local = false,
    this.token,
    this.trustSet = false,
    this.saved = false,
  });
  final Asset asset;
  final TokenSpec? token;
  final bool trustSet;
  // A disk snapshot is display evidence only, never a current confirmation.
  final bool saved;
  bool sameFacts(Movement other) =>
      key == other.key &&
      height == other.height &&
      time == other.time &&
      delta == other.delta &&
      fee == other.fee &&
      peer == other.peer &&
      nonce == other.nonce &&
      tag == other.tag &&
      failed == other.failed &&
      missing == other.missing &&
      local == other.local &&
      trustSet == other.trustSet &&
      token?.symbol == other.token?.symbol &&
      token?.decimals == other.token?.decimals;

  final String id;
  final int time, height;
  final int? tag, nonce;
  final BigInt? delta;
  final BigInt fee;
  final String? peer;
  final bool failed, missing, local;
  String get key => '${token?.id ?? asset.symbol}:$id';
  String get symbol => token?.symbol ?? asset.symbol;
  String format(BigInt units, {bool unit = true}) =>
      token?.format(units, unit: unit) ?? asset.format(units, unit: unit);
  // Solana's fee payer may also receive SOL in the transaction. In that
  // case the fee can mask a credit or even make the net change negative.
  // Keep the exact signed balance change for the portfolio and receipt.
  BigInt? get _payment {
    final change = delta;
    if (token != null || change == null || failed || feeOnly) return change;
    if (asset == Asset.sol || asset == Asset.eth || asset == Asset.bnb)
      return change + fee;
    if (asset != Asset.usdt && change < -fee) return change + fee;
    return change;
  }

  bool get outgoing => failed || (_payment?.isNegative ?? true);
  BigInt? get displayAmount => _payment?.abs();
  bool get feeOnly =>
      token == null &&
      fee > BigInt.zero &&
      delta == -fee &&
      asset != Asset.usdt;
  int depth(int tip) =>
      saved || height <= 0 || height > tip || missing ? 0 : tip - height + 1;

  factory Movement.bitcoin(Payment p) => Movement(
    asset: Asset.btc,
    id: p.txid,
    time: p.timestamp ?? 0,
    height: p.height ?? 0,
    delta: BigInt.from(p.delta),
    fee: BigInt.from(p.delta < 0 ? p.fee : 0),
    missing: p.missing,
  );

  // A disappearing index entry is not evidence of settlement. Keep the
  // expanded receipt available for a retry without adding it to the chart.
  Movement unverified() => Movement(
    asset: asset,
    id: id,
    time: time,
    height: 0,
    delta: delta,
    fee: fee,
    peer: peer,
    tag: tag,
    nonce: nonce,
    missing: true,
    local: local,
    token: token,
    trustSet: trustSet,
  );

  Map<String, Object?> snapshot() => {
    'asset': asset.symbol,
    'id': id,
    'time': time,
    'height': height,
    'delta': delta.toString(),
    'fee': fee.toString(),
    'failed': failed,
    if (peer != null) 'peer': peer,
    if (tag != null) 'tag': tag,
    if (nonce != null) 'nonce': nonce,
    if (token != null) ...{
      'contract': token!.address,
      'currency': token!.currency,
      'decimals': token!.decimals,
      'symbol': token!.symbol,
    },
  };

  static Movement decode(
    Asset network,
    Object? data, {
    bool saved = false,
    TokenSpec? token,
  }) {
    if (data is! Map) throw const FormatException();
    final asset = Asset.values.singleWhere(
      (a) => a.symbol == data['asset'],
      orElse: () => throw const FormatException(),
    );
    final id = data['id'], peer = data['peer'], failed = data['failed'];
    final time = data['time'], height = data['height'];
    final tag = data['tag'], nonce = data['nonce'];
    final pattern = switch (network) {
      Asset.eth || Asset.bnb => r'^0x[0-9a-fA-F]{64}$',
      Asset.sol => r'^[1-9A-HJ-NP-Za-km-z]{64,88}$',
      Asset.xrp => r'^[0-9A-F]{64}$',
      _ => throw const FormatException(),
    };
    if (asset.feeAsset != network ||
        id is! String ||
        !RegExp(pattern).hasMatch(id) ||
        peer != null &&
            (peer is! String ||
                !RegExp(r'^[a-zA-Z0-9]{1,128}$').hasMatch(peer)) ||
        failed is! bool ||
        tag != null &&
            (asset != Asset.xrp ||
                tag is! int ||
                tag < 0 ||
                tag > 0xffffffff) ||
        nonce != null &&
            (nonce is! int ||
                nonce < 0 ||
                (!asset.evm &&
                    (asset != Asset.xrp ||
                        nonce == 0 ||
                        nonce > 0xffffffff))) ||
        time is! int ||
        time < 0 ||
        time > 0xffffffff ||
        height is! int ||
        height < 1 ||
        height > 0x1fffffffffffff) {
      throw const FormatException();
    }
    BigInt units(Object? raw, {bool issued = false}) {
      if (raw is! String ||
          !(issued
                  ? RegExp(r'^-?(0|[1-9][0-9]{0,193})$')
                  : RegExp(r'^-?(0|[1-9][0-9]{0,77})$'))
              .hasMatch(raw)) {
        throw const FormatException();
      }
      final value = BigInt.parse(raw);
      if (!issued && value.abs().bitLength > (asset.evm ? 256 : 64))
        throw const FormatException();
      return value;
    }

    final delta = units(data['delta'], issued: token?.network == Asset.xrp),
        fee = units(data['fee']);
    if (fee.isNegative) throw const FormatException();
    return Movement(
      asset: asset,
      token: token,
      saved: saved,
      id: asset.evm ? id.toLowerCase() : id,
      time: time,
      height: height,
      delta: delta,
      fee: fee,
      peer: peer as String?,
      tag: tag as int?,
      nonce: nonce as int?,
      failed: failed,
    );
  }
}
