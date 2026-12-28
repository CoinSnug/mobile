import 'dart:convert';

import 'package:coinsnug_btc/asset_rows.dart';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:flutter_test/flutter_test.dart';

const btc = Asset.btc,
    eth = Asset.eth,
    sol = Asset.sol,
    bnb = Asset.bnb,
    xrp = Asset.xrp,
    usdt = Asset.usdt;
const original = [btc, eth, sol, bnb, xrp, usdt];

FiatRates quotes({String? ethereum = '20', String? solana = '500'}) =>
    FiatRates.decode(
      jsonEncode({
        'data': {
          'currency': 'BTC',
          'rates': {
            'USD': '50000',
            'AUD': '75000',
            'EUR': '40000',
            if (ethereum != null) 'ETH': ethereum,
            if (solana != null) 'SOL': solana,
            'BNB': '100',
            'XRP': '25000',
            'USDT': '50000',
          },
        },
      }),
    );

void main() {
  final rates = quotes();
  const usd = FiatCurrency.usd;
  test(
    'The empty dashboard keeps the original order while loading and at zero',
    () {
      expect(defaultDashboardOrder, original);
      expect(dashboardAssetOrder({}, null, usd), original);
      expect(
        dashboardAssetOrder(
          {for (final a in original) a: BigInt.zero},
          rates,
          usd,
        ),
        original,
      );
    },
  );

  test('All six sort by holding value in every display currency', () {
    final balances = {
      btc: btc.parseAmount('0.02'),
      eth: eth.parseAmount('2'),
      sol: sol.parseAmount('12.5'),
      bnb: bnb.scale,
      xrp: xrp.parseAmount('100'),
      usdt: usdt.parseAmount('750'),
    };
    for (final currency in FiatCurrency.values) {
      expect(dashboardAssetOrder(balances, rates, currency), [
        eth,
        sol,
        btc,
        usdt,
        bnb,
        xrp,
      ]);
    }
  });

  test('Equal values follow the default regardless of arrival order', () {
    final balances = Map<Asset, BigInt>.unmodifiable({
      usdt: usdt.parseAmount('1000'),
      xrp: xrp.parseAmount('500'),
      bnb: bnb.parseAmount('2'),
      sol: sol.parseAmount('10'),
      eth: eth.parseAmount('0.4'),
      btc: btc.parseAmount('0.02'),
    });
    expect(dashboardAssetOrder(balances, rates, usd), original);
    expect(balances.keys, original.reversed);
  });

  test(
    'A difference of one base unit survives display and double rounding',
    () {
      expect(
        dashboardAssetOrder(
          {eth: BigInt.one, bnb: BigInt.from(10), usdt: BigInt.one},
          rates,
          usd,
        ),
        [usdt, bnb, eth, btc, sol, xrp],
      );
      expect(
        dashboardAssetOrder(
          {eth: eth.scale, bnb: bnb.scale * BigInt.from(5) + BigInt.one},
          rates,
          usd,
        ),
        [bnb, eth, btc, sol, xrp, usdt],
      );
    },
  );

  test(
    'Missing prices still put funded rows ahead of unavailable and zero',
    () {
      final balances = {
        sol: sol.scale,
        usdt: usdt.scale,
        eth: eth.scale,
        xrp: null,
        btc: BigInt.zero,
      };
      expect(
        dashboardAssetOrder(
          balances,
          quotes(ethereum: null, solana: null),
          usd,
        ),
        [usdt, eth, sol, btc, bnb, xrp],
      );
      expect(dashboardAssetOrder(balances, null, usd), [
        eth,
        sol,
        usdt,
        btc,
        bnb,
        xrp,
      ]);
    },
  );

  test(
    'Updated prices can flip the leaders and zero restores default priority',
    () {
      final balances = {
        btc: btc.parseAmount('0.02'),
        eth: eth.scale,
        usdt: usdt.scale,
      };
      expect(dashboardAssetOrder(balances, rates, usd), [
        eth,
        btc,
        usdt,
        sol,
        bnb,
        xrp,
      ]);
      expect(dashboardAssetOrder(balances, quotes(ethereum: '100'), usd), [
        btc,
        eth,
        usdt,
        sol,
        bnb,
        xrp,
      ]);
      balances[eth] = BigInt.zero;
      expect(dashboardAssetOrder(balances, rates, usd), [
        btc,
        usdt,
        eth,
        sol,
        bnb,
        xrp,
      ]);
      balances[usdt] = BigInt.zero;
      expect(dashboardAssetOrder(balances, rates, usd), original);
    },
  );

  test(
    'Every funded subset keeps all six rows and the default zero suffix',
    () {
      const byValue = [btc, eth, bnb, sol, xrp, usdt];
      for (int mask = 0; mask < 64; mask++) {
        bool funded(Asset a) => (mask & (1 << a.index)) != 0;
        final balances = {
          for (final a in original) a: funded(a) ? a.scale : BigInt.zero,
        };
        expect(dashboardAssetOrder(balances, rates, usd), [
          ...byValue.where(funded),
          ...original.where((a) => !funded(a)),
        ]);
      }
    },
  );
}
