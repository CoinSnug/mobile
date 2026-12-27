import 'fiat.dart';
import 'portfolio_prices.dart';
import 'token_holdings.dart';
import 'token_ledger.dart';
import 'token_prices.dart';
import 'token_session.dart';

/// The live total includes every reliably priced holding. Keep a comparable
/// subset for the line when a priced token has no usable history at all.
/// Within a series, a missing observation breaks the line for that date.
final class TokenPortfolio {
  TokenPortfolio._(
    this.now,
    this.chartNow,
    this.dailyUsd,
    this.included,
    this.unavailable,
    this.withoutHistory,
  );

  final FiatAmount now, chartNow;
  final Map<int, FiatAmount> dailyUsd;
  final int included, unavailable, withoutHistory;

  factory TokenPortfolio.read({
    required TokenSession watch,
    required TokenLedger ledger,
    required TokenPriceFeed? prices,
    required FiatRates? rates,
    required FiatCurrency currency,
    required int today,
    required int days,
    required Map<String, Map<int, BigInt>> closes,
    bool liveOnly = false,
  }) {
    final daily = {
      if (!liveOnly)
        for (var d = today - days; d < today; d++) d: FiatAmount.zero,
    };
    var current = FiatAmount.zero, comparable = FiatAmount.zero;
    int included = 0, unavailable = 0, withoutHistory = 0;
    for (final token in watch.tokens) {
      final spec = watch.spec(token);
      final observed = watch.observedUnits(token);
      final balance = watch.reading(token);
      if (spec == null || observed == null || balance == null) {
        unavailable++;
        continue;
      }
      final value = balance.amount == '0'
          ? FiatAmount.zero
          : prices?.quote(token)?.amount(balance, rates, currency);
      if (value == null) {
        // Omitting a holding from both endpoints avoids an apparent loss
        // on the day a market goes offline. The UI labels the subtotal.
        unavailable++;
        continue;
      }
      current += value;
      if (value.n != BigInt.zero) included++;
      // Do not walk every day of every ledger on intermediate RPC replies.
      if (liveOnly) continue;
      final units = tokenHoldings(
        token: spec,
        observed: observed,
        ledger: ledger,
        today: today,
        days: days,
      );
      final table = closes[token.id];
      final scale = BigInt.from(10).pow(spec.decimals) * ClosingPrices.scale;
      final series = <int, FiatAmount>{};
      var held = false, priced = false;
      for (final entry in units.entries) {
        if (entry.value == BigInt.zero) {
          series[entry.key] = FiatAmount.zero;
          continue;
        }
        held = true;
        final price = table?[entry.key];
        if (price == null || price <= BigInt.zero) continue;
        series[entry.key] = FiatAmount(entry.value * price, scale);
        priced = true;
      }
      if (units.isEmpty || (held && !priced)) {
        withoutHistory++;
        continue;
      }
      comparable += value;
      daily.removeWhere((day, _) => !series.containsKey(day));
      for (final day in daily.keys) {
        daily[day] = daily[day]! + series[day]!;
      }
    }
    return TokenPortfolio._(
      current,
      comparable,
      daily,
      included,
      unavailable,
      withoutHistory,
    );
  }
}
