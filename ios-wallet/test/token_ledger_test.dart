import 'dart:async';
import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/native_rpc.dart' show TokenPage;
import 'package:coinsnug_btc/portfolio.dart';
import 'package:coinsnug_btc/payment_log.dart';
import 'package:coinsnug_btc/token_ledger.dart';
import 'package:flutter_test/flutter_test.dart';

TokenSpec _token(String byte, {Asset network = Asset.eth, int decimals = 6}) =>
    TokenSpec(
      network: network,
      address: '0x${byte * 40}',
      symbol: 'LOCAL',
      decimals: decimals,
    );
Movement _row(TokenSpec t, int amount, {String byte = 'a', int height = 90}) =>
    Movement(
      asset: t.network,
      token: t,
      id: '0x${byte * 64}',
      time: 100,
      height: height,
      delta: BigInt.from(amount),
      fee: BigInt.zero,
    );
Future<void> _tick() => Future<void>.delayed(Duration.zero);

void main() {
  test('Token quantities preserve all raw units and reject lossy inputs', () {
    for (final scale in [0, 1, 6, 18, 77, 255]) {
      final spec = _token('1', decimals: scale);
      for (final v in [BigInt.one, (BigInt.one << 256) - BigInt.one]) {
        expect(spec.parseAmount(spec.format(v, unit: false)), v);
      }
      for (final value in [
        '1e3',
        '${BigInt.one << 256}',
        '-1',
        '0',
        '0.${'0' * scale}1',
      ]) {
        expect(() => spec.parseAmount(value), throwsFormatException);
      }
    }
    const line = TokenSpec(
      network: Asset.xrp,
      address: 'issuer',
      currency: 'USD',
      symbol: 'USD',
      decimals: 96,
    );
    for (final value in [
      '0.${'0' * 80}1',
      '1${'0' * 95}',
      '12.34567890123456',
    ]) {
      expect(line.format(line.parseAmount(value), unit: false), value);
    }
    for (final value in [
      '0.${'0' * 81}1',
      '1${'0' * 96}',
      '1.2345678901234567',
    ]) {
      expect(() => line.parseAmount(value), throwsFormatException);
    }
  });
  test(
    'One receipt may involve two contracts sharing a label and one native fee',
    () {
      final a = _token('1'),
          b = _token('2'),
          c = _token('1', network: Asset.bnb);
      final outgoing = _row(a, -1234567), incoming = _row(b, 2000000);
      final fee = Movement(
        asset: Asset.eth,
        id: incoming.id,
        time: 100,
        height: 90,
        delta: BigInt.from(-9),
        fee: BigInt.from(9),
      );
      final local = NativeReservation(
        asset: Asset.eth,
        id: outgoing.id,
        cap: BigInt.zero,
        gasCap: BigInt.one,
        amount: BigInt.from(1234567),
        fee: BigInt.from(20),
        time: 90,
        nonce: 0,
        token: a,
      );
      final log = NetworkLog(Asset.eth)..rows[fee.key] = fee;
      final rows = reconcileActivity(
        PaymentLog.empty,
        [log],
        [local],
        (a, id) => NativeStatus.success,
        tokens: [outgoing, incoming, _row(c, 5), incoming],
      );
      expect(rows.length, 4);
      expect(filteredRows(rows, null), hasLength(3));
      expect(filteredRows(rows, null, outgoing: true), [outgoing]);
      expect(filteredRows(rows, Asset.eth), [fee]);
      expect(filteredRows(rows, Asset.bnb), isEmpty);
      expect(outgoing.format(outgoing.displayAmount!), '1.234567 LOCAL');
      expect(outgoing.local, isFalse);
      expect(incoming.outgoing, isFalse);
    },
  );
  test(
    'A partial token page can be retried, paged and refreshed without losing other transfers',
    () async {
      final ledger = TokenLedger();
      addTearDown(ledger.dispose);
      final t = _token('3');
      var tries = 0;
      Future<TokenPage> read(TokenSpec spec, String? cursor) async {
        tries++;
        if (cursor == null)
          return TokenPage(rows: [_row(t, 1)], tip: 100, next: 'page2');
        if (tries == 2) throw const FormatException();
        return TokenPage(
          rows: [
            _row(t, 1),
            _row(t, -2, byte: 'b'),
          ],
          tip: 100,
        );
      }

      ledger.sync([t], read);
      ledger.sync([t], read, refresh: true);
      await _tick();
      expect(tries, 1);
      expect(ledger.hasNext, isTrue);
      ledger.sync([t], read, older: true);
      await _tick();
      expect(ledger.partial, isTrue);
      expect(ledger.rows, hasLength(1));
      ledger.sync([t], read, retry: true);
      await _tick();
      expect(ledger.partial, isFalse);
      expect(ledger.rows, hasLength(2));
      ledger.sync([t], read, refresh: true);
      await _tick();
      expect(ledger.hasNext, isFalse);
      expect(ledger.rows, hasLength(2));
    },
  );
  test(
    'A truncated refresh shows new verified rows alongside old finalized rows and disables chart coverage',
    () async {
      final ledger = TokenLedger();
      addTearDown(ledger.dispose);
      final t = _token('1');
      final old = _row(t, 5);
      final latest = _row(t, 8, byte: 'b', height: 110);
      ledger.sync([t], (_, _) async => TokenPage(rows: [old], tip: 100));
      await _tick();
      ledger.sync(
        [t],
        (_, _) async => TokenPage(rows: [latest], tip: 120),
        refresh: true,
      );
      await _tick();
      expect(ledger.rows, unorderedEquals([old, latest]));
      expect(ledger.partial, isTrue);
      expect(ledger.canRetry, isTrue);
      expect(ledger.coverage(t), isNull);
      ledger.sync([t], (_, cursor) async {
        expect(cursor, isNull);
        return TokenPage(rows: [latest, old], tip: 120);
      }, retry: true);
      expect(ledger.canRetry, isFalse);
      await _tick();
      expect(ledger.coverage(t)?.exhausted, isTrue);
      expect(ledger.partial, isFalse);
      expect(ledger.rows, hasLength(2));
    },
  );

  test(
    'A missing finalized tail can be retried while another token is still loading',
    () async {
      final ledger = TokenLedger();
      addTearDown(ledger.dispose);
      final t = _token('1'), slow = _token('2');
      final pending = Completer<TokenPage>();
      final old = _row(t, 1);
      final latest = _row(t, 2, byte: 'b', height: 110);
      final tail = _row(t, 3, byte: 'c', height: 72);
      var refreshed = false, fixed = false;
      Future<TokenPage> read(TokenSpec token, String? cursor) async {
        if (token.id == slow.id) return pending.future;
        if (!refreshed) return TokenPage(rows: [old], tip: 100);
        if (cursor == null)
          return TokenPage(rows: [latest], tip: 120, next: 'tail');
        return TokenPage(rows: [if (fixed) old, tail], tip: 120);
      }

      void sync({
        bool older = false,
        bool refresh = false,
        bool retry = false,
      }) => ledger.sync(
        [t, slow],
        read,
        older: older,
        refresh: refresh,
        retry: retry,
      );
      sync();
      await _tick();
      refreshed = true;
      sync(refresh: true);
      await _tick();
      sync(older: true);
      await _tick();
      expect(ledger.busy, isTrue);
      expect(ledger.canRetry, isTrue);
      expect(ledger.rows, unorderedEquals([old, latest, tail]));
      expect(ledger.coverage(t), isNull);
      fixed = true;
      sync(retry: true);
      await _tick();
      expect(ledger.canPage, isTrue);
      sync(older: true);
      pending.complete(const TokenPage(rows: [], tip: 90));
      await _tick();
      expect(ledger.partial, isFalse);
      expect(ledger.coverage(t)?.exhausted, isTrue);
      expect(ledger.rows, unorderedEquals([old, latest, tail]));
    },
  );

  test(
    'Closing or removing a token discards late reads, including same-name contracts',
    () async {
      final ledger = TokenLedger();
      final a = _token('a'), b = _token('b');
      final waiting = Completer<TokenPage>();
      ledger.sync([a], (_, _) => waiting.future);
      ledger.sync([b], (_, _) async => TokenPage(rows: [_row(a, 1)], tip: 100));
      waiting.complete(TokenPage(rows: [_row(a, 2)], tip: 100));
      await _tick();
      expect(ledger.rows, isEmpty);
      expect(ledger.partial, isTrue);
      final late = Completer<TokenPage>();
      ledger.sync([b], (_, _) => late.future, retry: true);
      ledger.dispose();
      late.complete(TokenPage(rows: [_row(b, 3)], tip: 100));
      await _tick();
      expect(ledger.rows, isEmpty);
    },
  );

  test(
    'A custom token keeps its rows but waits for the verified head before rebuilding valuations',
    () async {
      final ledger = TokenLedger();
      addTearDown(ledger.dispose);
      final t = _token('1');
      final first = _row(t, 8);
      ledger.sync([t], (_, _) async => TokenPage(rows: [first], tip: 100));
      await _tick();
      final waiting = Completer<TokenPage>();
      ledger.sync([t], (_, _) => waiting.future, refresh: true);
      expect(ledger.loading(t), isTrue);
      expect(ledger.rows.single, same(first));
      expect(ledger.coverage(t), isNull);
      waiting.complete(TokenPage(rows: [_row(t, 8)], tip: 101));
      await _tick();
      expect(ledger.coverage(t)?.rows.single, same(first));
      expect(ledger.rows, hasLength(1));
    },
  );
}
