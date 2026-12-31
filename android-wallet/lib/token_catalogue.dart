import 'assets.dart';
import 'native_rpc.dart' show WatchedToken;

part 'token_entries.dart';

/// Only an EVM contract ignores letter case. Solana mints, XRPL issuers
/// and three-character currency codes are case sensitive.
String tokenKey(Asset network, String address, String currency) {
  final id = network.evm ? address.toLowerCase() : address;
  final code = currency.length == 40 ? currency.toUpperCase() : currency;
  return [network.name, id, if (code.isNotEmpty) code].join(':');
}

final class TokenListing {
  const TokenListing(
    this.network,
    this.symbol,
    this.name,
    this.address,
    this.icon, {
    this.currency = '',
  });
  final Asset network;
  final String symbol, name, address, icon, currency;
  String get key => tokenKey(network, address, currency);
  String get assetPath => 'assets/tokens/$icon.png';

  // Discovery never supplies the balance, precision or transfer capability.
  // Selection goes through the same parser and network check as manual entry.
  WatchedToken parse() => WatchedToken.parse(
    network: network,
    address: address,
    symbol: symbol,
    currency: currency,
  );
}

final _byKey = {for (final e in tokenDirectory) e.key: e};

TokenListing? findToken(Asset network, String address, String currency) =>
    _byKey[tokenKey(network, address, currency)];

const _networks = {
  Asset.eth: 'eth ethereum erc20 erc-20',
  Asset.sol: 'sol solana spl',
  Asset.bnb: 'bnb bsc binance bnb smart chain bep20 bep-20',
  Asset.xrp: 'xrp xrpl xrp ledger issued currency',
};

// Prepare searchable labels only on first use. A search never sends the
// query or any wallet identifier to a directory service.
final _index = [
  for (final e in tokenDirectory)
    (
      token: e,
      label: '${e.name} ${e.symbol} ${_networks[e.network]} ${e.currency}'
          .toLowerCase(),
    ),
];
final _words = RegExp(r'\s+');
final _identifier = RegExp(
  r'^(?:0[xX][0-9a-fA-F]{40}|[1-9A-HJ-NP-Za-km-z]{25,44})$',
);

List<TokenListing> searchTokens(String query, {Asset? network}) {
  final input = query.trim();
  if (input.isEmpty) {
    if (network == null) return tokenDirectory;
    return tokenDirectory.where((e) => e.network == network).toList();
  }
  final text = input.toLowerCase();
  final terms = [
    for (final word in input.split(_words))
      (
        raw: word,
        lower: word.toLowerCase(),
        identifier: _identifier.hasMatch(word),
      ),
  ];
  final exact = <TokenListing>[];
  final others = <TokenListing>[];
  for (final item in _index) {
    final e = item.token;
    if (network != null && network != e.network) continue;
    final matches = terms.every((q) {
      final addressPart = e.network.evm ? q.lower : q.raw;
      if (q.identifier) return e.address == addressPart;
      return item.label.contains(q.lower) ||
          (addressPart.length >= 4 && e.address.contains(addressPart));
    });
    if (!matches) continue;
    final ticker = e.symbol.toLowerCase();
    if (terms.any((q) => q.lower == ticker) || e.name.toLowerCase() == text) {
      exact.add(e);
    } else {
      others.add(e);
    }
  }
  return exact..addAll(others);
}
