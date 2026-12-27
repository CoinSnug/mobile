import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'assets.dart';
import 'bitcoin_address.dart';
import 'fiat.dart';
import 'wallet.dart' show nativeDestination;

// Android wallet builds are always non-debuggable. Only the private test
// launchers pair the sandbox with one update channel. The native host enforces
// the same flags and refuses Play bundles and ordinary distribution APKs.
const sandboxBuyEnabled =
    bool.fromEnvironment('COINSNUG_BUY_SANDBOX') &&
    (kDebugMode ||
        (bool.fromEnvironment('COINSNUG_PRIVATE_TEST') &&
            (bool.fromEnvironment('COINSNUG_LOCAL_REVIEW') !=
                bool.fromEnvironment('COINSNUG_DIRECT_APK'))));

// The wallet supports all six assets. Only enable a sandbox route where
// MoonPay documents delivery of that asset on the specified test network.
extension BuyNetwork on Asset {
  String? get testNetwork => switch (this) {
    Asset.btc => 'Bitcoin Testnet3',
    Asset.eth => 'Ethereum Sepolia',
    Asset.sol => 'Solana Devnet',
    Asset.xrp => 'XRP Ledger Testnet',
    Asset.bnb || Asset.usdt => null,
  };

  String? checkedReceive(String? address) {
    if (address == null || address.length > 64) return null;
    if (this == Asset.btc) {
      return address.startsWith('bc1q') &&
              address.length == 42 &&
              BitcoinAddress.parse(address)?.text == address
          ? address
          : null;
    }
    try {
      return nativeDestination(this, address) == address ? address : null;
    } on FormatException {
      return null;
    }
  }
}

final class TestPurchase {
  static const minimum = 30;
  static const maximum = 10000;

  TestPurchase(this.fiat, this.amount, this.asset, this.address) {
    if (amount < minimum || amount > maximum) {
      throw ArgumentError('Enter a whole amount from $minimum to $maximum.');
    }
    if (asset.testNetwork == null || asset.checkedReceive(address) == null) {
      throw ArgumentError('No valid checkout destination.');
    }
    destination = asset == Asset.btc
        ? BitcoinAddress.parse(address)!.sandboxP2wpkh!
        : address;
  }

  final FiatCurrency fiat;
  final int amount;
  final Asset asset;
  final String address;
  late final String destination;
  String get request => jsonEncode({
    'asset': asset.name,
    'fiat': fiat.name,
    'amount': amount,
    'walletAddress': destination,
  });
}

final class SandboxConfig {
  const SandboxConfig(this.host, this.token, this.publishable);

  final String host, token, publishable;

  static const build = SandboxConfig(
    String.fromEnvironment('CS_SANDBOX_HOST'),
    String.fromEnvironment('CS_SANDBOX_TOKEN'),
    String.fromEnvironment('CS_TEST_PUBLISHABLE'),
  );

  static final _worker = RegExp(
    r'^coinsnug-moonpay-sandbox\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.workers\.dev$',
  );

  bool get ready =>
      _worker.hasMatch(host) &&
      RegExp(r'^[0-9a-f]{64}$').hasMatch(token) &&
      RegExp(r'^pk_test_[A-Za-z0-9_-]{1,128}$').hasMatch(publishable);

  // Check the original serialization exactly. Decoding and rebuilding a URL
  // before handing it to the browser would risk changing the signed bytes.
  bool accepts(String url, TestPurchase order) {
    if (!ready || url.length > 1200) return false;
    final prefix =
        'https://buy-sandbox.moonpay.com/?apiKey=$publishable'
        '&currencyCode=${order.asset.name}&baseCurrencyCode=${order.fiat.name}'
        '&baseCurrencyAmount=${order.amount}&walletAddress=${order.destination}'
        '&lockAmount=true&showWalletAddressForm=true&allowedIpAddress=';
    if (!url.startsWith(prefix)) return false;
    final hashes = url.substring(prefix.length).split('&signature=');
    if (hashes.length != 2) return false;
    try {
      return hashes.every((encoded) {
        final raw = base64.decode(Uri.decodeComponent(encoded));
        return raw.length == 32 &&
            Uri.encodeComponent(base64.encode(raw)) == encoded;
      });
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }
}

enum SandboxFailure {
  config,
  access,
  network,
  unavailable,
  response,
  sessionExpired,
  screenBusy,
  interrupted,
  pageLoad,
  bridge,
  presentation,
}

/// One instance per visit. Only the reviewed test destination, asset, fiat
/// and amount are sent. This client has no ledger or vault access.
class SandboxCheckout {
  SandboxCheckout(this.config);
  final SandboxConfig config;
  static const _bridge = MethodChannel('com.coinsnug.bitcoin/moonpay-sandbox');
  HttpClient? _client;
  bool _closed = false;

  void close() {
    _closed = true;
    _client?.close(force: true);
  }

  Future<String> _request(HttpClient client, TestPurchase order) async {
    final request = await client.postUrl(Uri.https(config.host, '/v2/session'));
    if (_closed) throw SandboxFailure.unavailable;
    request.followRedirects = false;
    request.headers
      ..contentType = ContentType.json
      ..set(HttpHeaders.authorizationHeader, 'Bearer ${config.token}')
      ..set(HttpHeaders.acceptHeader, 'application/json')
      ..set(HttpHeaders.cacheControlHeader, 'no-store');
    request.add(utf8.encode(order.request));
    final response = await request.close();
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw SandboxFailure.access;
    }
    if (response.statusCode != 200) throw SandboxFailure.unavailable;
    if (response.headers.contentType?.mimeType != 'application/json' ||
        response.contentLength > 2048) {
      throw SandboxFailure.response;
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      if (bytes.length + chunk.length > 2048) throw SandboxFailure.response;
      bytes.add(chunk);
    }
    return decodeSession(bytes.takeBytes(), order);
  }

  @visibleForTesting
  String decodeSession(List<int> bytes, TestPurchase order) {
    try {
      final body = jsonDecode(utf8.decode(bytes));
      if (body is Map &&
          body.length == 1 &&
          body['url'] is String &&
          config.accepts(body['url'], order)) {
        return body['url'];
      }
    } on FormatException {
      // Avoid retaining a malformed response or signing URL in exceptions.
    }
    throw SandboxFailure.response;
  }

  Future<String> session(TestPurchase order) async {
    if (!sandboxBuyEnabled || !config.ready) throw SandboxFailure.config;
    if (_closed || _client != null) throw SandboxFailure.unavailable;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    _client = client;
    try {
      return await _request(client, order).timeout(const Duration(seconds: 12));
    } on SandboxFailure {
      rethrow;
    } catch (_) {
      throw SandboxFailure.network;
    } finally {
      client.close(force: true);
      _client = null;
    }
  }

  // The only meaning of a successful channel reply is that the customer
  // dismissed the browser. It says nothing about payment or settlement.
  Future<void> present(String url, TestPurchase order) async {
    if (_closed || !sandboxBuyEnabled || !config.accepts(url, order)) {
      throw SandboxFailure.response;
    }
    final Object? result;
    try {
      result = await _bridge.invokeMethod<Object?>('openSandbox', url);
    } on MissingPluginException {
      throw SandboxFailure.bridge;
    } catch (_) {
      // Never echo native exceptions. They can contain a signed link.
      throw SandboxFailure.presentation;
    }
    if (result == 'closed') return;
    throw switch (result) {
      'locked' => SandboxFailure.sessionExpired,
      'busy' => SandboxFailure.screenBusy,
      'link' => SandboxFailure.response,
      'interrupted' => SandboxFailure.interrupted,
      'load' => SandboxFailure.pageLoad,
      _ => SandboxFailure.presentation,
    };
  }
}
