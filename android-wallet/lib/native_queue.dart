part of 'native_session.dart';

// The exact stored record participates in compare-and-swap. Old bare IDs
// and ID:cap[:gasCap] records remain readable until a verified receipt.
final class _Hold {
  _Hold._(this.info, this.record);
  NativeReservation info;
  String record;
  Asset get asset => info.asset;
  String get id => info.id;
  (Asset, String) get key => (asset, id);
  bool get legacy => info.amount == null;
  NativeStatus status = NativeStatus.unknown;
  bool unavailable = false;
  HoldRelease? release;
  Future<NativeStatus?>? lookup, manual;

  factory _Hold(Asset asset, String record, {String? to, int? tag}) {
    if (record.isEmpty || record.length > 900) throw const FormatException();
    final split = record.split('~');
    if (split.length > 2) throw const FormatException();
    final parts = split.first.split(':');
    final id = parts.first;
    final pattern = switch (asset) {
      Asset.eth || Asset.usdt || Asset.bnb => r'^0x[0-9a-f]{64}$',
      Asset.sol => r'^[1-9A-HJ-NP-Za-km-z]{64,88}$',
      Asset.xrp => r'^[0-9A-F]{64}$',
      Asset.btc => throw const FormatException(),
    };
    if (!RegExp(pattern).hasMatch(id)) throw const FormatException();
    BigInt units(String raw, {bool positive = false}) {
      if (!RegExp(r'^(?:0|[1-9][0-9]{0,77})$').hasMatch(raw))
        throw const FormatException();
      final value = BigInt.parse(raw);
      if (value.bitLength > (asset.evm ? 256 : 63) ||
          positive && value == BigInt.zero)
        throw const FormatException();
      return value;
    }

    int? height, ledger;
    String? hash, replacement;
    BigInt? price;
    if (split.length == 2) {
      if (parts.length != 7 && parts.length != 15)
        throw const FormatException();
      final meta = split.last.split(':');
      if (asset == Asset.sol && meta.length == 3 && meta.first == 'S') {
        final h = units(meta[1], positive: true);
        if (!RegExp(r'^[1-9A-HJ-NP-Za-km-z]{32,44}$').hasMatch(meta[2]))
          throw const FormatException();
        height = h.toInt();
        hash = meta[2];
      } else if (asset == Asset.xrp && meta.length == 2 && meta.first == 'X') {
        final n = units(meta[1], positive: true);
        if (n.bitLength > 32) throw const FormatException();
        ledger = n.toInt();
      } else if (asset.evm && meta.length == 3 && meta.first == 'R') {
        if (!RegExp(pattern).hasMatch(meta[1]) || meta[1] == id)
          throw const FormatException();
        price = units(meta[2], positive: true);
        if (price >
            BigInt.from(asset == Asset.bnb ? 10000000000 : 300000000000))
          throw const FormatException();
        replacement = meta[1];
      } else {
        throw const FormatException();
      }
    }

    if (parts.length == 15) {
      final trust = parts[7] == 'L';
      if ((parts[7] != 'T' && !trust) ||
          asset == Asset.usdt ||
          (trust &&
              (asset != Asset.xrp ||
                  parts[1] != '-' ||
                  parts[13] != '-' ||
                  parts[12] != parts[8])))
        throw const FormatException();
      final code = ascii.decode(base64Decode(parts[9]));
      final w = WatchedToken.parse(
        network: asset,
        address: parts[8],
        symbol: parts[10],
        currency: code,
      );
      if (w.address != parts[8] ||
          w.symbol != parts[10] ||
          code != w.currency ||
          base64Encode(ascii.encode(code)) != parts[9] ||
          nativeDestination(asset, parts[12]) != parts[12])
        throw const FormatException();
      final decimals = units(parts[11]);
      if (decimals > BigInt.from(255)) throw const FormatException();
      final t = TokenSpec(
        network: asset,
        address: w.address,
        symbol: w.symbol,
        currency: code,
        decimals: decimals.toInt(),
      );
      BigInt raw(String field) {
        if (!RegExp(r'^(0|[1-9][0-9]{0,191})$').hasMatch(field))
          throw const FormatException();
        final n = BigInt.parse(field);
        if (asset != Asset.xrp && n.bitLength > (asset.evm ? 256 : 64))
          throw const FormatException();
        return n;
      }

      final amount = raw(parts[4]);
      if (t.parseAmount(t.format(amount, unit: false)) != amount)
        throw const FormatException();
      final cap = trust ? null : raw(parts[1]);
      final gas = units(parts[2]),
          fee = units(parts[5], positive: true),
          stamp = units(parts[6], positive: true),
          rent = units(parts[14]);
      final n = parts[3] == '-'
          ? null
          : units(parts[3], positive: asset == Asset.xrp);
      final destTag = parts[13] == '-' ? null : units(parts[13]);
      if (stamp.bitLength > 32 ||
          (asset == Asset.sol) != (n == null) ||
          n != null && n.bitLength > (asset == Asset.xrp ? 32 : 63) ||
          destTag != null && (asset != Asset.xrp || destTag.bitLength > 32) ||
          (asset != Asset.sol && !trust && rent != BigInt.zero) ||
          asset == Asset.sol && (gas + fee + rent).bitLength > 63)
        throw const FormatException();
      return _Hold._(
        NativeReservation(
          asset: asset,
          id: id,
          cap: cap,
          gasCap: gas,
          nonce: n?.toInt(),
          amount: amount,
          fee: fee,
          time: stamp.toInt(),
          to: parts[12],
          tag: destTag?.toInt(),
          token: t,
          rent: rent,
          trustSet: trust,
          lastLedger: ledger,
          lastValidHeight: height,
          blockhash: hash,
          replacementId: replacement,
          replacementPrice: price,
        ),
        record,
      );
    }
    final token = asset == Asset.usdt;
    final modern = parts.length == 7;
    if (!modern && parts.length != 1 && parts.length != (token ? 3 : 2))
      throw const FormatException();
    final cap = parts.length > 1 ? units(parts[1]) : null;
    final gas = token && parts.length > 1 ? units(parts[2]) : null;
    int? nonce;
    BigInt? amount, fee;
    int time = 0;
    if (modern) {
      if (!token && parts[2] != '-') throw const FormatException();
      if (asset == Asset.sol) {
        if (parts[3] != '-') throw const FormatException();
      } else {
        final n = units(parts[3], positive: asset == Asset.xrp);
        if (n.bitLength > (asset == Asset.xrp ? 32 : 63))
          throw const FormatException();
        nonce = n.toInt();
      }
      amount = units(parts[4], positive: true);
      fee = units(parts[5], positive: true);
      final stamp = units(parts[6], positive: true);
      if (stamp.bitLength > 32 ||
          asset == Asset.sol && (cap! + amount + fee).bitLength > 63) {
        throw const FormatException();
      }
      time = stamp.toInt();
    }
    return _Hold._(
      NativeReservation(
        asset: asset,
        id: id,
        cap: cap,
        gasCap: gas,
        nonce: nonce,
        amount: amount,
        fee: fee,
        time: time,
        to: to,
        tag: tag,
        lastLedger: ledger,
        lastValidHeight: height,
        blockhash: hash,
        replacementId: replacement,
        replacementPrice: price,
      ),
      record,
    );
  }
}
