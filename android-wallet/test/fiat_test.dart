import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:coinsnug_btc/dashboard.dart';
import 'package:coinsnug_btc/fiat.dart';
import 'package:coinsnug_btc/wallet_material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'motion122_test.dart' show MotionFixture;

// A fixed public quote, independent of the device, clock and wallet fixture.
const _json =
    '{"data":{"currency":"BTC","rates":{"USD":"49322.97",'
    '"AUD":"75636.497024953334977506","EUR":"46100.55","CAD":"67000"}}}';
final _quote = FiatRates.decode(_json);
const _usd = FiatCurrency.usd;
const _aud = FiatCurrency.aud;
const _eur = FiatCurrency.eur;
const _second = Duration(seconds: 1);

class _Headers extends Fake implements HttpHeaders {
  final values = <String, String>{};
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      values[name] = value.toString();
  @override
  String? value(String name) => values[name];
  @override
  ContentType? contentType = ContentType.json;
}

class _Reply extends Stream<List<int>> implements HttpClientResponse {
  @override
  final _Headers headers = _Headers();
  @override
  int statusCode = 200;
  @override
  int contentLength = -1;
  List<int> data = utf8.encode(_json);
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.fromIterable([data.take(15).toList(), data.skip(15).toList()])
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Request extends Fake implements HttpClientRequest {
  _Request(this.reply);
  final _Reply reply;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => reply;
}

class _Http extends Fake implements HttpClient {
  _Http(_Reply reply) : request = _Request(reply);
  final _Request request;
  final urls = <Uri>[];
  bool closed = false;
  @override
  bool autoUncompress = true;
  @override
  Duration? connectionTimeout;
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    urls.add(url);
    return request;
  }

  @override
  void close({bool force = false}) => closed = force;

  Future<FiatRates> run() => HttpOverrides.runZoned(() async {
    final source = CoinbaseRates();
    try {
      return await source.read();
    } finally {
      source.close();
    }
  }, createHttpClient: (_) => this);
}

class _Price implements FiatSource {
  final response = Completer<FiatRates>();
  bool closed = false;
  bool failClose = false;
  @override
  Future<FiatRates> read() => response.future;
  @override
  void close() {
    closed = true;
    if (failClose) throw StateError('Already disconnected');
  }
}

class _Provider {
  final requests = <_Price>[];
  int updates = 0;
  _Price open() {
    final price = _Price();
    requests.add(price);
    return price;
  }

  late final feed = FiatFeed(open, () => updates++);
}

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('A quote close error cannot interrupt hiding or locking', (
    t,
  ) async {
    final p = _Provider();
    final feed = p.feed..show(true);
    final old = p.requests.single..failClose = true;
    feed.show(false);
    expect(old.closed, isTrue);
    expect(feed.loading, isFalse);
    old.response.complete(_quote);
    await t.pump();
    expect(feed.rates, isNull);
    feed.show(true);
    await t.pump(const Duration(seconds: 11));
    expect(p.requests, hasLength(2));
    final current = p.requests.last..failClose = true;
    feed.close();
    current.response.complete(_quote);
    await t.pump();
    expect(current.closed, isTrue);
    expect(feed.loading, isFalse);
    expect(feed.rates, isNull);
    expect(p.updates, 0);
  });

  test('Decimal rates convert sats to a grouped, unambiguous value', () {
    expect(_quote.format(200000, _usd), r'$98.65');
    expect(_quote.format(200000, _aud), r'A$151.27');
    expect(_quote.format(200000, _eur), '€92.20');
    expect(_quote.format(100000000, _aud), r'A$75,636.50');
    expect(_quote.format(2100000000000000, _usd), r'$1,035,782,370,000.00');
    expect(() => _quote.format(-1, _usd), throwsRangeError);
    expect(() => _quote.format(2100000000000001, _usd), throwsRangeError);
  });
  test('Zero, sub-cent and half-cent boundaries are different', () {
    expect(_quote.format(0, _usd), r'$0.00');
    expect(_quote.format(1, _usd), r'< $0.01');
    expect(_quote.format(20, _eur), '< €0.01');
    expect(_quote.format(21, _usd), r'$0.01');
    final half = FiatRates.decode(_json.replaceFirst('49322.97', '50000'));
    expect(half.format(30, _usd), r'$0.02');
    final below = FiatRates.decode(
      _json.replaceFirst('49322.97', '49999.9999999999999999999999999'),
    );
    expect(below.format(30, _usd), r'$0.01');
  });
  test('Reject incomplete, wrong-base and out-of-range responses', () {
    for (final body in [
      '{}',
      'null',
      '[]',
      '{',
      _json.replaceFirst('BTC', 'USD'),
      _json.replaceFirst('AUD', 'GBP'),
      _json.replaceFirst('"46100.55"', 'null'),
      ' ' * (FiatRates.maxBytes + 1),
      for (final v in [
        '0',
        '-1',
        'NaN',
        '1e4',
        ' 12',
        '4.5.6',
        '1000000001',
        '2.\u0000',
        '1.' + '9' * 31,
      ])
        _json.replaceFirst('49322.97', v),
    ]) {
      expect(() => FiatRates.decode(body), throwsFormatException);
    }
  });
  test('Market GET has the same public BTC query for every currency', () async {
    final http = _Http(_Reply());
    expect((await http.run()).format(200000, _eur), '€92.20');
    expect(http.urls.map((v) => v.toString()), [
      'https://api.coinbase.com/v2/exchange-rates?currency=BTC',
    ]);
    expect(http.request.headers.values, {
      'accept': 'application/json',
      'accept-encoding': 'identity',
      'cache-control': 'no-cache',
    });
    expect(http.request.followRedirects, isFalse);
    expect(http.closed, isTrue);
  });
  test(
    'Reject redirects, failed, non-JSON, oversized or stale HTTP data',
    () async {
      for (final reply in [
        _Reply()..statusCode = 302,
        _Reply()..statusCode = 429,
        _Reply()..headers.contentType = ContentType.text,
        _Reply()..contentLength = FiatRates.maxBytes + 1,
        _Reply()..data = List.filled(FiatRates.maxBytes + 1, 32),
        _Reply()..data = [0xff, 0xfe],
        for (final age in ['61', '-1', 'one'])
          _Reply()..headers.set('age', age),
      ]) {
        final http = _Http(reply);
        await expectLater(http.run(), throwsFormatException);
        expect(http.closed, isTrue);
      }
    },
  );

  testWidgets(
    'Refresh, expire on failure and recover without retaining a balance',
    (t) async {
      final p = _Provider();
      final feed = p.feed..show(true);
      p.requests.single.response.complete(_quote);
      await t.pump();
      expect(p.updates, 1);
      expect(p.requests.single.closed, isTrue);
      await t.pump(_second * 59);
      expect(p.requests.length, 1);
      await t.pump(_second);
      p.requests[1].response.completeError(const FormatException('bad rate'));
      await t.pump();
      expect(feed.rates, _quote);
      await t.pump(_second * 30);
      expect(feed.rates, isNull);
      expect(p.updates, 2);
      await t.pump(_second * 30);
      p.requests[2].response.complete(_quote);
      await t.pump();
      expect(feed.rates, _quote);
      feed.close();
      expect(feed.rates, isNull);
    },
  );
  testWidgets('HTTP cache age counts toward expiry even off the dashboard', (
    t,
  ) async {
    final p = _Provider();
    p.feed.show(true);
    p.requests.single.response.complete(
      FiatRates.decode(_json, cacheSeconds: 52),
    );
    await t.pump();
    p.feed.show(false);
    await t.pump(_second * 38);
    expect(p.feed.rates, isNull);
    await t.pump(_second * 80);
    expect(p.requests.length, 1);
    expect(p.updates, 1);
    p.feed.show(true);
    expect(p.requests.length, 2);
    p.feed.close();
    p.requests.last.response.complete(_quote);
    await t.pump();
    expect(p.feed.rates, isNull);
  });
  testWidgets(
    'One in-flight read, bounded retries and no late prices on lock',
    (t) async {
      final p = _Provider();
      p.feed
        ..pull()
        ..show(false);
      expect(p.requests, isEmpty);
      p.feed
        ..show(true)
        ..pull()
        ..show(false)
        ..show(true)
        ..pull();
      expect(p.requests.single.closed, isTrue);
      p.requests.single.response.complete(_quote);
      await t.pump();
      expect(p.feed.rates, isNull);
      await t.pump(_second * 10);
      expect(p.requests.length, 2);
      await t.pump(_second * 10);
      expect(p.requests.last.closed, isTrue);
      expect(p.feed.loading, isFalse);
      expect(p.feed.rates, isNull);
      expect(p.updates, 1); // End the initial chart wait after timeout.
      p.feed
        ..pull()
        ..pull();
      expect(p.requests.length, 3);
      p.feed.close();
      for (final request in p.requests.skip(1)) {
        expect(request.closed, isTrue);
        request.response.complete(_quote);
      }
      await t.pump(_second * 120);
      expect(p.updates, 1); // No additional updates after closing.
      expect(p.requests.length, 3);
    },
  );

  final android = TargetPlatformVariant.only(TargetPlatform.android);
  final row = find.byKey(const ValueKey('fiat-balance'));
  testWidgets(
    'Centred USD reserves its space, changes currency locally and respects privacy',
    (t) async {
      final f = MotionFixture();
      final p = _Provider();
      await f.start(t, prices: p.open);
      await t.pumpAndSettle();
      expect(p.requests, isEmpty);
      await f.unlock(t);
      await t.pumpAndSettle();
      BitcoinPanel panel() => t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
      expect(panel().value, '0.002 BTC');
      expect(panel().fiatValue, '—');
      expect(panel().fiatCode, 'USD');
      final original = t.getRect(find.byType(BitcoinPanel));
      final status = t.getCenter(find.text(panel().status));
      final amount = t.getCenter(find.byType(BalanceFigure));
      p.requests.single.response.complete(_quote);
      await t.pumpAndSettle();
      expect(t.getCenter(row).dx, closeTo(196.5, .1));
      expect(t.getCenter(row).dy, inExclusiveRange(amount.dy, status.dy));
      expect(t.getCenter(find.byType(BalanceFigure)), amount);
      expect(t.getCenter(find.text(panel().status)), status);
      expect(
        find.bySemanticsLabel(r'Approximately $98.65 USD'),
        findsOneWidget,
      );
      expect(find.text('≈'), findsOneWidget);
      for (final (title, iso, display) in [
        ('Australian dollar', 'AUD', r'A$151.27'),
        ('Euro', 'EUR', '€92.20'),
        ('US dollar', 'USD', r'$98.65'),
      ]) {
        await _tap(t, find.text('Settings'));
        if (iso == 'EUR') await _tap(t, find.text('sats'));
        await _tap(t, find.text('Fiat currency'));
        await _tap(t, find.text(title));
        await _tap(t, find.text('Wallet'));
        expect(panel().fiatCode, iso);
        expect(panel().fiatValue, display);
        expect(panel().value, iso == 'AUD' ? '0.002 BTC' : '200,000 sat');
        expect(t.getRect(find.byType(BitcoinPanel)), original);
        expect(p.requests.length, 1);
      }
      await _tap(t, find.byTooltip('Hide balance'));
      expect(row, findsNothing);
      expect(find.textContaining(r'$98.65', skipOffstage: false), findsNothing);
      expect(find.bySemanticsLabel(r'Approximately $98.65 USD'), findsNothing);
      await t.pump(_second * 61);
      expect(p.requests.length, 1);
      await _tap(t, find.byTooltip('Show balance'));
      expect(p.requests.length, 2);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(p.requests.last.closed, isTrue);
      p.requests.last.response.complete(_quote);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(row, findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  for (final mode in ['offline', 'required', 'hidden', 'ok']) {
    testWidgets(
      'Price access follows version check, visibility and session • $mode',
      (t) async {
        final f = MotionFixture();
        final p = _Provider();
        final permission = Completer<String>();
        var checks = 0;
        await f.start(t, prices: p.open, checkUpdates: true);
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('com.coinsnug.bitcoin/local'),
          (m) async {
            switch (m.method) {
              case 'checkStorage':
                return 'btc-mainnet-v1';
              case 'preferences':
                return mode == 'hidden' ? 129 : 0;
              case 'pending':
                return '';
              case 'readBalance':
                return null;
              case 'readFolio':
                return [0, 0, 0];
              case 'writeBalance':
                return true;
              case 'checkForUpdate':
                checks++;
                return permission.future;
              default:
                throw StateError(m.method);
            }
          },
        );
        await t.pumpAndSettle();
        expect(p.requests, isEmpty);
        if (mode == 'offline') {
          await _tap(t, find.byTooltip('Privacy and support'));
          expect(find.text('Fiat prices'), findsOneWidget);
          final offline = find.text('Unlock offline');
          await t.ensureVisible(offline);
          await t.pumpAndSettle();
          await t.tap(offline);
          for (
            var n = 0;
            n < 200 && find.text('Receive').evaluate().isEmpty;
            n++
          ) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await t.pump();
          }
          await t.pumpAndSettle();
          expect(find.text('Offline for this session'), findsOneWidget);
          expect(row, findsNothing);
          expect(checks, 0);
          expect(f.service.events, isEmpty);
          expect(p.requests, isEmpty);
        } else {
          await f.unlock(t);
          await t.pump();
          expect(checks, 1);
          expect(p.requests, isEmpty);
          permission.complete(mode == 'required' ? 'required' : 'ok');
          await t.pumpAndSettle();
          if (mode == 'required') {
            expect(p.requests, isEmpty);
            expect(f.service.events, isEmpty);
          } else {
            if (mode == 'hidden') {
              expect(p.requests, isEmpty);
              expect(row, findsNothing);
              await _tap(t, find.byTooltip('Show balance'));
              p.requests.single.response.complete(_quote);
              await t.pumpAndSettle();
              expect(find.text('€92.20'), findsOneWidget);
              expect(find.text('EUR'), findsOneWidget);
            } else {
              p.requests.single.response.completeError(
                TimeoutException('no rate'),
              );
              await t.pumpAndSettle();
              final panel = t.widget<BitcoinPanel>(find.byType(BitcoinPanel));
              expect(panel.value, '0.002 BTC');
              expect(panel.fiatValue, '—');
              expect(find.text('≈'), findsNothing);
              expect(find.text('Send').hitTestable(), findsOneWidget);
              await _tap(t, find.text('Receive'));
              await t.pump(_second * 61);
              expect(p.requests.length, 1);
              await _tap(t, find.byType(BackButton));
              expect(p.requests.length, 2);
              p.requests.last.response.complete(_quote);
              await t.pumpAndSettle();
              expect(find.text(r'$98.65'), findsOneWidget);
            }
          }
        }
        await _tap(t, find.byTooltip('Lock'));
        final last = p.requests.length;
        await t.pump(_second * 92);
        expect(p.requests.length, last);
        expect(row, findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
      },
      variant: android,
    );
  }
}
