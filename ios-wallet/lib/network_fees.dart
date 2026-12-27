import 'bitcoin_probe.dart' show ProbeFailure;

/// Confirmation targets for the first inclusion, in Bitcoin blocks.
enum FeeSpeed {
  slow('Slow', 6),
  standard('Standard', 3),
  fast('Fast', 1);

  const FeeSpeed(this.label, this.blocks);
  final String label;
  final int blocks;
}

/// One public Esplora response, converted to distinct whole sat/vB presets.
/// Missing or inverted optional targets remain unavailable.
class NetworkFees {
  const NetworkFees._(
    this.slow,
    this.standard,
    this.fast,
    this.hasAdjustedRates,
  );
  static const _floor = 1, _ceiling = 1000;
  final int standard;
  final int? slow, fast;
  final bool hasAdjustedRates;

  factory NetworkFees.fromJson(Object? data) {
    if (data is! Map) throw ProbeFailure.invalid;
    int? read(FeeSpeed speed) {
      final rate = data[speed.blocks.toString()];
      if (rate is! num || !rate.isFinite || rate <= 0 || rate > _ceiling)
        return null;
      return rate.ceil();
    }

    final base = read(FeeSpeed.standard);
    if (base == null) throw ProbeFailure.invalid;
    var low = read(FeeSpeed.slow);
    var high = read(FeeSpeed.fast);
    if (low != null && low > base) low = null;
    if (high != null && high < base) high = null;
    final tied = low == base || high == base;

    // Keep the three-block estimate unless a tie at a signing bound
    // leaves no room for its neighbour. Move tied targets by the minimum
    // integer step, preserving wider market spreads. Review and Max use
    // these same rates to price the actual inputs and recipient script.
    final standard = base.clamp(
      low == null ? _floor : _floor + 1,
      high == null ? _ceiling : _ceiling - 1,
    );
    if (low != null && low >= standard) low = standard - 1;
    if (high != null && high <= standard) high = standard + 1;
    return NetworkFees._(low, standard, high, tied);
  }

  int? operator [](FeeSpeed speed) => switch (speed) {
    FeeSpeed.slow => slow,
    FeeSpeed.standard => standard,
    FeeSpeed.fast => fast,
  };
}
