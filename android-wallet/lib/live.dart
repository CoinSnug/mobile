import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'bitcoin_address.dart';
import 'bitcoin_activity.dart';
import 'bitcoin_reader.dart';
import 'bitcoin_probe.dart';
import 'explorer_json.dart';
import 'service_limits.dart';
import 'network_fees.dart';

class Live {
  final reader = BitcoinReader();
  HttpClient? client;
  bool stopped = false;
  void check() {
    if (stopped) throw ProbeFailure.offline;
  }

  void close() {
    stopped = true;
    reader.close();
    client?.close(force: true);
  }

  Future<AddressHistory> sync(String owner) async {
    check();
    final a = BitcoinAddress.parse(owner)!;
    final snapshot = await reader.readAll(a);
    check();
    return snapshot;
  }

  Future<String> _request(
    String? wire, {
    Future<void> Function()? beforeWrite,
  }) async {
    check();
    final http = client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 6)
      ..autoUncompress = false;
    try {
      final req = wire == null
          ? await http.getUrl(
              Uri.https('blockstream.info', '/api/fee-estimates'),
            )
          : await http
                .postUrl(Uri.https('blockstream.info', '/api/tx'))
                .timeout(const Duration(seconds: 8));
      check();
      req.followRedirects = false;
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      if (wire != null) {
        req.headers.contentType = ContentType.text;
        req.contentLength = wire.length;
        final body = ascii.encode(wire);
        // Nothing has been written yet. Commit this exact dispatch only
        // after opening the connection. The callback must also recheck
        // approval freshness and the current session before returning.
        await beforeWrite!();
        check();
        req.add(body);
      }
      Future<String> finish() async {
        final reply = await req.close();
        final data = await explorerBytes(
          reply,
          wire == null ? 16384 : 66,
          check,
          ServiceGroup.bitcoin,
        );
        check();
        return ascii.decode(data).trim();
      }

      // Bound the response separately. Timing out the entire function could
      // let an unfinished connection or commit continue into a later write.
      return await finish().timeout(const Duration(seconds: 12));
    } finally {
      http.close(force: true);
    }
  }

  Future<NetworkFees> fees() async {
    final response = await _request(null).timeout(const Duration(seconds: 12));
    check();
    return NetworkFees.fromJson(jsonDecode(response));
  }

  Future<void> broadcast(
    String wire,
    String expected, {
    required Future<void> Function() beforeWrite,
  }) async {
    if (await _request(wire, beforeWrite: beforeWrite) != expected)
      throw ProbeFailure.invalid;
  }
}
