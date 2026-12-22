import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'service_limits.dart';

enum ProbeFailure { offline, disagreement, invalid, limited, timeout }

/// Two explorers reported the same public block. This is a connectivity
/// diagnostic only. No chain validity, freshness or balance is established.
class BlockMatch {
  final int height;
  final String hash;
  const BlockMatch(this.height, this.hash);
}

class BitcoinProbe {
  static const _hosts = ['blockstream.info', 'mempool.space'];
  static const _genesis =
      '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';
  static final _height = RegExp(r'^[1-9][0-9]{5,6}$');
  static final _hash = RegExp(r'^00000000[0-9a-f]{56}$');

  bool _closed = false;
  HttpClient? _active;
  Future<BlockMatch>? _inFlight;
  Completer<BlockMatch>? _cancel;

  // No client, timer or traffic until the user requests a check.
  Future<BlockMatch> check() {
    if (_closed) return Future.error(ProbeFailure.offline);
    return _inFlight ??= _run().whenComplete(() => _inFlight = null);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _cancel?.completeError(ProbeFailure.offline);
  }

  Future<BlockMatch> _run() async {
    try {
      if (ServiceLimits.remaining(ServiceGroup.bitcoin) > Duration.zero) {
        throw ProbeFailure.limited;
      }
      final client = _active = HttpClient();
      client
        ..connectionTimeout = const Duration(seconds: 5)
        ..autoUncompress = false
        ..userAgent = null;
      final cancel = _cancel = Completer<BlockMatch>();
      final match = await Future.any([
        _compare(client),
        cancel.future,
      ]).timeout(const Duration(seconds: 25));
      _ensureActive(client);
      return match;
    } on ProbeFailure {
      rethrow;
    } on TimeoutException {
      throw ProbeFailure.timeout;
    } catch (_) {
      // Never expose transport exceptions, response bodies or device details.
      throw ProbeFailure.offline;
    } finally {
      _cancel = null;
      _active?.close(force: true);
      _active = null;
    }
  }

  void _ensureActive(HttpClient client) {
    if (_closed || !identical(_active, client)) throw ProbeFailure.offline;
  }

  Future<BlockMatch> _compare(HttpClient client) async {
    // Check both chain identities before requesting any tip information.
    await Future.wait(
      _hosts.map((host) async {
        if (await _read(client, host, 'block-height/0') != _genesis) {
          throw ProbeFailure.invalid;
        }
      }),
      eagerError: true,
    );

    final tips = await Future.wait(
      _hosts.map((host) async {
        final text = await _read(client, host, 'blocks/tip/height');
        if (!_height.hasMatch(text)) throw ProbeFailure.invalid;
        final tip = int.parse(text);
        // Reject clearly old responses. Block 840,000 is a historical floor.
        if (tip < 840000) throw ProbeFailure.invalid;
        return tip;
      }),
      eagerError: true,
    );

    // A new block may be announced while the two requests are in flight.
    if ((tips.first - tips.last).abs() > 1) throw ProbeFailure.disagreement;
    final common = tips.first < tips.last ? tips.first : tips.last;
    final hashes = await Future.wait(
      _hosts.map((host) async {
        final hash = await _read(client, host, 'block-height/$common');
        if (!_hash.hasMatch(hash) || hash == _genesis || hash == '0' * 64) {
          throw ProbeFailure.invalid;
        }
        return hash;
      }),
      eagerError: true,
    );
    if (hashes.first != hashes.last) throw ProbeFailure.disagreement;
    return BlockMatch(common, hashes.first);
  }

  Future<String> _read(HttpClient client, String host, String path) async {
    _ensureActive(client);
    if (ServiceLimits.remaining(ServiceGroup.bitcoin) > Duration.zero) {
      throw ProbeFailure.limited;
    }
    final request = await client
        .getUrl(Uri.https(host, '/api/$path'))
        .timeout(const Duration(seconds: 5));
    _ensureActive(client);
    request.followRedirects = false;
    request.headers
      ..set(HttpHeaders.acceptHeader, 'text/plain')
      ..set(HttpHeaders.acceptEncodingHeader, 'identity')
      ..set(HttpHeaders.cacheControlHeader, 'no-cache');
    final response = await request.close();
    _ensureActive(client);
    if (ServiceLimits.observeHttp(ServiceGroup.bitcoin, response)) {
      throw ProbeFailure.limited;
    }
    final status = response.statusCode;
    if (status >= 300 && status < 400) throw ProbeFailure.invalid;
    if (status != HttpStatus.ok) throw ProbeFailure.offline;

    // A 64-character ASCII hash plus an optional CRLF is the largest reply.
    const limit = 66;
    final encoding = response.headers[HttpHeaders.contentEncodingHeader];
    if (encoding != null &&
        (encoding.length != 1 || encoding.single.toLowerCase() != 'identity')) {
      throw ProbeFailure.invalid;
    }
    final length = response.contentLength;
    if (length > limit || length < -1) throw ProbeFailure.invalid;
    final bytes = <int>[];
    await for (final chunk in response) {
      _ensureActive(client);
      if (chunk.length > limit - bytes.length || chunk.any((b) => b > 127)) {
        throw ProbeFailure.invalid;
      }
      bytes.addAll(chunk);
    }
    _ensureActive(client);
    if (length >= 0 && bytes.length != length) throw ProbeFailure.invalid;
    if (bytes.isNotEmpty && bytes.last == 10) {
      bytes.removeLast();
      if (bytes.isNotEmpty && bytes.last == 13) bytes.removeLast();
    }
    return ascii.decode(bytes);
  }
}
