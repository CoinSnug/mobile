import 'dart:convert';
import 'package:coinsnug_btc/pending_sends.dart';
import 'package:coinsnug_btc/wallet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'accounting11821_test.dart' as data;
import 'wallet_test.dart' as vector;

void main() {
  final first = data.a;
  final second = Plan.make(
    vector.a,
    data.box.available(data.allPages(2)),
    vector.b,
    7000,
    2,
  );

  test(
    'Preparing preserves existing holds, including an uncertain earlier transfer',
    () {
      for (final prior in [data.box, Outbox.empty.reserve(first)]) {
        final attempt = prior.prepare(second);
        final staged = Outbox.decode(attempt.staged.raw);
        expect(staged.beforeDispatch!.raw, prior.raw);
        expect(staged.items.keys, [first.txid, second.txid]);
        expect(
          () => staged.reserve(second, retry: second.txid),
          throwsFormatException,
        );
        expect(Outbox.decode(attempt.dispatch.raw).beforeDispatch, isNull);
        expect(attempt.dispatch.available(data.allPages(2)), isEmpty);
        expect(prior.prepare(second).staged.raw, isNot(attempt.staged.raw));
        expect(prior.prepare(second).dispatch.raw, isNot(attempt.dispatch.raw));
        final retry = attempt.dispatch.reserve(second, retry: second.txid);
        expect(retry.raw, isNot(attempt.dispatch.raw));
        expect(retry.available(data.allPages(2)), isEmpty);
        expect(Outbox.decode(retry.raw).beforeDispatch, isNull);
      }
    },
  );

  test(
    'Malformed preparations and tags on acknowledged payments never load',
    () {
      final record = jsonDecode(data.box.prepare(second).staged.raw) as List;
      final accepted = jsonDecode(data.box.raw);
      for (final bad in [
        ['unknown', ...record.skip(1)],
        [record[0], 'bogus', record[2], record[3]],
        [record[0], record[1], first.txid, record[3]],
        [record[0], record[1], first.txid, accepted],
        [record[0], record[1], first.txid, []],
      ]) {
        expect(() => Outbox.decode(jsonEncode(bad)), throwsFormatException);
      }
      expect(
        Outbox.decode(Outbox.empty.reserve(first).raw).beforeDispatch,
        isNull,
      );
      expect(Outbox.decode(first.txid).beforeDispatch, isNull);
    },
  );

  for (final dispatched in [false, true]) {
    testWidgets(
      'Restart with a prior payment and second payment dispatched = $dispatched',
      (t) async {
        final attempt = data.box.prepare(second);
        final h = data.Harness(
          data.allPages(2),
          dispatched ? attempt.dispatch.raw : attempt.staged.raw,
        );
        await h.open(t);
        expect(
          find
              .textContaining(
                dispatched ? 'Status uncertain.' : 'Nothing sent.',
              )
              .hitTestable(),
          findsOneWidget,
        );
        expect(h.journal, dispatched ? attempt.dispatch.raw : data.box.raw);
        expect(
          find.textContaining(dispatched ? '2 sends pending' : 'Send pending'),
          findsOneWidget,
        );
        expect(find.text('Checking payment status'), findsNothing);
        expect(find.text('Review same transaction'), findsNothing);
        await data.tap(t, 'Activity');
        expect(
          find.text('Checking payment status'),
          dispatched ? findsOneWidget : findsNothing,
        );
        if (dispatched) {
          expect(find.text('2 sends · View attempt times'), findsOneWidget);
          expect(find.text('Review same transaction'), findsOneWidget);
          // Recovery for the missing second send sits above the timeline.
          await t.drag(find.byType(CustomScrollView), const Offset(0, -500));
          await t.pumpAndSettle();
        }
        expect(find.text('Pending'), findsOneWidget);
        await data.tap(t, 'Wallet');
        await data.tap(t, 'Send');
        expect(
          find.text(dispatched ? 'Available · 0 BTC' : 'Available · 0.001 BTC'),
          findsOneWidget,
        );
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
