import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:coinsnug_btc/bitcoin_address.dart';
import 'package:coinsnug_btc/bitcoin_probe.dart';
import 'package:coinsnug_btc/bitcoin_reader.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/portfolio.dart' show ledgerRows;
import 'package:coinsnug_btc/service_limits.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures112.dart';
import 'package:coinsnug_btc/live.dart';
import 'package:coinsnug_btc/wallet.dart' show spendable;

const _genesis =
    '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';
const _origin = '/api/block-height/0';
const _height = '/api/blocks/tip/height';
final _hash = '/api/block-height/${tip112.height}';
final _stats = '/api/address/${sample112.text}';
final _txs = '$_stats/txs';
const _second = 'mempool.space';

class _Headers extends Fake implements HttpHeaders {
  @override
  ContentType? contentType;

  final fields = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      fields[name] = value.toString();
  @override
  List<String>? operator [](String name) =>
      fields.containsKey(name) ? [fields[name]!] : null;
}

class _Reply extends Stream<List<int>> implements HttpClientResponse {
  _Reply(String text, {this.statusCode = 200, int? length, List<int>? raw})
    : contentLength = length ?? raw?.length ?? utf8.encode(text).length,
      body = raw ?? utf8.encode(text);
  @override
  final _Headers headers = _Headers();
  @override
  final int contentLength, statusCode;
  final List<int> body;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      Stream.fromIterable([
        body.sublist(0, body.length ~/ 2),
        body.sublist(body.length ~/ 2),
      ]).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

typedef _Answer = FutureOr<_Reply> Function(Uri url);

class _Call extends Fake implements HttpClientRequest {
  _Call(this.url, this.reply);
  final Uri url;
  final _Answer reply;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  int contentLength = -1;
  final body = <int>[];
  @override
  void add(List<int> bytes) => body.addAll(bytes);

  @override
  Future<HttpClientResponse> close() async => reply(url);
}

class _Client extends Fake implements HttpClient {
  _Client(this.network);
  final _Network network;
  bool stopped = false;
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  String? userAgent = 'default';
  @override
  Future<HttpClientRequest> postUrl(Uri url) async {
    expect(url.toString(), 'https://blockstream.info/api/tx');
    return getUrl(url);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final call = _Call(url, network.reply);
    network.calls.add(call);
    return call;
  }

  @override
  void close({bool force = false}) => stopped = force;
}

class _Network {
  _Network([this.reply = _ok]);
  final _Answer reply;
  final calls = <_Call>[];
  final clients = <_Client>[];
  Future<void> run(Future<void> Function(BitcoinReader) exercise) =>
      HttpOverrides.runZoned(
        () async {
          final reader = BitcoinReader();
          try {
            await exercise(reader);
            expect(clients.every((c) => c.stopped), isTrue);
          } finally {
            reader.close();
          }
        },
        createHttpClient: (_) {
          final client = _Client(this);
          clients.add(client);
          return client;
        },
      );
}

_Reply _ok(Uri url) {
  final path = url.path;
  if (path == _origin) return _Reply(_genesis);
  if (path == _height) return _Reply(tip112.height.toString());
  if (path == _hash) return _Reply('${tip112.hash}\r\n');
  if (path == _stats) return _Reply(jsonEncode(stats112()));
  if (path == _txs) return _Reply(jsonEncode(page112()), length: -1);
  throw StateError('Unapproved request');
}

// The fixture's confirmed IDs encode their position in hex. A malformed
// cursor must never map to any supported page.
_Reply _history(Uri url, {int count = 501, int pending = 0}) {
  if (url.path == _stats) {
    return _Reply(jsonEncode(stats112(count: count, pending: pending)));
  }
  if (url.path == _txs || url.path.startsWith('$_txs/chain/')) {
    final start = url.path == _txs
        ? 0
        : int.parse(url.pathSegments.last, radix: 16);
    if (start % 25 != 0 || start >= count) throw StateError('Unknown cursor');
    return _Reply(
      jsonEncode(
        page112(
          count: count,
          pending: pending,
          start: start,
          pageSize: url.host == _second ? 50 : 25,
        ),
      ),
    );
  }
  return _ok(url);
}

void main() {
  test(
    'Reopening Activity checks just the first page of 501 unchanged BTC transactions',
    () async {
      final network = _Network((url) => _history(url));
      await network.run((reader) async {
        final previous = await reader.readAll(sample112);
        network.calls.clear();
        expect(await reader.activityChanged(previous), isFalse);
        expect(network.calls.where((c) => c.url.path == _txs), hasLength(2));
        expect(
          network.calls.any((c) => c.url.path.contains('/chain/')),
          isFalse,
        );
      });
    },
  );

  test(
    'A changed BTC head requests a full sync without mutating the previous observation',
    () async {
      final network = _Network((url) => _history(url, count: 3, pending: 1));
      await network.run((reader) async {
        final previous = history112(count: 2, pending: 0);
        expect(await reader.activityChanged(previous), isTrue);
        expect(previous.entries, hasLength(2));
        expect(previous.pendingCount, 0);
      });
    },
  );

  for (final count in [25, 500, 501, 1027]) {
    test(
      'Live sync verifies all $count rows and derives every output',
      () async {
        final network = _Network((url) => _history(url, count: count));
        await network.run((_) async {
          final client = Live();
          final history = await client.sync(sample112.text);
          client.close();
          expect(history.confirmedCount, count);
          expect(history.entries.length, count);
          expect(history.cursor, isNull);
          expect(spendable(history).length, count);
          expect(history.balance, count * 100000);
          for (final host in ['blockstream.info', _second]) {
            final paths = network.calls
                .where((c) => c.url.host == host)
                .map((c) => c.url.path);
            expect(paths, [
              _origin,
              _height,
              _hash,
              _stats,
              _txs,
              for (int i = 25; i < count; i += 25)
                '$_txs/chain/${i.toRadixString(16).padLeft(64, '0')}',
              if (count > 25) ...[_stats, _origin, _height],
              _hash,
            ]);
          }
        });
      },
    );
  }
  for (final defect in [
    'summary',
    'fork',
    'duplicate',
    'truncated',
    'mismatch',
    'limited',
  ]) {
    test('The 501st receipt fails closed on $defect', () async {
      var tail = false;
      final network = _Network((url) {
        if (url.path ==
            '$_txs/chain/${500.toRadixString(16).padLeft(64, '0')}') {
          tail = true;
          if (defect == 'duplicate')
            return _Reply(jsonEncode(page112(count: 1, pending: 0)));
          if (defect == 'truncated') return _Reply('[]');
          if (defect == 'mismatch' && url.host == _second) {
            final items = page112(count: 501, start: 500);
            items.first['txid'] = 'c' * 64;
            return _Reply(jsonEncode(items));
          }
          if (defect == 'limited') return _Reply('', statusCode: 429);
        }
        if (tail && defect == 'summary' && url.path == _stats) {
          return _Reply(jsonEncode(stats112(count: 502, pending: 0)));
        }
        if (tail && defect == 'fork' && url.path == _hash) {
          return _Reply('00000000000000000000${'d' * 44}');
        }
        return _history(url);
      });
      await network.run((reader) async {
        final expected = switch (defect) {
          'duplicate' => ProbeFailure.invalid,
          'limited' => ProbeFailure.limited,
          _ => ProbeFailure.disagreement,
        };
        await expectLater(reader.readAll(sample112), throwsA(expected));
        expect(tail, isTrue);
      });
    });
  }

  test(
    'A divergent cursor with no continuation never publishes a partial sync',
    () async {
      final rows = page112(count: 26, pending: 0, pageSize: 26);
      rows[24]['status'] = rows[23]['status'];
      final network = _Network((url) {
        if (url.path == _txs) {
          return _Reply(
            jsonEncode(
              url.host == _second
                  ? [...rows.take(23), rows[24], rows[23]]
                  : rows.take(25).toList(),
            ),
          );
        }
        if (url.host == _second &&
            url.path == '$_txs/chain/${rows[23]['txid']}') {
          return _Reply('[]');
        }
        return _history(url, count: 26);
      });
      await network.run((reader) async {
        await expectLater(
          reader.readAll(sample112),
          throwsA(ProbeFailure.disagreement),
        );
        expect(
          network.calls.where((c) => c.url.path.contains('/chain/')),
          hasLength(2),
        );
      });
    },
  );

  // One block is larger than two pages. Each explorer orders its receipts
  // differently, and the 50-row service may overlap its own next request.
  _Network splitBlock({int pageSize = 50, String? defect}) {
    const count = 64;
    final rows = page112(count: count, pending: 0, pageSize: count);
    for (int i = 5; i < 56; i++) {
      rows[i]['status'] = rows[4]['status'];
    }
    var secondHeads = 0;
    final reversed = [
      ...rows.take(4),
      ...rows.sublist(4, 56).reversed,
      ...rows.skip(56),
    ];
    return _Network((url) {
      if (url.path != _txs && !url.path.startsWith('$_txs/chain/')) {
        return _history(url, count: count, pending: 1);
      }
      final second = url.host == _second;
      final ordered = second ? reversed : rows;
      final start = url.path == _txs
          ? 0
          : ordered.indexWhere((r) => r['txid'] == url.pathSegments.last) + 1;
      if (url.path != _txs && start != 25 && start != 50)
        throw StateError('Foreign cursor');
      final page = [
        if (start == 0) ...page112(count: 0),
        ...ordered.skip(start).take(second ? pageSize : 25),
      ];
      if (second &&
          start == 0 &&
          ++secondHeads > 1 &&
          defect == 'changed recheck') {
        // This confirmed ID appears on the first page of only one explorer.
        final changed = jsonDecode(jsonEncode(page[5])) as Map<String, dynamic>;
        changed['vin'][0]['prevout']['scriptpubkey'] = '52';
        page[5] = changed;
      }
      if (second && start == 50 && defect != null) {
        final changed =
            jsonDecode(jsonEncode(page.first)) as Map<String, dynamic>;
        switch (defect) {
          case 'duplicate':
            changed['txid'] = reversed.first['txid'];
          case 'wrong ID':
            changed['txid'] = 'f' * 64;
          case 'changed input':
            changed['vin'][0]['prevout']['scriptpubkey'] = '52';
          case 'changed block':
            changed['status']['block_time'] += 1;
        }
        page[0] = changed;
      }
      return _Reply(jsonEncode(page));
    });
  }

  for (final size in [25, 50]) {
    test(
      'Independent $size-row cursors recover every Bitcoin Activity row once',
      () async {
        final network = splitBlock(pageSize: size);
        await network.run((_) async {
          final client = Live();
          final h = await client.sync(sample112.text);
          client.close();
          expect(h.cursor, isNull);
          expect(h.balance, 6400000);
          expect(h.pendingDelta, 500);
          expect(spendable(h), hasLength(64));
          final log = PaymentLog.empty.update(h, {});
          expect(log.incomplete, isFalse);
          final restored = PaymentLog.decode(log.encode());
          final ledger = ledgerRows(restored, const [], null);
          expect(ledger, hasLength(65));
          expect(ledger.first.height, 0);
          expect(
            ledger.map((m) => m.id).toSet(),
            h.entries.map((tx) => tx.txid).toSet(),
          );
          expect(ledger.any((m) => m.missing), isFalse);
          expect(network.calls.where((c) => c.url.path == _txs), hasLength(4));
          expect(
            network.calls.where((c) => c.url.path.contains('/chain/')),
            hasLength(4),
          );
        });
      },
    );
  }

  for (final defect in [
    'duplicate',
    'wrong ID',
    'changed input',
    'changed block',
    'changed recheck',
  ]) {
    test('A split block fails closed on $defect', () async {
      final network = splitBlock(defect: defect);
      await network.run((reader) async {
        await expectLater(
          reader.readAll(sample112),
          throwsA(
            defect == 'duplicate'
                ? ProbeFailure.invalid
                : ProbeFailure.disagreement,
          ),
        );
        expect(
          network.calls.where((c) => c.url.path.contains('/chain/')),
          hasLength(4),
        );
      });
    });
  }

  test(
    'Matching summary cannot hide a pending replacement during a long scan',
    () async {
      var heads = 0;
      final network = _Network((url) {
        if (url.path == _txs && ++heads > 2) {
          final rows = page112(count: 501, pending: 1);
          rows.first['txid'] = 'b' * 64;
          return _Reply(jsonEncode(rows));
        }
        return _history(url, pending: 1);
      });
      await network.run((reader) async {
        await expectLater(
          reader.readAll(sample112),
          throwsA(ProbeFailure.disagreement),
        );
        expect(heads, 4);
      });
    },
  );

  for (final cancel in [true, false]) {
    testWidgets(
      'No partial sync escapes on ${cancel ? "close" : "timeout"} during a later page',
      (t) async {
        final stall = Completer<_Reply>();
        final network = _Network(
          (url) => url.path.contains('/chain/') ? stall.future : _history(url),
        );
        await network.run((r) async {
          final check = expectLater(
            r.readAll(sample112),
            throwsA(cancel ? ProbeFailure.offline : ProbeFailure.timeout),
          );
          await t.pump();
          final calls = network.calls.length;
          expect(network.calls.last.url.path, contains('/chain/'));
          if (cancel) {
            r.close();
          } else {
            await t.pump(const Duration(seconds: 76));
          }
          await check;
          stall.complete(_Reply('[]'));
          await t.pump();
          expect(network.calls.length, calls);
        });
      },
    );
  }

  test(
    'Fee request rounds up, bounded exact signed POST, no redirect or retry',
    () async {
      final id = 'a' * 64;
      final wire = '01' * 220;
      for (final code in [200, 301, 400, 429, 503, 201]) {
        final network = _Network(
          (url) => url.path == '/api/fee-estimates'
              ? _Reply('{"1":5.1,"3":1.25,"6":0.5}')
              : _Reply(
                  code == 201 ? 'b' * 64 : id,
                  statusCode: code == 201 ? 200 : code,
                ),
        );
        final service = Live();
        await network.run((_) async {
          final prices = await service.fees();
          expect(prices.standard, 2);
          expect(prices.slow, 1);
          expect(prices.fast, 6);
          var calls = 0;
          final response = service.broadcast(
            wire,
            id,
            beforeWrite: () async {
              calls++;
              expect(network.calls.last.body, isEmpty);
            },
          );
          if (code == 200) {
            await response;
          } else {
            await expectLater(response, throwsA(isA<ProbeFailure>()));
          }
          expect(calls, 1);
          expect(network.calls.length, 2);
          expect(
            network.calls.first.url.toString(),
            'https://blockstream.info/api/fee-estimates',
          );
          expect(network.calls.last.followRedirects, isFalse);
          expect(ascii.decode(network.calls.last.body), wire);
          expect(network.calls.last.contentLength, wire.length);
          service.close();
        });
        ServiceLimits.resetForTesting();
      }
    },
  );

  setUp(ServiceLimits.resetForTesting);
  tearDown(ServiceLimits.resetForTesting);

  test(
    'Address throttle blocks both a new probe and reader without any requests',
    () async {
      final limited = _Network(
        (url) => url.path == _stats && url.host == _second
            ? _Reply('', statusCode: 429)
            : _ok(url),
      );
      await limited.run((r) async {
        await expectLater(r.read(sample112), throwsA(ProbeFailure.limited));
        await expectLater(r.read(sample112), throwsA(ProbeFailure.limited));
        expect(limited.calls.length, 8);
      });
      final next = _Network();
      await next.run((r) async {
        final probe = BitcoinProbe();
        await expectLater(probe.check(), throwsA(ProbeFailure.limited));
        probe.close();
        await expectLater(r.read(sample112), throwsA(ProbeFailure.limited));
        expect(next.calls, isEmpty);
        expect(next.clients, isEmpty);
      });
    },
  );

  test('Pauses on unrelated endpoints do not block Bitcoin', () async {
    ServiceLimits.pause(ServiceGroup.ethereum);
    ServiceLimits.pause(ServiceGroup.solana);
    ServiceLimits.pause(ServiceGroup.routescan);
    await _Network().run(
      (r) async => expect((await r.read(sample112)).balance, 200000),
    );
  });

  test(
    'Only public HTTPS GETs after identity, then recheck the common block',
    () async {
      final network = _Network();
      await network.run((reader) async {
        expect(network.calls, isEmpty);
        final history = await reader.read(sample112);
        expect(history.balance, 200000);
        expect(history.pendingDelta, 500);
        expect(history.address.text, sample112.text);
        expect(history.entries.length, 3);
        expect(network.calls.map((c) => c.url.toString()), [
          for (final path in [_origin, _height, _hash, _stats, _txs, _hash])
            for (final host in ['blockstream.info', _second])
              'https://$host$path',
        ]);
        for (final req in network.calls) {
          expect(req.followRedirects, isFalse);
          expect(req.headers.fields, {
            'accept': req.url.path.startsWith(_stats)
                ? 'application/json'
                : 'text/plain',
            'accept-encoding': 'identity',
            'cache-control': 'no-cache',
          });
        }
        for (final client in network.clients) {
          expect(client.autoUncompress, isFalse);
          expect(client.userAgent, isNull);
        }
      });
    },
  );
  test('Wrong genesis sends no address query', () async {
    final network = _Network(
      (url) => url.host == _second ? _Reply(tip112.hash) : _ok(url),
    );
    await network.run((r) async {
      await expectLater(r.read(sample112), throwsA(ProbeFailure.invalid));
      expect(network.calls.map((r) => r.url.path), [_origin, _origin]);
    });
  });
  test(
    'Replaced anchor after address replies cannot publish a result',
    () async {
      var matches = 0;
      final network = _Network((url) {
        if (url.host == _second && url.path == _hash && ++matches == 2) {
          return _Reply('00000000000000000000${'d' * 44}');
        }
        return _ok(url);
      });
      await network.run((r) async {
        await expectLater(
          r.read(sample112),
          throwsA(ProbeFailure.disagreement),
        );
        expect(network.calls.length, 12);
      });
    },
  );
  test('Paging uses only a confirmed cursor for the same tip', () async {
    final previous = history112(count: 27);
    final next = '$_txs/chain/${previous.cursor}';
    final network = _Network((url) {
      if (url.path == _stats) return _Reply(jsonEncode(stats112(count: 27)));
      if (url.path == next)
        return _Reply(jsonEncode(page112(count: 27, start: 25)));
      return _ok(url);
    });
    await network.run((r) async {
      final result = await r.read(sample112, previous: previous);
      expect(result.entries.length, 28);
      expect(result.cursor, isNull);
      expect(network.calls.where((e) => e.url.path == next).length, 2);
      expect(network.calls.any((e) => e.url.path == _txs), isFalse);
    });
  });
  test(
    'Wrong address or absent cursor is rejected before any request',
    () async {
      final network = _Network();
      await network.run((r) async {
        final other = BitcoinAddress.parse(
          'bc1qnjg0jd8228aq7egyzacy8cys3knf9xvrerkf9g',
        )!;
        await expectLater(
          r.read(other, previous: history112(count: 26)),
          throwsA(ProbeFailure.invalid),
        );
        await expectLater(
          r.read(sample112, previous: history112()),
          throwsA(ProbeFailure.invalid),
        );
        expect(network.calls, isEmpty);
      });
    },
  );
  test(
    'Paging against an old block stops before sending the address',
    () async {
      final previous = history112(
        count: 26,
        tip: BlockMatch(tip112.height - 1, '00000000000000000000${'e' * 44}'),
      );
      final network = _Network();
      await network.run((r) async {
        await expectLater(
          r.read(sample112, previous: previous),
          throwsA(ProbeFailure.disagreement),
        );
        expect(network.calls.length, 6);
        expect(
          network.calls.any((r) => r.url.path.startsWith('/api/address/')),
          isFalse,
        );
      });
    },
  );
  test(
    'A large valid page and quotes inside strings are decoded safely',
    () async {
      final records = page112();
      records.first['memo'] = 'quote " ] } \\ \" : ${'x' * 70000}';
      final network = _Network(
        (url) => url.path == _txs ? _Reply(jsonEncode(records)) : _ok(url),
      );
      await network.run((r) async {
        expect((await r.read(sample112)).entries.length, 3);
      });
    },
  );

  test('Disagreeing summaries stop before either history request', () async {
    final network = _Network((url) {
      if (url.path == _stats && url.host == _second) {
        return _Reply(jsonEncode(stats112(count: 3)));
      }
      return _ok(url);
    });
    await network.run((r) async {
      await expectLater(r.read(sample112), throwsA(ProbeFailure.disagreement));
      expect(network.calls.length, 8);
    });
  });

  test('An updated summary stops paging before sending the cursor', () async {
    final older = history112(count: 27);
    final network = _Network();
    await network.run((r) async {
      await expectLater(
        r.read(sample112, previous: older),
        throwsA(ProbeFailure.disagreement),
      );
      expect(network.calls.length, 8);
      expect(
        network.calls.any((c) => c.url.path.contains(older.cursor!)),
        isFalse,
      );
    });
  });

  test('Chunked history beyond the byte limit is blocked', () async {
    final network = _Network((url) {
      if (url.path == _txs && url.host == _second) {
        return _Reply('', raw: Uint8List(4 * 1024 * 1024 + 1), length: -1);
      }
      return _ok(url);
    });
    await network.run((r) async {
      await expectLater(r.read(sample112), throwsA(ProbeFailure.invalid));
      expect(network.calls.length, 10);
    });
  });

  final valid = jsonEncode(stats112());
  for (final (label, bad, error) in [
    (
      'address mismatch',
      _Reply(jsonEncode({...stats112(), 'address': 'wrong'})),
      ProbeFailure.invalid,
    ),
    ('redirect', _Reply('', statusCode: 307), ProbeFailure.invalid),
    ('service error', _Reply('', statusCode: 502), ProbeFailure.offline),
    ('throttled', _Reply('', statusCode: 429), ProbeFailure.limited),
    (
      'compressed',
      _Reply(valid)..headers.set('content-encoding', 'gzip'),
      ProbeFailure.invalid,
    ),
    (
      'truncated',
      _Reply(valid, length: valid.length + 1),
      ProbeFailure.invalid,
    ),
    ('oversize', _Reply(valid, length: 8193), ProbeFailure.invalid),
    (
      'unbounded chunks',
      _Reply('${' ' * 8192}$valid', length: -1),
      ProbeFailure.invalid,
    ),
    ('non-UTF8', _Reply('', raw: [252, 253]), ProbeFailure.invalid),
    (
      'deep JSON',
      _Reply('{"data":${'[' * 100}${']' * 100},${valid.substring(1)}'),
      ProbeFailure.invalid,
    ),
    ('malformed JSON', _Reply('$valid*'), ProbeFailure.invalid),
    (
      'duplicate field',
      _Reply('{"address":"irrelevant",${valid.substring(1)}'),
      ProbeFailure.invalid,
    ),
    (
      'escaped duplicate',
      _Reply('{"\\u0061ddress":"other",${valid.substring(1)}'),
      ProbeFailure.invalid,
    ),
    (
      'nested duplicate',
      _Reply(valid.replaceFirst('"tx_count":', '"tx_count":0,"tx_count":')),
      ProbeFailure.invalid,
    ),
  ]) {
    test('Reject $label from one service without fallback or retry', () async {
      final network = _Network(
        (url) => url.path == _stats && url.host == _second ? bad : _ok(url),
      );
      await network.run((r) async {
        await expectLater(r.read(sample112), throwsA(error));
        expect(network.calls.length, 8);
      });
    });
  }
  test(
    'Closing an active read interrupts both providers, including late replies',
    () async {
      final pending = Completer<_Reply>();
      final network = _Network(
        (url) => url.path == _stats ? pending.future : _ok(url),
      );
      await network.run((r) async {
        final first = expectLater(
          r.read(sample112),
          throwsA(ProbeFailure.offline),
        );
        await Future<void>.delayed(Duration.zero);
        expect(network.calls.length, 8);
        await expectLater(r.read(sample112), throwsA(ProbeFailure.offline));
        r.close();
        r.close();
        await first;
        pending.complete(_Reply(jsonEncode(stats112())));
        await Future<void>.delayed(Duration.zero);
        await expectLater(r.read(sample112), throwsA(ProbeFailure.offline));
        expect(network.calls.length, 8);
      });
    },
  );
  test(
    'Cancel before the identity response protects address privacy',
    () async {
      final origin = Completer<_Reply>();
      final network = _Network((_) => origin.future);
      await network.run((r) async {
        final first = expectLater(
          r.read(sample112),
          throwsA(ProbeFailure.offline),
        );
        r.close();
        await first;
        origin.complete(_Reply(_genesis));
        await Future<void>.delayed(Duration.zero);
        expect(network.calls.every((c) => c.url.path == _origin), isTrue);
      });
    },
  );
  test('No raw transport error escapes, explicit retry is possible', () async {
    var down = true;
    final network = _Network((url) {
      if (down && url.path == _txs)
        throw SocketException('transport ${url.path}');
      return _ok(url);
    });
    await network.run((r) async {
      await expectLater(r.read(sample112), throwsA(ProbeFailure.offline));
      expect(network.calls.length, 10);
      down = false;
      expect((await r.read(sample112)).balance, 200000);
    });
  });
  testWidgets('Slow checks allow six pairs without an early address request', (
    tester,
  ) async {
    final network = _Network((url) async {
      await Future<void>.delayed(const Duration(seconds: 6));
      return _ok(url);
    });
    await network.run((r) async {
      final result = r.read(sample112);
      await tester.pump();
      for (var i = 1; i <= 6; i++) {
        expect(network.calls.length, i * 2);
        if (i <= 3) {
          expect(
            network.calls.any((c) => c.url.path.startsWith('/api/address/')),
            isFalse,
          );
        }
        await tester.pump(const Duration(seconds: 6));
      }
      expect((await result).confirmedCount, 2);
      expect(network.calls.length, 12);
    });
  });
  testWidgets('Deadline expires if one provider hangs after identity', (
    tester,
  ) async {
    final delayed = Completer<_Reply>();
    final network = _Network(
      (url) =>
          url.path == _txs && url.host == _second ? delayed.future : _ok(url),
    );
    await network.run((r) async {
      final first = expectLater(
        r.read(sample112),
        throwsA(ProbeFailure.timeout),
      );
      await tester.pump();
      expect(network.calls.length, 10);
      await tester.pump(const Duration(seconds: 51));
      await first;
      delayed.complete(_Reply(jsonEncode(page112())));
      await tester.pump();
      expect(network.calls.length, 10);
    });
  });
}
