import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coinsnug_btc/bitcoin_probe.dart';
import 'package:coinsnug_btc/service_limits.dart';
import 'package:flutter_test/flutter_test.dart';

const genesis =
    '000000000019d6689c085ae165831e934ff763ae46a2a6c172b3f1b60a8ce26f';
final block = '000000000000000000${'a' * 46}';
const origin = '/api/block-height/0';
const tip = '/api/blocks/tip/height';
const common = '/api/block-height/928600';

_Response good(Uri url) => _Response(switch (url.path) {
  origin => '$genesis\n',
  tip => url.host == 'mempool.space' ? '928601' : '928600\r\n',
  common => block,
  _ => throw StateError('Unexpected path'),
});

typedef _Answer = FutureOr<_Response> Function(Uri url);

class _Headers extends Fake implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value.toString();
  @override
  List<String>? operator [](String name) =>
      values.containsKey(name) ? [values[name]!] : null;
}

class _Response extends Stream<List<int>> implements HttpClientResponse {
  @override
  final _Headers headers = _Headers();
  @override
  final int statusCode;
  @override
  final int contentLength;
  final List<int> data;
  _Response(String body, {this.statusCode = 200, int? length})
    : data = utf8.encode(body),
      contentLength = length ?? utf8.encode(body).length;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.fromIterable([data.take(33).toList(), data.skip(33).toList()])
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Get extends Fake implements HttpClientRequest {
  final Uri url;
  final _Answer answer;
  _Get(this.url, this.answer);
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => answer(url);
}

class _Client extends Fake implements HttpClient {
  final _Answer answer;
  final sent = <_Get>[];
  bool forced = false;
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  String? userAgent = 'default';
  _Client(this.answer);
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    final req = _Get(url, answer);
    sent.add(req);
    return req;
  }

  @override
  void close({bool force = false}) => forced = force;
}

Future<void> withClient(
  _Client client,
  Future<void> Function(BitcoinProbe) test,
) {
  return HttpOverrides.runZoned(() async {
    final probe = BitcoinProbe();
    try {
      await test(probe);
    } finally {
      probe.close();
    }
  }, createHttpClient: (_) => client);
}

void main() {
  setUp(ServiceLimits.resetForTesting);
  tearDown(ServiceLimits.resetForTesting);

  test(
    'Bitcoin network check suppresses 100 manual retries after one 429',
    () async {
      var elapsed = Duration.zero;
      ServiceLimits.resetForTesting(elapsed: () => elapsed);
      final calls = <_Client>[];
      var throttle = true;
      // Each press gets a new check, exactly as when re-opening the screen.
      Future<BlockMatch> manual() async {
        final check = BitcoinProbe();
        try {
          return await check.check();
        } finally {
          check.close();
        }
      }

      await HttpOverrides.runZoned(
        () async {
          await expectLater(manual(), throwsA(ProbeFailure.limited));
          expect(calls.single.sent.length, 2);
          expect(calls.single.sent.every((c) => c.url.path == origin), isTrue);
          throttle = false;
          for (var i = 0; i < 100; ++i) {
            await expectLater(manual(), throwsA(ProbeFailure.limited));
          }
          elapsed = const Duration(milliseconds: 8999);
          await expectLater(manual(), throwsA(ProbeFailure.limited));
          elapsed += const Duration(milliseconds: 1);
          await Future<void>.delayed(Duration.zero);
          expect(calls.single.sent.length, 2);
          expect(ServiceLimits.remaining(ServiceGroup.bitcoin), Duration.zero);

          final result = await manual();
          expect(result.height, 928600);
          expect(result.hash, block);
          expect(calls.length, 2);
          expect(calls.every((c) => c.forced), isTrue);
          expect(calls.last.sent.map((req) => req.url.toString()), [
            for (final path in [origin, tip, common])
              for (final host in ['blockstream.info', 'mempool.space'])
                'https://$host$path',
          ]);
        },
        createHttpClient: (_) {
          final client = _Client(
            (url) => throttle && url.host == 'mempool.space'
                ? (_Response('', statusCode: 429)
                    ..headers.set('retry-after', '9'))
                : good(url),
          );
          calls.add(client);
          return client;
        },
      );
    },
  );

  test(
    'Bitcoin check rejects an alternate genesis before requesting tips',
    () async {
      final client = _Client(
        (url) => url.host == 'blockstream.info' ? _Response(block) : good(url),
      );
      await withClient(client, (probe) async {
        final check = probe;
        await expectLater(check.check(), throwsA(ProbeFailure.invalid));
        check.close();
        await expectLater(check.check(), throwsA(ProbeFailure.offline));
        expect(client.sent.map((req) => req.url.path), [origin, origin]);
      });
    },
  );

  test(
    'A valid 503 pause prevents even a new genesis request until expiry',
    () async {
      var elapsed = Duration.zero;
      ServiceLimits.resetForTesting(elapsed: () => elapsed);
      final first = _Client(
        (url) => url.host == 'mempool.space'
            ? (_Response('', statusCode: 503)..headers.set('retry-after', '14'))
            : good(url),
      );
      await withClient(first, (probe) async {
        await expectLater(probe.check(), throwsA(ProbeFailure.limited));
        expect(first.sent.length, 2);
      });
      final next = _Client(good);
      await withClient(next, (probe) async {
        await expectLater(probe.check(), throwsA(ProbeFailure.limited));
        expect(next.sent, isEmpty);
        elapsed = const Duration(seconds: 14);
        expect(next.sent, isEmpty);
        expect((await probe.check()).hash, block);
      });
    },
  );

  test(
    'Malformed Retry-After on a generic 503 does not pause checks',
    () async {
      final client = _Client(
        (_) =>
            _Response('', statusCode: 503)..headers.set('retry-after', 'soon'),
      );
      await withClient(client, (probe) async {
        await expectLater(probe.check(), throwsA(ProbeFailure.offline));
        expect(ServiceLimits.remaining(ServiceGroup.bitcoin), Duration.zero);
      });
    },
  );

  test(
    'A connection timeout is distinct from cancellation and a service limit',
    () async {
      final client = _Client((_) => throw TimeoutException('redacted'));
      await withClient(client, (probe) async {
        await expectLater(probe.check(), throwsA(ProbeFailure.timeout));
        expect(ServiceLimits.remaining(ServiceGroup.bitcoin), Duration.zero);
      });
    },
  );

  test(
    'Manual read only, exact public paths, one common height, no redirects',
    () async {
      final client = _Client(good);
      await withClient(client, (probe) async {
        expect(client.sent, isEmpty);
        final pending = probe.check();
        expect(identical(pending, probe.check()), isTrue);
        final result = await pending;
        expect(result.height, 928600);
        expect(result.hash, block);
        expect(client.forced, isTrue);
        expect(client.autoUncompress, isFalse);
        expect(client.userAgent, isNull);
        expect(client.sent.map((r) => r.url.toString()), [
          for (final path in [origin, tip, common])
            for (final host in ['blockstream.info', 'mempool.space'])
              'https://$host$path',
        ]);
        for (final request in client.sent) {
          expect(request.followRedirects, isFalse);
          expect(request.headers.values, {
            'accept': 'text/plain',
            'accept-encoding': 'identity',
            'cache-control': 'no-cache',
          });
        }
      });
    },
  );

  for (final (label, path, bad, reason) in [
    ('wrong genesis', origin, _Response(block), ProbeFailure.invalid),
    (
      'redirect',
      origin,
      _Response(genesis, statusCode: 302),
      ProbeFailure.invalid,
    ),
    (
      'rate limited',
      tip,
      _Response('928600', statusCode: 429),
      ProbeFailure.limited,
    ),
    (
      'server error',
      tip,
      _Response('928600', statusCode: 503),
      ProbeFailure.offline,
    ),
    (
      'claimed oversize',
      origin,
      _Response(genesis, length: 67),
      ProbeFailure.invalid,
    ),
    (
      'chunked oversize',
      origin,
      _Response('$genesis   ', length: -1),
      ProbeFailure.invalid,
    ),
    ('truncated', origin, _Response(genesis, length: 66), ProbeFailure.invalid),
    (
      'unexpected compression',
      origin,
      _Response(genesis)..headers.set('content-encoding', 'gzip'),
      ProbeFailure.invalid,
    ),
    ('non-ASCII', tip, _Response('92é600'), ProbeFailure.invalid),
    ('leading zero', tip, _Response('0928600'), ProbeFailure.invalid),
    ('trailing content', tip, _Response('928600\n\n'), ProbeFailure.invalid),
    ('impossible height', tip, _Response('92860000'), ProbeFailure.invalid),
    ('historical tip', tip, _Response('839999'), ProbeFailure.invalid),
    ('tip gap', tip, _Response('928602'), ProbeFailure.disagreement),
    (
      'wrong hash',
      common,
      _Response('${block.substring(0, 63)}b'),
      ProbeFailure.disagreement,
    ),
    ('invalid hash', common, _Response('g' * 64), ProbeFailure.invalid),
    ('impossible hash', common, _Response('a' * 64), ProbeFailure.invalid),
    ('null hash', common, _Response('0' * 64), ProbeFailure.invalid),
    ('genesis as tip', common, _Response(genesis), ProbeFailure.invalid),
  ]) {
    test('Reject $label from one provider', () async {
      final client = _Client(
        (uri) =>
            uri.host == 'mempool.space' && uri.path == path ? bad : good(uri),
      );
      await withClient(client, (probe) async {
        await expectLater(probe.check(), throwsA(reason));
        expect(client.forced, isTrue);
        expect(
          client.sent.length,
          path == origin
              ? 2
              : path == tip
              ? 4
              : 6,
        );
      });
    });
  }

  test(
    'Connection errors do not escape or trigger automatic retries',
    () async {
      final client = _Client((_) => throw const SocketException('details'));
      await withClient(client, (probe) async {
        await expectLater(probe.check(), throwsA(ProbeFailure.offline));
        expect(client.sent.length, 2);
        expect(client.forced, isTrue);
      });
    },
  );

  test(
    'Closing interrupts a hung check and late replies cannot advance it',
    () async {
      final never = Completer<_Response>();
      final client = _Client((_) => never.future);
      await withClient(client, (probe) async {
        final pending = expectLater(
          probe.check(),
          throwsA(ProbeFailure.offline),
        );
        await Future<void>.delayed(Duration.zero);
        probe.close();
        probe.close();
        await pending;
        expect(client.forced, isTrue);
        never.complete(_Response(genesis));
        await Future<void>.delayed(Duration.zero);
        await expectLater(probe.check(), throwsA(ProbeFailure.offline));
        expect(client.sent.length, 2);
      });
    },
  );

  testWidgets(
    'Overall deadline closes both requests and allows explicit retry',
    (tester) async {
      final slow = _Client((_) => Completer<_Response>().future);
      final second = _Client(
        (uri) => uri.path == tip ? _Response('928600') : good(uri),
      );
      final probe = BitcoinProbe();
      var tries = 0;
      await HttpOverrides.runZoned(() async {
        final pending = expectLater(
          probe.check(),
          throwsA(ProbeFailure.timeout),
        );
        await tester.pump(const Duration(seconds: 26));
        await pending;
        expect(slow.forced, isTrue);
        expect(tries, 1);
        final match = await probe.check();
        expect(match.hash, block);
        expect(tries, 2);
        expect(second.forced, isTrue);
        probe.close();
      }, createHttpClient: (_) => tries++ == 0 ? slow : second);
    },
  );
}
