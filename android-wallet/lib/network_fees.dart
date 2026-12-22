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

/// One public Esplora response. All rates are integer sat/vB, rounded up
/// using the same rule as the original three-block estimate. Allow ties.
/// An unusable optional estimate must never become a different speed.
class NetworkFees {
  const NetworkFees._(this.slow, this.standard, this.fast);
  final int standard;
  final int? slow, fast;

  factory NetworkFees.fromJson(Object? data) {
    if (data is! Map) throw ProbeFailure.invalid;
    int? read(FeeSpeed speed) {
      final rate = data[speed.blocks.toString()];
      if (rate is! num || !rate.isFinite || rate <= 0 || rate > 1000)
        return null;
      return rate.ceil();
    }

    final base = read(FeeSpeed.standard);
    if (base == null) throw ProbeFailure.invalid;
    final low = read(FeeSpeed.slow);
    final high = read(FeeSpeed.fast);
    return NetworkFees._(
      low != null && low <= base ? low : null,
      base,
      high != null && high >= base ? high : null,
    );
  }

  int? operator [](FeeSpeed speed) => switch (speed) {
    FeeSpeed.slow => slow,
    FeeSpeed.standard => standard,
    FeeSpeed.fast => fast,
  };
}
