import 'dart:async';

import 'package:coinsnug_btc/assets.dart';
import 'package:coinsnug_btc/movement.dart';
import 'package:coinsnug_btc/native_rpc.dart' show TokenPage;
import 'package:coinsnug_btc/token_holdings.dart';
import 'package:coinsnug_btc/token_ledger.dart';
import 'package:flutter_test/flutter_test.dart';

const today = 21000;
const eth = TokenSpec(
  network: Asset.eth,
  address: '0x1111111111111111111111111111111111111111',
  symbol: 'TEST',
  decimals: 18,
);
const bnb = TokenSpec(
  network: Asset.bnb,
  address: '0x1111111111111111111111111111111111111111',
  symbol: 'TEST',
  decimals: 18,
);
const sol = TokenSpec(
  network: Asset.sol,
  address: 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v',
  symbol: 'TEST',
  decimals: 6,
);
TokenSpec line(String currency) => TokenSpec(
  network: Asset.xrp,
  address: 'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh',
  symbol: 'TEST',
  currency: currency,
  decimals: 96,
);

Movement transfer(
  TokenSpec token,
  int id,
  int age,
  BigInt change, {
  int second = 0,
  int? timestamp,
  bool local = false,
  bool failed = false,
  bool missing = false,
}) => Movement(
  asset: token.network,
  token: token,
  id: '0x${id.toRadixString(16).padLeft(64, '0')}',
  time: timestamp ?? ((today - age) * Duration.secondsPerDay + second),
  height: 1000 - age,
  delta: change,
  fee: change.isNegative ? BigInt.from(21000) : BigInt.zero,
  local: local,
  failed: failed,
  missing: missing,
);

void main() {
  late TokenLedger ledger;
  setUp(() => ledger = TokenLedger());
  tearDown(() => ledger.dispose());

  Map<int, BigInt> closes(TokenSpec token, BigInt observed, {int days = 3}) =>
      tokenHoldings(
        token: token,
        observed: observed,
        ledger: ledger,
        today: today,
        days: days,
      );

  Future<void> sync(
    TokenSpec token,
    List<Movement> rows, {
    String? next,
    bool complete = true,
    bool older = false,
    bool retry = false,
  }) async {
    ledger.sync(
      [token],
      (_, _) async =>
          TokenPage(rows: rows, tip: 1010, next: next, complete: complete),
      older: older,
      retry: retry,
      refresh: !older && !retry,
    );
    await Future<void>.delayed(Duration.zero);
  }

  test(
    'Automatic chart paging stops at a covered date, a gap or the end',
    () async {
      await sync(eth, [transfer(eth, 1, 10, BigInt.one)], next: 'older');
      expect(ledger.needsHistory(eth, today - 7), isFalse);
      expect(ledger.needsHistory(eth, today - 30), isTrue);
      await sync(eth, [], older: true, complete: false, next: 'tail');
      expect(ledger.needsHistory(eth, today - 30), isFalse);
      await sync(eth, [], retry: true);
      expect(ledger.needsHistory(eth, today - 90), isFalse);
      await sync(sol, [transfer(sol, 1, 40, BigInt.one)], next: 'next-account');
      expect(ledger.needsHistory(sol, today - 30), isTrue);
    },
  );

  test(
    'UTC boundaries reverse exact base units once, including a sale to zero today',
    () async {
      final amount = (BigInt.one << 180) + BigInt.one;
      final debit = transfer(eth, 3, 0, -amount);
      await sync(eth, [
        debit,
        debit,
        transfer(eth, 2, 1, BigInt.one, second: 86399),
        transfer(eth, 1, 2, amount - BigInt.one),
      ]);
      expect(closes(eth, BigInt.zero), {
        today - 1: amount,
        today - 2: amount - BigInt.one,
        today - 3: BigInt.zero,
      });
      expect(closes(eth, BigInt.zero, days: 1), {today - 1: amount});
      expect(closes(eth, BigInt.zero, days: 0), isEmpty);
    },
  );

  test(
    'Trust line balances retain signed 96-place units and exact issuer currency identity',
    () async {
      final usd = line('USD'), lower = line('usd');
      final whole = BigInt.from(10).pow(96), dust = BigInt.from(10).pow(15);
      ledger.sync(
        [usd, lower],
        (token, _) async => TokenPage(
          tip: 1010,
          rows: [
            transfer(token, 1, 2, token == usd ? -whole : dust),
            transfer(token, 2, 0, token == usd ? whole : -dust),
          ],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(closes(usd, BigInt.zero)[today - 1], -whole);
      expect(closes(lower, BigInt.zero)[today - 1], dust);
      expect(closes(usd, BigInt.zero)[today - 3], BigInt.zero);
      expect(closes(line('EUR'), BigInt.zero), isEmpty);
    },
  );

  test(
    'One bad contract cannot erase or supply history for another network with the same label',
    () async {
      final debit = transfer(eth, 2, 0, -BigInt.one);
      final credit = transfer(eth, 1, 2, BigInt.two);
      ledger.sync([
        eth,
        bnb,
      ], (token, _) async => TokenPage(tip: 1010, rows: [debit, credit]));
      await Future<void>.delayed(Duration.zero);
      expect(ledger.partial, isTrue);
      expect(closes(eth, BigInt.one)[today - 1], BigInt.two);
      expect(closes(bnb, BigInt.one), isEmpty);
      expect(closes(eth, BigInt.zero), isEmpty);
      final wrongScale = TokenSpec(
        network: eth.network,
        address: eth.address,
        symbol: eth.symbol,
        decimals: 2,
      );
      expect(closes(wrongScale, BigInt.one), isEmpty);
    },
  );

  test(
    'A verified prefix stops at its oldest day and a successful retry reconnects the older tail',
    () async {
      final sale = transfer(bnb, 3, 0, -BigInt.two);
      final second = transfer(bnb, 2, 1, BigInt.one);
      final initial = transfer(bnb, 1, 2, BigInt.one);
      await sync(bnb, [sale, second], next: 'a');
      expect(closes(bnb, BigInt.zero), {today - 1: BigInt.two});
      await sync(bnb, [], next: 'b', older: true, complete: false);
      await sync(bnb, [initial], older: true);
      expect(ledger.rows, hasLength(3));
      expect(ledger.partial, isTrue);
      expect(closes(bnb, BigInt.zero), {today - 1: BigInt.two});
      await sync(bnb, [second], next: 'b', retry: true);
      expect(ledger.partial, isFalse);
      expect(closes(bnb, BigInt.zero), {
        today - 1: BigInt.two,
        today - 2: BigInt.one,
        today - 3: BigInt.zero,
      });
    },
  );

  test(
    'SPL pages can interleave wallet and associated token account history',
    () async {
      final initial = transfer(sol, 1, 3, BigInt.two);
      await sync(sol, [initial], next: 'wallet');
      expect(closes(sol, BigInt.one), isEmpty);
      await sync(sol, [initial, transfer(sol, 2, 0, -BigInt.one)], older: true);
      expect(closes(sol, BigInt.one).values, everyElement(BigInt.two));
      expect(closes(sol, BigInt.one), hasLength(3));
    },
  );

  test(
    'Absent, unresolved, contradictory and empty histories differ from verified zero',
    () async {
      expect(closes(eth, BigInt.zero), isEmpty);
      await sync(eth, [], complete: false);
      expect(closes(eth, BigInt.zero), isEmpty);
      await sync(eth, [], retry: true);
      expect(closes(eth, BigInt.zero), hasLength(3));
      expect(closes(eth, BigInt.one), isEmpty);
      await sync(eth, [transfer(eth, 1, 1, BigInt.two)]);
      await sync(eth, [transfer(eth, 1, 1, BigInt.one)]);
      expect(ledger.partial, isTrue);
      expect(ledger.rows.single.delta, BigInt.two);
      expect(closes(eth, BigInt.one), isEmpty);
      await sync(eth, [], retry: true);
      expect(ledger.rows.single.delta, BigInt.two);
      expect(closes(eth, BigInt.zero), isEmpty);
    },
  );

  test(
    'Pending local holds, missing entries, failed calls and bad times never inflate inventory',
    () async {
      for (final movement in [
        transfer(eth, 1, 0, BigInt.one, local: true),
        transfer(eth, 1, 0, BigInt.one, missing: true),
        transfer(eth, 1, 0, BigInt.one, failed: true),
        transfer(eth, 2, 0, BigInt.one, timestamp: 0),
        transfer(eth, 3, -1, BigInt.one),
      ]) {
        await sync(eth, [movement]);
        expect(closes(eth, BigInt.one), isEmpty);
      }
    },
  );

  test(
    'An in-flight or failed head blocks valuation without clearing activity',
    () async {
      final movement = transfer(eth, 1, 2, BigInt.one);
      await sync(eth, [movement]);
      final refresh = Completer<TokenPage>();
      ledger.sync([eth], (_, _) => refresh.future, refresh: true);
      expect(closes(eth, BigInt.one), isEmpty);
      refresh.completeError(const FormatException());
      await Future<void>.delayed(Duration.zero);
      expect(ledger.rows.single, movement);
      expect(closes(eth, BigInt.one), isEmpty);
      await sync(eth, [movement], retry: true);
      expect(closes(eth, BigInt.one)[today - 1], BigInt.one);
      await sync(eth, [transfer(eth, 1, 2, BigInt.one, timestamp: 0)]);
      expect(closes(eth, BigInt.one)[today - 1], BigInt.one);
      await sync(eth, [transfer(eth, 2, 3, BigInt.one)], next: 'new-tail');
      expect(ledger.rows, hasLength(2));
      expect(closes(eth, BigInt.two), isEmpty);
    },
  );

  test(
    'An invalid negative ERC balance leaves a gap and a cyclic cursor never completes',
    () async {
      await sync(eth, [
        transfer(eth, 3, 0, BigInt.two),
        transfer(eth, 2, 2, BigInt.one),
      ], next: 'a');
      expect(closes(eth, BigInt.one), isEmpty);
      expect(closes(eth, BigInt.two), isEmpty);
      expect(closes(eth, -BigInt.one), isEmpty);
      await sync(eth, [], next: 'b', older: true);
      await sync(eth, [], next: 'a', older: true);
      expect(ledger.partial, isTrue);
      expect(ledger.coverage(eth)?.exhausted, isFalse);
    },
  );
}
