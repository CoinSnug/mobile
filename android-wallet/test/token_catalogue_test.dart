import 'dart:io';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/token_catalogue.dart';
import 'package:flutter_test/flutter_test.dart';

// Flutter asset keys use forward slashes even when Directory returns Windows paths.
String _assetKey(String path) => path.replaceAll(r'\', '/');

void main() {
  test('Every listing parses, round trips and resolves to its own emblem', () {
    expect(_assetKey(r'assets/tokens\cg6319.png'), 'assets/tokens/cg6319.png');
    final ids = <String>{};
    final paths = <String>{};
    final networks = <Asset>{};
    for (final entry in tokenDirectory) {
      final token = entry.parse();
      expect(ids.add(token.id), isTrue, reason: token.id);
      expect(
        findToken(token.network, token.address, token.currency),
        same(entry),
      );
      expect(token.symbol, entry.symbol);
      expect(
        entry.assetPath,
        matches(r'^assets/tokens/(?:cg|xrpl)[0-9]+\.png$'),
      );
      paths.add(entry.assetPath);
      networks.add(token.network);
    }
    expect(networks, {Asset.eth, Asset.sol, Asset.bnb, Asset.xrp});
    expect(ids.length, greaterThan(1000));
    expect(
      Directory('assets/tokens')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.png'))
          .map((f) => _assetKey(f.path))
          .toSet(),
      paths,
    );
  });

  test('A checksummed contract matches only on its own network', () {
    const address = '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48';
    final usdc = findToken(Asset.eth, address, '')!;
    expect(usdc.symbol, 'USDC');
    expect(findToken(Asset.bnb, address, ''), isNull);
    expect(findToken(Asset.eth, usdtContract, ''), isNull);
    expect(searchTokens(address), [usdc]);
    expect(searchTokens('  usdC   eRc-20 ').first, same(usdc));
    expect(
      searchTokens('usd coin', network: Asset.sol).first.network,
      Asset.sol,
    );
    expect(searchTokens('CAKE bsc').first.network, Asset.bnb);
  });

  test('Search keeps versions distinct and ranks exact symbols first', () {
    final entries = searchTokens('usdc');
    final matches = entries.takeWhile((e) => e.symbol == 'USDC');
    expect(matches.map((e) => e.network).toSet(), {
      Asset.eth,
      Asset.bnb,
      Asset.sol,
      Asset.xrp,
    });
    expect(matches.map((e) => e.key).toSet().length, matches.length);
    expect(searchTokens('    '), same(tokenDirectory));
    expect(searchTokens('jUpItEr', network: Asset.sol).first.symbol, 'JUP');
    expect(searchTokens('Ripple USD XRPL').first.symbol, 'RLUSD');
    expect(searchTokens('zzz no such token'), isEmpty);
    expect(
      searchTokens('', network: Asset.sol).every((e) => e.network == Asset.sol),
      isTrue,
    );
  });

  test('An issuer alone cannot select a currency or its icon', () {
    final usd = tokenDirectory.singleWhere(
      (e) => e.network == Asset.xrp && e.currency == 'USD',
    );
    final eur = findToken(Asset.xrp, usd.address, 'EUR')!;
    expect(eur.assetPath, isNot(usd.assetPath));
    expect(findToken(Asset.xrp, usd.address, 'usd'), isNull);
    expect(findToken(Asset.xrp, usd.address, ''), isNull);
    expect(searchTokens(usd.address), containsAll([eur, usd]));
    expect(searchTokens(usd.address.toLowerCase()), isEmpty);
    final ripple = searchTokens('RLUSD', network: Asset.xrp).first;
    expect(
      findToken(Asset.xrp, ripple.address, ripple.currency.toLowerCase()),
      same(ripple),
    );
    expect(searchTokens(ripple.currency), contains(ripple));
  });

  test('Solana mints preserve letter case in search and recognition', () {
    final e = tokenDirectory.firstWhere((e) => e.network == Asset.sol);
    expect(searchTokens(e.address), [e]);
    final wrong = e.address.replaceFirst('E', 'e');
    expect(wrong, isNot(e.address));
    expect(findToken(Asset.sol, wrong, ''), isNull);
    expect(searchTokens(wrong), isEmpty);
  });
}
